from __future__ import annotations

import asyncio
import hashlib
import hmac
import logging
import os
import time
from collections import deque
from dataclasses import dataclass

import httpx
from fastapi import Depends, FastAPI, Header, HTTPException, Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from .providers import (AISettings, CommonsProvider, DictionaryEntry,
                        DictionaryProvider, OpenAICompatibleProvider)
from .schemas import (EnrichRequest, EnrichResponse, EnrichmentData, HealthResponse,
                      ImageSearchRequest, ImageSearchResponse, SourceAttribution)

logging.basicConfig(level=os.getenv("LOG_LEVEL", "INFO"))
# httpx logs the full request URL at INFO, including dictionary terms in path segments.
# Keep provider traffic metadata out of logs; application logs retain request IDs only.
logging.getLogger("httpx").setLevel(logging.WARNING)
logger = logging.getLogger("lexora.api")


@dataclass(frozen=True)
class Config:
    device_token: str
    requests_per_minute: int
    max_request_bytes: int
    timeout: float


def load_config() -> Config:
    return Config(device_token=os.getenv("DEVICE_TOKEN", "").strip(),
        requests_per_minute=max(1, min(120, int(os.getenv("REQUESTS_PER_MINUTE", "24")))),
        max_request_bytes=max(2048, min(64000, int(os.getenv("MAX_REQUEST_BYTES", "16000")))),
        timeout=max(5.0, min(60.0, float(os.getenv("REQUEST_TIMEOUT_SECONDS", "32")))))


config = load_config()
dictionary_provider: DictionaryProvider = DictionaryProvider()
commons_provider: CommonsProvider = CommonsProvider()
ai_provider = OpenAICompatibleProvider(AISettings(
    base_url=os.getenv("AI_BASE_URL", "https://apivn.vn/v1").strip(),
    model=os.getenv("AI_MODEL", "").strip(),
    api_key=os.getenv("AI_API_KEY", "").strip(), timeout=config.timeout))

app = FastAPI(title="Lexora private enrichment service", version="1.0.0",
              description="Stateless enrichment for a user-owned, on-device English notebook.")
bearer = HTTPBearer(auto_error=False)
rate_events: dict[str, deque[float]] = {}
idempotency_cache: dict[str, tuple[float, str, EnrichResponse]] = {}
idempotency_lock = asyncio.Lock()


@app.middleware("http")
async def request_size_guard(request: Request, call_next):
    declared = request.headers.get("content-length")
    if declared:
        try:
            if int(declared) > config.max_request_bytes:
                return _json_error(413, "request_too_large", "Yêu cầu vượt giới hạn kích thước.")
        except ValueError:
            return _json_error(400, "invalid_content_length", "Content-Length không hợp lệ.")
    response = await call_next(request)
    return response


def _json_error(status: int, code: str, message: str):
    from fastapi.responses import JSONResponse
    return JSONResponse(status_code=status, content={"error": {"code": code, "message": message}})


async def require_device(credentials: HTTPAuthorizationCredentials | None = Depends(bearer)) -> str:
    if not config.device_token:
        raise HTTPException(status_code=503, detail={"code": "device_auth_not_configured",
                                                    "message": "DEVICE_TOKEN chưa được cấu hình trên backend."})
    supplied = credentials.credentials if credentials and credentials.scheme.lower() == "bearer" else ""
    if not hmac.compare_digest(supplied.encode(), config.device_token.encode()):
        raise HTTPException(status_code=401, detail={"code": "invalid_device_token",
                                                    "message": "Token thiết bị không hợp lệ."},
                            headers={"WWW-Authenticate": "Bearer"})
    token_fingerprint = hashlib.sha256(supplied.encode()).hexdigest()[:20]
    now = time.monotonic()
    events = rate_events.setdefault(token_fingerprint, deque())
    while events and events[0] <= now - 60:
        events.popleft()
    if len(events) >= config.requests_per_minute:
        retry_after = max(1, int(60 - (now - events[0])))
        raise HTTPException(status_code=429, detail={"code": "rate_limited",
            "message": "Đã đạt giới hạn yêu cầu cho thiết bị."}, headers={"Retry-After": str(retry_after)})
    events.append(now)
    return token_fingerprint


@app.get("/health", response_model=HealthResponse)
async def health() -> HealthResponse:
    return HealthResponse()


@app.post("/v1/enrich", response_model=EnrichResponse)
async def enrich(payload: EnrichRequest, _device: str = Depends(require_device),
                 idempotency_header: str | None = Header(default=None, alias="Idempotency-Key")) -> EnrichResponse:
    if idempotency_header and idempotency_header != payload.requestId:
        raise HTTPException(status_code=409, detail={"code": "idempotency_mismatch",
                                                    "message": "Idempotency-Key không khớp requestId."})
    now = time.monotonic()
    request_json = payload.model_dump_json()
    fingerprint = hashlib.sha256(request_json.encode()).hexdigest()
    cache_key = f"{payload.requestId}:{payload.revision}"
    async with idempotency_lock:
        for key, (expiry, _, _) in list(idempotency_cache.items()):
            if expiry <= now:
                idempotency_cache.pop(key, None)
        cached = idempotency_cache.get(cache_key)
        if cached:
            if cached[1] != fingerprint:
                raise HTTPException(status_code=409, detail={"code": "idempotency_conflict",
                    "message": "requestId đã được dùng cho nội dung khác."})
            return cached[2].model_copy(deep=True)

    entries: list[DictionaryEntry] = []
    warnings: list[str] = []
    errors: dict[str, str] = {}
    sources: list[SourceAttribution] = []
    data = EnrichmentData()
    if payload.input.kind in {"word", "phrase"} and payload.input.term:
        try:
            entries = await dictionary_provider.lookup(payload.input.term)
            if entries:
                sources.append(SourceAttribution(id="dictionaryapi-dev", provider="Free Dictionary API",
                    label="Dữ liệu từ điển tiếng Anh", url=entries[0].source_url, kind="dictionary"))
                data.partOfSpeech = entries[0].part_of_speech
                data.ipa = next((entry.ipa for entry in entries if entry.ipa), None)
                data.pronunciationAudioURL = next((entry.audio_url for entry in entries if entry.audio_url), None)
                data.dictionaryDefinitions = list(dict.fromkeys(
                    definition for entry in entries for definition in entry.definitions))[:8]
            else:
                warnings.append("Không tìm thấy mục từ trong nguồn từ điển đã cấu hình; chưa thể xác minh chính tả.")
        except httpx.TimeoutException:
            warnings.append("Nguồn từ điển hết thời gian chờ; các phần còn lại vẫn có thể dùng.")
            errors["dictionary"] = "timeout"
        except (httpx.HTTPError, ValueError):
            warnings.append("Nguồn từ điển tạm thời không khả dụng.")
            errors["dictionary"] = "unavailable"

    ai_used = False
    if ai_provider.configured:
        try:
            generated = await ai_provider.enrich(payload, entries)
            # Never allow a model response to invent externally verified metadata.
            generated.ipa = data.ipa
            generated.pronunciationAudioURL = data.pronunciationAudioURL
            generated.dictionaryDefinitions = data.dictionaryDefinitions
            data = generated
            ai_used = True
        except httpx.TimeoutException:
            warnings.append("Model hết thời gian chờ. Dữ liệu từ điển nếu có vẫn được giữ.")
            errors["ai"] = "timeout"
        except httpx.HTTPStatusError as exc:
            status = exc.response.status_code
            if status == 429:
                retry = exc.response.headers.get("Retry-After", "30")
                raise HTTPException(status_code=429, detail={"code": "provider_rate_limited",
                    "message": "Nhà cung cấp đang giới hạn yêu cầu."}, headers={"Retry-After": retry}) from exc
            if status in {401, 403}:
                raise HTTPException(status_code=424, detail={"code": "provider_auth_failed",
                    "message": "Thông tin xác thực nhà cung cấp không được chấp nhận."}) from exc
            if status >= 500:
                raise HTTPException(status_code=502, detail={"code": "provider_unavailable",
                    "message": "Nhà cung cấp model tạm thời không khả dụng."}) from exc
            warnings.append("Model không chấp nhận yêu cầu này; có thể sửa cấu hình hoặc thử lại.")
            errors["ai"] = "request_rejected"
        except (ValueError, httpx.HTTPError):
            warnings.append("Model trả về dữ liệu không hợp lệ hoặc không khả dụng.")
            errors["ai"] = "invalid_or_unavailable"
    else:
        warnings.append("AI chưa được cấu hình. Có thể dùng dữ liệu từ điển hoặc tiếp tục nhập offline.")
        errors["ai"] = "not_configured"

    not_applicable = [field for field in data.notApplicableFields if field in payload.fields]
    missing = [field for field in payload.fields if field not in not_applicable and
               not _field_present(field, payload, data)]

    if payload.input.kind == "word" or payload.input.kind == "phrase":
        if payload.input.meaningVi:
            validation = "userProvided"
            status = "ready" if ai_used and not missing else "partial"
        else:
            validation = "dictionarySupported" if entries else "unverified"
            status = "needsReview"
            missing = []
            if data.candidateSenses:
                warnings.append("Có nhiều nghĩa khả dĩ; hãy chọn nghĩa trước khi tạo nội dung sâu.")
    else:
        validation = "unverified"
        status = "ready" if ai_used and not missing else "partial"

    result = EnrichResponse(requestId=payload.requestId, revision=payload.revision,
        kind=payload.input.kind, status=status, validation=validation, data=data,
        sources=sources, warnings=warnings, errors=errors,
        missingFields=missing, notApplicableFields=not_applicable)
    async with idempotency_lock:
        idempotency_cache[cache_key] = (time.monotonic() + 900, fingerprint, result)
    logger.info("enrichment_complete request_id=%s revision=%d status=%s sources=%d",
                payload.requestId, payload.revision, status, len(sources))
    return result


def _field_present(field: str, request: EnrichRequest, data: EnrichmentData) -> bool:
    if field == "meaning":
        return bool(request.input.meaningVi or data.suggestedMeaningVi or data.candidateSenses)
    if field == "definition": return bool(data.definitionEn)
    if field == "examples": return bool(data.examples)
    if field == "forms": return bool(data.forms)
    if field == "collocations": return bool(data.collocations)
    if field == "translation": return bool(data.english or data.vietnamese)
    if field == "explanation": return bool(data.explanation)
    if field == "chunks": return bool(data.chunks)
    if field == "usage": return bool(data.usageExplanation or data.structures)
    if field == "memory": return bool(data.memoryTip)
    if field == "wordFamily": return bool(data.wordFamily)
    if field == "synonyms": return bool(data.synonyms)
    if field == "antonyms": return bool(data.antonyms)
    if field == "structures": return bool(data.structures)
    if field == "registerNotes": return bool(data.registerNotes)
    if field == "confusableWords": return bool(data.confusableWords)
    if field == "commonMistakes": return bool(data.commonMistakes)
    if field == "stress": return bool(data.stress)
    if field == "syllables": return data.syllables is not None
    if field == "usageExplanation": return bool(data.usageExplanation)
    if field == "memoryTip": return bool(data.memoryTip)
    if field == "themedExamples": return bool(data.themedExamples)
    if field == "correction": return bool(data.correctionSuggestion)
    return True


@app.post("/v1/images/search", response_model=ImageSearchResponse)
async def search_images(payload: ImageSearchRequest, _device: str = Depends(require_device)) -> ImageSearchResponse:
    try:
        candidates = await commons_provider.search(payload.term, payload.meaningVi, payload.limit)
    except httpx.TimeoutException as exc:
        raise HTTPException(status_code=504, detail={"code": "commons_timeout", "message": "Wikimedia Commons hết thời gian chờ."}) from exc
    except httpx.HTTPStatusError as exc:
        if exc.response.status_code == 429:
            raise HTTPException(status_code=429, detail={"code": "commons_rate_limited", "message": "Commons đang giới hạn yêu cầu."},
                headers={"Retry-After": exc.response.headers.get("Retry-After", "30")}) from exc
        raise HTTPException(status_code=502, detail={"code": "commons_unavailable", "message": "Wikimedia Commons tạm thời không khả dụng."}) from exc
    except RuntimeError as exc:
        raise HTTPException(status_code=503, detail={"code": "commons_contact_required",
            "message": "Cấu hình WIKIMEDIA_USER_AGENT với email liên hệ thật của người vận hành."}) from exc
    except (httpx.HTTPError, ValueError) as exc:
        raise HTTPException(status_code=502, detail={"code": "commons_unavailable", "message": "Không đọc được kết quả Commons."}) from exc
    logger.info("image_search_complete request_id=%s candidates=%d", payload.requestId, len(candidates))
    return ImageSearchResponse(requestId=payload.requestId, candidates=candidates,
        warnings=[] if candidates else ["Không có ảnh phù hợp. Hãy chọn ảnh riêng hoặc bỏ qua."])

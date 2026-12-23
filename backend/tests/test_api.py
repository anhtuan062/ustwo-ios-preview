from __future__ import annotations

import pytest
from httpx import ASGITransport, AsyncClient

from app import main
from app.main import Config
from app.providers import DictionaryEntry
from app.schemas import EnrichmentData, Example, ImageCandidate


class DictionaryFixture:
    async def lookup(self, term: str):
        assert term == "bank"
        return [DictionaryEntry("noun", ["the land alongside a river"], "/bæŋk/", None,
                                "https://dictionaryapi.dev/api/v2/entries/en/bank")]


class AIProviderFixture:
    configured = True

    async def enrich(self, request, dictionary_entries):
        assert request.input.raw == "bank - bờ sông"
        assert request.input.term == "bank"
        assert request.input.meaningVi == "bờ sông"
        assert dictionary_entries[0].part_of_speech == "noun"
        return EnrichmentData(lemma="bank", partOfSpeech="noun", suggestedMeaningVi="bờ sông",
            definitionEn="the land alongside a river", examples=[Example(
                english="They walked along the river bank.", vietnamese="Họ đi dọc bờ sông.")])


class CommonsFixture:
    async def search(self, term: str, meaning_vi: str | None, limit: int):
        assert term == "bank" and meaning_vi == "bờ sông"
        return [ImageCandidate(id="fixture-1", title="File:River bank.jpg",
            thumbnailURL="https://upload.wikimedia.org/example.jpg",
            sourceURL="https://commons.wikimedia.org/wiki/File:River_bank.jpg",
            author="Test fixture", license="CC BY-SA 4.0",
            licenseURL="https://creativecommons.org/licenses/by-sa/4.0/")]


@pytest.fixture(autouse=True)
def test_configuration(monkeypatch):
    monkeypatch.setattr(main, "config", Config("test-device-token", 24, 16000, 32))
    monkeypatch.setattr(main, "rate_events", {})
    monkeypatch.setattr(main, "idempotency_cache", {})
    monkeypatch.setattr(main, "dictionary_provider", DictionaryFixture())
    monkeypatch.setattr(main, "commons_provider", CommonsFixture())
    monkeypatch.setattr(main, "ai_provider", AIProviderFixture())


@pytest.mark.asyncio
async def test_health_does_not_call_model_or_expose_configuration():
    async with AsyncClient(transport=ASGITransport(app=main.app), base_url="http://test") as client:
        response = await client.get("/health")
    assert response.status_code == 200
    assert response.json() == {"status": "ok", "version": "1.0.0"}


@pytest.mark.asyncio
async def test_word_enrichment_preserves_selected_meaning_and_request_id():
    body = {"requestId": "request-bank-river-1", "revision": 1, "operation": "core",
            "input": {"raw": "bank - bờ sông", "kind": "word", "term": "bank", "meaningVi": "bờ sông"},
            "fields": ["meaning", "definition", "examples"], "locale": "vi"}
    async with AsyncClient(transport=ASGITransport(app=main.app), base_url="http://test") as client:
        response = await client.post("/v1/enrich", json=body,
            headers={"Authorization": "Bearer test-device-token", "Idempotency-Key": body["requestId"]})
    assert response.status_code == 200
    data = response.json()
    assert data["requestId"] == body["requestId"]
    assert data["revision"] == 1
    assert data["data"]["suggestedMeaningVi"] == "bờ sông"
    assert data["data"]["examples"][0]["english"] == "They walked along the river bank."
    assert data["sources"][0]["kind"] == "dictionary"
    assert data["validation"] == "userProvided"


@pytest.mark.asyncio
async def test_same_idempotency_key_returns_cached_response_and_rejects_changed_body():
    body = {"requestId": "same-id", "revision": 1, "operation": "core",
            "input": {"raw": "bank - bờ sông", "kind": "word", "term": "bank", "meaningVi": "bờ sông"},
            "fields": ["meaning"]}
    headers = {"Authorization": "Bearer test-device-token", "Idempotency-Key": "same-id"}
    async with AsyncClient(transport=ASGITransport(app=main.app), base_url="http://test") as client:
        first = await client.post("/v1/enrich", json=body, headers=headers)
        second = await client.post("/v1/enrich", json=body, headers=headers)
        changed = {**body, "input": {**body["input"], "meaningVi": "ngân hàng"}}
        conflict = await client.post("/v1/enrich", json=changed, headers=headers)
    assert first.status_code == second.status_code == 200
    assert first.json() == second.json()
    assert conflict.status_code == 409


@pytest.mark.asyncio
async def test_protected_routes_require_device_token():
    body = {"requestId": "image-1", "term": "bank", "meaningVi": "bờ sông"}
    async with AsyncClient(transport=ASGITransport(app=main.app), base_url="http://test") as client:
        response = await client.post("/v1/images/search", json=body)
    assert response.status_code == 401


@pytest.mark.asyncio
async def test_image_search_is_meaning_scoped_and_keeps_attribution():
    body = {"requestId": "image-1", "term": "bank", "meaningVi": "bờ sông", "limit": 8}
    async with AsyncClient(transport=ASGITransport(app=main.app), base_url="http://test") as client:
        response = await client.post("/v1/images/search", json=body,
            headers={"Authorization": "Bearer test-device-token"})
    assert response.status_code == 200
    candidate = response.json()["candidates"][0]
    assert candidate["author"] == "Test fixture"
    assert candidate["license"] == "CC BY-SA 4.0"
    assert candidate["sourceURL"].startswith("https://commons.wikimedia.org/")


@pytest.mark.asyncio
async def test_rate_limit_returns_retry_after(monkeypatch):
    monkeypatch.setattr(main, "config", Config("test-device-token", 1, 16000, 32))
    body = {"requestId": "image-rate", "term": "bank", "meaningVi": "bờ sông"}
    async with AsyncClient(transport=ASGITransport(app=main.app), base_url="http://test") as client:
        headers = {"Authorization": "Bearer test-device-token"}
        first = await client.post("/v1/images/search", json=body, headers=headers)
        limited = await client.post("/v1/images/search", json=body, headers=headers)
    assert first.status_code == 200
    assert limited.status_code == 429
    assert int(limited.headers["Retry-After"]) > 0


@pytest.mark.asyncio
async def test_unconfigured_ai_keeps_real_dictionary_data(monkeypatch):
    class Unconfigured:
        configured = False
    monkeypatch.setattr(main, "ai_provider", Unconfigured())
    body = {"requestId": "request-bank-2", "revision": 1, "operation": "core",
            "input": {"raw": "bank", "kind": "word", "term": "bank"}, "fields": ["meaning"]}
    async with AsyncClient(transport=ASGITransport(app=main.app), base_url="http://test") as client:
        response = await client.post("/v1/enrich", json=body,
            headers={"Authorization": "Bearer test-device-token"})
    assert response.status_code == 200
    data = response.json()
    assert data["status"] == "needsReview"
    assert data["data"]["dictionaryDefinitions"] == ["the land alongside a river"]
    assert data["data"]["ipa"] == "/bæŋk/"
    assert data["errors"]["ai"] == "not_configured"


def test_chunk_offsets_are_recomputed_from_unicode_and_repeated_tokens():
    from app.providers import _validated_chunks
    from app.schemas import ChunkDraft

    original = "Pick me up—please, then pick me up 😊."
    chunks = _validated_chunks(original, [
        ChunkDraft(surface="Pick me up", lemma="pick someone up", meaningVi="đón ai"),
        ChunkDraft(surface="pick me up", lemma="pick someone up", meaningVi="đón ai"),
        ChunkDraft(surface="not present", lemma="not present", meaningVi="không có"),
    ])
    assert [(chunk.tokenStart, chunk.tokenEnd) for chunk in chunks] == [(0, 3), (5, 8)]
    assert chunks[1].surface == "pick me up"


def test_request_schema_rejects_term_guess_for_sentences():
    from pydantic import ValidationError
    from app.schemas import EnrichRequest
    with pytest.raises(ValidationError):
        EnrichRequest.model_validate({"requestId": "x", "revision": 1, "operation": "core",
            "input": {"raw": "Tôi quên mang ô.", "kind": "sentence", "term": "umbrella"},
            "fields": ["translation"]})


def test_structured_output_schema_marks_all_objects_strict():
    from app.providers import _model_output_schema
    schema = _model_output_schema("sentence")
    assert schema["additionalProperties"] is False
    assert set(schema["required"]) == set(schema["properties"])
    example_schema = schema["$defs"]["Example"]
    assert example_schema["additionalProperties"] is False
    assert set(example_schema["required"]) == set(example_schema["properties"])


@pytest.mark.asyncio
async def test_chat_completions_falls_back_to_json_mode_when_schema_is_unsupported():
    import httpx
    import json
    from app.providers import AISettings, _chat_completion

    requests = []

    def respond(request):
        requests.append(json.loads(request.content))
        if len(requests) == 1:
            return httpx.Response(400, text="response_format json_schema unsupported")
        return httpx.Response(200, json={"choices": [{"message": {"content": "{}"}}]})

    async with httpx.AsyncClient(transport=httpx.MockTransport(respond)) as client:
        result = await _chat_completion(client, "https://model.example/v1/chat/completions",
            AISettings("https://model.example/v1", "test-model", "test-key"),
            {"model": "test-model", "response_format": {"type": "json_schema"}},
            [{"role": "system", "content": "Return JSON only."}])
    assert result["choices"][0]["message"]["content"] == "{}"
    assert [item["response_format"]["type"] for item in requests] == ["json_schema", "json_object"]


@pytest.mark.asyncio
async def test_topic_operation_keeps_one_independently_editable_example(monkeypatch):
    import json
    import app.providers as providers

    async def completion(*args, **kwargs):
        return {"choices": [{"message": {"content": json.dumps({
            "themedExamples": [
                {"english": "They walked by the river bank.", "vietnamese": "Họ đi cạnh bờ sông."},
                {"english": "The bank was muddy.", "vietnamese": "Bờ sông lầy bùn."},
            ],
        })}}]}

    monkeypatch.setattr(providers, "_chat_completion", completion)
    from app.schemas import EnrichRequest
    payload = EnrichRequest.model_validate({"requestId": "topic-one", "revision": 1,
        "operation": "examples", "input": {"raw": "bank - bờ sông", "kind": "word",
            "term": "bank", "meaningVi": "bờ sông", "context": "a walk"},
        "fields": ["themedExamples"]})
    result = await providers.OpenAICompatibleProvider(providers.AISettings(
        "https://model.example/v1", "test-model", "test-key")).enrich(payload, [])
    assert len(result.themedExamples) == 1
    assert result.themedExamples[0].english == "They walked by the river bank."

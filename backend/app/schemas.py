from __future__ import annotations

from typing import Literal
from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator


class EnrichInput(BaseModel):
    model_config = ConfigDict(extra="forbid")
    raw: str = Field(min_length=1, max_length=6000)
    kind: Literal["word", "phrase", "sentence"]
    term: str | None = Field(default=None, max_length=120)
    meaningVi: str | None = Field(default=None, max_length=500)
    context: str | None = Field(default=None, max_length=300)

    @model_validator(mode="after")
    def validate_kind(self) -> "EnrichInput":
        if self.kind in {"word", "phrase"} and not (self.term or "").strip():
            raise ValueError("term is required for a word or phrase")
        if self.kind == "sentence" and self.term is not None:
            raise ValueError("sentence requests cannot include a term")
        return self


class EnrichRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    requestId: str = Field(min_length=1, max_length=80)
    revision: int = Field(ge=1)
    operation: Literal["core", "examples", "usage", "memory"]
    input: EnrichInput
    fields: list[str] = Field(min_length=1, max_length=12)
    locale: Literal["vi"] = "vi"

    @field_validator("fields")
    @classmethod
    def field_names(cls, value: list[str]) -> list[str]:
        allowed = {"meaning", "definition", "examples", "forms", "collocations",
                   "translation", "explanation", "chunks", "correction", "usage", "memory",
                   "wordFamily", "synonyms", "antonyms", "structures", "registerNotes",
                   "confusableWords", "commonMistakes", "stress", "syllables",
                   "usageExplanation", "memoryTip", "themedExamples"}
        if any(field not in allowed for field in value):
            raise ValueError("unsupported enrichment field")
        return list(dict.fromkeys(value))


class Example(BaseModel):
    model_config = ConfigDict(extra="forbid")
    english: str = Field(min_length=1, max_length=500)
    vietnamese: str = Field(min_length=1, max_length=500)
    source: str | None = Field(default=None, max_length=80)


class ChunkDraft(BaseModel):
    model_config = ConfigDict(extra="forbid")
    surface: str = Field(min_length=1, max_length=140)
    lemma: str = Field(min_length=1, max_length=140)
    meaningVi: str = Field(min_length=1, max_length=300)


class Chunk(ChunkDraft):
    tokenStart: int = Field(ge=0)
    tokenEnd: int = Field(gt=0)


class EnrichmentData(BaseModel):
    model_config = ConfigDict(extra="forbid")
    lemma: str | None = None
    suggestedLemma: str | None = None
    partOfSpeech: str | None = None
    candidateSenses: list[str] = Field(default_factory=list)
    dictionaryDefinitions: list[str] = Field(default_factory=list)
    suggestedMeaningVi: str | None = None
    definitionEn: str | None = None
    ipa: str | None = None
    pronunciationAudioURL: str | None = None
    examples: list[Example] = Field(default_factory=list)
    forms: list[str] = Field(default_factory=list)
    collocations: list[str] = Field(default_factory=list)
    english: str | None = None
    vietnamese: str | None = None
    correctionSuggestion: str | None = None
    explanation: str | None = None
    chunks: list[Chunk] = Field(default_factory=list)
    wordFamily: list[str] = Field(default_factory=list)
    synonyms: list[str] = Field(default_factory=list)
    antonyms: list[str] = Field(default_factory=list)
    structures: list[str] = Field(default_factory=list)
    registerNotes: list[str] = Field(default_factory=list)
    confusableWords: list[str] = Field(default_factory=list)
    commonMistakes: list[str] = Field(default_factory=list)
    stress: str | None = None
    syllables: int | None = Field(default=None, ge=1, le=12)
    usageExplanation: str | None = None
    memoryTip: str | None = None
    themedExamples: list[Example] = Field(default_factory=list)
    notApplicableFields: list[str] = Field(default_factory=list)


class SourceAttribution(BaseModel):
    model_config = ConfigDict(extra="forbid")
    id: str
    provider: str
    label: str
    url: str
    kind: Literal["dictionary", "model", "image"]
    license: str | None = None
    author: str | None = None


class EnrichResponse(BaseModel):
    model_config = ConfigDict(extra="forbid")
    requestId: str
    revision: int
    kind: Literal["word", "phrase", "sentence"]
    status: Literal["ready", "partial", "needsReview"]
    validation: Literal["unverified", "dictionarySupported", "userProvided"]
    data: EnrichmentData
    sources: list[SourceAttribution] = Field(default_factory=list)
    warnings: list[str] = Field(default_factory=list)
    errors: dict[str, str] = Field(default_factory=dict)
    missingFields: list[str] = Field(default_factory=list)
    notApplicableFields: list[str] = Field(default_factory=list)


class ImageSearchRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    requestId: str = Field(min_length=1, max_length=80)
    term: str = Field(min_length=1, max_length=120)
    meaningVi: str | None = Field(default=None, max_length=300)
    limit: int = Field(default=8, ge=1, le=12)


class ImageCandidate(BaseModel):
    id: str
    title: str
    thumbnailURL: str
    sourceURL: str
    author: str
    license: str
    licenseURL: str | None = None


class ImageSearchResponse(BaseModel):
    requestId: str
    candidates: list[ImageCandidate]
    warnings: list[str] = Field(default_factory=list)


class HealthResponse(BaseModel):
    status: Literal["ok"] = "ok"
    version: str = "1.0.0"

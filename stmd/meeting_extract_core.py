from dataclasses import dataclass
import json
from pathlib import Path
import re

import dspy

from .dspy_program import load_config_from_env

MEETING_SCHEMA_VERSION = "1.0.0"
SECTION_NAMES = ("use_cases", "decisions", "actions", "questions", "risks")


@dataclass(frozen=True)
class SegmentRecord:
    id: int
    speaker: str
    start: float
    end: float
    text: str


@dataclass(frozen=True)
class EvidenceClaim:
    segment_id: int | None
    quote: str


@dataclass(frozen=True)
class CandidateItem:
    section: str
    text: str
    confidence_hint: float
    evidence: tuple[EvidenceClaim, ...]


@dataclass(frozen=True)
class LLMExtractionOutcome:
    candidates: tuple[CandidateItem, ...]
    status: str
    error: str


def _clamp_confidence(value: float) -> float:
    return max(0.0, min(1.0, round(value, 6)))


def _normalize_text(value: str) -> str:
    return re.sub(r"\s+", " ", value.strip().lower())


def _keyword_match(text: str, keywords: tuple[str, ...]) -> bool:
    return any(token in text for token in keywords)


def _token_overlap_ratio(left: str, right: str) -> float:
    left_tokens = set(re.findall(r"[a-z0-9]+", _normalize_text(left)))
    right_tokens = set(re.findall(r"[a-z0-9]+", _normalize_text(right)))
    if not left_tokens or not right_tokens:
        return 0.0
    shared = len(left_tokens.intersection(right_tokens))
    union = len(left_tokens.union(right_tokens))
    if union == 0:
        return 0.0
    return shared / union


def _parse_segments(payload: dict[str, object]) -> list[SegmentRecord]:
    raw_segments = payload.get("segments")
    if not isinstance(raw_segments, list):
        raise ValueError("input payload missing segments[]")

    rows: list[SegmentRecord] = []
    for raw in raw_segments:
        if not isinstance(raw, dict):
            continue
        text = str(raw.get("text", "")).strip()
        if not text:
            continue
        rows.append(
            SegmentRecord(
                id=int(raw.get("id", 0)),
                speaker=str(raw.get("speaker", "UNKNOWN")).strip() or "UNKNOWN",
                start=float(raw.get("start", 0.0)),
                end=float(raw.get("end", 0.0)),
                text=text,
            )
        )

    rows.sort(key=lambda item: (item.start, item.end, item.id, item.speaker))
    return rows


def _build_llm_transcript(segments: list[SegmentRecord]) -> str:
    lines = []
    for segment in segments:
        lines.append(
            f"{segment.id}|{segment.speaker}|{segment.start:.3f}|{segment.end:.3f}|{segment.text}"
        )
    return "\n".join(lines)


def _parse_evidence_claim(raw: object) -> EvidenceClaim | None:
    if not isinstance(raw, dict):
        return None
    segment_id_value = raw.get("segment_id")
    segment_id: int | None = None
    if isinstance(segment_id_value, int):
        segment_id = segment_id_value
    elif isinstance(segment_id_value, str) and segment_id_value.strip().isdigit():
        segment_id = int(segment_id_value.strip())
    quote = str(raw.get("quote", "")).strip()
    return EvidenceClaim(segment_id=segment_id, quote=quote)


def _parse_candidate_items(root: dict[str, object]) -> list[CandidateItem]:
    sections = root.get("sections")
    if not isinstance(sections, dict):
        return []

    candidates: list[CandidateItem] = []
    for section in SECTION_NAMES:
        raw_items = sections.get(section)
        if not isinstance(raw_items, list):
            continue
        for raw_item in raw_items:
            if not isinstance(raw_item, dict):
                continue
            text = str(raw_item.get("text", "")).strip()
            if not text:
                continue
            confidence = _clamp_confidence(float(raw_item.get("confidence", 0.5)))
            raw_evidence = raw_item.get("evidence", [])
            evidence_claims = []
            if isinstance(raw_evidence, list):
                for raw_claim in raw_evidence:
                    parsed_claim = _parse_evidence_claim(raw_claim)
                    if parsed_claim is not None:
                        evidence_claims.append(parsed_claim)
            candidates.append(
                CandidateItem(
                    section=section,
                    text=text,
                    confidence_hint=confidence,
                    evidence=tuple(evidence_claims),
                )
            )
    return candidates


def _extract_llm_candidates(segments: list[SegmentRecord]) -> LLMExtractionOutcome:
    try:
        config = load_config_from_env()
    except Exception as exc:
        return LLMExtractionOutcome(candidates=(), status="config-unavailable", error=str(exc))

    transcript = _build_llm_transcript(segments)
    if not transcript:
        return LLMExtractionOutcome(candidates=(), status="empty-input", error="")

    class MeetingExtractionSignature(dspy.Signature):
        """Extract meeting items by section with explicit segment-id evidence."""

        transcript: str = dspy.InputField(desc="Transcript lines: id|speaker|start|end|text")
        extraction_json: str = dspy.OutputField(
            desc=(
                "Strict JSON object with key sections.{use_cases,decisions,actions,questions,risks}; "
                "each item has text, confidence, evidence[{segment_id,quote}]"
            )
        )

    try:
        lm_kwargs = {"temperature": 0, "top_p": 1, "seed": 0}
        if config.api_base:
            lm = dspy.LM(
                config.model, api_key=config.api_key, api_base=config.api_base, **lm_kwargs
            )
        else:
            lm = dspy.LM(config.model, api_key=config.api_key, **lm_kwargs)
        dspy.configure(lm=lm)
        prediction = dspy.Predict(MeetingExtractionSignature)(transcript=transcript)
        raw_json = str(getattr(prediction, "extraction_json", "")).strip()
        if not raw_json:
            return LLMExtractionOutcome(candidates=(), status="empty-output", error="")
        parsed = json.loads(raw_json)
        if not isinstance(parsed, dict):
            return LLMExtractionOutcome(
                candidates=(), status="invalid-output", error="non-object-json"
            )
        return LLMExtractionOutcome(
            candidates=tuple(_parse_candidate_items(parsed)),
            status="ok",
            error="",
        )
    except Exception as exc:
        return LLMExtractionOutcome(candidates=(), status="runtime-failure", error=str(exc))


def _split_sentences(text: str) -> list[str]:
    chunks = re.split(r"(?<=[.!?])\s+", text.strip())
    output = [chunk.strip() for chunk in chunks if chunk.strip()]
    return output or [text.strip()]


def _extract_rule_candidates(segments: list[SegmentRecord]) -> list[CandidateItem]:
    candidates: list[CandidateItem] = []
    for segment in segments:
        lower_text = segment.text.lower()
        sentences = _split_sentences(segment.text)

        for sentence in sentences:
            lower_sentence = sentence.lower()
            claim = EvidenceClaim(segment_id=segment.id, quote=sentence)
            if _keyword_match(lower_sentence, ("we decided", "decision", "agreed", "approved")):
                candidates.append(
                    CandidateItem(
                        section="decisions",
                        text=sentence,
                        confidence_hint=0.62,
                        evidence=(claim,),
                    )
                )
            if _keyword_match(
                lower_sentence,
                ("action", "todo", "follow up", "will ", "next step", "owner"),
            ):
                candidates.append(
                    CandidateItem(
                        section="actions",
                        text=sentence,
                        confidence_hint=0.58,
                        evidence=(claim,),
                    )
                )
            if "?" in sentence or _keyword_match(
                lower_sentence,
                ("can we", "should we", "what if", "how do we", "open question"),
            ):
                candidates.append(
                    CandidateItem(
                        section="questions",
                        text=sentence,
                        confidence_hint=0.57,
                        evidence=(claim,),
                    )
                )
            if _keyword_match(
                lower_sentence,
                ("risk", "blocker", "concern", "issue", "dependency", "unknown"),
            ):
                candidates.append(
                    CandidateItem(
                        section="risks",
                        text=sentence,
                        confidence_hint=0.59,
                        evidence=(claim,),
                    )
                )
            if _keyword_match(
                lower_sentence,
                ("user", "customer", "workflow", "use case", "needs to", "goal"),
            ):
                candidates.append(
                    CandidateItem(
                        section="use_cases",
                        text=sentence,
                        confidence_hint=0.55,
                        evidence=(claim,),
                    )
                )

        # Deterministic fallback: keep long descriptive segments as potential use cases.
        if len(lower_text.split()) >= 10 and not _keyword_match(
            lower_text,
            ("decision", "action", "risk", "?"),
        ):
            candidates.append(
                CandidateItem(
                    section="use_cases",
                    text=segment.text,
                    confidence_hint=0.5,
                    evidence=(EvidenceClaim(segment_id=segment.id, quote=segment.text),),
                )
            )

    return candidates


def _resolve_evidence(
    *,
    candidate: CandidateItem,
    segments_by_id: dict[int, SegmentRecord],
    all_segments: list[SegmentRecord],
) -> list[dict[str, object]]:
    resolved: list[dict[str, object]] = []

    def _append(segment: SegmentRecord, quote: str) -> None:
        cleaned_quote = quote.strip() or segment.text
        resolved.append(
            {
                "segment_id": segment.id,
                "speaker": segment.speaker,
                "start": round(segment.start, 6),
                "end": round(segment.end, 6),
                "quote": cleaned_quote,
            }
        )

    for claim in candidate.evidence:
        segment = None
        if claim.segment_id is not None:
            segment = segments_by_id.get(claim.segment_id)
        if segment is None and claim.quote:
            normalized_quote = _normalize_text(claim.quote)
            for row in all_segments:
                row_text = _normalize_text(row.text)
                overlap = _token_overlap_ratio(claim.quote, row.text)
                if normalized_quote and normalized_quote in row_text and overlap >= 0.8:
                    segment = row
                    break
        if segment is not None:
            _append(segment, claim.quote)

    deduped: dict[tuple[int, str], dict[str, object]] = {}
    for evidence in resolved:
        key = (int(evidence["segment_id"]), _normalize_text(str(evidence["quote"])))
        deduped[key] = evidence

    output = list(deduped.values())
    output.sort(
        key=lambda item: (int(item["segment_id"]), float(item["start"]), str(item["quote"]))
    )
    return output


def _score_item(candidate: CandidateItem, evidence_count: int) -> float:
    evidence_bonus = min(0.3, evidence_count * 0.1)
    return _clamp_confidence(candidate.confidence_hint * 0.7 + 0.2 + evidence_bonus)


def _short_key(text: str) -> str:
    tokens = re.findall(r"[a-z0-9]+", _normalize_text(text))
    stop_tokens = {"no", "not", "never", "cannot", "cant", "won", "without"}
    filtered = [token for token in tokens if token not in stop_tokens]
    return " ".join(filtered[:10])


def _polarity(text: str) -> str:
    normalized = _normalize_text(text)
    if re.search(r"\b(no|not|never|can't|cannot|won't|without|none)\b", normalized):
        return "negative"
    return "positive"


def _annotate_dedupe_and_contradictions(section: str, items: list[dict[str, object]]) -> None:
    buckets: dict[str, list[dict[str, object]]] = {}
    for item in items:
        key = _short_key(str(item["text"]))
        if not key:
            continue
        buckets.setdefault(key, []).append(item)

    group_index = 1
    for key in sorted(buckets.keys()):
        rows = buckets[key]
        if len(rows) > 1:
            group = f"{section}-dg-{group_index:02d}"
            for row in rows:
                row["dedupe_group"] = group
            group_index += 1

        polarities = {row["id"]: _polarity(str(row["text"])) for row in rows}
        has_positive = any(value == "positive" for value in polarities.values())
        has_negative = any(value == "negative" for value in polarities.values())
        if has_positive and has_negative:
            first_positive = next(
                item_id for item_id, value in polarities.items() if value == "positive"
            )
            first_negative = next(
                item_id for item_id, value in polarities.items() if value == "negative"
            )
            for row in rows:
                if polarities[row["id"]] == "positive":
                    row["contradiction_note"] = f"Potential contradiction with {first_negative}"
                else:
                    row["contradiction_note"] = f"Potential contradiction with {first_positive}"


def _build_empty_sections() -> dict[str, list[dict[str, object]]]:
    return {section: [] for section in SECTION_NAMES}


def build_insufficient_evidence_payload(*, input_path: str, reason: str) -> dict[str, object]:
    return {
        "schema_version": MEETING_SCHEMA_VERSION,
        "source_artifact": str(Path(input_path).expanduser().resolve(strict=False)),
        "status": "insufficient_evidence",
        "reason": reason,
        "sections": _build_empty_sections(),
        "meta": {
            "llm_status": "not-run",
            "llm_error": "",
            "llm_candidates": 0,
            "rule_candidates": 0,
            "emitted_items": 0,
        },
    }


def extract_meeting_payload(
    *, input_path: str, input_payload: dict[str, object]
) -> dict[str, object]:
    segments = _parse_segments(input_payload)
    if not segments:
        return build_insufficient_evidence_payload(
            input_path=input_path,
            reason="no transcript segments available",
        )

    llm_outcome = _extract_llm_candidates(segments)
    llm_candidates = list(llm_outcome.candidates)
    rule_candidates = _extract_rule_candidates(segments)
    combined = [*llm_candidates, *rule_candidates]

    sections: dict[str, list[dict[str, object]]] = _build_empty_sections()
    segments_by_id = {segment.id: segment for segment in segments}

    for section in SECTION_NAMES:
        scoped = [candidate for candidate in combined if candidate.section == section]
        emitted: list[dict[str, object]] = []
        for candidate in scoped:
            evidence = _resolve_evidence(
                candidate=candidate,
                segments_by_id=segments_by_id,
                all_segments=segments,
            )
            if not evidence:
                continue
            emitted.append(
                {
                    "text": candidate.text,
                    "confidence": _score_item(candidate, len(evidence)),
                    "evidence": evidence,
                }
            )

        emitted.sort(
            key=lambda item: (
                -float(item["confidence"]),
                _normalize_text(str(item["text"])),
                int(item["evidence"][0]["segment_id"]),
            )
        )

        for idx, item in enumerate(emitted, start=1):
            item["id"] = f"{section}-{idx:03d}"
            item["dedupe_group"] = None
            item["contradiction_note"] = None

        _annotate_dedupe_and_contradictions(section, emitted)

        sections[section] = emitted

    emitted_total = sum(len(rows) for rows in sections.values())
    status = "ok" if emitted_total > 0 else "insufficient_evidence"
    reason = "" if emitted_total > 0 else "unable to support claims with evidence"

    return {
        "schema_version": MEETING_SCHEMA_VERSION,
        "source_artifact": str(Path(input_path).expanduser().resolve(strict=False)),
        "status": status,
        "reason": reason,
        "sections": sections,
        "meta": {
            "llm_status": llm_outcome.status,
            "llm_error": llm_outcome.error,
            "llm_candidates": len(llm_candidates),
            "rule_candidates": len(rule_candidates),
            "emitted_items": emitted_total,
        },
    }

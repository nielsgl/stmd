import copy
from dataclasses import dataclass
import json
from pathlib import Path
import re
import wave

from .attribution import AttributedSegment
from .renderers import format_srt, format_txt

SPEAKER_MAP_SCHEMA_VERSION = "1.0.0"


@dataclass(frozen=True)
class SnippetCandidate:
    speaker_id: str
    segment_id: int
    start: float
    end: float
    duration: float
    score: float
    text: str


@dataclass(frozen=True)
class SnippetArtifact:
    speaker_id: str
    rank: int
    path: str
    start: float
    end: float
    duration: float
    segment_id: int
    score: float


def load_json_file(path: str | Path) -> dict[str, object]:
    payload = json.loads(Path(path).expanduser().read_text(encoding="utf-8"))
    if not isinstance(payload, dict):
        raise ValueError("json root must be an object")
    return payload


def _require_segments(payload: dict[str, object]) -> list[dict[str, object]]:
    raw_segments = payload.get("segments")
    if not isinstance(raw_segments, list):
        raise ValueError("input attributed payload missing segments[]")
    output: list[dict[str, object]] = []
    for item in raw_segments:
        if isinstance(item, dict):
            output.append(item)
    if not output:
        raise ValueError("input attributed payload has no segment objects")
    return output


def ordered_speaker_ids(payload: dict[str, object]) -> list[str]:
    speakers: list[str] = []
    seen: set[str] = set()
    for segment in _require_segments(payload):
        speaker = str(segment.get("speaker", "")).strip()
        if not speaker or speaker in seen:
            continue
        seen.add(speaker)
        speakers.append(speaker)
    return speakers


def build_speaker_map_scaffold(*, input_path: str, payload: dict[str, object]) -> dict[str, object]:
    mappings = [
        {
            "speaker_id": speaker_id,
            "display_name": "",
            "notes": "",
        }
        for speaker_id in ordered_speaker_ids(payload)
    ]
    return {
        "schema_version": SPEAKER_MAP_SCHEMA_VERSION,
        "source_artifact": str(Path(input_path).expanduser()),
        "mappings": mappings,
    }


def _normalize_mapping_row(item: object) -> dict[str, str]:
    if not isinstance(item, dict):
        raise ValueError("each mappings[] row must be an object")
    speaker_id = str(item.get("speaker_id", "")).strip()
    if not speaker_id:
        raise ValueError("mappings[] rows require speaker_id")
    return {
        "speaker_id": speaker_id,
        "display_name": str(item.get("display_name", "")).strip(),
        "notes": str(item.get("notes", "")).strip(),
    }


def validate_speaker_map(
    *,
    map_payload: dict[str, object],
    known_speakers: set[str] | None = None,
    expected_source_artifact: str | None = None,
) -> tuple[list[dict[str, str]], list[str]]:
    schema_version = map_payload.get("schema_version")
    if not isinstance(schema_version, str) or not schema_version.strip():
        raise ValueError("speaker map requires schema_version")
    source_artifact = map_payload.get("source_artifact")
    if not isinstance(source_artifact, str) or not source_artifact.strip():
        raise ValueError("speaker map requires source_artifact")
    if expected_source_artifact is not None:
        expected = str(Path(expected_source_artifact).expanduser().resolve(strict=False))
        declared = str(Path(source_artifact).expanduser().resolve(strict=False))
        if declared != expected:
            raise ValueError("speaker map source_artifact does not match --input artifact")

    raw_mappings = map_payload.get("mappings")
    if not isinstance(raw_mappings, list):
        raise ValueError("speaker map requires mappings[]")

    normalized = [_normalize_mapping_row(item) for item in raw_mappings]
    warnings: list[str] = []

    display_seen: dict[str, str] = {}
    for row in normalized:
        display_name = row["display_name"]
        if display_name:
            if display_name in display_seen and display_seen[display_name] != row["speaker_id"]:
                warnings.append(
                    "duplicate-display-name: "
                    f"{display_name!r} reused by {display_seen[display_name]} and {row['speaker_id']}"
                )
            else:
                display_seen[display_name] = row["speaker_id"]

    if known_speakers is not None:
        unknown_rows = sorted(
            row["speaker_id"] for row in normalized if row["speaker_id"] not in known_speakers
        )
        if unknown_rows:
            warnings.append("unknown-speakers-in-map: " + ", ".join(unknown_rows))

    return normalized, warnings


def _dict_to_segment(item: dict[str, object]) -> AttributedSegment:
    candidates: list[object] = (
        item.get("candidates", []) if isinstance(item.get("candidates"), list) else []
    )
    return AttributedSegment(
        id=int(item.get("id", 0)),
        start=float(item.get("start", 0.0)),
        end=float(item.get("end", 0.0)),
        duration=float(item.get("duration", 0.0)),
        text=str(item.get("text", "")),
        speaker=str(item.get("speaker", "UNKNOWN")),
        score=float(item.get("score", 0.0)),
        overlap_ratio=float(item.get("overlap_ratio", 0.0)),
        boundary_gap_ms=int(item.get("boundary_gap_ms", 0)),
        candidates=[],
        smoothed=bool(item.get("smoothed", False)),
    )


def _base_output_name(input_path: str | Path) -> str:
    stem = Path(input_path).expanduser().stem
    if stem.endswith(".attributed"):
        return stem[: -len(".attributed")]
    return stem


def apply_speaker_map(
    *,
    input_payload: dict[str, object],
    input_path: str,
    mappings: list[dict[str, str]],
    warnings: list[str],
) -> dict[str, object]:
    named_payload = copy.deepcopy(input_payload)
    segments = _require_segments(named_payload)

    map_index = {
        row["speaker_id"]: row["display_name"] for row in mappings if row["display_name"].strip()
    }

    seen_speakers: list[str] = []
    seen_set: set[str] = set()

    for segment in segments:
        speaker = str(segment.get("speaker", "")).strip()
        if speaker and speaker not in seen_set:
            seen_set.add(speaker)
            seen_speakers.append(speaker)
        mapped_name = map_index.get(speaker)
        if mapped_name:
            segment["speaker"] = mapped_name

    mapped_speakers = sorted(speaker for speaker in seen_set if speaker in map_index)
    unmapped_speakers = sorted(speaker for speaker in seen_set if speaker not in map_index)
    mapped_ratio = 0.0
    if seen_set:
        mapped_ratio = round(len(mapped_speakers) / len(seen_set), 6)

    named_payload["speaker_map"] = {
        "schema_version": SPEAKER_MAP_SCHEMA_VERSION,
        "source_artifact": str(Path(input_path).expanduser()),
        "mapped_speakers": mapped_speakers,
    }
    named_payload["mapped_ratio"] = mapped_ratio
    named_payload["unmapped_speakers"] = unmapped_speakers
    named_payload["warnings"] = list(warnings)
    return named_payload


def write_named_artifacts(
    *,
    named_payload: dict[str, object],
    input_path: str,
    out_dir: str,
) -> tuple[str, str, str]:
    base = _base_output_name(input_path)
    target = Path(out_dir).expanduser()
    target.mkdir(parents=True, exist_ok=True)

    json_path = target / f"{base}.named.json"
    txt_path = target / f"{base}.named.txt"
    srt_path = target / f"{base}.named.srt"

    segments = [_dict_to_segment(item) for item in _require_segments(named_payload)]
    txt_output = format_txt(segments)
    srt_output = format_srt(segments)

    json_path.write_text(
        json.dumps(named_payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )
    txt_path.write_text(txt_output, encoding="utf-8")
    srt_path.write_text(srt_output, encoding="utf-8")
    return str(json_path), str(txt_path), str(srt_path)


def build_snippet_candidates(payload: dict[str, object]) -> dict[str, list[SnippetCandidate]]:
    candidates: dict[str, list[SnippetCandidate]] = {}
    for segment in _require_segments(payload):
        speaker_id = str(segment.get("speaker", "")).strip()
        if not speaker_id:
            continue
        start = max(0.0, float(segment.get("start", 0.0)))
        end = max(start, float(segment.get("end", start)))
        duration = max(0.0, float(segment.get("duration", end - start)))
        score = float(segment.get("score", 0.0))
        candidate = SnippetCandidate(
            speaker_id=speaker_id,
            segment_id=int(segment.get("id", 0)),
            start=start,
            end=end,
            duration=duration,
            score=score,
            text=str(segment.get("text", "")),
        )
        candidates.setdefault(speaker_id, []).append(candidate)

    for speaker_id, rows in candidates.items():
        rows.sort(
            key=lambda item: (
                -item.score,
                -item.duration,
                item.start,
                item.segment_id,
            )
        )
    return candidates


def _safe_component(value: str) -> str:
    normalized = re.sub(r"[^a-zA-Z0-9]+", "-", value).strip("-").lower()
    return normalized or "speaker"


def export_speaker_snippets(
    *,
    audio_path: str,
    payload: dict[str, object],
    out_dir: str,
    max_snippets_per_speaker: int,
) -> list[SnippetArtifact]:
    if max_snippets_per_speaker < 1:
        raise ValueError("max_snippets_per_speaker must be >= 1")

    source = Path(audio_path).expanduser()
    target = Path(out_dir).expanduser()
    target.mkdir(parents=True, exist_ok=True)

    candidates = build_snippet_candidates(payload)
    artifacts: list[SnippetArtifact] = []

    with wave.open(str(source), "rb") as wav_in:
        params = wav_in.getparams()
        sample_rate = wav_in.getframerate()
        total_frames = wav_in.getnframes()

        base = _base_output_name(source)

        for speaker_id in sorted(candidates.keys()):
            speaker_candidates = candidates[speaker_id][:max_snippets_per_speaker]
            for rank, candidate in enumerate(speaker_candidates, start=1):
                start_frame = min(total_frames, max(0, int(candidate.start * sample_rate)))
                if start_frame >= total_frames:
                    continue
                end_frame = min(
                    total_frames, max(start_frame + 1, int(candidate.end * sample_rate))
                )
                frame_count = max(1, end_frame - start_frame)

                wav_in.setpos(start_frame)
                frames = wav_in.readframes(frame_count)
                frame_size = params.sampwidth * params.nchannels
                actual_frame_count = len(frames) // frame_size if frame_size > 0 else 0
                if actual_frame_count <= 0:
                    continue

                out_path = target / (
                    f"{base}.speaker-{_safe_component(speaker_id)}.snippet-{rank:02d}.wav"
                )
                with wave.open(str(out_path), "wb") as wav_out:
                    wav_out.setparams(params)
                    wav_out.writeframes(frames)

                artifacts.append(
                    SnippetArtifact(
                        speaker_id=speaker_id,
                        rank=rank,
                        path=str(out_path),
                        start=round(start_frame / sample_rate, 6),
                        end=round((start_frame + actual_frame_count) / sample_rate, 6),
                        duration=round(actual_frame_count / sample_rate, 6),
                        segment_id=candidate.segment_id,
                        score=candidate.score,
                    )
                )

    return artifacts

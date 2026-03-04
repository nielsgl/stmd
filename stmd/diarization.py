from dataclasses import asdict, dataclass
import os
from pathlib import Path
import time
from typing import Any

from pyannote.audio import Pipeline
import torch

DEFAULT_DIARIZATION_MODEL = "pyannote/speaker-diarization-community-1"


@dataclass(frozen=True)
class DiarizationSegment:
    speaker: str
    start: float
    end: float
    duration: float


@dataclass(frozen=True)
class SpeakerTurn:
    id: int
    start: float
    end: float
    duration: float
    speaker: str
    source: str


@dataclass(frozen=True)
class DiarizationResult:
    audio_path: str
    model_id: str
    speaker_count: int
    segments: list[DiarizationSegment]
    duration_ms: int

    def to_json_dict(self) -> dict[str, object]:
        return {
            "audio_path": self.audio_path,
            "model_id": self.model_id,
            "speaker_count": self.speaker_count,
            "segments": [asdict(segment) for segment in self.segments],
            "duration_ms": self.duration_ms,
        }


@dataclass(frozen=True)
class DiarizationFailure(Exception):
    code: str
    message: str
    detail: str | None = None

    def __str__(self) -> str:
        if self.detail:
            return f"{self.message} ({self.detail})"
        return self.message


def _bounded_detail(text: str, max_chars: int = 280) -> str:
    compact = " ".join(text.split())
    if len(compact) <= max_chars:
        return compact
    return f"{compact[:max_chars]}..."


def _resolve_annotation(output: Any) -> Any:
    if hasattr(output, "itertracks"):
        return output

    speaker_diarization = getattr(output, "speaker_diarization", None)
    if speaker_diarization is not None and hasattr(speaker_diarization, "itertracks"):
        return speaker_diarization

    if isinstance(output, dict):
        candidate = output.get("speaker_diarization")
        if candidate is not None and hasattr(candidate, "itertracks"):
            return candidate

    raise DiarizationFailure(
        code="runtime-failure",
        message="diarization output shape is unsupported",
        detail=f"type={type(output).__name__}",
    )


def run_diarization(
    audio_path: str,
    model_id: str = DEFAULT_DIARIZATION_MODEL,
    environment: dict[str, str] | None = None,
) -> tuple[DiarizationResult, Any]:
    env = dict(os.environ if environment is None else environment)
    token = (env.get("HF_TOKEN") or "").strip()
    if not token:
        raise DiarizationFailure(
            code="auth-missing",
            message="HF_TOKEN is required to run pyannote diarization",
            detail="export HF_TOKEN in your shell environment",
        )

    audio = Path(audio_path).expanduser()
    if not audio.exists() or not audio.is_file():
        raise DiarizationFailure(
            code="audio-invalid",
            message="audio file does not exist or is not a file",
            detail=audio_path,
        )

    started = time.perf_counter()
    try:
        pipeline = Pipeline.from_pretrained(model_id, token=token)
        pipeline.to(torch.device("cpu"))
    except Exception as exc:
        raise DiarizationFailure(
            code="model-load-failure",
            message="failed to load diarization model",
            detail=_bounded_detail(str(exc)),
        ) from exc

    try:
        raw_output = pipeline(str(audio))
        diarization = _resolve_annotation(raw_output)
    except Exception as exc:
        if isinstance(exc, DiarizationFailure):
            raise
        raise DiarizationFailure(
            code="runtime-failure",
            message="diarization inference failed",
            detail=_bounded_detail(str(exc)),
        ) from exc

    segments: list[DiarizationSegment] = []
    speakers: set[str] = set()
    for segment, _, speaker in diarization.itertracks(yield_label=True):
        start = round(float(segment.start), 3)
        end = round(float(segment.end), 3)
        duration = round(max(0.0, end - start), 3)
        speaker_id = str(speaker)
        speakers.add(speaker_id)
        segments.append(
            DiarizationSegment(
                speaker=speaker_id,
                start=start,
                end=end,
                duration=duration,
            )
        )
    segments.sort(key=lambda item: (item.start, item.end, item.speaker))

    duration_ms = int((time.perf_counter() - started) * 1000)
    result = DiarizationResult(
        audio_path=str(audio),
        model_id=model_id,
        speaker_count=len(speakers),
        segments=segments,
        duration_ms=duration_ms,
    )
    return result, diarization


def extract_speaker_turns(diarization_output: Any, source: str = "pyannote") -> list[SpeakerTurn]:
    annotation = _resolve_annotation(diarization_output)
    turns: list[SpeakerTurn] = []
    for segment, _, speaker in annotation.itertracks(yield_label=True):
        start = round(float(segment.start), 3)
        end = round(float(segment.end), 3)
        duration = round(max(0.0, end - start), 3)
        if duration <= 0.0:
            continue
        label = str(speaker)
        if not label.startswith("SPEAKER_"):
            normalized = label.upper()
            if normalized.startswith("SPEAKER_"):
                label = normalized
            elif normalized.replace("_", "").isdigit():
                label = f"SPEAKER_{int(normalized.replace('_', '')):02d}"
            else:
                numeric = "".join(ch for ch in normalized if ch.isdigit())
                if numeric:
                    label = f"SPEAKER_{int(numeric):02d}"
                else:
                    label = f"SPEAKER_{len(turns):02d}"
        turns.append(
            SpeakerTurn(
                id=len(turns),
                start=start,
                end=end,
                duration=duration,
                speaker=label,
                source=source,
            )
        )
    turns.sort(key=lambda turn: (turn.start, turn.end, turn.id))
    return turns

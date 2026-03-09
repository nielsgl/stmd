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
    device_requested: str
    device_effective: str
    fallback_applied: bool
    fallback_reason: str

    def to_json_dict(self) -> dict[str, object]:
        return {
            "audio_path": self.audio_path,
            "model_id": self.model_id,
            "speaker_count": self.speaker_count,
            "segments": [asdict(segment) for segment in self.segments],
            "duration_ms": self.duration_ms,
            "device_requested": self.device_requested,
            "device_effective": self.device_effective,
            "fallback_applied": self.fallback_applied,
            "fallback_reason": self.fallback_reason,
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


def _mps_available() -> bool:
    backends = getattr(torch, "backends", None)
    if backends is None:
        return False
    mps = getattr(backends, "mps", None)
    if mps is None:
        return False
    is_built = getattr(mps, "is_built", None)
    is_available = getattr(mps, "is_available", None)
    if not callable(is_built) or not callable(is_available):
        return False
    return bool(is_built() and is_available())


def _resolve_attempt_plan(requested_device: str) -> tuple[list[str], bool, str]:
    requested = requested_device.strip().lower()
    if requested not in {"auto", "cpu", "mps"}:
        requested = "auto"
    mps_supported = _mps_available()
    if requested == "cpu":
        return ["cpu"], False, ""
    if requested == "mps":
        if mps_supported:
            return ["mps", "cpu"], False, ""
        return ["cpu"], True, "mps-unavailable"
    if mps_supported:
        return ["mps", "cpu"], False, ""
    return ["cpu"], True, "auto-mps-unavailable"


def _run_pipeline(
    *,
    audio: Path,
    model_id: str,
    token: str,
    device: str,
) -> tuple[list[DiarizationSegment], set[str], Any]:
    try:
        pipeline = Pipeline.from_pretrained(model_id, token=token)
        pipeline.to(torch.device(device))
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
    return segments, speakers, diarization


def run_diarization(
    audio_path: str,
    model_id: str = DEFAULT_DIARIZATION_MODEL,
    environment: dict[str, str] | None = None,
    requested_device: str = "auto",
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
    attempts, fallback_applied, fallback_reason = _resolve_attempt_plan(requested_device)
    last_failure: DiarizationFailure | None = None
    diarization: Any | None = None
    segments: list[DiarizationSegment] | None = None
    speakers: set[str] | None = None
    effective_device = attempts[-1]
    for attempt in attempts:
        try:
            segments, speakers, diarization = _run_pipeline(
                audio=audio,
                model_id=model_id,
                token=token,
                device=attempt,
            )
            effective_device = attempt
            break
        except DiarizationFailure as exc:
            last_failure = exc
            if attempt == "mps" and "cpu" in attempts:
                fallback_applied = True
                fallback_reason = (
                    "mps-model-load-failure"
                    if exc.code == "model-load-failure"
                    else "mps-runtime-failure"
                )
                continue
            raise

    if segments is None or speakers is None or diarization is None:
        if last_failure is not None:
            raise last_failure
        raise DiarizationFailure(
            code="runtime-failure",
            message="diarization inference failed",
            detail="unknown execution state",
        )

    duration_ms = int((time.perf_counter() - started) * 1000)
    result = DiarizationResult(
        audio_path=str(audio),
        model_id=model_id,
        speaker_count=len(speakers),
        segments=segments,
        duration_ms=duration_ms,
        device_requested=requested_device.strip().lower() or "auto",
        device_effective=effective_device,
        fallback_applied=fallback_applied,
        fallback_reason=fallback_reason,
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

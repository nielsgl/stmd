import argparse
import json
from pathlib import Path
import sys
import time

from dotenv import load_dotenv
from rich.console import Console
from rich.progress import Progress, SpinnerColumn, TextColumn, TimeElapsedColumn

from .attribution import (
    attribute_transcript_segments,
    attribute_transcript_words_as_segments,
    build_attribution_result,
)
from .diarization import (
    DEFAULT_DIARIZATION_MODEL,
    DiarizationFailure,
    extract_speaker_turns,
    run_diarization,
)
from .renderers import format_srt, format_txt
from .transcription_cli import TranscriptionFailure, transcribe_audio

load_dotenv()

SCHEMA_VERSION = "1.1.0"
STAGES = ("transcription", "diarization", "attribution", "render")


class StageTimer:
    def __init__(self) -> None:
        self._run_started = time.perf_counter()
        self._stage_started: dict[str, float] = {}
        self._timings_ms: dict[str, int] = {stage: 0 for stage in STAGES}
        self._total_ms: int | None = None

    def stage_start(self, stage: str) -> None:
        self._stage_started[stage] = time.perf_counter()

    def stage_end(self, stage: str) -> int:
        started = self._stage_started.pop(stage, None)
        if started is None:
            return self._timings_ms.get(stage, 0)
        duration = int((time.perf_counter() - started) * 1000)
        self._timings_ms[stage] = max(0, duration)
        return self._timings_ms[stage]

    def finish_total(self) -> int:
        if self._total_ms is None:
            self._total_ms = max(0, int((time.perf_counter() - self._run_started) * 1000))
        return self._total_ms

    def snapshot(
        self, *, include_partial_total: bool, include_active_stages: bool = False
    ) -> dict[str, int]:
        timings = dict(self._timings_ms)
        if include_active_stages:
            now = time.perf_counter()
            for stage, started in self._stage_started.items():
                timings[stage] = max(timings.get(stage, 0), int((now - started) * 1000))
        if include_partial_total:
            total = max(0, int((time.perf_counter() - self._run_started) * 1000))
        else:
            total = self.finish_total()
        timings["total"] = total
        return timings


class ProgressReporter:
    def __init__(self, mode: str) -> None:
        requested = mode.strip().lower()
        if requested not in {"auto", "plain", "off"}:
            requested = "auto"
        if requested == "auto":
            self._effective = "rich" if sys.stderr.isatty() else "plain"
        elif requested == "plain":
            self._effective = "plain"
        else:
            self._effective = "off"
        self._console = Console(file=sys.stderr) if self._effective == "rich" else None
        self._progress: Progress | None = None
        self._active_task_id: int | None = None

    def _ensure_progress(self) -> Progress:
        if self._progress is None:
            self._progress = Progress(
                SpinnerColumn(),
                TextColumn("{task.description}"),
                TimeElapsedColumn(),
                transient=True,
                console=self._console,
            )
            self._progress.start()
        return self._progress

    def _write(self, line: str) -> None:
        print(line, file=sys.stderr, flush=True)

    def stage_start(self, stage: str) -> None:
        if self._effective == "off":
            return
        if self._effective == "rich":
            progress = self._ensure_progress()
            self._active_task_id = progress.add_task(f"{stage} running...", total=1)
            return
        self._write(f"[progress] stage={stage} status=start")

    def stage_end(self, stage: str, duration_ms: int) -> None:
        if self._effective == "off":
            return
        if self._effective == "rich":
            progress = self._ensure_progress()
            if self._active_task_id is not None:
                progress.update(
                    self._active_task_id,
                    description=f"{stage} done ({duration_ms} ms)",
                    completed=1,
                )
                progress.remove_task(self._active_task_id)
                self._active_task_id = None
            self._console.print(f"[green]✓[/green] {stage} done ({duration_ms} ms)")
            return
        self._write(f"[progress] stage={stage} status=done duration_ms={duration_ms}")

    def message(self, text: str) -> None:
        if self._effective == "off":
            return
        if self._effective == "rich":
            self._console.print(f"[yellow][progress][/yellow] {text}")
            return
        self._write(f"[progress] {text}")

    def finalize(self) -> None:
        if self._progress is not None:
            self._progress.stop()
            self._progress = None


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="stmd-attributed-transcript-test",
        description="Create speaker-attributed transcript artifacts from local audio.",
    )
    parser.add_argument(
        "--audio", required=True, help="Absolute or relative path to input audio file."
    )
    parser.add_argument(
        "--out-dir", required=True, help="Directory where attributed artifacts are written."
    )
    parser.add_argument(
        "--engine",
        default="sherpa",
        help="Transcription engine. WI-011 supports 'sherpa' only.",
    )
    parser.add_argument(
        "--timeout-seconds",
        type=int,
        default=60,
        help="STT subprocess timeout in seconds. Defaults to 60.",
    )
    parser.add_argument(
        "--min-overlap-ratio",
        type=float,
        default=0.10,
        help="Minimum overlap ratio for speaker assignment. Defaults to 0.10.",
    )
    parser.add_argument(
        "--attribution-mode",
        choices=["segment", "word"],
        default="segment",
        help="Attribution strategy. Defaults to segment.",
    )
    parser.add_argument(
        "--word-mode-strict",
        action="store_true",
        help="Fail if word mode prerequisites are unavailable instead of falling back to segment.",
    )
    parser.add_argument(
        "--progress",
        choices=["auto", "plain", "off"],
        default="auto",
        help="Progress output mode. Defaults to auto.",
    )
    parser.add_argument(
        "--json",
        action="store_true",
        help="Emit result payload JSON to stdout.",
    )
    return parser


def _write_artifacts(
    audio_path: str, out_dir: str, payload: dict[str, object], txt: str, srt: str
) -> tuple[str, str, str]:
    audio = Path(audio_path).expanduser()
    target_dir = Path(out_dir).expanduser()
    target_dir.mkdir(parents=True, exist_ok=True)

    base = audio.stem
    json_path = target_dir / f"{base}.attributed.json"
    txt_path = target_dir / f"{base}.attributed.txt"
    srt_path = target_dir / f"{base}.attributed.srt"

    json_path.write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    txt_path.write_text(txt, encoding="utf-8")
    srt_path.write_text(srt, encoding="utf-8")
    return str(json_path), str(txt_path), str(srt_path)


def _build_error_payload(
    *,
    code: str,
    message: str,
    detail: str,
    requested_attribution_mode: str,
    attribution_mode: str,
    fallback_applied: bool,
    fallback_reason: str,
    stage_timings_ms: dict[str, int],
) -> dict[str, object]:
    return {
        "ok": False,
        "code": code,
        "message": message,
        "detail": detail,
        "schema_version": SCHEMA_VERSION,
        "requested_attribution_mode": requested_attribution_mode,
        "attribution_mode": attribution_mode,
        "fallback_applied": fallback_applied,
        "fallback_reason": fallback_reason,
        "stage_timings_ms": stage_timings_ms,
    }


def run(argv: list[str] | None = None) -> int:
    parser = _build_parser()
    args = parser.parse_args(argv)
    progress = ProgressReporter(args.progress)
    timer = StageTimer()
    requested_mode = args.attribution_mode
    effective_mode = args.attribution_mode
    fallback_applied = False
    fallback_reason = ""

    def _fail(code: str, message: str, detail: str = "") -> int:
        payload = _build_error_payload(
            code=code,
            message=message,
            detail=detail,
            requested_attribution_mode=requested_mode,
            attribution_mode=effective_mode,
            fallback_applied=fallback_applied,
            fallback_reason=fallback_reason,
            stage_timings_ms=timer.snapshot(
                include_partial_total=True,
                include_active_stages=True,
            ),
        )
        progress.finalize()
        if args.json:
            print(json.dumps(payload, separators=(",", ":"), ensure_ascii=False))
        else:
            print(f"{payload['code']}: {payload['message']}", file=sys.stderr)
            if payload["detail"]:
                print(payload["detail"], file=sys.stderr)
        return 1

    if args.engine.strip().lower() != "sherpa":
        return _fail(
            code="engine-unsupported",
            message="WI-011 supports sherpa engine only",
            detail=f"received '{args.engine}'",
        )

    try:
        progress.stage_start("transcription")
        timer.stage_start("transcription")
        transcription = transcribe_audio(
            audio_path=args.audio,
            engine="sherpa",
            timeout_seconds=args.timeout_seconds,
        )
        progress.stage_end("transcription", timer.stage_end("transcription"))

        if not transcription.has_timestamps or not transcription.segments:
            return _fail(
                code="timestamps-missing",
                message="transcription output did not include usable timestamps",
                detail="rerun with sherpa model/runtime that emits timestamps and tokens",
            )

        if requested_mode == "word" and not transcription.words:
            if args.word_mode_strict:
                return _fail(
                    code="timestamps-missing",
                    message="word attribution requires token-level timestamps",
                    detail="rerun with sherpa model/runtime that emits timestamps and tokens",
                )
            fallback_applied = True
            fallback_reason = "word-prerequisites-missing"
            effective_mode = "segment"
            progress.message("word mode prerequisites missing; falling back to segment")

        progress.stage_start("diarization")
        timer.stage_start("diarization")
        diarization_result, diarization_obj = run_diarization(
            audio_path=args.audio,
            model_id=DEFAULT_DIARIZATION_MODEL,
        )
        progress.stage_end("diarization", timer.stage_end("diarization"))

        progress.stage_start("attribution")
        timer.stage_start("attribution")
        speaker_turns = extract_speaker_turns(diarization_obj, source="pyannote")
        smoothing_enabled = effective_mode == "segment"
        if effective_mode == "word":
            attributed_segments = attribute_transcript_words_as_segments(
                transcript_segments=transcription.segments,
                transcript_words=transcription.words,
                speaker_turns=speaker_turns,
                min_overlap_ratio=args.min_overlap_ratio,
                smoothing_enabled=False,
            )
        else:
            attributed_segments = attribute_transcript_segments(
                transcript_segments=transcription.segments,
                speaker_turns=speaker_turns,
                min_overlap_ratio=args.min_overlap_ratio,
                smoothing_enabled=smoothing_enabled,
            )
        progress.stage_end("attribution", timer.stage_end("attribution"))

        if not attributed_segments:
            return _fail(
                code="attribution-failed",
                message="no attributed segments could be produced",
                detail="input timestamps or diarization turns were empty after normalization",
            )

        progress.stage_start("render")
        timer.stage_start("render")
        duration_ms = transcription.duration_ms + diarization_result.duration_ms
        result = build_attribution_result(
            audio_path=transcription.audio_path,
            engine=transcription.engine,
            diarization_model=diarization_result.model_id,
            speaker_count=diarization_result.speaker_count,
            segments=attributed_segments,
            duration_ms=duration_ms,
            smoothing_enabled=smoothing_enabled,
        )
        segments_payload = [
            {
                "id": segment.id,
                "start": segment.start,
                "end": segment.end,
                "duration": segment.duration,
                "text": segment.text,
                "speaker": segment.speaker,
                "score": segment.score,
                "overlap_ratio": segment.overlap_ratio,
                "boundary_gap_ms": segment.boundary_gap_ms,
                "smoothed": segment.smoothed,
                "candidates": [
                    {
                        "speaker": candidate.speaker,
                        "overlap_ratio": candidate.overlap_ratio,
                        "boundary_gap_ms": candidate.boundary_gap_ms,
                        "score": candidate.score,
                    }
                    for candidate in segment.candidates
                ],
            }
            for segment in result.segments
        ]
        output_payload: dict[str, object] = {
            "ok": True,
            "schema_version": SCHEMA_VERSION,
            "requested_attribution_mode": requested_mode,
            "attribution_mode": effective_mode,
            "fallback_applied": fallback_applied,
            "fallback_reason": fallback_reason,
            "audio_path": result.audio_path,
            "engine": result.engine,
            "diarization_model": result.diarization_model,
            "speaker_count": result.speaker_count,
            "duration_ms": result.duration_ms,
            "full_text": result.full_text,
            "segments": segments_payload,
            "metrics": result.metrics,
        }

        txt_output = format_txt(result.segments)
        srt_output = format_srt(result.segments)
        json_path, txt_path, srt_path = _write_artifacts(
            audio_path=args.audio,
            out_dir=args.out_dir,
            payload=output_payload,
            txt=txt_output,
            srt=srt_output,
        )
        timer.stage_end("render")
        timer.finish_total()
        output_payload["stage_timings_ms"] = timer.snapshot(include_partial_total=False)
        output_payload["json_path"] = json_path
        output_payload["txt_path"] = txt_path
        output_payload["srt_path"] = srt_path
        progress.stage_end("render", output_payload["stage_timings_ms"]["render"])
    except (TranscriptionFailure, DiarizationFailure) as exc:
        return _fail(code=exc.code, message=exc.message, detail=exc.detail or "")
    except Exception as exc:  # pragma: no cover - runtime integration surface
        return _fail(
            code="runtime-failure", message="unexpected attribution failure", detail=str(exc)
        )

    progress.finalize()
    if args.json:
        print(json.dumps(output_payload, separators=(",", ":"), ensure_ascii=False))
    else:
        print(json.dumps(output_payload, indent=2, ensure_ascii=False))
    return 0


def main() -> None:
    raise SystemExit(run())


if __name__ == "__main__":
    main()

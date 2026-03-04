import argparse
import json
from pathlib import Path
import sys

from dotenv import load_dotenv

from .attribution import attribute_transcript_segments, build_attribution_result
from .diarization import (
    DEFAULT_DIARIZATION_MODEL,
    DiarizationFailure,
    extract_speaker_turns,
    run_diarization,
)
from .renderers import format_srt, format_txt
from .transcription_cli import TranscriptionFailure, transcribe_audio

load_dotenv()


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
        "--json",
        action="store_true",
        help="Emit result payload JSON to stdout.",
    )
    return parser


def _to_payload(code: str, message: str, detail: str = "") -> dict[str, object]:
    return {
        "ok": False,
        "code": code,
        "message": message,
        "detail": detail,
    }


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


def run(argv: list[str] | None = None) -> int:
    parser = _build_parser()
    args = parser.parse_args(argv)

    if args.engine.strip().lower() != "sherpa":
        payload = _to_payload(
            code="engine-unsupported",
            message="WI-011 supports sherpa engine only",
            detail=f"received '{args.engine}'",
        )
        if args.json:
            print(json.dumps(payload, separators=(",", ":"), ensure_ascii=False))
        else:
            print(f"{payload['code']}: {payload['message']}", file=sys.stderr)
            print(payload["detail"], file=sys.stderr)
        return 1

    try:
        transcription = transcribe_audio(
            audio_path=args.audio,
            engine="sherpa",
            timeout_seconds=args.timeout_seconds,
        )
        if not transcription.has_timestamps or not transcription.segments:
            payload = _to_payload(
                code="timestamps-missing",
                message="transcription output did not include usable timestamps",
                detail="rerun with sherpa model/runtime that emits timestamps and tokens",
            )
            if args.json:
                print(json.dumps(payload, separators=(",", ":"), ensure_ascii=False))
            else:
                print(f"{payload['code']}: {payload['message']}", file=sys.stderr)
                print(payload["detail"], file=sys.stderr)
            return 1

        diarization_result, diarization_obj = run_diarization(
            audio_path=args.audio,
            model_id=DEFAULT_DIARIZATION_MODEL,
        )
        speaker_turns = extract_speaker_turns(diarization_obj, source="pyannote")
        attributed_segments = attribute_transcript_segments(
            transcript_segments=transcription.segments,
            speaker_turns=speaker_turns,
            min_overlap_ratio=args.min_overlap_ratio,
            smoothing_enabled=True,
        )
        if not attributed_segments:
            payload = _to_payload(
                code="attribution-failed",
                message="no attributed segments could be produced",
                detail="input timestamps or diarization turns were empty after normalization",
            )
            if args.json:
                print(json.dumps(payload, separators=(",", ":"), ensure_ascii=False))
            else:
                print(f"{payload['code']}: {payload['message']}", file=sys.stderr)
                print(payload["detail"], file=sys.stderr)
            return 1

        duration_ms = transcription.duration_ms + diarization_result.duration_ms
        result = build_attribution_result(
            audio_path=transcription.audio_path,
            engine=transcription.engine,
            diarization_model=diarization_result.model_id,
            speaker_count=diarization_result.speaker_count,
            segments=attributed_segments,
            duration_ms=duration_ms,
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
        output_payload["json_path"] = json_path
        output_payload["txt_path"] = txt_path
        output_payload["srt_path"] = srt_path
    except (TranscriptionFailure, DiarizationFailure) as exc:
        payload = _to_payload(
            code=exc.code,
            message=exc.message,
            detail=exc.detail or "",
        )
        if args.json:
            print(json.dumps(payload, separators=(",", ":"), ensure_ascii=False))
        else:
            print(f"{payload['code']}: {payload['message']}", file=sys.stderr)
            if payload["detail"]:
                print(payload["detail"], file=sys.stderr)
        return 1
    except Exception as exc:  # pragma: no cover - runtime integration surface
        payload = _to_payload(
            code="runtime-failure",
            message="unexpected attribution failure",
            detail=str(exc),
        )
        if args.json:
            print(json.dumps(payload, separators=(",", ":"), ensure_ascii=False))
        else:
            print(f"{payload['code']}: {payload['message']}", file=sys.stderr)
            print(payload["detail"], file=sys.stderr)
        return 1

    if args.json:
        print(json.dumps(output_payload, separators=(",", ":"), ensure_ascii=False))
    else:
        print(json.dumps(output_payload, indent=2, ensure_ascii=False))
    return 0


def main() -> None:
    raise SystemExit(run())


if __name__ == "__main__":
    main()

import argparse
import json
import sys

from .transcription_cli import TranscriptionFailure, transcribe_audio


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="stmd-transcribe-test",
        description="Run local STT transcription on an audio file for experimentation.",
    )
    parser.add_argument(
        "--audio", required=True, help="Absolute or relative path to input audio file."
    )
    parser.add_argument(
        "--engine",
        choices=["sherpa", "whisperkit"],
        default="sherpa",
        help="Transcription engine to use. Defaults to sherpa.",
    )
    parser.add_argument(
        "--timeout-seconds",
        type=int,
        default=60,
        help="Subprocess timeout in seconds. Defaults to 60.",
    )
    parser.add_argument(
        "--json",
        action="store_true",
        help="Emit JSON payload instead of raw transcript text.",
    )
    parser.add_argument(
        "--include-segments",
        action="store_true",
        help="Include timestamped transcript segments in JSON output when available.",
    )
    return parser


def run(argv: list[str] | None = None) -> int:
    parser = _build_parser()
    args = parser.parse_args(argv)

    try:
        result = transcribe_audio(
            audio_path=args.audio,
            engine=args.engine,
            timeout_seconds=args.timeout_seconds,
        )
    except TranscriptionFailure as exc:
        payload = {
            "ok": False,
            "code": exc.code,
            "message": exc.message,
            "detail": exc.detail or "",
        }
        if args.json:
            print(json.dumps(payload, separators=(",", ":"), ensure_ascii=False))
        else:
            print(f"{payload['code']}: {payload['message']}", file=sys.stderr)
            if payload["detail"]:
                print(payload["detail"], file=sys.stderr)
        return 1
    except Exception as exc:  # pragma: no cover - runtime integration surface
        payload = {
            "ok": False,
            "code": "runtime-failure",
            "message": "unexpected transcription failure",
            "detail": str(exc),
        }
        if args.json:
            print(json.dumps(payload, separators=(",", ":"), ensure_ascii=False))
        else:
            print(f"{payload['code']}: {payload['message']}", file=sys.stderr)
            print(payload["detail"], file=sys.stderr)
        return 1

    if args.json:
        payload: dict[str, object] = {
            "ok": True,
            "engine": result.engine,
            "audio_path": result.audio_path,
            "transcript": result.transcript,
            "duration_ms": result.duration_ms,
            "has_timestamps": result.has_timestamps,
        }
        if args.include_segments:
            payload["segments"] = [
                {
                    "id": segment.id,
                    "start": segment.start,
                    "end": segment.end,
                    "duration": segment.duration,
                    "text": segment.text,
                    "source": segment.source,
                    "confidence": segment.confidence,
                }
                for segment in result.segments
            ]
        print(json.dumps(payload, separators=(",", ":"), ensure_ascii=False))
    else:
        print(result.transcript)
    return 0


def main() -> None:
    raise SystemExit(run())


if __name__ == "__main__":
    main()

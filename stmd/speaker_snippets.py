import argparse
import json
import sys

from .speaker_map import export_speaker_snippets, load_json_file


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="stmd-speaker-snippets",
        description="Export deterministic per-speaker snippet WAVs from attributed artifacts.",
    )
    parser.add_argument("--audio", required=True, help="Path to WAV audio source.")
    parser.add_argument(
        "--input", required=True, help="Path to <base>.attributed.json input artifact."
    )
    parser.add_argument("--out-dir", required=True, help="Directory for snippet WAV outputs.")
    parser.add_argument(
        "--max-snippets-per-speaker",
        type=int,
        default=3,
        help="Maximum snippets exported per speaker. Defaults to 3.",
    )
    parser.add_argument("--json", action="store_true", help="Emit machine-readable result payload.")
    return parser


def run(argv: list[str] | None = None) -> int:
    parser = _build_parser()
    args = parser.parse_args(argv)

    try:
        attributed_payload = load_json_file(args.input)
        artifacts = export_speaker_snippets(
            audio_path=args.audio,
            payload=attributed_payload,
            out_dir=args.out_dir,
            max_snippets_per_speaker=args.max_snippets_per_speaker,
        )

        result = {
            "ok": True,
            "audio": args.audio,
            "input": args.input,
            "out_dir": args.out_dir,
            "max_snippets_per_speaker": args.max_snippets_per_speaker,
            "snippet_count": len(artifacts),
            "snippets": [
                {
                    "speaker_id": item.speaker_id,
                    "rank": item.rank,
                    "path": item.path,
                    "start": item.start,
                    "end": item.end,
                    "duration": item.duration,
                    "segment_id": item.segment_id,
                    "score": item.score,
                }
                for item in artifacts
            ],
        }

        if args.json:
            print(json.dumps(result, separators=(",", ":"), ensure_ascii=False))
        else:
            print(json.dumps(result, indent=2, ensure_ascii=False))
        return 0
    except Exception as exc:
        error = {
            "ok": False,
            "code": "speaker-snippets-failed",
            "message": str(exc),
            "audio": args.audio,
            "input": args.input,
        }
        if args.json:
            print(json.dumps(error, separators=(",", ":"), ensure_ascii=False))
        else:
            print(f"speaker-snippets-failed: {exc}", file=sys.stderr)
        return 1


def main() -> None:
    raise SystemExit(run())


if __name__ == "__main__":
    main()

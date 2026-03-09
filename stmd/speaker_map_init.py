import argparse
import json
import sys

from .speaker_map import build_speaker_map_scaffold, load_json_file


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="stmd-speaker-map-init",
        description="Scaffold a speaker-map JSON from an attributed transcript artifact.",
    )
    parser.add_argument(
        "--input", required=True, help="Path to <base>.attributed.json input artifact."
    )
    parser.add_argument("--out", required=True, help="Path to write speaker-map JSON.")
    parser.add_argument("--json", action="store_true", help="Emit machine-readable result payload.")
    return parser


def run(argv: list[str] | None = None) -> int:
    parser = _build_parser()
    args = parser.parse_args(argv)

    try:
        attributed_payload = load_json_file(args.input)
        speaker_map = build_speaker_map_scaffold(input_path=args.input, payload=attributed_payload)

        with open(args.out, "w", encoding="utf-8") as handle:
            json.dump(speaker_map, handle, indent=2, ensure_ascii=False)
            handle.write("\n")

        result = {
            "ok": True,
            "input": args.input,
            "out": args.out,
            "schema_version": speaker_map["schema_version"],
            "speaker_count": len(speaker_map["mappings"]),
        }
        if args.json:
            print(json.dumps(result, separators=(",", ":"), ensure_ascii=False))
        else:
            print(json.dumps(result, indent=2, ensure_ascii=False))
        return 0
    except Exception as exc:
        error = {
            "ok": False,
            "code": "speaker-map-init-failed",
            "message": str(exc),
            "input": args.input,
            "out": args.out,
        }
        if args.json:
            print(json.dumps(error, separators=(",", ":"), ensure_ascii=False))
        else:
            print(f"speaker-map-init-failed: {exc}", file=sys.stderr)
        return 1


def main() -> None:
    raise SystemExit(run())


if __name__ == "__main__":
    main()

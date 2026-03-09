import argparse
import json
import sys

from .speaker_map import (
    apply_speaker_map,
    load_json_file,
    ordered_speaker_ids,
    validate_speaker_map,
    write_named_artifacts,
)


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="stmd-speaker-map-apply",
        description="Apply speaker-map labels to attributed artifacts and emit named derivatives.",
    )
    parser.add_argument(
        "--input", required=True, help="Path to <base>.attributed.json input artifact."
    )
    parser.add_argument("--map", required=True, dest="map_path", help="Path to speaker-map JSON.")
    parser.add_argument("--out-dir", required=True, help="Directory for named output artifacts.")
    parser.add_argument("--json", action="store_true", help="Emit machine-readable result payload.")
    return parser


def run(argv: list[str] | None = None) -> int:
    parser = _build_parser()
    args = parser.parse_args(argv)

    try:
        input_payload = load_json_file(args.input)
        map_payload = load_json_file(args.map_path)
        known_speakers = set(ordered_speaker_ids(input_payload))
        mappings, warnings = validate_speaker_map(
            map_payload=map_payload,
            known_speakers=known_speakers,
            expected_source_artifact=args.input,
        )

        named_payload = apply_speaker_map(
            input_payload=input_payload,
            input_path=args.input,
            mappings=mappings,
            warnings=warnings,
        )
        json_path, txt_path, srt_path = write_named_artifacts(
            named_payload=named_payload,
            input_path=args.input,
            out_dir=args.out_dir,
        )

        result = {
            "ok": True,
            "input": args.input,
            "map": args.map_path,
            "out_dir": args.out_dir,
            "json_path": json_path,
            "txt_path": txt_path,
            "srt_path": srt_path,
            "mapped_ratio": named_payload["mapped_ratio"],
            "unmapped_speakers": named_payload["unmapped_speakers"],
            "warnings": warnings,
        }
        if args.json:
            print(json.dumps(result, separators=(",", ":"), ensure_ascii=False))
        else:
            print(json.dumps(result, indent=2, ensure_ascii=False))
        return 0
    except Exception as exc:
        error = {
            "ok": False,
            "code": "speaker-map-apply-failed",
            "message": str(exc),
            "input": args.input,
            "map": args.map_path,
            "out_dir": args.out_dir,
        }
        if args.json:
            print(json.dumps(error, separators=(",", ":"), ensure_ascii=False))
        else:
            print(f"speaker-map-apply-failed: {exc}", file=sys.stderr)
        return 1


def main() -> None:
    raise SystemExit(run())


if __name__ == "__main__":
    main()

import argparse
import json
from pathlib import Path
import sys

from .meeting_extract_core import extract_meeting_payload


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="stmd-meeting-extract",
        description="Extract evidence-linked meeting intelligence from attributed/named transcript artifacts.",
    )
    parser.add_argument(
        "--input",
        required=True,
        help="Path to <base>.attributed.json or <base>.named.json artifact.",
    )
    parser.add_argument(
        "--out-dir",
        required=True,
        help="Directory where <base>.meeting.json is written.",
    )
    parser.add_argument("--json", action="store_true", help="Emit compact JSON response to stdout.")
    return parser


def _base_name(input_path: str | Path) -> str:
    stem = Path(input_path).expanduser().stem
    if stem.endswith(".attributed"):
        return stem[: -len(".attributed")]
    if stem.endswith(".named"):
        return stem[: -len(".named")]
    return stem


def run(argv: list[str] | None = None) -> int:
    parser = _build_parser()
    args = parser.parse_args(argv)

    try:
        input_path = Path(args.input).expanduser()
        payload = json.loads(input_path.read_text(encoding="utf-8"))
        if not isinstance(payload, dict):
            raise ValueError("input json root must be an object")

        meeting_payload = extract_meeting_payload(input_path=str(input_path), input_payload=payload)

        target_dir = Path(args.out_dir).expanduser()
        target_dir.mkdir(parents=True, exist_ok=True)
        meeting_path = target_dir / f"{_base_name(input_path)}.meeting.json"
        meeting_path.write_text(
            json.dumps(meeting_payload, indent=2, ensure_ascii=False) + "\n",
            encoding="utf-8",
        )

        response = {
            "ok": True,
            "meeting_path": str(meeting_path),
            "status": meeting_payload.get("status", ""),
            "schema_version": meeting_payload.get("schema_version", ""),
            "emitted_items": int(meeting_payload.get("meta", {}).get("emitted_items", 0)),
        }
        if args.json:
            print(json.dumps(response, separators=(",", ":"), ensure_ascii=False))
        else:
            print(json.dumps(response, indent=2, ensure_ascii=False))
        return 0
    except Exception as exc:
        error = {
            "ok": False,
            "code": "meeting-extract-failed",
            "message": "meeting extraction failed",
            "detail": str(exc),
        }
        if args.json:
            print(json.dumps(error, separators=(",", ":"), ensure_ascii=False))
        else:
            print(f"{error['code']}: {error['message']}", file=sys.stderr)
            if error["detail"]:
                print(error["detail"], file=sys.stderr)
        return 1


def main() -> None:
    raise SystemExit(run())


if __name__ == "__main__":
    main()

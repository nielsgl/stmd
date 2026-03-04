import argparse
import json
from pathlib import Path
import sys

from dotenv import load_dotenv

from .diarization import DEFAULT_DIARIZATION_MODEL, DiarizationFailure, run_diarization

load_dotenv()


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="stmd-diarize-test",
        description="Run pyannote speaker diarization on an audio file and write JSON/RTTM outputs.",
    )
    parser.add_argument(
        "--audio", required=True, help="Absolute or relative path to input audio file."
    )
    parser.add_argument(
        "--out-dir", required=True, help="Directory where diarization artifacts are written."
    )
    parser.add_argument(
        "--json",
        action="store_true",
        help="Print result JSON to stdout in addition to writing artifact files.",
    )
    return parser


def _write_artifacts(
    audio_path: str, out_dir: str, result: dict[str, object], diarization_obj: object
) -> tuple[str, str]:
    audio = Path(audio_path).expanduser()
    target_dir = Path(out_dir).expanduser()
    target_dir.mkdir(parents=True, exist_ok=True)

    base_name = audio.stem
    json_path = target_dir / f"{base_name}.diarization.json"
    rttm_path = target_dir / f"{base_name}.rttm"

    json_path.write_text(json.dumps(result, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    with rttm_path.open("w", encoding="utf-8") as handle:
        diarization_obj.write_rttm(handle)
    return str(json_path), str(rttm_path)


def run(argv: list[str] | None = None) -> int:
    parser = _build_parser()
    args = parser.parse_args(argv)

    try:
        result, diarization_obj = run_diarization(
            audio_path=args.audio,
            model_id=DEFAULT_DIARIZATION_MODEL,
        )
        payload = result.to_json_dict()
        json_path, rttm_path = _write_artifacts(
            audio_path=args.audio,
            out_dir=args.out_dir,
            result=payload,
            diarization_obj=diarization_obj,
        )
    except DiarizationFailure as exc:
        error_payload = {
            "ok": False,
            "code": exc.code,
            "message": exc.message,
            "detail": exc.detail or "",
        }
        if args.json:
            print(json.dumps(error_payload, separators=(",", ":"), ensure_ascii=False))
        else:
            print(f"{error_payload['code']}: {error_payload['message']}", file=sys.stderr)
            if error_payload["detail"]:
                print(error_payload["detail"], file=sys.stderr)
        return 1
    except Exception as exc:  # pragma: no cover - runtime integration surface
        error_payload = {
            "ok": False,
            "code": "runtime-failure",
            "message": "unexpected diarization failure",
            "detail": str(exc),
        }
        if args.json:
            print(json.dumps(error_payload, separators=(",", ":"), ensure_ascii=False))
        else:
            print(f"{error_payload['code']}: {error_payload['message']}", file=sys.stderr)
            print(error_payload["detail"], file=sys.stderr)
        return 1

    output_payload = {
        "ok": True,
        **payload,
        "json_path": json_path,
        "rttm_path": rttm_path,
    }

    if args.json:
        print(json.dumps(output_payload, separators=(",", ":"), ensure_ascii=False))
    else:
        print(json.dumps(output_payload, indent=2, ensure_ascii=False))
    return 0


def main() -> None:
    raise SystemExit(run())


if __name__ == "__main__":
    main()

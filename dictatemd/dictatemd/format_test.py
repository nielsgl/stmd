from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Final

from dotenv import load_dotenv

from .dspy_program import FormatterConfig, format_dictation, load_config_from_env

DEFAULT_SAMPLE_TEXT: Final[str] = (
    "we're going to organize this todo list. one do something. two something else"
)


def _load_env() -> None:
    package_root = Path(__file__).resolve().parents[1]
    repo_root = package_root.parent
    load_dotenv(repo_root / ".env", override=False)
    load_dotenv(package_root / ".env", override=True)


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="dictatemd-format-test",
        description="Run DictateMD DSPy formatter from CLI with sample or provided dictation.",
    )
    parser.add_argument(
        "--dictation",
        type=str,
        default=DEFAULT_SAMPLE_TEXT,
        help="Transcript text to format. Defaults to a built-in sample text.",
    )
    parser.add_argument("--model", type=str, help="Override DSPY_MODEL for this run.")
    parser.add_argument("--api-key", type=str, help="Override DSPY_API_KEY for this run.")
    parser.add_argument("--api-base", type=str, help="Override DSPY_API_BASE for this run.")
    parser.add_argument(
        "--json",
        action="store_true",
        help="Emit JSON response object instead of human-readable sections.",
    )
    return parser


def run(argv: list[str] | None = None) -> int:
    parser = _build_parser()
    args = parser.parse_args(argv)

    _load_env()

    config = load_config_from_env()
    if args.model:
        config = FormatterConfig(api_key=config.api_key, api_base=config.api_base, model=args.model)
    if args.api_key:
        config = FormatterConfig(api_key=args.api_key, api_base=config.api_base, model=config.model)
    if args.api_base is not None:
        normalized_api_base = args.api_base.strip() or None
        config = FormatterConfig(
            api_key=config.api_key,
            api_base=normalized_api_base,
            model=config.model,
        )

    try:
        result = format_dictation(dictation=args.dictation, config=config)
    except Exception as exc:
        print(f"formatting failed: {exc}", file=sys.stderr)
        return 1

    payload = {
        "markdown": result.markdown,
        "debug_transcript": result.debug_transcript,
        "meta": {
            "model": config.model,
            "api_base": config.api_base,
        },
    }

    if args.json:
        print(json.dumps(payload, separators=(",", ":"), ensure_ascii=False))
    else:
        print("=== Debug Transcript ===")
        print(payload["debug_transcript"])
        print("\n=== Markdown ===")
        print(payload["markdown"])
        print("\n=== Meta ===")
        print(json.dumps(payload["meta"], indent=2, ensure_ascii=False))

    return 0


def main() -> None:
    raise SystemExit(run())


if __name__ == "__main__":
    main()

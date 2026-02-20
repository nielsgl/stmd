from __future__ import annotations

import json
from pathlib import Path
import sys
import time
from typing import Any

from dotenv import load_dotenv

from .dspy_program import format_dictation, load_config_from_env


def _sanitize_error_message(raw: str) -> str:
    compact = " ".join(raw.split())
    if len(compact) <= 240:
        return compact
    return f"{compact[:240]}..."


def _read_request() -> dict[str, Any]:
    line = sys.stdin.readline()
    if not line:
        raise ValueError("missing request payload")

    try:
        payload = json.loads(line)
    except json.JSONDecodeError as exc:
        raise ValueError("request payload is not valid JSON") from exc

    if not isinstance(payload, dict):
        raise ValueError("request payload must be a JSON object")

    return payload


def main() -> int:
    started = time.perf_counter()

    try:
        # Load shared repo .env first, then package-local .env for optional overrides.
        package_root = Path(__file__).resolve().parents[1]
        repo_root = package_root.parent
        load_dotenv(repo_root / ".env", override=False)
        load_dotenv(package_root / ".env", override=True)

        payload = _read_request()
        dictation = payload.get("dictation")
        if not isinstance(dictation, str):
            raise ValueError("request field 'dictation' must be a string")

        config = load_config_from_env()
        result = format_dictation(dictation=dictation, config=config)

        response = {
            "markdown": result.markdown,
            "debug_transcript": result.debug_transcript,
            "meta": {
                "model": config.model,
                "latency_ms": int((time.perf_counter() - started) * 1000),
            },
        }

        print(json.dumps(response, separators=(",", ":")), flush=True)
        return 0
    except Exception as exc:  # pragma: no cover - runtime integration surface
        print(_sanitize_error_message(str(exc)), file=sys.stderr, flush=True)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())

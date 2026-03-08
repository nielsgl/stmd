# WI-012 Attribution Modes And Progress

## Status
In Progress

## Objective
Add deterministic attribution mode controls and operator-facing progress telemetry for `stmd-attributed-transcript-test` so long-running runs are observable and mode behavior is explicit.

## In scope
- Add CLI flag `--attribution-mode segment|word` with `segment` as default.
- Add progress mode controls via `--progress auto|plain|off`.
- Add stage telemetry in JSON outputs (stage names and timings).
- Add schema versioning fields in attributed output artifacts.
- Define deterministic fallback when `word` mode prerequisites are unavailable.

## Out of scope
- Any app runtime integration.
- New diarization/STT engines.
- UI visualization beyond CLI output.
- Changing immutable raw artifact generation.

## Dependencies
- WI-011

## Public interfaces and contracts
- CLI contract:
  - `uv run stmd-attributed-transcript-test --audio <path> --out-dir <dir> [--attribution-mode segment|word] [--word-mode-strict] [--progress auto|plain|off] [--json]`
- Defaults:
  - `--attribution-mode segment`
  - `--progress auto`
- JSON schema additions (required):
  - `schema_version` (semver-like string, e.g. `1.1.0`)
  - `requested_attribution_mode` (`segment` or `word`)
  - `attribution_mode` (`segment` or `word`)
  - `stage_timings_ms` object with `transcription`, `diarization`, `attribution`, `render`, `total`
- Fallback contract:
  - If `word` mode is requested but timestamp/word-token prerequisites are missing, behavior is deterministic:
    - return structured error `timestamps-missing` when strict mode is enabled in this WI, or
    - fallback to `segment` mode with explicit marker `fallback_applied=true` and `fallback_reason`.
  - No silent fallback.

## Implementation outline
- Add attribution mode parser and validation in CLI argument handling.
- Add progress renderer abstraction with three modes:
  - `auto`: Rich `Progress` tasks when TTY, otherwise plain.
  - `plain`: text stage events and percentages.
  - `off`: no progress emission.
- Add stage lifecycle instrumentation across pipeline phases.
- Extend result models with schema version + mode + timing payloads.
- Add deterministic fallback/error path for unsupported `word` mode data.
- Keep existing WI-011 outputs backward-compatible where possible; if changed, version schema and document migration.

## Validation
- `--help` documents new flags and defaults.
- Executed:
  - `uv sync`
  - `uv run ruff check stmd tests`
  - `uv run pytest tests/test_attribution.py tests/test_renderers.py tests/test_attributed_transcript_cli.py tests/test_transcription_cli.py`
  - `uv run stmd-attributed-transcript-test --help`
  - `uv run pre-commit run --all-files -c .pre-commit-config.yaml`
- Latest validation evidence (UTC, 2026-03-08):
  - `2026-03-08T21:52:25Z` `uv run ruff check stmd tests` => `All checks passed!`
  - `2026-03-08T21:52:26Z` `uv run pytest tests/test_attribution.py tests/test_renderers.py tests/test_attributed_transcript_cli.py tests/test_transcription_cli.py` => `18 passed`
  - `2026-03-08T21:52:34Z` `uv run pre-commit run --all-files -c .pre-commit-config.yaml` => all hooks passed
  - `2026-03-08T21:52:36Z` `uv run stmd-attributed-transcript-test --help` => includes `--attribution-mode`, `--word-mode-strict`, `--progress`
- Determinism checks:
  - same input + same mode => stable speaker assignments and artifact content.
- Mode checks:
  - `segment` output remains baseline-compatible.
  - `word` with sufficient data produces attributed output.
  - `word` without prerequisites triggers documented fallback/error behavior.
- Progress checks:
  - `auto` uses rich in TTY, plain in non-TTY.
  - `plain` always emits stage updates.
  - `off` emits no progress lines.
- Schema checks:
  - artifacts contain `schema_version`, `attribution_mode`, and `stage_timings_ms`.

### Decision Risks And Mitigations
- Risk: Progress noise obscures parseable output.
  - Mitigation: keep JSON output on stdout deterministic; send progress to stderr.

## Execution Risks And Mitigations
- Risk: Word mode quality regressions due to sparse timestamps.
  - Mitigation: strict threshold + deterministic fallback + explicit reason codes.
- Risk: Schema drift across WIs.
  - Mitigation: version every schema-affecting change and enforce docs contract sync.

## Ship gate checklist
- [x] New flags implemented and documented in CLI help.
- [x] `schema_version` present in emitted JSON artifacts.
- [x] `attribution_mode` and `stage_timings_ms` validated in sample outputs.
- [x] Deterministic fallback/error for unsupported `word` mode validated.
- [x] Progress mode behavior verified for `auto`, `plain`, and `off`.
- [x] No app runtime code or non-doc scope introduced by this WI.

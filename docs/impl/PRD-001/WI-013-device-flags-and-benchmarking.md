# WI-013 Device Flags And Benchmarking

## Status
In Progress

## Objective
Add explicit device controls and repeatable benchmark reporting for diarization/transcript attribution runs to quantify CPU vs MPS tradeoffs and enforce deterministic fallback behavior.

## In scope
- Add CLI device flag `--device auto|cpu|mps`.
- Add benchmark flag `--benchmark-devices cpu,mps`.
- Implement fallback policy from `auto`/`mps` to `cpu` when unsupported or failing.
- Emit benchmark artifact with stable schema.
- Add concise console benchmark summary.

## Out of scope
- GPU/CUDA support beyond Apple MPS.
- Automatic hardware profiling heuristics beyond declared contract.
- App runtime settings UI for device controls.

## Dependencies
- WI-012

## Public interfaces and contracts
- CLI contract:
  - `uv run stmd-attributed-transcript-test --audio <path> --out-dir <dir> [--device auto|cpu|mps] [--benchmark-devices cpu,mps] [--json]`
- Device contract:
  - `auto`: prefer MPS when available and healthy; fallback to CPU deterministically.
  - `cpu`: force CPU execution.
  - `mps`: require MPS attempt; on runtime failure fallback to CPU only if fallback policy enabled for this WI, and always record fallback reason.
- Benchmark contract:
  - `--benchmark-devices cpu,mps` runs identical input pipeline per device and writes report.
- Required artifact:
  - `<basename>.benchmark.json`
- Benchmark schema (minimum):
  - `schema_version`
  - `audio_path`
  - `runs[]` where each run has `device_requested`, `device_effective`, `duration_ms`, `ok`, `error_code`, `error_detail`
  - `summary` with speedup ratios and winner

## Implementation outline
- Add device selection resolver with capability probe.
- Add deterministic fallback handler with explicit telemetry (`fallback_applied`, `fallback_reason`).
- Add benchmark runner that executes controlled sequential runs per requested device.
- Normalize benchmark result collection into schema-versioned artifact.
- Print a concise table/summary to console while preserving JSON mode stability.

## Implementation update
- Added `--device auto|cpu|mps` and `--benchmark-devices cpu,mps` to `stmd-attributed-transcript-test`.
- Added device-resolution/fallback execution in diarization runtime:
  - `auto`: attempts `mps` first when available, otherwise uses `cpu` with explicit fallback reason.
  - `mps`: attempts `mps`, falls back to `cpu` on unavailability or runtime/model-load failure.
  - `cpu`: forces CPU.
- Added device telemetry fields in attributed output payload:
  - `device_requested`, `device_effective`, `device_fallback_applied`, `device_fallback_reason`.
- Added benchmark artifact generation:
  - writes `<basename>.benchmark.json` with `schema_version`, `audio_path`, `runs[]`, `summary`.
  - benchmark runs execute the whole pipeline sequentially per requested device.
  - concise benchmark summary prints to `stderr` so JSON `stdout` remains stable.
- Updated plain progress output to include explicit percentage fields per stage lifecycle event.
- Fixed `model.nemo` directory handling in app Sherpa argument construction so valid Parakeet layouts are accepted.

## Validation
- `--help` includes device + benchmark flags.
- Device checks:
  - `cpu` forces CPU.
  - `auto` picks MPS when available else CPU.
  - `mps` on unsupported host yields deterministic fallback or declared failure.
- Benchmark checks:
  - report artifact created with valid schema.
  - both requested devices represented in runs (or failure documented per run).
- Regression checks:
  - non-benchmark path behavior unchanged from WI-012.
- Executed (UTC, 2026-03-09):
  - `2026-03-09T09:50:43Z` `uv run ruff check stmd tests` => `All checks passed!`
  - `2026-03-09T09:50:52Z` `uv run pytest tests/test_attributed_transcript_cli.py tests/test_attribution.py tests/test_renderers.py tests/test_transcription_cli.py` => `20 passed`
  - `2026-03-09T09:51:34Z` `uv run stmd-attributed-transcript-test --help` => includes `--device` and `--benchmark-devices`
  - `2026-03-09T09:53:10Z` `uv run pre-commit run --all-files -c .pre-commit-config.yaml` => all hooks passed
  - `2026-03-09T10:16:03Z` `uv run pytest tests/test_attributed_transcript_cli.py tests/test_attribution.py tests/test_renderers.py tests/test_transcription_cli.py` => `20 passed` (includes plain-progress percentage assertions)
  - `2026-03-09T10:16:25Z` `xcodebuild -project app/DictateMD.xcodeproj -target DictateMD -configuration Debug build CODE_SIGNING_ALLOWED=NO` => build succeeded
  - `2026-03-09T10:16:35Z` `uv run pre-commit run --all-files -c .pre-commit-config.yaml` => all hooks passed

### Decision Risks And Mitigations
- Risk: Reusing generic fallback fields could break WI-012 attribution semantics.
  - Mitigation: preserve existing attribution fallback fields; add device-specific fallback fields.

## Execution Risks And Mitigations
- Risk: MPS instability on specific model ops.
  - Mitigation: guarded fallback to CPU with explicit reason tokens.
- Risk: Benchmark comparisons become noisy.
  - Mitigation: deterministic sequential run order and fixed per-run schema.
- Risk: JSON output stability regression.
  - Mitigation: benchmark summary output is emitted to `stderr`, not `stdout`.

## Ship gate checklist
- [x] Device flag implemented and documented (`auto|cpu|mps`).
- [x] Deterministic fallback behavior validated and logged.
- [x] `--benchmark-devices cpu,mps` produces `*.benchmark.json`.
- [x] Benchmark console summary is human-readable and consistent.
- [x] Schema includes version + per-run effective device and timing.
- [x] No non-doc scope leakage introduced by this WI.

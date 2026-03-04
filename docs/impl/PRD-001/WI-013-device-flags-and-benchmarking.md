# WI-013 Device Flags And Benchmarking

## Status
Planned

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

## Risks and mitigations
- Risk: MPS instability on specific model ops.
  - Mitigation: guarded fallback, structured failure capture, no silent downgrade.
- Risk: Benchmark variance makes comparisons noisy.
  - Mitigation: stable run order, clear caveats, optional repeated runs in future WI.
- Risk: Output contract bloat.
  - Mitigation: keep benchmark schema separate from primary attributed artifact.

## Ship gate checklist
- [ ] Device flag implemented and documented (`auto|cpu|mps`).
- [ ] Deterministic fallback behavior validated and logged.
- [ ] `--benchmark-devices cpu,mps` produces `*.benchmark.json`.
- [ ] Benchmark console summary is human-readable and consistent.
- [ ] Schema includes version + per-run effective device and timing.
- [ ] No non-doc scope leakage introduced by this WI.

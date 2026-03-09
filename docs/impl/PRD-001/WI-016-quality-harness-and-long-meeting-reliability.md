# WI-016 Quality Harness And Long Meeting Reliability

## Status
In Progress

## Objective
Establish a repeatable quality harness for long-meeting workloads to detect regressions in attribution quality, extraction evidence coverage, and pipeline reliability before app integration.

## In scope
- Add quality harness command/script for end-to-end evaluation runs.
- Define `*.quality.json` metrics contract.
- Add baseline thresholds and regression policy.
- Include long-meeting reliability checks (multi-speaker, ~2h class).
- Publish pass/fail criteria for release readiness.

## Out of scope
- New model training/fine-tuning.
- Production app rollout controls.
- Human labeling platform integration.

## Dependencies
- WI-015

## Public interfaces and contracts
- CLI/script contract:
  - `uv run stmd-quality-harness --config <quality-config.json> --out-dir <dir> [--json]`
- Required artifact:
  - `<run-id>.quality.json`
- Metrics schema (minimum):
  - `schema_version`
  - `run_id`
  - `dataset`
  - `metrics`:
    - `unknown_speaker_ratio`
    - `attribution_score_mean`
    - `attribution_score_p50`
    - `evidence_coverage_ratio`
    - `dedupe_collapse_rate`
    - `pipeline_success_rate`
    - `p95_duration_ms`
  - `thresholds`
  - `pass` boolean
  - `regressions[]`

## Implementation outline
- Define fixture manifest and deterministic run ordering.
- Execute end-to-end pipeline (attribution -> naming -> extraction) across dataset.
- Aggregate metrics into schema-versioned report.
- Compare against baseline thresholds and previous benchmark runs.
- Emit actionable regression list with category and impacted fixture IDs.

## Implementation update
- Added quality harness CLI module `stmd/quality_harness.py`:
  - command contract: `uv run stmd-quality-harness --config <quality-config.json> --out-dir <dir> [--json]`,
  - deterministic fixture ordering by fixture `id`,
  - per-fixture execution reads attributed/named artifact JSON and runs meeting extraction core to compute quality signals,
  - threshold-first pass/fail evaluation for required metrics,
  - optional baseline delta comparison that is advisory by default (does not flip `pass`),
  - synthetic long-meeting fallback when no real long fixture is provided.
- Added script registration in `pyproject.toml`:
  - `stmd-quality-harness = "stmd.quality_harness:main"`.
- Added test coverage `tests/test_quality_harness_cli.py`:
  - parser/help flags,
  - required schema + metric fields,
  - threshold breach behavior (`pass=false`, populated `regressions`),
  - induced failure classification for missing fixture,
  - long-meeting reliability summary with synthetic fallback,
  - deterministic repeatability with bounded timing variance and stable payload structure.
- Context proof before first mutation:
  - branch: `codex/prd-001-wi-016-quality-harness-and-long-meeting-reliability`,
  - cwd: `/Users/niels.van.Galen.last/code/stmd`,
  - `main`-branch mutation avoided.

## Validation
- Harness runs on small fixture set and writes valid `*.quality.json`.
- Metrics computed for all required fields.
- Threshold violations flip `pass=false` and populate `regressions`.
- Long-meeting fixture run completes with explicit reliability summary.
- Repeated run variance remains within documented tolerance.
- Executed (UTC, 2026-03-09):
  - `2026-03-09T12:27:00Z` `uv sync` => completed.
  - `2026-03-09T12:29:00Z` `uv run ruff check stmd tests` => `All checks passed!`
  - `2026-03-09T12:34:00Z` `uv run pytest tests/test_quality_harness_cli.py tests/test_meeting_extract_cli.py tests/test_attributed_transcript_cli.py` => `24 passed`.
  - `2026-03-09T12:34:00Z` `uv run stmd-quality-harness --help` => help output rendered with required flags.
  - `2026-03-09T12:36:00Z` `uv run pre-commit run --all-files -c .pre-commit-config.yaml` => all hooks passed.

### Decision Risks And Mitigations
- Risk: Threshold defaults can be too permissive for some datasets.
  - Mitigation: thresholds are fully config-driven and checked on every run.
- Risk: Baseline-delta advisories may be ignored by operators.
  - Mitigation: advisories are emitted explicitly in artifact output for gating policy promotion later.

## Execution Risks And Mitigations
- Risk: Synthetic long-meeting fallback does not perfectly match real 2h acoustics.
  - Mitigation: fallback is explicit and labeled; real long fixtures are supported and preferred when available.
- Risk: Runtime-duration variance causes false determinism failures.
  - Mitigation: deterministic checks keep payload structure strict while allowing bounded timing variance.

## Ship gate checklist
- [x] `stmd-quality-harness` documented and runnable.
- [x] `*.quality.json` schema versioned and validated.
- [x] Required metrics present with thresholds.
- [x] Regression detection logic verified on induced-failure fixture.
- [x] Long-meeting reliability report produced.
- [x] Gate policy documented for downstream app integration readiness.

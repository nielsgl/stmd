# WI-016 Quality Harness And Long Meeting Reliability

## Status
Planned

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

## Validation
- Harness runs on small fixture set and writes valid `*.quality.json`.
- Metrics computed for all required fields.
- Threshold violations flip `pass=false` and populate `regressions`.
- Long-meeting fixture run completes with explicit reliability summary.
- Repeated run variance remains within documented tolerance.

## Risks and mitigations
- Risk: Fixture bias hides real-world failure modes.
  - Mitigation: curate diverse fixture set and update quarterly.
- Risk: Metric gaming.
  - Mitigation: track multiple orthogonal metrics and evidence coverage.
- Risk: Long-run runtime cost slows iteration.
  - Mitigation: maintain quick smoke profile and full nightly profile.

## Ship gate checklist
- [ ] `stmd-quality-harness` documented and runnable.
- [ ] `*.quality.json` schema versioned and validated.
- [ ] Required metrics present with thresholds.
- [ ] Regression detection logic verified on induced-failure fixture.
- [ ] Long-meeting reliability report produced.
- [ ] Gate policy documented for downstream app integration readiness.

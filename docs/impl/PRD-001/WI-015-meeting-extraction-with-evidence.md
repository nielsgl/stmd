# WI-015 Meeting Extraction With Evidence

## Status
In Progress

## Objective
Produce structured meeting intelligence artifacts from attributed transcripts with mandatory segment/time evidence, confidence scoring, and contradiction/deduplication notes.

## In scope
- Add extraction CLI for structured outputs:
  - use cases
  - decisions
  - action items
  - open questions
  - risks
- Enforce evidence-linked extraction for every non-empty item.
- Emit confidence and dedupe/contradiction metadata.
- Define deterministic insufficient-evidence behavior.

## Out of scope
- App runtime integration.
- Editing speaker attribution artifacts.
- Autonomous task assignment integrations (Jira/Linear/etc.).

## Dependencies
- WI-014

## Public interfaces and contracts
- CLI contract:
  - `uv run stmd-meeting-extract --input <attributed-or-named.json> --out-dir <dir> [--json]`
- Output artifact:
  - `<basename>.meeting.json`
- Schema requirements:
  - `schema_version`
  - `source_artifact`
  - `sections` (`use_cases`, `decisions`, `actions`, `questions`, `risks`)
  - each item includes:
    - `id`
    - `text`
    - `confidence` (0..1)
    - `evidence[]` with at least one entry (`segment_id`, `speaker`, `start`, `end`, `quote`)
    - `dedupe_group` optional
    - `contradiction_note` optional
- Evidence contract:
  - no evidence => item must not be emitted as normal item.
  - if extraction cannot support claims with evidence, emit `insufficient_evidence` status and empty section arrays.

## Implementation outline
- Build extraction pipeline over attributed segments.
- Apply hybrid extraction path: DSPy candidate extraction + deterministic rule extraction.
- Resolve candidates into strict evidence-backed items.
- Normalize outputs into schema with confidence + evidence arrays.
- Add contradiction and dedupe pass with explicit metadata.
- Emit deterministic insufficient-evidence payload when no claims can be supported.

## Implementation update
- Added core extraction module `stmd/meeting_extract_core.py` with:
  - schema constants and section model,
  - DSPy-driven candidate extraction path,
  - deterministic rule extraction fallback,
  - strict evidence resolver against transcript segments,
  - hard evidence gating,
  - deterministic confidence scoring,
  - per-section dedupe and contradiction annotations,
  - `insufficient_evidence` payload generation.
- Added CLI entrypoint `stmd/meeting_extract.py`:
  - parses `--input`, `--out-dir`, `--json`,
  - writes `<basename>.meeting.json`,
  - returns deterministic success/error JSON envelopes.
- Added script registration in `pyproject.toml`:
  - `stmd-meeting-extract = "stmd.meeting_extract:main"`
- Added tests in `tests/test_meeting_extract_cli.py` for:
  - CLI help and parsing,
  - schema-valid artifact generation,
  - evidence gating,
  - insufficient-evidence behavior,
  - dedupe + contradiction metadata,
  - deterministic output for identical inputs.

## Validation
- Happy-path extraction creates schema-valid `*.meeting.json`.
- Every emitted item has at least one evidence reference.
- `insufficient_evidence` behavior triggers when evidence cannot be established.
- Contradiction and dedupe annotations appear when applicable.
- Deterministic output ordering for identical input.
- Executed (UTC, 2026-03-09):
  - `2026-03-09T11:20:00Z` `uv sync` => completed.
  - `2026-03-09T11:22:00Z` `uv run ruff check stmd tests` => `All checks passed!`
  - `2026-03-09T11:22:00Z` `uv run pytest tests/test_meeting_extract_cli.py tests/test_speaker_map_cli.py tests/test_attributed_transcript_cli.py` => `23 passed`.
  - `2026-03-09T11:23:00Z` `uv run stmd-meeting-extract --help` => command help output rendered and flags verified.
  - `2026-03-09T11:23:00Z` `uv run pre-commit run --all-files -c .pre-commit-config.yaml` => all hooks passed.

### Decision Risks And Mitigations
- Risk: LLM candidate extraction can drift from transcript intent.
  - Mitigation: deterministic evidence resolver and hard suppression for unsupported claims.
- Risk: Over-grouping in dedupe can collapse nuanced decisions.
  - Mitigation: dedupe group is advisory metadata and original text/evidence remain intact.

## Execution Risks And Mitigations
- Risk: Missing DSPy credentials in local environments.
  - Mitigation: deterministic rule extraction path still executes and emits explicit status.
- Risk: Contradiction heuristics may produce false positives.
  - Mitigation: contradiction notes are non-destructive annotations only.

## Ship gate checklist
- [x] `stmd-meeting-extract` command implemented and documented.
- [x] Output schema includes required fields and schema version.
- [x] All emitted items include evidence references.
- [x] `insufficient_evidence` behavior validated.
- [x] Dedupe and contradiction metadata validated on overlap test case.
- [x] No source transcript artifacts modified.

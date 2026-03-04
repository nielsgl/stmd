# WI-015 Meeting Extraction With Evidence

## Status
Planned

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
- Apply section-specific prompts/rules with evidence back-references.
- Normalize outputs into schema with confidence + evidence arrays.
- Add contradiction and dedupe pass with explicit metadata.
- Emit deterministic failure/insufficient evidence payloads.

## Validation
- Happy-path extraction creates schema-valid `*.meeting.json`.
- Every emitted item has at least one evidence reference.
- `insufficient_evidence` behavior triggers when evidence cannot be established.
- Contradiction and dedupe annotations appear when applicable.
- Deterministic output ordering for identical input.

## Risks and mitigations
- Risk: Hallucinated summaries.
  - Mitigation: hard evidence gating and item suppression without citations.
- Risk: Over-aggressive dedupe removes nuance.
  - Mitigation: preserve source evidence references and dedupe grouping metadata.
- Risk: Confidence inflation.
  - Mitigation: calibrate heuristic thresholds and include transparent scoring basis.

## Ship gate checklist
- [ ] `stmd-meeting-extract` command implemented and documented.
- [ ] Output schema includes required fields and schema version.
- [ ] All emitted items include evidence references.
- [ ] `insufficient_evidence` behavior validated.
- [ ] Dedupe and contradiction metadata validated on overlap test case.
- [ ] No source transcript artifacts modified.

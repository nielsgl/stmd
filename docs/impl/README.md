# Implementation Notes Guide

This folder contains implementation plans and execution logs for each PRD work item.

## File Layout
- `docs/impl/PRD-001/WI-xxx-*.md`: one canonical file per WI.

## Per-WI Document Expectations
Each WI file should include and keep updated:
- `## Status`
- `## Objective`
- `## In scope`
- `## Out of scope`
- `## Dependencies`
- `## Implementation outline`
- `## Validation`
- `## Risks and mitigations`
- `## Ship gate checklist`

## Contract Consistency Rule
- WI contracts must match the canonical contracts defined in `docs/prd/PRD-001-dictatemd-mvp.md`.
- If a WI introduces a contract detail, the PRD must be updated in the same change set.

## Gate Checkpoints
- Plan Gate:
  - implementation plan is decision-complete for the claimed WI.
  - assumptions, dependencies, and acceptance criteria are explicit.
- Ship Gate:
  - implementation complete for in-scope items.
  - validations executed and documented.
  - runtime status (`docs/STATUS.md`) reconciled.

## Required Validation Evidence
- Permission-path evidence:
  - microphone denied path with "Open System Settings" behavior.
  - accessibility denied clipboard-only fallback messaging.
- Fallback-path evidence:
  - formatting failure -> fallback markdown -> delivery path.
- Contract evidence:
  - audio format conformance (`16kHz`, `mono`, `PCM16 WAV`).
  - subprocess error taxonomy handling documented per WI.

## Update Expectations
- Keep one WI `In Progress` per execution session.
- Keep `docs/STATUS.md` aligned with WI file status at each transition.
- Record failures, fallbacks, and risk decisions in the WI file before shipment.

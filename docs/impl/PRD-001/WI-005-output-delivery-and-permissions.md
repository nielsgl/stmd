# WI-005 - Output Delivery And Permissions

## Status
Planned

## Objective
Implement output delivery semantics: always set clipboard and auto-paste when Accessibility is granted.

## In scope
- `OutputSink.deliver(markdown)` behavior.
- Clipboard write as mandatory output path.
- Conditional paste (`Cmd+V`) when Accessibility permission exists.
- Permission fallback messaging and menu actions to copy artifacts.

## Out of scope
- Hotkey customization and settings UI.
- Advanced delivery modes.

## Dependencies
- WI-004

## Implementation outline
- Implement clipboard write as first-class path.
- Add Accessibility check and conditional paste action.
- Add non-blocking fallback toast when permission missing.
- Wire menu actions: copy last markdown, copy last transcript.
- Treat paste as best effort; clipboard success is non-negotiable.

## Validation
- Verify clipboard always contains markdown output.
- Verify paste occurs only when Accessibility granted.
- Verify missing Accessibility results in clipboard-only path and user feedback.
- Verify Accessibility granted path attempts paste after clipboard write.
- Verify copy menu actions return expected values.
- Verify output behavior is invariant across STT engine choice (`whisperkit` and `sherpaOnnxParakeet`).
- Verify transcription engine-specific failures still preserve clipboard safety rules (no stale overwrite on transcription failure).
- Verify WI-007 transcription regressions remain green via `scripts/wi007-smoke.sh` before ship gate.

## Risks and mitigations
- Risk: paste events fail in some focused apps.
  - Mitigation: treat paste as best effort while preserving clipboard correctness.
- Risk: permission UX confusion.
  - Mitigation: clear, contextual guidance and settings shortcut.

## Ship gate checklist
- [ ] Clipboard path validated as always-on.
- [ ] Accessibility-granted path validated (clipboard + paste attempt).
- [ ] Accessibility-denied fallback path validated (clipboard-only + toast).
- [ ] Copy menu actions validated.
- [ ] WI-007 smoke harness regression checks passed.

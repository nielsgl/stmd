# WI-001 - App Shell Hotkey HUD

## Status
Planned

## Objective
Create the macOS menu bar app shell with global `Option+Space` hotkey and canonical HUD state handling.

## In scope
- Menu bar app bootstrap and dropdown shell.
- Global hotkey registration and toggle callback wiring.
- HUD component shell with canonical state rendering for:
  - `Idle`, `Recording`, `Transcribing`, `Formatting`, `Delivering`, `DeliveringFallback`, `Done`, `Error`.

## Out of scope
- Audio recording implementation details.
- Transcription and formatting integrations.
- Output delivery logic.

## Dependencies
- None.

## Implementation outline
- Create app startup structure for menu bar lifecycle.
- Implement `HotkeyManager` registration and toggle event path.
- Implement HUD shell and state enum with transitions driven by placeholders.
- Add placeholder menu actions for later WIs.
- Implement baseline error recovery transition (`Error -> Idle`) using dismiss action or timeout.

## Validation
- Verify app launches as menu bar app.
- Verify `Option+Space` toggles state between `Idle` and `Recording` placeholders.
- Verify HUD appears and reflects canonical states.
- Verify `Error -> Idle` recovery works through configured recovery path.

## Risks and mitigations
- Risk: global hotkey conflicts.
  - Mitigation: log registration failure and provide visible fallback status.
- Risk: HUD window layering behavior issues.
  - Mitigation: use deterministic window level and explicit show/hide transitions.

## Ship gate checklist
- [ ] App shell and menu bar startup functional.
- [ ] Global hotkey path verified.
- [ ] Canonical HUD state rendering verified.
- [ ] `Error -> Idle` recovery verified.
- [ ] No non-scope implementation added.

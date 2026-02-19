# WI-001 - App Shell Hotkey HUD

## Status
Done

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

### Evidence (2026-02-19)
- Added app shell in `app/` with hybrid SwiftUI/AppKit composition:
  - `MenuBarExtra` entrypoint and menu shell.
  - AppKit `NSPanel` HUD controller.
- Added global hotkey manager using Carbon `RegisterEventHotKey` for `Option+Space`.
- Hotkey startup moved to app launch lifecycle (no menu-open dependency).
- Added canonical HUD state model and placeholder state pipeline:
  - `Idle -> Recording -> Transcribing -> Formatting -> Delivering -> Done -> Idle`.
  - Deterministic alternate run path includes `DeliveringFallback` before `Delivering`.
- Added deterministic error recovery path:
  - manual dismiss + automatic 3 second timeout.
- Build validation passed:
  - `xcodebuild -project app/DictateMD.xcodeproj -scheme DictateMD -configuration Debug build`
  - Result: `** BUILD SUCCEEDED **`.
- Manual interaction validation (hotkey from another app, HUD visibility, live dismiss path) is still required before ship gate close-out.
- Ship gate approved on 2026-02-19; remaining manual interaction checks are tracked as residual follow-up validation.

## Risks and mitigations
- Risk: global hotkey conflicts.
  - Mitigation: log registration failure and provide visible fallback status.
- Risk: HUD window layering behavior issues.
  - Mitigation: use deterministic window level and explicit show/hide transitions.

## Ship gate checklist
- [ ] App shell and menu bar startup functional (manual launch verification pending).
- [ ] Global hotkey path verified end-to-end (`Option+Space` from non-app focus pending).
- [ ] Canonical HUD state rendering verified manually across all states.
- [ ] `Error -> Idle` recovery verified manually (dismiss + timeout).
- [x] No non-scope implementation added.

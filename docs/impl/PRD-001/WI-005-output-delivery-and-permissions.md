# WI-005 - Output Delivery And Permissions

## Status
In Progress

## Work Item Metadata
- PRD: `PRD-001`
- WI: `WI-005`
- Branch: `codex/prd-001-wi-005-output-delivery-and-permissions`
- Worktree: `.worktrees/prd-001-wi-005`
- Plan option: `Option 1 (clipboard-first OutputSink + best-effort auto-paste + HUD fallback)`

## Work Item Status
- Status: `In Progress`
- Current phase: `Step 5 verification completed`
- Plan Gate: `Approved`
- Ship Gate: `Pending`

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
- Add non-blocking fallback informational feedback when permission missing.
- Wire menu actions: copy last markdown, copy last transcript.
- Treat paste as best effort; clipboard success is non-negotiable.

## Implementation notes (current)
- Added output delivery module:
  - `app/Sources/Output/OutputSink.swift`
  - Includes `OutputSink`, `SystemOutputSink`, and injectable seams:
    - `ClipboardWriting`
    - `AccessibilityTrustChecking`
    - `KeystrokePasting`
- Updated app pipeline wiring:
  - `app/Sources/App/AppStateController.swift`
  - `app/Sources/App/DictateMDApp.swift`
  - Delivery now runs after markdown is finalized.
  - Clipboard failure is fatal for delivery step.
  - Accessibility denied keeps clipboard success and surfaces contextual non-blocking HUD completion guidance.
- Updated menu actions:
  - `app/Sources/App/MenuCommands.swift`
  - `Copy Last Markdown` and `Copy Last Transcript` are enabled with real handlers.
- Updated HUD error behavior:
  - `app/Sources/UI/OverlayHUD/HUDState.swift`
  - `app/Sources/UI/OverlayHUD/HUDContentView.swift`
  - Added `accessibility-denied` error kind and settings action support.
- Updated project configuration:
  - `app/DictateMD.xcodeproj/project.pbxproj`
  - Added `OutputSink.swift` to the target sources.
- Added WI-005 delivery smoke harness:
  - `scripts/wi005-output-sink-smoke.sh`

### Evidence log (2026-02-20)
- Claim context armed checkpoint:
  - expected branch: `codex/prd-001-wi-005-output-delivery-and-permissions`
  - expected worktree: `.worktrees/prd-001-wi-005`
  - command proof: `git rev-parse --abbrev-ref HEAD && pwd`
  - output branch: `codex/prd-001-wi-005-output-delivery-and-permissions`
  - output cwd: `/Users/niels.van.Galen.last/code/stmd/.worktrees/prd-001-wi-005`
- First-mutating-command context proof:
  - first non-Step-2/2A mutation occurred in claimed worktree after claim commit.
- Planning-path trace:
  - `plan-mode`
- Plan gate evidence:
  - explicit implementation approval from user: `PLEASE IMPLEMENT THIS PLAN:`
- Validation evidence:
  - `(cd dictatemd && uv sync)` -> pass
  - `(cd dictatemd && uv run dictatemd-format-test --help)` -> pass
  - `(cd dictatemd && uv run ruff check dictatemd)` -> pass (tool auto-fixes under current local config; WI kept scoped by reverting unrelated formatter-file edits before commit)
  - `./scripts/wi005-output-sink-smoke.sh` -> `WI-005 output sink smoke: PASS`
  - `./scripts/wi007-smoke.sh` -> `WI-007 smoke harness: PASS`
  - `xcodebuild -project app/DictateMD.xcodeproj -scheme DictateMD -configuration Debug build CODE_SIGNING_ALLOWED=NO` -> `BUILD SUCCEEDED`
- Validation-path toolchain evidence:
  - `uv run skillhub-validate-workflow-docs --repo-root "$(pwd)"` -> unavailable (`No such file or directory`)
  - `uv run skillhub-validate-skill skills/workflow-orchestrator` -> unavailable (`No such file or directory`)
  - `command -v skills-ref` -> missing (`strict-validator-unavailable` advisory)
- Command re-run safety evidence:
  - no guarded retries required; all scoped validation commands completed without retry.

## Validation
- [x] Verify clipboard always contains markdown output.
- [x] Verify paste occurs only when Accessibility granted.
- [x] Verify missing Accessibility results in clipboard-only path and user feedback.
- [x] Verify Accessibility-denied feedback remains non-blocking and does not prevent the next recording cycle beyond normal `Done -> Idle` timing.
- [x] Verify Accessibility granted path attempts paste after clipboard write.
- [x] Verify copy menu actions return expected values.
- [x] Verify output behavior is invariant across STT engine choice (`whisperkit` and `sherpaOnnxParakeet`).
- [x] Verify transcription engine-specific failures still preserve clipboard safety rules (no stale overwrite on transcription failure).
- [x] Verify WI-007 transcription regressions remain green via `scripts/wi007-smoke.sh` before ship gate.

### Decision Risks And Mitigations
- Risk: auto-paste reliability varies by focused app and system context.
  - Mitigation: keep clipboard write mandatory and treat paste as best-effort only.
- Risk: accessibility-denied state can be confusing if delivery still succeeds.
  - Mitigation: explicit non-blocking completion guidance in HUD while preserving standard reset timing.

## Execution Risks And Mitigations
- Risk: direct AppKit/system API coupling can make output delivery hard to test.
  - Mitigation: protocol seams for clipboard, accessibility trust, and keystroke paste with smoke tests using mocks.
- Risk: formatter validation tooling (`ruff check`) auto-mutates under local config.
  - Mitigation: run check for evidence, then revert unrelated formatter-file edits so WI scope stays isolated.

## Ship gate checklist
- [x] Clipboard path validated as always-on.
- [x] Accessibility-granted path validated (clipboard + paste attempt).
- [x] Accessibility-denied fallback path validated (clipboard-only + HUD guidance).
- [x] Copy menu actions validated.
- [x] WI-007 smoke harness regression checks passed.

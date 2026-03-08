# WI-009 - macOS UI Automation and End-to-End Validation Harness

## Status
In Progress

## Objective
Add deterministic automated end-to-end validation for the DictateMD macOS app using XCUITest-driven UI flows plus integration smoke harnesses, so onboarding/model download/settings/runtime behaviors do not depend on manual testing.

## In scope
- Add a macOS UI test target (`DictateMDUITests`) and shared scheme.
- Add launch-environment UI-test hooks for deterministic fixtures/state.
- Add stable accessibility identifiers required by UI tests.
- Add core click-path XCUITest coverage:
  - open Settings from menu
  - onboarding visibility when no model exists
  - model catalog/download feedback from fixture data
  - pipeline mode persistence across relaunch
- Add CI-invokable UI harness script.
- Keep WI-007/WI-008 shell smoke checks as baseline regression guard.

## Out of scope
- Rewriting app runtime architecture.
- Replacing shell smoke scripts with UI tests only.
- Snapshot/visual diff testing.

## Dependencies
- WI-008

## Public interfaces and contracts
- Status: `In Progress` (mirrors `docs/STATUS.md`)
- New UI test launch contract (app-side, test-only):
  - `STMD_UI_TEST_MODE=1`
  - `STMD_UI_TEST_FIXTURE_DIR=<abs-path>`
  - `STMD_UI_TEST_USERDEFAULTS_SUITE=<suite-name>`
  - `STMD_UI_TEST_DISABLE_AUTODOWNLOAD=1`
- Deterministic fixture wiring in UI test mode:
  - `STMD_MODEL_MANIFEST_PATH=<fixture>/parakeet-manifest.json`
  - `STMD_MODEL_CACHE_DIR=<fixture>/model-cache`
  - `STMD_DOTENV_PATH=<fixture>/.env`
- Stable selector contract (minimum set):
  - Menu action: `stmd.menu.openSettings`
  - Settings root: `stmd.settings.window`
  - Onboarding section: `stmd.settings.onboarding.section`
  - Model row/buttons: `stmd.settings.model.<model-id>.*`
  - Pipeline picker: `stmd.settings.pipelineMode.picker`
  - Save/Close/Test buttons: `stmd.settings.save`, `stmd.settings.close`, `stmd.settings.testConfiguration`

## Implementation outline
1. Add `DictateMDUITests` target and `DictateMDUITests` shared scheme in `app/DictateMD.xcodeproj`.
2. Add launch-options parser and deterministic runtime-environment setup in `DictateMDApp` guarded by `STMD_UI_TEST_MODE`.
3. Add accessibility identifiers in menu/settings SwiftUI views.
4. Add UI tests in `app/UITests/DictateMDUITests.swift` with explicit waits and fixture creation.
5. Add `scripts/wi009-ui-e2e.sh` for CI/local invocation.
6. Update docs for split-gate validation policy and WI-009 evidence.

## Validation
- `uv sync`
- `scripts/wi007-smoke.sh`
- `scripts/wi008-e2e.sh`
- `scripts/wi009-ui-e2e.sh`
- `uv run pre-commit run --all-files -c .pre-commit-config.yaml`

## Validation evidence
- ✅ `uv sync`
- ✅ `scripts/wi007-smoke.sh`
- ✅ `scripts/wi008-e2e.sh`
- ✅ `scripts/wi009-ui-e2e.sh`
- ✅ `uv run pre-commit run --all-files -c .pre-commit-config.yaml`

## Risks and mitigations
### Decision Risks And Mitigations
- Risk: UI test hooks leak into normal app behavior.
  - Mitigation: all hooks are guarded behind `STMD_UI_TEST_MODE`; default path remains unchanged.
- Risk: selectors drift as UI changes.
  - Mitigation: explicit accessibility IDs used as stable contract surface.

## Execution Risks And Mitigations
- Risk: macOS menu bar UI tests can be timing-sensitive.
  - Mitigation: explicit `waitForExistence`/predicate waits and fixture-driven deterministic state.
- Risk: host Xcode/plugin state blocks test execution.
  - Mitigation: keep WI-007/WI-008 smoke scripts as baseline and record host blocker evidence when UI test command cannot run.

## Ship gate checklist
- [x] UI test target and shared scheme added.
- [x] Onboarding/settings click-path tests added.
- [x] Deterministic launch fixture strategy implemented.
- [x] CI/local invocation script added.
- [x] Validation command suite executed and recorded.
- [ ] Ship Gate approved.

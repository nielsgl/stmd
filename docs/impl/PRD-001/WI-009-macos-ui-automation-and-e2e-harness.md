# WI-009 - macOS UI Automation and End-to-End Validation Harness

## Status
Planned

## Objective
Add deterministic automated end-to-end validation for the DictateMD macOS app using XCUITest-driven UI flows plus integration smoke harnesses, so onboarding/model download/settings/runtime behaviors do not depend on manual testing.

## In scope
- Add a macOS UI test target (XCUITest) for DictateMD.
- Add accessibility identifiers and UI-test launch hooks required for stable selectors and deterministic app state.
- Cover core click-path assertions:
  - open Settings from menu
  - onboarding visibility when no model exists
  - model catalog and download-state UI feedback
  - pipeline mode toggling and persistence behavior checks
- Add test fixtures/environment strategy for deterministic runs (no production network dependency in CI by default).
- Add CI-invokable command(s) for UI and E2E smoke execution.
- Extend documentation with run instructions and troubleshooting for UI automation.

## Out of scope
- Rewriting app runtime architecture.
- Replacing existing shell-smoke scripts with UI tests only.
- Full visual snapshot-testing system.

## Dependencies
- WI-008

## Implementation outline
1. Create `DictateMDUITests` target and scheme integration in Xcode project.
2. Add minimal UI-test control surface in app launch path (environment flags and deterministic state setup).
3. Add accessibility identifiers to menu rows/settings controls needed by tests.
4. Implement XCUITest cases for onboarding/settings click-path coverage.
5. Keep and align shell E2E smoke scripts as complementary contract checks.
6. Add validation commands and evidence to WI docs.

## Validation
- `xcodebuild -project app/DictateMD.xcodeproj -scheme DictateMDUITests -destination 'platform=macOS' test`
- `scripts/wi007-smoke.sh`
- `scripts/wi008-e2e.sh`
- `uv run pre-commit run --all-files -c .pre-commit-config.yaml`

## Risks and mitigations
- Risk: UI tests are flaky due to timing and menu-bar behavior.
  - Mitigation: explicit wait helpers, deterministic launch env, and stable accessibility identifiers.
- Risk: CI runner differences break UI test assumptions.
  - Mitigation: document required runner settings and keep non-UI E2E smoke as fallback signal.

## Ship gate checklist
- [ ] UI test target compiles and runs locally.
- [ ] Onboarding/settings click-path test coverage added.
- [ ] Deterministic launch/test fixture strategy documented.
- [ ] CI-compatible invocation documented and validated.
- [ ] Existing WI-007/WI-008 smoke coverage remains green.

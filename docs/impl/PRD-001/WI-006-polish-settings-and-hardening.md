# WI-006 - Polish Settings And Hardening

## Status
In Progress

## Work Item Metadata
- PRD: `PRD-001`
- WI: `WI-006`
- Branch: `codex/prd-001-wi-006-polish-settings-and-hardening`
- Worktree: `.worktrees/prd-001-wi-006-polish-settings-and-hardening`
- Plan option: `Option 1 (minimal settings + hardening, STT full UI deferred to WI-008)`

## Work Item Status
- Status: `In Progress`
- Current phase: `Step 6 ship gate pending`
- Plan Gate: `Approved`
- Ship Gate: `Pending`

## Objective
Add MVP polish controls and harden end-to-end behavior for reliable daily use.

## In scope
- Settings UI for formatter settings (`model`, `api_base`, `api_key`) and paste mode toggle.
- HUD visual improvements and UX polish.
- End-to-end reliability hardening across all previous WIs.
- `.env`-based formatter configuration and secret handling policy for MVP.
- STT engine hardening (`STT_ENGINE_DEFAULT` validation + diagnostics) while full STT settings UI remains in WI-008.

## Out of scope
- Feature expansions beyond MVP (VAD, history DB, embedded runtime).
- Distribution/signing/notarization pipeline.
- Keychain-based secret storage in MVP.
- Hotkey configurability (PRD-001 locked UX keeps `Option+Space`).

## Dependencies
- WI-005

## Implementation outline
- Add settings persistence and retrieval for configurable options.
- Define and document `.env` config contract for formatter:
  - `DSPY_API_KEY`
  - `DSPY_API_BASE`
  - `DSPY_MODEL`
- Define and document `.env` config contract for STT selection:
  - `STT_ENGINE_DEFAULT`
  - `WHISPERKIT_CLI_PATH`
  - `WHISPERKIT_MODEL`
  - `SHERPA_ONNX_CLI_PATH`
  - `SHERPA_ONNX_MODEL_PATH`
- Apply config precedence:
  - explicit runtime args > `.env` > defaults.
- Enforce no-secret-logging policy with redaction for sensitive values.
- Improve HUD transitions and visual clarity.
- Run full regression path for recording -> transcription -> formatting -> delivery.
- Tighten error handling, logs, and user-facing fallback signals.

## Implementation notes (current)
- Added app settings and `.env` persistence model:
  - `app/Sources/App/AppSettings.swift`
  - `app/Sources/App/AppSettingsStore.swift`
  - `app/Sources/App/DotEnvConfigStore.swift`
  - `app/Sources/App/RuntimeConfigResolver.swift`
- Added secret redaction utility:
  - `app/Sources/App/SecretRedactor.swift`
- Added settings UI:
  - `app/Sources/App/SettingsView.swift`
  - `MenuCommands` now includes `Settings…`.
  - `AppCoordinator` opens a settings window and applies changes immediately.
- Paste mode implemented and persisted:
  - `auto-paste when trusted`
  - `clipboard-only`
  - Updated `SystemOutputSink` to honor paste mode deterministically.
- Formatter and transcription hardening:
  - formatter stderr details pass through secret redaction before surfacing.
  - transcription stderr sanitization now redacts secret-like patterns.
  - invalid `STT_ENGINE_DEFAULT` diagnostics now include source (`.env` or process environment) and supported values.
- HUD polish:
  - updated state copy for clearer progression.
  - refined HUD layout with status tag and adjusted sizing.
- Added WI-006 smoke harness:
  - `scripts/wi006-smoke.sh`
  - validates settings persistence, `.env` update policy, paste mode behavior, redaction behavior, and STT diagnostics.

## Validation
- [x] Verify settings persist across app restarts.
- [x] Verify updated paste mode toggles are honored.
- [x] Verify `.env` values are loaded and applied with documented precedence.
- [x] Verify no API key values appear in logs.
- [x] Verify full end-to-end flow including permission fallback paths.
- [x] Verify no regressions in copy actions and state transitions.
- [x] Verify STT engine selection persists and applies correctly across app restarts.
- [x] Verify invalid STT engine config fails with actionable diagnostics (no silent engine switching).
- [x] Verify WI-007 HUD feedback states remain coherent:
  - `Preparing Model` shown for model-id WhisperKit runs,
  - `Transcribing` shown for local model-path runs.
- [x] Verify WI-007 transcription regressions remain green via `scripts/wi007-smoke.sh`.
- [x] Verify automated validation suite contains executable tests (`uv run pytest`).

### PRD Guardrail Tracking (Quantitative)
- Reliability target (`19/20` successful E2E runs for <=60s dictations):
  - Status: `tracked (evidence owner: WI-008 + PRD-001 final ship gate)`
  - Current evidence: smoke harnesses validate deterministic failure/success paths.
  - Required close-out evidence (not in WI-006 scope): measured run table with `20` E2E attempts and success count on Apple Silicon baseline.
- Latency target (`p50 <= 8s`, `p95 <= 20s` for <=30s dictations):
  - Status: `tracked (evidence owner: WI-008 + PRD-001 final ship gate)`
  - Current evidence: formatter response includes latency metadata.
  - Required close-out evidence (not in WI-006 scope): measured E2E latency table (`p50`, `p95`) from the same benchmark set.
- Determinism target (formatting fallback always delivers clipboard output):
  - Status: `validated`
  - Evidence: WI-005 and WI-006 smoke harness paths plus app pipeline fallback checks.
- Ownership note:
  - WI-006 ships hardening prerequisites.
  - Quantitative PRD guardrail sign-off is explicitly owned by `WI-008` validation and cannot be considered complete until PRD-001 final ship gate reviews benchmark evidence against `/docs/prd/PRD-001-dictatemd-mvp.md` guardrails.

### Evidence log (2026-02-21)
- Pre-mutation context evidence:
  - context-armed checkpoint: expected branch/worktree matched claimed context.
  - first non-Step-2/2A mutation happened in claimed worktree after claim write.
- Validation results:
  - `xcodebuild -project app/DictateMD.xcodeproj -scheme DictateMD -configuration Debug build CODE_SIGNING_ALLOWED=NO` -> `BUILD SUCCEEDED`
  - `./scripts/wi005-output-sink-smoke.sh` -> `WI-005 output sink smoke: PASS`
  - `./scripts/wi006-smoke.sh` -> `WI-006 smoke harness: PASS`
  - `./scripts/wi007-smoke.sh` -> `WI-007 smoke harness: PASS`
  - `uv sync` -> pass
  - `uv run pytest -q` -> `2 passed`
  - `uv run stmd-format-test --help` -> pass
  - `uv run ruff check stmd tests` -> pass
- Validation-path toolchain evidence:
  - `uv run skillhub-validate-workflow-docs --repo-root "$(pwd)"` -> unavailable (`No such file or directory`)
  - `uv run skillhub-validate-skill skills/workflow-orchestrator` -> unavailable (`No such file or directory`)
  - `CODEX_HOME="${CODEX_HOME:-$HOME/.codex}" uv run skillhub-validate-skill "$CODEX_HOME/skills/workflow-orchestrator"` -> unavailable (`No such file or directory`)
  - `command -v skills-ref` -> missing (`strict-validator-unavailable` advisory)
- Command re-run safety evidence:
  - no guarded retries were required; first-run command paths completed without retry.

### Decision Risks And Mitigations
- Risk: `.env` handling leaks secrets in logs or diagnostics.
  - Mitigation: explicit redaction policy and no key echoing.
- Risk: settings complexity introduces unstable defaults.
  - Mitigation: keep safe defaults and validate configuration before apply.
- Risk: quantitative reliability/latency guardrails can be under-evidenced if only smoke tests run.
  - Mitigation: keep explicit PRD guardrail tracking rows and run integrated benchmark pass before final MVP readiness sign-off.

## Execution Risks And Mitigations
- Risk: polish changes regress core flow.
  - Mitigation: run explicit regression checklist before ship gate.
- Risk: introducing new source dependencies in smoke harnesses can break older harness compile lists.
  - Mitigation: WI-005 and WI-007 harness compile file lists were updated to include new app shared types (`AppSettings`, `RuntimeConfigResolver`, `SecretRedactor`).

## Ship gate checklist
- [x] Settings paths validated and persisted.
- [x] `.env` loading and precedence validated.
- [x] Secret redaction/no-key-logging validated.
- [x] HUD polish does not regress state clarity.
- [x] Full MVP regression checklist passed.
- [x] Post-MVP items remain out of scope.
- [x] WI-007 HUD state and smoke-harness regressions passed.

## Post-MVP follow-up
- Migrate API key storage from `.env` to macOS Keychain.
- Evaluate embedded STT runtime integration for WhisperKit and/or sherpa-onnx after subprocess baseline is stable.

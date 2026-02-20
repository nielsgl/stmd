# WI-006 - Polish Settings And Hardening

## Status
Planned

## Objective
Add MVP polish controls and harden end-to-end behavior for reliable daily use.

## In scope
- Settings UI for hotkey, formatter settings (`model`, `api_base`, `api_key`), and paste mode toggle.
- HUD visual improvements and UX polish.
- End-to-end reliability hardening across all previous WIs.
- `.env`-based formatter configuration and secret handling policy for MVP.
- STT engine settings and hardening (`STT_ENGINE_DEFAULT`, engine CLI paths, model paths).

## Out of scope
- Feature expansions beyond MVP (VAD, history DB, embedded runtime).
- Distribution/signing/notarization pipeline.
- Keychain-based secret storage in MVP.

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

## Validation
- Verify settings persist across app restarts.
- Verify updated hotkey and paste mode toggles are honored.
- Verify `.env` values are loaded and applied with documented precedence.
- Verify no API key values appear in logs.
- Verify full end-to-end flow including permission fallback paths.
- Verify no regressions in copy actions and state transitions.
- Verify STT engine selection persists and applies correctly across app restarts.
- Verify invalid STT engine config fails with actionable diagnostics (no silent engine switching).
- Verify WI-007 HUD feedback states remain coherent:
  - `Preparing Model` shown for model-id WhisperKit runs,
  - `Transcribing` shown for local model-path runs.
- Verify WI-007 transcription regressions remain green via `scripts/wi007-smoke.sh`.

## Risks and mitigations
- Risk: `.env` handling leaks secrets in logs or diagnostics.
  - Mitigation: explicit redaction policy and no key echoing.
- Risk: settings complexity introduces unstable defaults.
  - Mitigation: keep safe defaults and validate configuration before apply.
- Risk: polish changes regress core flow.
  - Mitigation: run explicit regression checklist before ship gate.

## Ship gate checklist
- [ ] Settings paths validated and persisted.
- [ ] `.env` loading and precedence validated.
- [ ] Secret redaction/no-key-logging validated.
- [ ] HUD polish does not regress state clarity.
- [ ] Full MVP regression checklist passed.
- [ ] Post-MVP items remain out of scope.
- [ ] WI-007 HUD state and smoke-harness regressions passed.

## Post-MVP follow-up
- Migrate API key storage from `.env` to macOS Keychain.
- Evaluate embedded STT runtime integration for WhisperKit and/or sherpa-onnx after subprocess baseline is stable.

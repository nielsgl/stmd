# WI-008 - Settings UI And Runtime Config Management

## Status
Planned

## Objective
Add a first-class settings experience to configure transcription runtime values (engine, CLI paths, model path/model id) and other operational options without requiring manual `.env` edits.

## In scope
- Add a settings UI accessible from the menu bar app.
- Add editable fields for transcription configuration:
  - `STT_ENGINE_DEFAULT`
  - `WHISPERKIT_CLI_PATH`
  - `WHISPERKIT_MODEL`
  - `WHISPERKIT_MODEL_PATH`
  - `SHERPA_ONNX_CLI_PATH`
  - `SHERPA_ONNX_MODEL_PATH`
- Add a model switcher control for common WhisperKit model presets (for example `large-v3`, `large-v3_turbo`, `distil-large-v3`) plus custom model id/path entry.
- Persist settings locally and load at app startup.
- Define precedence and apply values consistently at runtime.
- Validate path fields and show actionable inline diagnostics.

## Out of scope
- Cloud sync of settings across machines.
- Secrets/keychain migration changes outside current formatter policy.
- Advanced profile management/multi-config presets.

## Dependencies
- WI-006

## Implementation outline
- Introduce app settings model and persistence layer.
- Add menu action to open settings window/panel.
- Add STT settings form with save/reset actions.
- Add STT model picker with preset list + custom override input.
- Wire saved settings into `TranscriptionEngineFactory` resolution flow.
- Keep deterministic error taxonomy behavior unchanged.

## Validation
- Verify settings can be edited and persist across app restarts.
- Verify configured CLI path is used when provided.
- Verify configured model path/id is used and resolves transcription errors.
- Verify model switcher changes are applied on next transcription run.
- Verify model switcher drives WI-007 feedback states correctly:
  - preset/model-id selection shows `Preparing Model` before `Transcribing` when model prep is needed,
  - local model-path selection transitions directly to `Transcribing`.
- Verify invalid paths produce clear diagnostics and do not crash the app.
- Verify fallback to defaults when settings are empty.
- Verify WI-007 transcription regressions remain green via `scripts/wi007-smoke.sh`.
- Capture quantitative PRD guardrail benchmark evidence for final MVP sign-off:
  - Reliability: measured table of `20` E2E runs (<=60s dictations) with success count and pass/fail against `19/20`.
  - Latency: measured table for <=30s dictations with computed `p50` and `p95` and pass/fail against PRD targets.

## Risks and mitigations
- Risk: settings and env precedence become confusing.
  - Mitigation: document precedence in UI and WI evidence, with deterministic rules.
- Risk: invalid user-provided paths increase runtime failures.
  - Mitigation: add preflight validation and actionable message copy.

## Ship gate checklist
- [ ] Settings entry point added and reachable.
- [ ] STT settings persist/reload correctly.
- [ ] Path/model validation and error messaging verified.
- [ ] Model switcher presets and custom override behavior verified.
- [ ] Runtime precedence behavior documented and validated.
- [ ] WI-007 HUD-state and smoke-harness regressions passed.
- [ ] Quantitative PRD guardrail evidence table recorded (reliability + latency) and linked for PRD-001 final ship gate review.

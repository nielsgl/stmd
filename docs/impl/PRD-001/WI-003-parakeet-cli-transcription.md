# WI-003 - Parakeet CLI Transcription

## Status
Done

## Work Item Metadata
- PRD: `PRD-001`
- WI: `WI-003`
- Branch: `codex/prd-001-wi-003-parakeet-cli-transcription`
- Worktree: `.worktrees/prd-001-wi-003`
- Plan option: `Option 1 (Parakeet CLI subprocess with strict taxonomy)`

## Work Item Status
- Status: `Done`
- Current phase: `Step 7 cleanup completed`
- Plan Gate: `Approved`
- Ship Gate: `Approved`

## Objective
Integrate Parakeet CLI subprocess transcription behind `TranscriptionEngine` and persist last transcript.

## In scope
- `TranscriptionEngine` protocol implementation: `ParakeetCLIEngine`.
- Subprocess invocation of `parakeet_cli` with model/audio args.
- Stdout parsing into transcript string.
- HUD state transition for transcribing and error reporting.
- Strict error taxonomy and timeout behavior.

## Out of scope
- Embedded ORT/sherpa runtime.
- Formatter pipeline behavior.
- Output sink/paste behavior.

## Dependencies
- WI-002

## Implementation outline
- Implement CLI invocation wrapper with `60s` timeout and exit-code checks.
- Resolve model path by precedence:
  - `PARAKEET_MODEL_PATH` environment variable
  - default path `/Users/niels.van.Galen.last/code/stmd/models/parakeet/model.nemo`
  - otherwise classify as `model-missing`
- Accept two stdout schemas:
  - plain text transcript
  - JSON transcript from `transcript` or `text`
- Normalize transcript output and store as `lastTranscript`.
- Classify and surface failures:
  - `cli-missing`
  - `model-missing`
  - `timeout`
  - `malformed-output`
  - `runtime-failure` (non-zero exit)
- Keep clipboard unchanged on transcription failure.

### Evidence log (2026-02-19)
- Claim context armed:
  - expected branch: `codex/prd-001-wi-003-parakeet-cli-transcription`
  - expected worktree: `.worktrees/prd-001-wi-003`
  - command proof: `git rev-parse --abbrev-ref HEAD && pwd`
- First-mutating-command context proof:
  - branch: `codex/prd-001-wi-003-parakeet-cli-transcription`
  - cwd: `/Users/niels.van.Galen.last/code/stmd/.worktrees/prd-001-wi-003`
- Planning-path trace:
  - `plan-mode`
- Plan gate evidence:
  - user requested execution of the approved plan with explicit implementation instruction.
- Build validation:
  - `xcodebuild -project app/DictateMD.xcodeproj -scheme DictateMD -configuration Debug build`
  - Result: `** BUILD SUCCEEDED **`
- Validation toolchain coverage:
  - `command -v uv` -> present (`/opt/homebrew/bin/uv`)
  - `uv run skillhub-validate-workflow-docs --repo-root /Users/niels.van.Galen.last/code/stmd` -> unavailable (`No such file or directory`)
  - `command -v skills-ref` -> missing (`strict-validator-unavailable` advisory evidence)
- Runtime evidence status:
  - manual failure-path validation is pending (`cli-missing`, `model-missing`, `timeout`, `malformed-output`, `runtime-failure`)
- Ship gate evidence:
  - user approval received: `approved ship gate`
- Merge evidence:
  - `git merge --no-ff codex/prd-001-wi-003-parakeet-cli-transcription` completed on `main`

## Validation
- Verify successful transcription from recorded file.
- Verify transcript persistence for future menu copy action.
- Verify `cli-missing` failure path.
- Verify `model-missing` failure path.
- Verify timeout failure at `60s`.
- Verify malformed stdout handling.
- Verify non-zero exit classification and user-visible error.

### Decision Risks And Mitigations
- Risk: hardcoding only one model path would be brittle for different local setups.
  - Mitigation: use env override first, then a deterministic default fallback path.

## Execution Risks And Mitigations
- Risk: environment-dependent CLI/model availability.
  - Mitigation: explicit `cli-missing`/`model-missing` classification and actionable error messaging.
- Risk: output format drift in CLI responses.
  - Mitigation: limited accepted schema set (`plain`, JSON `transcript`, JSON `text`) with deterministic classification.

## Ship gate checklist
- [x] CLI command path and argument contract validated (compile-level integration + deterministic invocation contract).
- [x] Transcript extraction and storage validated (engine parsing and `lastTranscript` persistence wiring).
- [x] Error taxonomy branches implemented and wired (`cli-missing`, `model-missing`, `timeout`, `malformed-output`, `runtime-failure`).
- [x] Timeout behavior implemented at `60s` with completion-race guard.
- [x] No formatter/output logic implemented in WI-003 scope.

## Follow-up recommendations
- Run manual runtime matrix checks for all failure-classification paths in a local environment with `parakeet_cli` and controlled model-path/test fixtures.

## Historical note
- WI-003 remains closed as shipped historical work and is not reopened.
- Runtime-default transcription strategy is superseded by `WI-007` (WhisperKit default with sherpa-onnx Parakeet as secondary).
- Migration/adapter/factory changes are tracked in `WI-007` to preserve WI-003 audit history.

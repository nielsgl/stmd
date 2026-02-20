# WI-007 - Transcription Engine Pluggability

## Status
In Progress

## Objective
Introduce a pluggable transcription layer with `WhisperKitEngine` as the MVP default and `SherpaOnnxEngine` (Parakeet) as a secondary selectable engine, while preserving existing error semantics and pipeline behavior.

## In scope
- Define `TranscriptionEngineType` with supported values:
  - `whisperkit`
  - `sherpaOnnxParakeet`
- Implement `WhisperKitEngine` subprocess adapter (`whisperkit-cli` path).
- Implement `SherpaOnnxEngine` subprocess adapter (sherpa-onnx Parakeet path).
- Add `TranscriptionEngineFactory` resolution flow:
  - runtime override > `.env` > process environment > default (`whisperkit`).
- Normalize engine-specific failures into existing taxonomy:
  - `cli-missing`, `model-missing`, `timeout`, `malformed-output`, `runtime-failure`.
- Wire app bootstrap to factory instead of direct `ParakeetCLIEngine()` construction.

## Out of scope
- Embedded runtime integration for WhisperKit or sherpa-onnx.
- Automatic engine failover heuristics in MVP.
- Changes to formatter contract, output sink behavior, or permissions UX.

## Dependencies
- WI-003

## Implementation outline
- Add transcription type and config parsing for `STT_ENGINE_DEFAULT`.
- Implement shared subprocess execution helper semantics for both engines:
  - deterministic `60s` timeout
  - stdout/stderr capture
  - normalized parsing and error mapping
- Implement `WhisperKitEngine` adapter:
  - resolve CLI path from `WHISPERKIT_CLI_PATH` or PATH
  - resolve model from `WHISPERKIT_MODEL`
  - parse transcript from plain text or supported JSON keys
- Implement `SherpaOnnxEngine` adapter:
  - resolve CLI path from `SHERPA_ONNX_CLI_PATH` or PATH
  - resolve model path from `SHERPA_ONNX_MODEL_PATH`
  - parse transcript from plain text or supported JSON keys
- Implement `TranscriptionEngineFactory` and replace app startup direct `ParakeetCLIEngine()` wiring.
- Add hybrid smoke harness command `scripts/wi007-smoke.sh` to validate selection and taxonomy mappings.
- Preserve no-silent-fallback policy unless explicitly configured in future work.

## Implementation notes (current)
- Added `TranscriptionEngineType` enum with canonical values:
  - `whisperkit`
  - `sherpaOnnxParakeet`
- Added shared subprocess utility `TranscriptionCLIShared` for:
  - deterministic process timeout (`60s`)
  - stdout/stderr capture
  - transcript parsing (`plain`, `transcript`, `text`)
  - runtime-failure detail sanitization
- Added `WhisperKitEngine`:
  - CLI resolution via `WHISPERKIT_CLI_PATH` fallback `whisperkit-cli`
  - model resolution via `WHISPERKIT_MODEL`
- Added `SherpaOnnxEngine` compat bridge:
  - preferred keys `SHERPA_ONNX_CLI_PATH` and `SHERPA_ONNX_MODEL_PATH`
  - fallback keys `PARAKEET_CLI_PATH` and `PARAKEET_MODEL_PATH`
  - fallback command shape preserved from existing Parakeet path
- Added `TranscriptionEngineFactory`:
  - `.env` parser (`KEY=VALUE`, ignores comments/blank lines)
  - engine type resolution `override > .env > process > default`
  - unsupported `STT_ENGINE_DEFAULT` values fail deterministically
- Rewired app startup:
  - `AppCoordinator` now constructs the engine via `TranscriptionEngineFactory.make()`
  - invalid factory config maps to a deterministic transcription runtime failure
- Kept `ParakeetCLIEngine` as a compatibility wrapper over `SherpaOnnxEngine` for non-breaking migration.

## Validation
- Verify default engine selection resolves to `whisperkit` when no override is provided.
- Verify explicit engine selection resolves to `sherpaOnnxParakeet`.
- Verify `cli-missing` classification for both adapters.
- Verify `model-missing` classification for both adapters.
- Verify timeout behavior at `60s` for both adapters.
- Verify malformed stdout produces `malformed-output` for both adapters.
- Verify non-zero exit produces `runtime-failure` for both adapters.
- Verify transcript still flows unchanged into formatter input contract (`dictation` string).
- Validation evidence executed on `2026-02-20`:
  - `./scripts/wi007-smoke.sh` -> `WI-007 smoke harness: PASS`
  - `xcodebuild -project app/DictateMD.xcodeproj -scheme DictateMD -configuration Debug build CODE_SIGNING_ALLOWED=NO` -> `BUILD SUCCEEDED`

## Risks and mitigations
- Risk: environment drift across local CLIs and model paths.
  - Mitigation: explicit env keys, deterministic path resolution, and actionable diagnostics.
- Risk: divergent output schema between engines.
  - Mitigation: constrained parser contract with strict normalization and taxonomy mapping.
- Risk: increased test matrix for dual engines.
  - Mitigation: define a minimal required matrix and defer advanced failover/heuristics.

## Ship gate checklist
- [x] `TranscriptionEngineType` and `TranscriptionEngineFactory` implemented.
- [x] `WhisperKitEngine` adapter implemented and validated.
- [x] `SherpaOnnxEngine` adapter implemented and validated.
- [x] Error taxonomy parity verified across both engines.
- [x] App startup wiring uses factory (no hardcoded `ParakeetCLIEngine()` default).
- [x] No formatter/output behavior regression introduced.

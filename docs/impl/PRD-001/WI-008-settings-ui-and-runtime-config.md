# WI-008 - Settings UI, Runtime Config, and Parakeet Out-of-Box (Phase 1)

## Status
In Progress

## Objective
Deliver WI-008 Phase 1 as Handy-inspired Parakeet onboarding + runtime configuration hardening while preserving the current Swift app + CLI-backed STT architecture.

## Scope classification for expansion
- Classification: `clearly in scope`
- Mandatory criteria:
  - `M1`: pass (directly supports WI-008 runtime config and operational diagnostics)
  - `M2`: pass (stays in app settings/runtime/engine pipeline)
  - `M3`: pass (no workflow lifecycle/source-of-truth changes)
- Secondary score: `S=6/6`
- Decision rationale: first-run model onboarding, model selection, and run metrics are required to benchmark and select STT models safely in MVP.

## Phase boundary
- In scope for WI-008 (Phase 1 only):
  - settings/runtime for WhisperKit + Sherpa/Parakeet
  - model manifest, model manager, first-run model onboarding
  - robust Sherpa CLI command contract (no `parakeet_cli` hard dependency)
  - pipeline mode default (`transcribe_then_format`) with `transcribe_only` toggle
  - run sidecars and timing metrics for benchmark visibility
  - menu/settings UX polish needed for day-to-day model operations
- Explicitly deferred to WI-009:
  - macOS UI automation and end-to-end validation harness
  - native Rust runtime/sidecar inference migration
  - app-bundled model assets
  - cloud profile/sync features

## Implemented in code

### 1) Settings model + persistence expansion
- Added WI-008 settings fields in `app/Sources/App/AppSettings.swift`:
  - STT engine selection (`whisperkit` / `sherpaOnnxParakeet`)
  - WhisperKit model mode + preset/custom/path values
  - Sherpa CLI/model path values
  - `selectedModelID`
  - `pipelineMode` (`transcribeOnly` / `transcribeThenFormat`)
  - `autoDownloadRecommendedModelOnFirstRun` (default `true`)
  - `modelUnloadTimeout`
  - `artifactLoggingEnabled` (default `true`)
- Persisted via `app/Sources/App/AppSettingsStore.swift`:
  - `UserDefaults` for non-secret UI settings and toggles
  - `.env` fallback compatibility for subprocess keys
- Effective precedence implemented in runtime resolution:
  - `runtime overrides > .env > process/defaults` in `app/Sources/Transcription/TranscriptionEngineFactory.swift`
  - app settings are translated into runtime overrides before engine creation in `app/Sources/App/DictateMDApp.swift`

### 2) Model manifest + model manager
- Added project-hosted manifest at `docs/models/parakeet-manifest.json` with recommended model `parakeet-v3-int8`.
- Added model contracts and loader in `app/Sources/App/ModelCatalog.swift`:
  - `ModelCatalogEntry`
  - `ModelDownloadProgress`
  - manifest validation + fallback/embedded catalog path.
- Added `ModelManaging`/`ModelManager` in `app/Sources/App/ModelManager.swift`:
  - list/refresh catalog
  - download/extract/install model
  - archive extraction support for `.zip`, `.tar.gz`/`.tgz`, and `.tar.bz2`/`.tbz2`
  - local `file://` archive URL support for deterministic test fixtures
  - checksum validation hook
  - cancel active download
  - select current model
  - delete model
  - resolve local model path for runtime wiring.

### 3) First-run onboarding + settings UX
- Added onboarding and model operations in `app/Sources/App/SettingsView.swift`:
  - onboarding section when no model is installed
  - "Download Recommended Model"
  - model catalog with use/download/delete actions
  - live progress text + linear progress bar
  - cancel active download
  - selected-engine configuration test action
  - logging toggle and pipeline mode controls.
- Added onboarding lifecycle in `app/Sources/App/DictateMDApp.swift`:
  - detects installed models at startup
  - opens settings automatically on first run
  - optionally auto-downloads recommended model on first run
  - auto-selects downloaded model and switches default engine to Sherpa if default was untouched.

### 4) Sherpa runtime contract hardening (no fake `parakeet_cli` dependency)
- Updated command resolution in `app/Sources/Transcription/SherpaOnnxEngine.swift`:
  - accepts configured executable path/name
  - searches fallback binaries (`sherpa-onnx`, `sherpa-onnx-offline`, `sherpa-onnx-offline-cli`)
  - supports folder/nemo/onnx layouts via argument builder
  - preserves deterministic error taxonomy.
- Added managed runtime fallback in `app/Sources/Transcription/ManagedSherpaRuntime.swift`:
  - if no CLI exists, auto-downloads Sherpa runtime archive
  - extracts to app support runtime directory
  - reuses runtime binary for future runs.

### 5) Pipeline toggle integration
- Added default pipeline mode `transcribe_then_format` with `transcribe_only` option in settings + runtime.
- Integrated behavior in `app/Sources/App/AppStateController.swift`:
  - `transcribe_only` bypasses formatter stage and delivers transcript
  - `transcribe_then_format` keeps formatter path and fallback behavior.
- Implemented `modelUnloadTimeout` runtime behavior:
  - timeout values map to concrete seconds in `ModelUnloadTimeout.delaySeconds`
  - post-run unload scheduling in `AppStateController`
  - unload hooks in transcription engines via `TranscriptionModelUnloadControlling`.

### 6) Artifacts + metrics for benchmarking
- Added run artifact writer in `app/Sources/App/RunArtifactWriter.swift`.
- Added per-run sidecars next to WAV in `app/Sources/App/AppStateController.swift`:
  - `<base>.transcript.json`
  - `<base>.formatter.json`
  - `<base>.metrics.json`
- Included run metadata:
  - run id, timestamps, selected model id, pipeline mode, config snapshot
  - bounded stdout/stderr snippets and execution metadata
  - durations: recording/download/model-prepare/transcription/formatting/delivery/stop-to-done
  - delivery outcome details
  - `cache_hit` field
- Added secret redaction before persistence via `app/Sources/App/SecretRedactor.swift`.

### 7) Menu + settings window behavior polish
- Reworked menu UI styling in `app/Sources/App/MenuCommands.swift` to text-forward action rows with improved visual hierarchy.
- Fixed settings reopen lifecycle in `app/Sources/App/DictateMDApp.swift`:
  - close action now hides settings window (`orderOut`)
  - settings window set to reusable (`isReleasedWhenClosed = false`) so menu "Open Settings" works reliably after launch.

### 8) E2E smoke harness for WI-008 paths
- Added script `scripts/wi008-e2e.sh` covering:
  - model manifest fallback resolution
  - `ModelManager.downloadModel` extraction path for real `.tar.bz2` archive fixture
  - Sherpa transcription path without `parakeet_cli`
  - formatter invocation path
  - artifact sidecar creation and redaction checks.

## Validation evidence
- ✅ `xcodebuild -project app/DictateMD.xcodeproj -scheme DictateMD -configuration Debug build CODE_SIGNING_ALLOWED=NO`
- ✅ `uv sync`
- ✅ `uv run pytest`
- ✅ `uv run ruff check stmd`
- ✅ `uv run pre-commit run --all-files -c .pre-commit-config.yaml`
- ✅ `scripts/wi007-smoke.sh`
- ✅ `scripts/wi008-e2e.sh`
- ✅ post-fix rebuild for settings window reopen behavior:
  - `xcodebuild -project app/DictateMD.xcodeproj -scheme DictateMD -configuration Debug build CODE_SIGNING_ALLOWED=NO`

## Manual review checklist
- [ ] Fresh install: onboarding appears and recommends Parakeet V3 int8.
- [ ] Download recommended model: progress bar updates, cancel/retry works.
- [ ] Download success: model auto-selects; default engine flips to Sherpa for first-time users.
- [ ] Returning user with installed model: onboarding not shown.
- [ ] Menu `Open Settings` reopens settings repeatedly after close.
- [ ] Pipeline mode `transcribe_only`: transcript delivered without formatter stage.
- [ ] Pipeline mode `transcribe_then_format`: formatter runs and fallback still works.
- [ ] Sidecars are generated when logging is enabled, skipped when disabled.
- [ ] Metrics values are non-negative/coherent and include model/pipeline metadata.

## Risks and mitigations
### Decision Risks And Mitigations
- Risk: manifest URL or archive format drift.
  - Mitigation: strict manifest validation + actionable fallback errors.
- Risk: CLI argument contracts differ by Sherpa binary build.
  - Mitigation: deterministic model-path resolution and bounded diagnostics in sidecars.

### Execution Risks And Mitigations
- Risk: download/extract failures during onboarding.
  - Mitigation: cancel/retry path and non-blocking app behavior.
- Risk: diagnostics output leaks sensitive values.
  - Mitigation: bounded payload + secret redaction before persistence.

## Ship gate checklist
- [x] Settings fields and persistence expanded.
- [x] Model manifest + model manager implemented.
- [x] First-run onboarding and model catalog actions wired into settings UI.
- [x] Download progress and cancel behavior surfaced in settings UI.
- [x] Sherpa contract updated to remove hard dependency on `parakeet_cli`.
- [x] Managed Sherpa runtime fallback added (no manual CLI install required for default flow).
- [x] Pipeline mode toggle integrated.
- [x] Sidecar metrics expanded with model/pipeline/timing metadata and redaction.
- [x] Menu visual polish shipped.
- [x] Settings window reopen bug fixed.
- [x] Validation command suite completed.
- [ ] Manual E2E checklist executed and evidence logged.

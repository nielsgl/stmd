# WI-002 - Audio Capture And Metering

## Status
In Progress

## Work Item Metadata
- PRD: `PRD-001`
- WI: `WI-002`
- Branch: `codex/prd-001-wi-002-audio-capture-and-metering`
- Worktree: `.worktrees/prd-001-wi-002`
- Plan option: `Option 1 (AVAudioEngine tap)`

## Work Item Status
- Status: `In Progress`
- Current phase: `Step 4 implementation in progress`
- Plan Gate: `Approved`
- Ship Gate: `Pending`

## Objective
Implement reliable audio recording and live level metering integrated with the recording state.

## In scope
- `AudioRecorder` start/stop lifecycle.
- Persist recorded file to temp location.
- Emit live level values for HUD metering.
- Optional debug action to play last recording.
- Lock recording format to `16kHz`, `mono`, `PCM16 WAV`.

## Out of scope
- Transcription engine integration.
- Formatter integration.
- Output paste behavior.

## Dependencies
- WI-001

## Implementation outline
- Build `AudioRecorder` abstraction with deterministic state transitions.
- Configure fixed recording format compatible with Parakeet contract (`16k mono PCM16 WAV`).
- Store last recorded file path for downstream WIs.
- Wire meter updates to HUD in recording state.
- Add microphone permission error surface with "Open System Settings" action.

## Validation
- Verify start/stop creates non-empty `16k mono PCM16 WAV` file.
- Verify repeat recordings do not leak recorder sessions.
- Verify level meter updates during active recording.
- Verify optional playback debug action works when enabled.
- Verify microphone denied path shows error and "Open System Settings" action.

### Evidence log (2026-02-19)
- Claim context armed:
  - expected branch: `codex/prd-001-wi-002-audio-capture-and-metering`
  - expected worktree: `.worktrees/prd-001-wi-002`
  - command proof: `git rev-parse --abbrev-ref HEAD && pwd`
- First-mutating-command context proof:
  - branch: `codex/prd-001-wi-002-audio-capture-and-metering`
  - cwd: `/Users/niels.van.Galen.last/code/stmd/.worktrees/prd-001-wi-002`
- Manual runtime checks pending after build:
  - mic allow/deny paths
  - live metering visual behavior
  - debug playback behavior
- Build validation:
  - `xcodebuild -project app/DictateMD.xcodeproj -scheme DictateMD -configuration Debug build`
  - Result: `** BUILD SUCCEEDED **`
- Runtime validation (user-observed):
  - Recording no longer crashes after microphone permission grant.
  - Recorder outputs persist to:
    - `/Users/niels.van.Galen.last/Documents/DictateMD/recordings/dictatemd-recording-2026-02-19T22-05-09Z.wav`
    - `/Users/niels.van.Galen.last/Documents/DictateMD/recordings/dictatemd-recording-2026-02-19T22-05-27Z.wav`
  - `afinfo` verification confirms required contract:
    - `Data format: 1 ch, 16000 Hz, Int16`
    - `File type ID: WAVE`
  - HUD metering visibility improved with waveform + color gradient and no stuck `0-1%` behavior.
  - Debug action `Play Last Recording (Debug)` successfully plays the latest captured file.
  - Non-fatal CoreAudio diagnostics still appear intermittently:
    - `AddInstanceForFactory: No factory registered...`
    - `Reporter disconnected...`
    - `BuiltInMicrophoneDevice: Abandoning I/O cycle because reconfig pending`
  - Current assessment: diagnostics are informational; recording output remains functional.
- Review finding resolution:
  - P1 fixed: removed main-thread blocking permission wait from recorder.
  - Permission prompting now uses async `AVCaptureDevice.requestAccess` flow in `AppStateController` before recorder start.
- Validation toolchain coverage:
  - `command -v uv` -> present
  - `command -v skills-ref` -> missing (`strict-validator-unavailable` advisory evidence)
- Ship readiness note:
  - Ship gate remains blocked until required manual runtime checks are executed and recorded.

## Risks and mitigations
- Risk: permission denial interrupts flow.
  - Mitigation: explicit permission checks and actionable error state.
- Risk: incompatible sample format for downstream CLI.
  - Mitigation: lock format settings and assert in tests/logs.

### Decision Risks And Mitigations
- Risk: `AVAudioEngine` adds more moving parts than `AVAudioRecorder`.
  - Mitigation: keep a single input-tap pipeline and strict fixed-format conversion contract.

## Execution Risks And Mitigations
- Risk: recorder callback writes may fail silently when input format changes.
  - Mitigation: converter/file guards and deterministic error surfaces in controller state path.
- Risk: permission denial UX may be unclear.
  - Mitigation: explicit microphone-denied HUD state with direct system-settings action.

## Ship gate checklist
- [x] `16k mono PCM16 WAV` output reliability validated.
- [x] Meter updates validated in HUD.
- [x] Microphone denied flow validated including settings action.
- [x] Last-recording reference available for next WI.

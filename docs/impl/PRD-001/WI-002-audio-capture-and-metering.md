# WI-002 - Audio Capture And Metering

## Status
Planned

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

## Risks and mitigations
- Risk: permission denial interrupts flow.
  - Mitigation: explicit permission checks and actionable error state.
- Risk: incompatible sample format for downstream CLI.
  - Mitigation: lock format settings and assert in tests/logs.

## Ship gate checklist
- [ ] `16k mono PCM16 WAV` output reliability validated.
- [ ] Meter updates validated in HUD.
- [ ] Microphone denied flow validated including settings action.
- [ ] Last-recording reference available for next WI.

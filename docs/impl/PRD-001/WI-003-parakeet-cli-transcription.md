# WI-003 - Parakeet CLI Transcription

## Status
Planned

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

## Validation
- Verify successful transcription from recorded file.
- Verify transcript persistence for menu copy action.
- Verify `cli-missing` failure path.
- Verify `model-missing` failure path.
- Verify timeout failure at `60s`.
- Verify malformed stdout handling.
- Verify non-zero exit classification and user-visible error.

## Risks and mitigations
- Risk: environment-dependent CLI/model availability.
  - Mitigation: explicit preflight checks and actionable error messaging.
- Risk: output format drift in CLI responses.
  - Mitigation: limited accepted schema set with deterministic classification.

## Ship gate checklist
- [ ] CLI command path and argument contract validated.
- [ ] Transcript extraction and storage validated.
- [ ] All error taxonomy branches validated.
- [ ] Timeout behavior validated.
- [ ] No formatter/output logic implemented here.

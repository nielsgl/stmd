# WI-004 - DSPy Subprocess Formatting

## Status
Planned

## Objective
Implement `FormatterEngine` using a Python DSPy subprocess with JSONL stdin/stdout contract.

## In scope
- `DSPySubprocessFormatter` implementation.
- JSONL request/response schema handling.
- Return `(markdown, debug_transcript)` tuple to app flow.
- Formatting failure fallback to raw transcript markdown code block.
- Lock formatter lifecycle to per-request subprocess for MVP.

## Out of scope
- HTTP/FastAPI service mode.
- Local/offline formatter model.
- Warm/persistent formatter process in MVP.
- Final output delivery behavior.

## Dependencies
- WI-007

## Implementation outline
- Spawn one formatter subprocess per formatting request.
- Build subprocess request writer and response reader.
- Validate required response fields and metadata passthrough.
- Integrate formatting state transition in HUD.
- Add deterministic fallback formatting when subprocess/errors occur.
- Keep failure path deterministic: malformed/missing fields/timeouts route to fallback markdown.
- Keep transcript input engine-agnostic; WI-004 must not depend on STT vendor-specific payload shapes.

## Deferred alternatives (post-MVP)
- Warm persistent formatter process to reduce startup latency.
- Hybrid strategy with warm process and per-request fallback.

## Validation
- Verify valid JSONL round-trip with expected schema.
- Verify malformed response handling.
- Verify missing required fields handling.
- Verify timeout/process-failure fallback behavior.
- Verify fallback markdown is delivered to next stage when formatting fails.
- Verify formatting parity for transcripts produced by both `WhisperKitEngine` and `SherpaOnnxEngine`.
- Verify WI-007 transcription regressions remain green via `scripts/wi007-smoke.sh` before ship gate.

## Risks and mitigations
- Risk: Python environment or package mismatch.
  - Mitigation: startup checks and clear remediation guidance.
- Risk: response schema mismatch.
  - Mitigation: strict field checks with explicit fallback behavior.

## Ship gate checklist
- [ ] Per-request subprocess lifecycle implemented and validated.
- [ ] JSONL subprocess contract validated.
- [ ] Required output fields validated.
- [ ] Timeout/failure fallback verified.
- [ ] Transcript debug value preserved.
- [ ] WI-007 smoke harness regression checks passed.

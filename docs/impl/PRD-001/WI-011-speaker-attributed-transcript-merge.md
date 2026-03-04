# WI-011 - Speaker-Attributed Transcript Merge Pipeline (CLI)

## Status
Done

## Objective
Build an independent, deterministic speaker-attributed transcript pipeline in Python CLI tooling without adding any runtime dependency on external helper repos.

## In scope
- Canonical transcript segment model for timestamped STT output.
- Canonical speaker-turn model for diarization output.
- Deterministic overlap-based merge/scoring engine.
- New CLI:
  - `stmd-attributed-transcript-test`
- Artifact outputs:
  - `<base>.attributed.json`
  - `<base>.attributed.txt`
  - `<base>.attributed.srt`
- Unit and integration-level validation for merge determinism and renderers.

## Out of scope
- App runtime integration.
- WhisperKit attribution path (WI-011 is sherpa-only for attribution).
- Word-level attribution.
- Dual-speaker/overlap-rich textual rendering.

## Dependencies
- WI-010

## Implementation outline
1. Extend `stmd/transcription_cli.py`
   - add `TranscriptSegment` model
   - parse sherpa JSON payload (`text`, `timestamps`, `tokens`)
   - build punctuation-aware timestamped transcript segments
   - preserve previous plain transcript behavior for existing CLI consumers
2. Extend `stmd/transcribe_test.py`
   - add optional `--include-segments` for JSON output
3. Extend `stmd/diarization.py`
   - add canonical `SpeakerTurn` extraction helper
4. Add `stmd/attribution.py`
   - overlap scoring
   - tie-break rules
   - optional smoothing for short low-confidence segments
   - metrics summary
5. Add `stmd/renderers.py`
   - deterministic TXT renderer
   - deterministic SRT renderer
6. Add `stmd/attributed_transcript_test.py`
   - orchestrate STT + diarization + merge
   - write JSON/TXT/SRT artifacts
   - expose deterministic error taxonomy in `--json` mode
7. Register script in `pyproject.toml`:
   - `stmd-attributed-transcript-test`
8. Add tests:
   - `tests/test_attribution.py`
   - `tests/test_renderers.py`

## Validation
- `uv run stmd-attributed-transcript-test --help`
- `uv run stmd-transcribe-test --help`
- `uv run stmd-diarize-test --help`
- `uv run stmd-format-test --help`
- `uv run pytest`
- `uv run pre-commit run --all-files -c .pre-commit-config.yaml`

## Risks and mitigations
- Risk: sherpa payload format drift for timestamps/tokens.
  - Mitigation: fallback parsing logic + explicit `timestamps-missing` classification.
- Risk: merge instability in short segments.
  - Mitigation: deterministic tie-break and bounded smoothing.
- Risk: confusion about scope with app integration.
  - Mitigation: explicit CLI-only scope and app-decoupled status in docs.

## Ship gate checklist
- [x] New canonical segment/turn models added.
- [x] Deterministic merge engine implemented.
- [x] `stmd-attributed-transcript-test` CLI added.
- [x] JSON/TXT/SRT artifacts emitted.
- [x] Error taxonomy includes `engine-unsupported`, `timestamps-missing`, `attribution-failed`.
- [x] Tests added for merge logic and renderers.
- [x] Docs/status/PRD updated for WI-011 lifecycle.

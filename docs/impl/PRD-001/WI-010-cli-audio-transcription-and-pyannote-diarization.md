# WI-010 - CLI Audio Transcription + Pyannote Diarization (Experiment Lane)

## Status
Done

## Objective
Add a Python-first experimentation lane, decoupled from app runtime, with two CLIs:
- `stmd-transcribe-test` for audio-file transcription experiments.
- `stmd-diarize-test` for pyannote speaker diarization experiments with JSON + RTTM artifacts.

## In scope
- Add `stmd-transcribe-test` CLI entrypoint and subprocess STT wrapper for file input.
- Add `stmd-diarize-test` CLI entrypoint with pyannote diarization inference.
- Fix diarization model/auth contract for this WI:
  - model id: `pyannote/speaker-diarization-community-1`
  - auth source: `HF_TOKEN` environment variable
  - runtime baseline: CPU-first
- Emit stable diarization artifact outputs:
  - `<base>.diarization.json`
  - `<base>.rttm`
- Update docs/backlog for WI-010 lifecycle state and usage commands.

## Out of scope
- App runtime integration for diarization (HUD/state machine/output pipeline).
- Speaker-attributed transcript alignment.
- UI settings for diarization.
- Cloud diarization services.

## Dependencies
- WI-008

## Implementation outline
1. Add Python STT subprocess helper:
   - file: `stmd/transcription_cli.py`
   - engine support:
     - `sherpa` (default)
     - `whisperkit`
   - taxonomy mapping:
     - `cli-missing`
     - `model-missing`
     - `timeout`
     - `malformed-output`
     - `runtime-failure`
2. Add transcription experiment CLI:
   - file: `stmd/transcribe_test.py`
   - command:
     - `uv run stmd-transcribe-test --audio <wav> [--engine whisperkit|sherpa] [--json]`
3. Add diarization runtime module:
   - file: `stmd/diarization.py`
   - fixed model id:
     - `pyannote/speaker-diarization-community-1`
   - enforce `HF_TOKEN` env requirement (`auth-missing` on absent token)
   - normalize segments and metadata.
4. Add diarization experiment CLI:
   - file: `stmd/diarize_test.py`
   - command:
     - `uv run stmd-diarize-test --audio <wav> --out-dir <dir> [--json]`
   - outputs:
     - JSON metadata and segments
     - RTTM sidecar file
5. Register new CLI entry points in `pyproject.toml`.
6. Update README and status docs to reflect WI-010.

## Validation
- `uv run stmd-transcribe-test --help`
- `uv run stmd-diarize-test --help`
- `uv run stmd-format-test --help`
- `./scripts/wi007-smoke.sh`
- `./scripts/wi006-smoke.sh`
- `uv run pre-commit run --all-files -c .pre-commit-config.yaml`

## Risks and mitigations
- Risk: pyannote model access/auth confusion.
  - Mitigation: explicit `HF_TOKEN` requirement with deterministic `auth-missing` code.
- Risk: STT subprocess output formats differ across binaries.
  - Mitigation: parser accepts plain text and JSON transcript keys (`transcript`, `text`), with deterministic malformed-output classification.
- Risk: users assume diarization is wired into app runtime.
  - Mitigation: WI explicitly documents app decoupling and CLI-only scope.

## Ship gate checklist
- [x] `stmd-transcribe-test` CLI added and callable via `uv run`.
- [x] `stmd-diarize-test` CLI added and callable via `uv run`.
- [x] pyannote diarization contract locked to community-1 + `HF_TOKEN` env.
- [x] JSON + RTTM artifact outputs implemented for diarization.
- [x] Existing formatter CLI flow remains available.
- [x] Docs and status board updated for WI-010.

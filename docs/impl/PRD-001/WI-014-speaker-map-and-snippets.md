# WI-014 Speaker Map And Snippets

## Status
Done

## Objective
Introduce a deterministic post-processing workflow to map `SPEAKER_XX` labels to human-readable names and generate audio snippets for identity confirmation, while preserving immutable raw artifacts.

## In scope
- Add CLI `stmd-speaker-map-init` to scaffold speaker map from attributed artifacts.
- Add CLI `stmd-speaker-snippets` to export per-speaker audio snippets.
- Add CLI `stmd-speaker-map-apply` to generate named derivative artifacts.
- Define speaker map schema and validation rules.
- Enforce immutable source artifact policy.

## Out of scope
- Automatic speaker identity inference.
- Editing canonical raw attributed artifacts in place.
- App UI for naming workflow.

## Dependencies
- WI-013

## Public interfaces and contracts
- CLI contracts:
  - `uv run stmd-speaker-map-init --input <attributed.json> --out <speaker-map.json>`
  - `uv run stmd-speaker-snippets --audio <wav> --input <attributed.json> --out-dir <dir> [--max-snippets-per-speaker 3]`
  - `uv run stmd-speaker-map-apply --input <attributed.json> --map <speaker-map.json> --out-dir <dir>`
- Speaker map schema:
  - `schema_version`
  - `source_artifact`
  - `mappings[]` with `speaker_id`, `display_name`, `notes`
- Immutable artifact rule:
  - Input attributed JSON/TXT/SRT remain unchanged.
  - Named outputs are new files:
    - `*.named.json`
    - `*.named.txt`
    - `*.named.srt`
- Validation contract:
  - unknown speakers without mapping remain as `SPEAKER_XX` (no destructive fail).
  - duplicate `display_name` allowed but flagged as warning.
  - coverage metrics (`mapped_ratio`, `unmapped_speakers`) are emitted in `*.named.json`.

## Implementation outline
- Build speaker inventory from attributed segments.
- Scaffold map file with stable ordering and placeholders.
- Generate snippet clips per speaker from top-confidence windows, ranked deterministically by `(score desc, duration desc, start asc, id asc)`.
- Apply mapping as pure transform to create derivative outputs.
- Emit mapping coverage metrics (`mapped_ratio`, `unmapped_speakers`).

## Implementation update
- Added shared module `stmd/speaker_map.py` for:
  - speaker-map scaffold generation and validation,
  - deterministic snippet candidate ranking and WAV clip export,
  - pure-transform map application to named derivative artifacts.
- Added CLI entrypoints:
  - `stmd-speaker-map-init` (`stmd/speaker_map_init.py`)
  - `stmd-speaker-snippets` (`stmd/speaker_snippets.py`)
  - `stmd-speaker-map-apply` (`stmd/speaker_map_apply.py`)
- Added script registrations in `pyproject.toml`.
- Added test suite `tests/test_speaker_map_cli.py` covering:
  - schema-valid scaffold generation,
  - named artifact generation and immutability of source attributed JSON,
  - duplicate display-name warning behavior,
  - snippet ranking determinism and per-speaker cap behavior.

## Validation
- `stmd-speaker-map-init` produces schema-valid mapping scaffold.
- `stmd-speaker-snippets` generates playable snippets for each detected speaker.
- `stmd-speaker-map-apply` creates named artifacts without mutating source files.
- Coverage metrics reflect mapped/unmapped speakers accurately.
- Re-running apply with same inputs is deterministic.
- Executed:
  - `uv sync`
  - `uv run ruff check stmd tests`
  - `uv run pytest tests/test_speaker_map_cli.py tests/test_attributed_transcript_cli.py tests/test_attribution.py tests/test_renderers.py tests/test_transcription_cli.py`
  - `uv run stmd-speaker-map-init --help`
  - `uv run stmd-speaker-snippets --help`
  - `uv run stmd-speaker-map-apply --help`
  - `uv run pre-commit run --all-files -c .pre-commit-config.yaml`

### Decision Risks And Mitigations
- Risk: Mislabeling speakers from low-quality snippets.
  - Mitigation: prefer higher-confidence, longer snippets; allow notes and iterative map updates.

## Execution Risks And Mitigations
- Risk: Users assume named outputs are canonical truth.
  - Mitigation: include provenance fields linking raw source artifact.
- Risk: Large meetings create many snippets.
  - Mitigation: cap snippet count per speaker (`--max-snippets-per-speaker`, default `3`) and document defaults.

## Ship gate checklist
- [x] All three CLI commands implemented and documented.
- [x] Speaker map schema versioned and validated.
- [x] Source artifacts confirmed immutable in validation run.
- [x] Named outputs generated with correct suffixes.
- [x] Snippets generated for each detected speaker (or documented skip reason).
- [x] Mapping coverage metrics included in outputs.

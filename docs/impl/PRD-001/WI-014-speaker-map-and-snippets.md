# WI-014 Speaker Map And Snippets

## Status
Planned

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
  - `uv run stmd-speaker-snippets --audio <wav> --input <attributed.json> --out-dir <dir>`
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

## Implementation outline
- Build speaker inventory from attributed segments.
- Scaffold map file with stable ordering and placeholders.
- Generate snippet clips per speaker from top-confidence short windows.
- Apply mapping as pure transform to create derivative outputs.
- Emit mapping coverage metrics (`mapped_ratio`, `unmapped_speakers`).

## Validation
- `stmd-speaker-map-init` produces schema-valid mapping scaffold.
- `stmd-speaker-snippets` generates playable snippets for each detected speaker.
- `stmd-speaker-map-apply` creates named artifacts without mutating source files.
- Coverage metrics reflect mapped/unmapped speakers accurately.
- Re-running apply with same inputs is deterministic.

## Risks and mitigations
- Risk: Mislabeling speakers from low-quality snippets.
  - Mitigation: prefer higher-confidence, longer snippets; allow notes and iterative map updates.
- Risk: Users assume named outputs are canonical truth.
  - Mitigation: include provenance fields linking raw source artifact.
- Risk: Large meetings create many snippets.
  - Mitigation: cap snippet count per speaker and document defaults.

## Ship gate checklist
- [ ] All three CLI commands implemented and documented.
- [ ] Speaker map schema versioned and validated.
- [ ] Source artifacts confirmed immutable in validation run.
- [ ] Named outputs generated with correct suffixes.
- [ ] Snippets generated for each detected speaker (or documented skip reason).
- [ ] Mapping coverage metrics included in outputs.

# stmd (DictateMD)

Speed to Markdown macOS menu bar app (planned MVP):
- `Option+Space` starts/stops recording
- Parakeet CLI transcribes locally
- DSPy formatter returns Markdown
- Output is always copied to clipboard and auto-pasted when Accessibility is granted

## Current status
This repository now has shipped app shell/audio/transcription and in-progress formatter integration.

Present in repo:
- `app/` (macOS menu bar app)
- `stmd/` (Python DSPy formatter package)
- `docs/` planning + WI execution state

Canonical planning docs:
- `/Users/niels.van.Galen.last/code/stmd/docs/prd/PRD-001-dictatemd-mvp.md`
- `/Users/niels.van.Galen.last/code/stmd/docs/STATUS.md`
- `/Users/niels.van.Galen.last/code/stmd/docs/impl/PRD-001/WI-001-app-shell-hotkey-hud.md`
- `/Users/niels.van.Galen.last/code/stmd/docs/impl/PRD-001/WI-002-audio-capture-and-metering.md`
- `/Users/niels.van.Galen.last/code/stmd/docs/impl/PRD-001/WI-003-parakeet-cli-transcription.md`
- `/Users/niels.van.Galen.last/code/stmd/docs/impl/PRD-001/WI-004-dspy-subprocess-formatting.md`
- `/Users/niels.van.Galen.last/code/stmd/docs/impl/PRD-001/WI-005-output-delivery-and-permissions.md`
- `/Users/niels.van.Galen.last/code/stmd/docs/impl/PRD-001/WI-006-polish-settings-and-hardening.md`
- `/Users/niels.van.Galen.last/code/stmd/docs/impl/PRD-001/WI-007-transcription-engine-pluggability.md`
- `/Users/niels.van.Galen.last/code/stmd/docs/impl/PRD-001/WI-008-settings-ui-and-runtime-config.md`
- `/Users/niels.van.Galen.last/code/stmd/docs/impl/PRD-001/WI-009-macos-ui-automation-and-e2e-harness.md`
- `/Users/niels.van.Galen.last/code/stmd/docs/impl/PRD-001/WI-010-cli-audio-transcription-and-pyannote-diarization.md`
- `/Users/niels.van.Galen.last/code/stmd/docs/impl/PRD-001/WI-011-speaker-attributed-transcript-merge.md`
- `/Users/niels.van.Galen.last/code/stmd/docs/impl/PRD-001/WI-014-speaker-map-and-snippets.md`

## How to validate the project now
Use document checks, app build checks, and formatter package checks.

From repo root:

```bash
# 1) See all planned docs
find docs -type f | sort

# 2) Confirm WI status board
cat docs/STATUS.md

# 3) Build app
xcodebuild -project app/DictateMD.xcodeproj -scheme DictateMD -configuration Debug build

# 4) Validate formatter package
uv sync
uv run ruff check stmd
uv run stmd-format-test --help
uv run stmd-transcribe-test --help
uv run stmd-diarize-test --help
uv run stmd-attributed-transcript-test --help
uv run stmd-speaker-map-init --help
uv run stmd-speaker-snippets --help
uv run stmd-speaker-map-apply --help
uv run stmd-meeting-extract --help

# 5) Read the PRD contract
cat docs/prd/PRD-001-dictatemd-mvp.md

# 6) Run WI-006 hardening smoke harness
./scripts/wi006-smoke.sh

# 7) Run WI-009 macOS UI automation harness (macOS runner lane)
./scripts/wi009-ui-e2e.sh
```

## Implementation workflow (recommended)
1. Implement one WI at a time (`WI-001` -> `WI-006`).
2. Keep `docs/STATUS.md` in sync as each WI moves `Planned` -> `In Progress` -> `Done`.
3. Keep each WI file's `Validation` and `Ship gate checklist` up to date with evidence.

## Current run instructions
- Build app shell:
  - `xcodebuild -project app/DictateMD.xcodeproj -scheme DictateMD -configuration Debug build`
- Open in Xcode:
  - `open app/DictateMD.xcodeproj`
- Run formatter CLI test:
  - `uv sync`
  - `uv run stmd-format-test --dictation "summarize this into markdown bullets"`
- Run transcription CLI test (audio file input):
  - `uv run stmd-transcribe-test --audio /absolute/path/to/sample.wav --engine sherpa --json`
- Run diarization CLI test (audio file -> JSON + RTTM):
  - `export HF_TOKEN=...`
  - `uv run stmd-diarize-test --audio /absolute/path/to/sample.wav --out-dir /absolute/path/to/output --json`
- Run speaker-attributed transcript pipeline (audio file -> JSON + TXT + SRT):
  - `export HF_TOKEN=...`
  - `uv run stmd-attributed-transcript-test --audio /absolute/path/to/sample.wav --out-dir /absolute/path/to/output --json`
- Initialize speaker map from attributed artifact:
  - `uv run stmd-speaker-map-init --input /absolute/path/to/sample.attributed.json --out /absolute/path/to/speaker-map.json --json`
- Export per-speaker snippets for identity confirmation:
  - `uv run stmd-speaker-snippets --audio /absolute/path/to/sample.wav --input /absolute/path/to/sample.attributed.json --out-dir /absolute/path/to/output --max-snippets-per-speaker 3 --json`
- Apply speaker map and emit named derivative artifacts:
  - `uv run stmd-speaker-map-apply --input /absolute/path/to/sample.attributed.json --map /absolute/path/to/speaker-map.json --out-dir /absolute/path/to/output --json`
- Extract meeting intelligence with evidence-linked outputs:
  - `uv run stmd-meeting-extract --input /absolute/path/to/sample.named.json --out-dir /absolute/path/to/output --json`

## Formatter package docs
Detailed formatter instructions live in:
- `/Users/niels.van.Galen.last/code/stmd/docs/formatter-python.md`

## Agent/new-worktree bootstrap
When starting work in a fresh worktree:

```bash
# from repo root
git status --short

# bootstrap formatter env (required before formatter commands)
uv sync

# optional sanity checks
uv run ruff check stmd
uv run stmd-format-test --help
uv run pre-commit install -c .pre-commit-config.yaml
uv run pre-commit run --all-files -c .pre-commit-config.yaml
```

Agents should assume `uv sync` is required in each new worktree before running formatter scripts.

## Next updates expected
As later WIs land, this README will be expanded with integrated end-to-end output delivery steps.

## WI-009 split-gate validation policy
- Baseline smoke checks (`scripts/wi007-smoke.sh`, `scripts/wi008-e2e.sh`) remain required on every validation pass.
- macOS UI automation (`scripts/wi009-ui-e2e.sh`) runs in a dedicated macOS-capable lane and is required in that lane.
- UI test fixtures are launch-environment driven (`STMD_UI_TEST_*`) to avoid production-network dependency by default.

## WI-006 settings contract
- Menu includes `Settings…` for:
  - hotkey is fixed to `Option+Space` per PRD locked UX decision
  - paste mode (`auto-paste when trusted` or `clipboard only`)
  - formatter `.env` values (`DSPY_MODEL`, `DSPY_API_BASE`, `DSPY_API_KEY`)
- Formatter values are persisted in repo `.env` (MVP policy) and API key values are redacted from surfaced runtime diagnostics.
- STT config remains `.env`-driven in WI-006 (`STT_ENGINE_DEFAULT`, CLI/model path keys); full STT settings UI is deferred to WI-008.

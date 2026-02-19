# stmd (DictateMD)

Speed to Markdown macOS menu bar app (planned MVP):
- `Option+Space` starts/stops recording
- Parakeet CLI transcribes locally
- DSPy formatter returns Markdown
- Output is always copied to clipboard and auto-pasted when Accessibility is granted

## Current status
This repository is currently in **planning/docs phase**.
Implementation code (`app/`, `formatter/`) is not in this repo yet.

Canonical planning docs:
- `/Users/niels.van.Galen.last/code/stmd/docs/prd/PRD-001-dictatemd-mvp.md`
- `/Users/niels.van.Galen.last/code/stmd/docs/STATUS.md`
- `/Users/niels.van.Galen.last/code/stmd/docs/impl/PRD-001/WI-001-app-shell-hotkey-hud.md`
- `/Users/niels.van.Galen.last/code/stmd/docs/impl/PRD-001/WI-002-audio-capture-and-metering.md`
- `/Users/niels.van.Galen.last/code/stmd/docs/impl/PRD-001/WI-003-parakeet-cli-transcription.md`
- `/Users/niels.van.Galen.last/code/stmd/docs/impl/PRD-001/WI-004-dspy-subprocess-formatting.md`
- `/Users/niels.van.Galen.last/code/stmd/docs/impl/PRD-001/WI-005-output-delivery-and-permissions.md`
- `/Users/niels.van.Galen.last/code/stmd/docs/impl/PRD-001/WI-006-polish-settings-and-hardening.md`

## How to validate the project now
Since there is no app code yet, "test/run" currently means validating docs and work-item readiness.

From repo root:

```bash
# 1) See all planned docs
find docs -type f | sort

# 2) Confirm WI status board
cat docs/STATUS.md

# 3) Confirm all WIs are still Planned
rg "\| Planned \|" docs/STATUS.md

# 4) Read the PRD contract
cat docs/prd/PRD-001-dictatemd-mvp.md
```

## Implementation workflow (recommended)
1. Implement one WI at a time (`WI-001` -> `WI-006`).
2. Keep `docs/STATUS.md` in sync as each WI moves `Planned` -> `In Progress` -> `Done`.
3. Keep each WI file's `Validation` and `Ship gate checklist` up to date with evidence.

## Run/test instructions once code lands
When `app/` and `formatter/` are added, this README should be updated with exact commands for:
- building/running the macOS app
- running formatter locally
- running automated tests
- configuring `.env` (`DSPY_API_KEY`, `DSPY_API_BASE`, `DSPY_MODEL`)

Until those folders exist, there is no runnable binary or automated test suite in this repo.

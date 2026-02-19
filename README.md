# stmd (DictateMD)

Speed to Markdown macOS menu bar app (planned MVP):
- `Option+Space` starts/stops recording
- Parakeet CLI transcribes locally
- DSPy formatter returns Markdown
- Output is always copied to clipboard and auto-pasted when Accessibility is granted

## Current status
This repository now has **WI-001 app implementation in progress**.

Present in repo:
- `app/` (macOS menu bar app shell, hotkey manager, HUD shell)
- `docs/` planning + WI execution state

Not yet present:
- `formatter/` Python DSPy subprocess implementation (later WI)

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
Use both document checks and app build checks.

From repo root:

```bash
# 1) See all planned docs
find docs -type f | sort

# 2) Confirm WI status board
cat docs/STATUS.md

# 3) Build WI-001 app shell
xcodebuild -project app/DictateMD.xcodeproj -scheme DictateMD -configuration Debug build

# 4) Read the PRD contract
cat docs/prd/PRD-001-dictatemd-mvp.md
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

## Next updates expected
As later WIs land, this README will be expanded with:
- formatter subprocess run commands
- integrated end-to-end run steps
- environment setup details for DSPy config

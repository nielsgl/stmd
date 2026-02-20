# Repository Guidelines

## Project Structure & Module Organization
This repository has active implementation work. The active source of truth for WI lifecycle still lives under `docs/`.

- `docs/prd/`: canonical product requirements (currently `PRD-001`).
- `docs/impl/PRD-001/`: one implementation spec per work item (`WI-001` to `WI-006`).
- `docs/STATUS.md`: runtime status board for WI state (`Planned`, `In Progress`, `Blocked`, `Done`).
- `dictatemd/`: Python DSPy formatter package and CLI test tooling.
- `README.md` and `PROJECT.md`: high-level context and architecture notes.

Current code layout: `app/` (Swift macOS app) and `dictatemd/` (Python DSPy subprocess package).

## Build, Test, and Development Commands
Use these commands to validate docs, app build, and formatter package readiness:

```bash
find docs -type f | sort                # list all planning and WI documents
cat docs/STATUS.md                      # inspect live WI status board
rg -n "\| (Planned|In Progress|Blocked|Done) \|" docs/STATUS.md  # status distribution sanity check
cat docs/prd/PRD-001-dictatemd-mvp.md   # verify contract/source-of-truth details
xcodebuild -project app/DictateMD.xcodeproj -scheme DictateMD -configuration Debug build CODE_SIGNING_ALLOWED=NO
(cd dictatemd && uv sync)               # REQUIRED in every new worktree before formatter commands
(cd dictatemd && uv run ruff check dictatemd)
(cd dictatemd && uv run dictatemd-format-test --help)
```

## New Worktree Bootstrap (Agents)
- For any new git worktree, run `uv sync` inside `dictatemd/` before using formatter scripts (`uv run dictatemd` or `uv run dictatemd-format-test`).
- Do not assume `.venv` portability across worktrees.
- If formatter commands fail unexpectedly, re-run `(cd dictatemd && uv sync)` first.
- Install and run pre-commit from `dictatemd/` while targeting repo-root config:
  - `(cd dictatemd && uv run pre-commit install -c ../.pre-commit-config.yaml)`
  - `(cd dictatemd && uv run pre-commit run --all-files -c ../.pre-commit-config.yaml)`

## Coding Style & Naming Conventions
For documentation updates:
- Use clear, short headings and deterministic terminology matching the PRD.
- Keep WI files named `WI-XXX-kebab-case.md` (example: `WI-004-dspy-subprocess-formatting.md`).
- Keep status and contract terms consistent across `docs/prd/`, `docs/impl/`, and `docs/STATUS.md`.

For future code modules:
- Follow the planned module names from `PROJECT.md` (e.g., `HotkeyManager`, `AudioRecorder`, `FormatterEngine`).
- Keep interface-first boundaries between Swift app code and Python formatter subprocess.

## Testing Guidelines
Current testing is document and contract validation:
- Ensure each WI file includes: `Status`, `Validation`, and `Ship gate checklist`.
- Confirm permission/fallback evidence is captured per `docs/impl/README.md`.
- Keep `docs/STATUS.md` synchronized with actual WI progress in the same change set.

## Commit & Pull Request Guidelines
Follow the existing commit style visible in history:
- `<type>(<scope>): <summary>` with optional emoji, e.g. `📝 docs(readme): refresh run and test guidance`.

For PRs:
- Reference the WI ID in title/description (example: `WI-003`).
- Summarize scope, dependency impact, and contract changes.
- Include validation evidence and explicitly note status updates in `docs/STATUS.md`.
- If a WI changes a contract, update `docs/prd/PRD-001-dictatemd-mvp.md` in the same PR.

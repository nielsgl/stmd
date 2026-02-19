# Repository Guidelines

## Project Structure & Module Organization
This repository is currently in a planning/docs phase. The active source of truth lives under `docs/`.

- `docs/prd/`: canonical product requirements (currently `PRD-001`).
- `docs/impl/PRD-001/`: one implementation spec per work item (`WI-001` to `WI-006`).
- `docs/STATUS.md`: runtime status board for WI state (`Planned`, `In Progress`, `Blocked`, `Done`).
- `README.md` and `PROJECT.md`: high-level context and architecture notes.

Planned code layout (when implementation lands): `app/` (Swift macOS app) and `formatter/` (Python DSPy subprocess).

## Build, Test, and Development Commands
There is no runnable app/test suite yet. Use these commands to validate docs readiness:

```bash
find docs -type f | sort                # list all planning and WI documents
cat docs/STATUS.md                      # inspect live WI status board
rg -n "\| (Planned|In Progress|Blocked|Done) \|" docs/STATUS.md  # status distribution sanity check
cat docs/prd/PRD-001-dictatemd-mvp.md   # verify contract/source-of-truth details
```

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

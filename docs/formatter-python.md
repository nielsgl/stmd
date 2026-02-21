# DictateMD

Python formatter package for DictateMD.

## First-time setup in a new worktree

```bash
cd /Users/niels.van.Galen.last/code/stmd
uv sync
```

Run `uv sync` in each new worktree before using `uv run ...` commands.

## CLI entrypoints

- Formatter subprocess entrypoint (used by Swift):
  - `uv run stmd`

- Manual formatter test entrypoint:
  - `uv run stmd-format-test --dictation "we're going to organize this todo list. one do something. two something else"`

### Notes
- Both commands load `.env` from repo root.
- You can override config per run:
  - `uv run stmd-format-test --dictation "..." --model "openai/gpt-4o-mini" --api-base "https://..." --api-key "..."`
- Emit machine-readable output:
  - `uv run stmd-format-test --json`

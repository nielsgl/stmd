# DictateMD

Python formatter package for DictateMD.

## First-time setup in a new worktree

```bash
cd /Users/niels.van.Galen.last/code/stmd/dictatemd
uv sync
```

Run `uv sync` in each new worktree before using `uv run ...` commands.

## CLI entrypoints

- Formatter subprocess entrypoint (used by Swift):
  - `uv run dictatemd`

- Manual formatter test entrypoint:
  - `uv run dictatemd-format-test --dictation "we're going to organize this todo list. one do something. two something else"`

### Notes
- Both commands load `.env` from repo root first and `dictatemd/.env` second (override).
- You can override config per run:
  - `uv run dictatemd-format-test --dictation "..." --model "openai/gpt-4o-mini" --api-base "https://..." --api-key "..."`
- Emit machine-readable output:
  - `uv run dictatemd-format-test --json`

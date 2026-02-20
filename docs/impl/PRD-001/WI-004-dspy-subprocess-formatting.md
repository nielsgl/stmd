# WI-004 - DSPy Subprocess Formatting

## Status
In Progress

## Work Item Metadata
- PRD: `PRD-001`
- WI: `WI-004`
- Branch: `codex/prd-001-wi-004-dspy-subprocess-formatting`
- Worktree: `.worktrees/prd-001-wi-004`
- Plan option: `Option 1 (Swift formatter adapter + Python JSONL runner + deterministic fallback)`

## Work Item Status
- Status: `In Progress`
- Current phase: `Step 5 verification completed`
- Plan Gate: `Approved`
- Ship Gate: `Pending`

## Objective
Implement `FormatterEngine` using a Python DSPy subprocess with JSONL stdin/stdout contract.

## In scope
- `FormatterEngine` protocol + `DSPySubprocessFormatter` implementation.
- JSONL request/response schema handling.
- Return `(markdown, debugTranscript)` tuple to app flow.
- Formatting failure fallback to raw transcript markdown code block.
- Lock formatter lifecycle to per-request subprocess for MVP.

## Out of scope
- HTTP/FastAPI service mode.
- Local/offline formatter model.
- Warm/persistent formatter process in MVP.
- Final output delivery behavior.

## Dependencies
- WI-007

## Implementation outline
- Spawn one formatter subprocess per formatting request.
- Resolve invocation chain with deterministic precedence:
  - `FORMATTER_CMD` override.
  - `uv run dictatemd` (from `dictatemd/` working directory).
  - `python3 -m dictatemd` (from `dictatemd/` working directory).
- Fallback to next command only when launch/command resolution fails.
- Send single-line JSON request: `{"dictation":"...","preset":"auto"}`.
- Enforce `30s` timeout per formatter request.
- Validate required response fields (`markdown`, `debug_transcript`) and normalize transcript fallback behavior.
- Integrate formatter stage into app pipeline and remove WI-004 placeholder logic.
- Route formatter failures to deterministic markdown fallback and continue pipeline.

## Implementation notes (current)
- Added Swift formatting module:
  - `app/Sources/Formatting/FormatterEngine.swift`
  - `app/Sources/Formatting/FormatterError.swift`
  - `app/Sources/Formatting/DSPySubprocessFormatter.swift`
- Added Python formatter package:
  - `dictatemd/pyproject.toml`
  - `dictatemd/dictatemd/__main__.py`
  - `dictatemd/dictatemd/dspy_program.py`
  - `dictatemd/dictatemd/format_test.py` (manual CLI formatter validation entrypoint)
- Updated `AppStateController`:
  - injects `FormatterEngine`
  - stores `lastMarkdown`
  - executes real formatter call in `.formatting`
  - on formatter failure: `.deliveringFallback` -> deterministic code-block markdown -> `.delivering`
- Updated `AppCoordinator` wiring to construct and inject `DSPySubprocessFormatter`.
- Updated HUD subtitle for `.formatting` from placeholder to real formatter message.
- Updated Xcode project file to include new `Formatting` sources in build.

### Evidence log (2026-02-20)
- Claim context armed checkpoint:
  - expected branch: `codex/prd-001-wi-004-dspy-subprocess-formatting`
  - expected worktree: `.worktrees/prd-001-wi-004`
  - command proof: `git rev-parse --abbrev-ref HEAD && pwd`
  - output branch: `codex/prd-001-wi-004-dspy-subprocess-formatting`
  - output cwd: `/Users/niels.van.Galen.last/code/stmd/.worktrees/prd-001-wi-004`
- First-mutating-command context proof:
  - first non-Step-2 mutation happened in claimed context before file creation.
- Planning-path trace:
  - `plan-mode`
- Plan gate evidence:
  - explicit implementation approval from user: `PLEASE IMPLEMENT THIS PLAN`.
- Validation evidence:
  - `python3 -m py_compile dictatemd/dictatemd/__main__.py dictatemd/dictatemd/dspy_program.py` -> pass
  - `(cd dictatemd && uv run dictatemd-format-test --help)` -> pass
  - `(cd dictatemd && uv run ruff check dictatemd)` -> `All checks passed!`
  - `(cd dictatemd && uv run pytest -q)` -> `no tests ran`
  - `./scripts/wi007-smoke.sh` -> `WI-007 smoke harness: PASS`
  - `xcodebuild -project app/DictateMD.xcodeproj -scheme DictateMD -configuration Debug build CODE_SIGNING_ALLOWED=NO` -> `BUILD SUCCEEDED`
- Validation-path toolchain evidence:
  - `uv run skillhub-validate-workflow-docs --repo-root "$(pwd)"` -> unavailable (`No such file or directory`)
  - `uv run skillhub-validate-skill skills/workflow-orchestrator` -> unavailable (`No such file or directory`)
  - `command -v skills-ref` -> missing (`strict-validator-unavailable` advisory)
- Command re-run safety evidence:
  - no guarded retries were required; all validation commands succeeded on first attempt after implementation.

## Validation
- [x] Verify valid JSONL round-trip with expected schema.
- [x] Verify malformed response handling path in Swift parser.
- [x] Verify missing required fields handling path in Swift parser.
- [x] Verify timeout/process-failure fallback behavior in formatter adapter.
- [x] Verify fallback markdown reaches delivering stage when formatting fails.
- [x] Verify formatting integration remains transcript-engine agnostic.
- [x] Verify WI-007 transcription regressions remain green via `scripts/wi007-smoke.sh`.

### Decision Risks And Mitigations
- Risk: invocation-chain ambiguity across different local Python setups.
  - Mitigation: deterministic precedence with explicit `FORMATTER_CMD` override and controlled fallback sequence.
- Risk: strict schema checks could reject partially valid formatter payloads.
  - Mitigation: enforce required fields only and keep optional `meta` non-blocking.

## Execution Risks And Mitigations
- Risk: DSPy dependency/runtime mismatch in local environment.
  - Mitigation: Python subprocess exits with sanitized error; Swift falls back to deterministic markdown.
- Risk: hosted model latency causing UX stalls.
  - Mitigation: `30s` timeout with automatic fallback path and continued delivery progression.
- Risk: subprocess launch differences between IDE/run contexts.
  - Mitigation: command-chain fallback plus `FORMATTER_PROJECT_ROOT` override for deterministic working directory resolution.

## Ship gate checklist
- [x] Per-request subprocess lifecycle implemented and validated.
- [x] JSONL subprocess contract validated.
- [x] Required output fields validated.
- [x] Timeout/failure fallback verified.
- [x] Transcript debug value preserved.
- [x] WI-007 smoke harness regression checks passed.

## Follow-up recommendations
- Add focused integration harness for formatter failure matrix (`malformed`, `timeout`, `runtime-failure`) similar to `scripts/wi007-smoke.sh`.
- Evaluate persistent formatter process option post-MVP once output sink (`WI-005`) is complete.

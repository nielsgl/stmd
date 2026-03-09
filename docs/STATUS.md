# Work Item Status Board

This file is the runtime status source of truth for PRD/WI execution.

## PRD-001 - DictateMD MVP

| Wave | WI | Title | Status | Dependencies | Branch | Worktree | Owner |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | WI-001 | App shell + hotkey + HUD | Done | none | codex/prd-001-wi-001-app-shell-hotkey-hud | .worktrees/prd-001-wi-001 | codex (claim-state=closed; claim-owner=codex; claim-token=codex/prd-001-wi-001; claimed-at=2026-02-19T16:32:54Z; plan-gate=approved; ship-gate=approved) |
| 1 | WI-002 | Audio capture and metering | Done | WI-001 | codex/prd-001-wi-002-audio-capture-and-metering | .worktrees/prd-001-wi-002 | codex (claim-state=closed; claim-owner=codex; claim-token=codex/prd-001-wi-002; claimed-at=2026-02-19T16:58:09Z; plan-gate=approved; ship-gate=approved; merged-at=2026-02-19T22:31:10Z) |
| 2 | WI-003 | Parakeet CLI transcription | Done | WI-002 | codex/prd-001-wi-003-parakeet-cli-transcription | .worktrees/prd-001-wi-003 | codex (claim-state=closed; claim-owner=codex; claim-token=codex/prd-001-wi-003; claimed-at=2026-02-19T22:39:34Z; plan-gate=approved; ship-gate=approved; merged-at=2026-02-19T23:03:48Z) |
| 3 | WI-007 | Transcription engine pluggability (WhisperKit + sherpa-onnx) | Done | WI-003 | codex/prd-001-wi-007-transcription-engine-pluggability | .worktrees/prd-001-wi-007 | codex (claim-state=closed; claim-owner=codex; claim-token=codex/prd-001-wi-007; claimed-at=2026-02-20T10:29:49Z; plan-gate=approved; ship-gate=approved; merged-at=2026-02-20T10:34:53Z) |
| 4 | WI-004 | DSPy subprocess formatting | Done | WI-007 | codex/prd-001-wi-004-dspy-subprocess-formatting | .worktrees/prd-001-wi-004 | codex (claim-state=closed; claim-owner=codex; claim-token=codex/prd-001-wi-004; claimed-at=2026-02-20T12:03:12Z; plan-gate=approved; ship-gate=approved; merged-at=2026-02-20T13:07:05Z) |
| 5 | WI-005 | Output delivery and permissions | Done | WI-004 | codex/prd-001-wi-005-output-delivery-and-permissions | .worktrees/prd-001-wi-005 | codex (claim-state=closed; claim-owner=codex; claim-token=codex/prd-001-wi-005; claimed-at=2026-02-20T13:12:31Z; plan-gate=approved; ship-gate=approved; merged-at=2026-02-20T13:58:31Z) |
| 6 | WI-006 | Polish, settings, and hardening | Done | WI-005 | codex/prd-001-wi-006-polish-settings-and-hardening | .worktrees/prd-001-wi-006-polish-settings-and-hardening | codex (claim-state=closed; claim-owner=codex; claim-token=codex/prd-001-wi-006; claimed-at=2026-02-21T13:08:18Z; plan-gate=approved; ship-gate=approved; merged-at=2026-02-21T13:38:35Z) |
| 7 | WI-008 | Settings UI/runtime config + Parakeet out-of-box (Phase 1) | Done | WI-006 | codex/prd-001-wi-008-settings-ui-and-runtime-config | .worktrees/prd-001-wi-008-settings-ui-and-runtime-config | codex (claim-state=closed; claim-owner=codex; claim-token=codex/prd-001-wi-008; claimed-at=2026-02-21T14:23:19Z; plan-gate=approved; ship-gate=approved; merged-at=2026-02-27T12:08:08Z) |
| 8 | WI-009 | macOS UI automation and end-to-end validation harness | Done | WI-008 | codex/prd-001-wi-009-macos-ui-automation-and-e2e-harness | .codex/worktrees/9712/stmd | codex (claim-state=closed; claim-owner=codex; claim-token=codex/prd-001-wi-009; claimed-at=2026-03-04T20:06:39Z; plan-gate=approved; ship-gate=approved; merged-at=2026-03-08T22:13:58Z) |
| 9 | WI-010 | CLI audio transcription + pyannote diarization experiments | Done | WI-008 | main | n/a | codex (claim-state=closed; plan-gate=approved; ship-gate=approved) |
| 10 | WI-011 | Speaker-attributed transcript merge pipeline (CLI) | Done | WI-010 | main | n/a | codex (claim-state=closed; plan-gate=approved; ship-gate=approved) |
| 11 | WI-012 | Attribution modes and progress telemetry | Done | WI-011 | codex/prd-001-wi-012-attribution-modes-and-progress | .worktrees/prd-001-wi-012-attribution-modes-and-progress | codex (claim-state=closed; claim-owner=codex; claim-token=codex/prd-001-wi-012; claimed-at=2026-03-04T20:06:45Z; plan-gate=approved; ship-gate=approved; merged-at=2026-03-08T21:57:59Z) |
| 12 | WI-013 | Device flags and benchmarking | Done | WI-012 | codex/prd-001-wi-013-device-flags-and-benchmarking | /Users/niels.van.Galen.last/code/stmd | codex (claim-state=closed; claim-owner=codex; claim-token=codex/prd-001-wi-013; claimed-at=2026-03-09T09:52:37Z; plan-gate=approved; ship-gate=approved; merged-at=2026-03-09T10:21:08Z) |
| 13 | WI-014 | Speaker map and snippets | Planned | WI-013 | tbd | tbd | unassigned |
| 14 | WI-015 | Meeting extraction with evidence | Planned | WI-014 | tbd | tbd | unassigned |
| 15 | WI-016 | Quality harness and long-meeting reliability | Planned | WI-015 | tbd | tbd | unassigned |

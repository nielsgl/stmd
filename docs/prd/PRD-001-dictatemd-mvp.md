# PRD-001 - DictateMD MVP

## Goal
Build a macOS menu bar app that turns dictated speech into polished Markdown and delivers it into the active app with minimal friction.

Primary flow:
1. Toggle recording with `Option+Space`.
2. Transcribe locally using a pluggable STT engine (WhisperKit default, sherpa-onnx Parakeet secondary).
3. Format transcript into Markdown via DSPy (hosted LLM for MVP).
4. Deliver output by always setting clipboard and auto-pasting when Accessibility permission is available.
5. Expose menu actions to copy last Markdown and last transcript.

## Non-goals (MVP)
- Shipping/signing/notarization.
- History database.
- Streaming partial transcription.
- Embedded Parakeet runtime (Path B).

## Locked UX Decisions
- Hotkey: `Option+Space`.
- Recording model: press once to start, press again to stop.
- Output model: always clipboard, plus auto-paste if Accessibility granted.
- Formatter model: DSPy signature with transcript input and markdown output.
- Hardware target: Apple Silicon (M3 Pro).

## Architecture Overview
Keep OS integration native in Swift and isolate AI components behind interfaces.

### Swift Modules
- `HotkeyManager`: registers global hotkey and triggers recording toggle.
- `AudioRecorder`: records WAV/PCM in temp and emits live levels for HUD.
- `OverlayHUD`: bottom-center status overlay with deterministic states.
- `TranscriptionEngine` protocol:
  - `transcribe(audioURL) async -> String`
  - MVP default implementation: `WhisperKitEngine` via subprocess.
  - MVP secondary implementation: `SherpaOnnxEngine` (Parakeet) via subprocess.
  - Runtime selection via `TranscriptionEngineFactory`.
- `FormatterEngine` protocol:
  - `format(transcript) async -> (markdown: String, debug_transcript: String)`
  - MVP implementation: `DSPySubprocessFormatter` via stdin/stdout JSONL.
- `OutputSink`:
  - always set clipboard
  - auto-paste (`Cmd+V`) when Accessibility is granted
  - fallback to clipboard-only when not granted

### Python Module
- `stmd/` process using DSPy.
- Request/response via JSONL on stdio.

Representative formatter invocation shapes:
```bash
uv run stmd
python3 -m stmd
```

## Integration Contracts

### Progress mode contract (post-MVP CLI expansion)
- `--progress auto|off|plain`
- `auto`: rich progress on TTY, plain progress on non-TTY.
- `plain`: deterministic stage logs suitable for terminal capture.
- `off`: suppress progress emissions.
- Progress output must not mutate machine-readable JSON payloads.

### Device contract (post-MVP CLI expansion)
- `--device auto|cpu|mps`
- `auto`: prefer MPS when available and healthy, otherwise CPU.
- `cpu`: force CPU execution.
- `mps`: request MPS explicitly; fallback behavior must be explicit and logged.

### Benchmark contract (post-MVP CLI expansion)
- `--benchmark-devices cpu,mps`
- Benchmark runs must emit schema-versioned report artifacts.
- Reports must record requested device, effective device, duration, and failure metadata per run.

### Schema versioning contract
- New or changed experiment artifacts must include `schema_version`.
- Schema version bumps are required for backward-incompatible field changes.
- Consumers must treat unknown schema versions as unsupported unless explicitly handled.

### Swift -> DSPy subprocess (JSONL)
Request:
```json
{"dictation":"<transcript>","preset":"auto"}
```

Response:
```json
{"markdown":"<markdown>","debug_transcript":"<transcript>","meta":{"model":"...","latency_ms":1234}}
```

Validation contract:
- Required response keys: `markdown`, `debug_transcript`.
- Missing required keys or malformed JSON triggers formatting fallback behavior.

### Swift -> STT subprocess adapters
MVP engine adapters:
- `WhisperKitEngine` (default path)
- `SherpaOnnxEngine` for Parakeet via sherpa-onnx (secondary path)

Representative invocation shapes:
```bash
whisperkit-cli transcribe --model <model_id_or_path> --audio-path <wav_path>
sherpa-onnx ... --model <path> --tokens <path> --audio <wav_path>
```

Accepted stdout formats:
- Plain text transcript on stdout.
- JSON stdout with transcript in one of: `transcript`, `text`.

Wrapper behavior contract:
- Timeout: `60s` max process runtime per request.
- Non-zero exit code: classify as `runtime-failure` and surface as transcription error.
- Missing CLI binary: classify as `cli-missing`.
- Missing model/path config: classify as `model-missing`.
- Malformed/empty stdout after successful exit: classify as `malformed-output`.
- No silent engine auto-fallback in MVP unless explicitly enabled by configuration.

### Formatter process lifecycle (MVP)
- **MVP policy: per-request subprocess only**.
- One formatter subprocess is spawned per formatting request.
- No long-lived/warm formatter process in MVP.

Deferred alternatives (post-MVP review):
- Warm persistent formatter process.
- Hybrid mode (warm primary + per-request fallback).

## Permission Behavior
- Microphone:
  - prompt on first recording attempt.
  - if denied: show HUD error and provide "Open System Settings" action.
- Accessibility:
  - if missing during paste attempt: keep clipboard flow and show feedback toast.
  - never block primary workflow on missing permission.
  - paste is best effort; clipboard correctness is mandatory.

## Deterministic State Machine
Canonical states:
- `Idle`
- `Recording`
- `Transcribing`
- `Formatting`
- `Delivering`
- `DeliveringFallback`
- `Done`
- `Error`

Transition contract:
- `Idle` -> `Recording` on hotkey.
- `Recording` -> `Transcribing` on hotkey stop.
- `Transcribing` -> `Formatting` on transcription success.
- `Transcribing` -> `Error` on transcription failure.
- `Formatting` -> `Delivering` on formatter success.
- `Formatting` -> `DeliveringFallback` on formatter failure.
- `DeliveringFallback` -> `Delivering` after fallback markdown is prepared.
- `Delivering` -> `Done` after output sink completes clipboard/paste attempt.
- `Done` -> `Idle` after short completion display.
- `Error` -> `Idle` via explicit dismiss action or bounded timeout.

## Audio Handling (MVP)
- Fixed recording format: `16kHz`, `mono`, `PCM16 WAV`.
- Live input level metering for HUD.
- Optional post-stop silence trim via simple RMS threshold.
- No VAD auto-stop in MVP.

## Config And Secrets (MVP)
- Formatter API config is loaded from local `.env` by Python (`python-dotenv`) for MVP.
- Expected env keys:
  - `DSPY_API_KEY`
  - `DSPY_API_BASE`
  - `DSPY_MODEL`
  - `STT_ENGINE_DEFAULT` (`whisperkit` or `sherpaOnnxParakeet`)
  - `WHISPERKIT_CLI_PATH`
  - `WHISPERKIT_MODEL`
  - `SHERPA_ONNX_CLI_PATH`
  - `SHERPA_ONNX_MODEL_PATH`
- Precedence:
  - explicit runtime arguments (if provided) override `.env`
  - `.env` values override hardcoded defaults
- Security rules:
  - `.env` must remain local-only and excluded from git.
  - never log API keys or full auth headers.
  - log redaction is required for secret-bearing fields.

## Milestones
- M0: app shell, menu bar, hotkey, HUD shell.
- M1: reliable audio capture and meter.
- M2: Parakeet CLI transcription.
- M2b: transcription pluggability pivot (WI-007): WhisperKit default + sherpa-onnx Parakeet secondary.
- M3: DSPy formatting subprocess.
- M4: output delivery (clipboard + conditional paste).
- M5: settings and UX polish.

## Acceptance Criteria
Functional criteria:
- End-to-end flow works from hotkey start to delivered markdown.
- Clipboard is always populated with final markdown.
- Accessibility absence degrades gracefully to clipboard-only.
- Formatting failures degrade gracefully using raw transcript fallback markdown code block.
- Menu actions can copy last markdown and transcript.
- All MVP WIs are completed with per-WI validation evidence.
- Dual-engine transcription matrix passes:
  - default `whisperkit` selection works,
  - explicit `sherpaOnnxParakeet` selection works,
  - both emit normalized error taxonomy for missing CLI/model, timeout, malformed output, runtime failure.

Guardrail targets for MVP readiness (M3 Pro baseline):
- Reliability: at least `19/20` successful end-to-end runs for <=60s dictations.
- Latency: for <=30s dictations, target `p50 <= 8s` and `p95 <= 20s` from stop-recording to delivery completion.
- Determinism: formatting failure path must always produce fallback markdown and still deliver clipboard output.

## Work Items
- WI-001 App shell + hotkey + HUD
- WI-002 Audio capture and metering
- WI-003 Parakeet CLI transcription (historical, `Done`)
- WI-007 Transcription engine pluggability (WhisperKit default + sherpa-onnx Parakeet)
- WI-004 DSPy subprocess formatting
- WI-005 Output delivery and permissions
- WI-006 Polish, settings, and hardening
- WI-008 Settings UI/runtime config + Parakeet out-of-box (Phase 1)
- WI-009 macOS UI automation and end-to-end validation harness
- WI-010 CLI audio transcription + pyannote diarization experiments (app-decoupled)
- WI-011 Speaker-attributed transcript merge pipeline (CLI, app-decoupled)
- WI-012 Attribution modes and progress telemetry
- WI-013 Device flags and benchmarking
- WI-014 Speaker map and snippets
- WI-015 Meeting extraction with evidence
- WI-016 Quality harness and long-meeting reliability

## Post-MVP Expansion Track: Meeting Intelligence
- Attribution mode feature flags:
  - default `segment`
  - experimental `word`
  - strict prerequisite enforcement via `--word-mode-strict`; otherwise deterministic fallback to `segment` with explicit fallback markers
- Speaker naming workflow remains post-processing over canonical artifacts.
- Meeting extraction adds structured outputs with mandatory evidence citations.
- Progress observability and stage timing telemetry are required for long-running flows.
- Device controls and benchmark workflows are required for CPU/MPS characterization.

### Non-negotiable constraints
- No dependency on `parakeet-diarized` code/runtime.
- Extraction outputs are evidence-required (segment/time references per extracted item).
- Canonical raw artifacts are immutable; derivative artifacts must be written as new files.

## Post-MVP Upgrade Paths
- Replace subprocess STT engines with embedded runtime(s) where justified.
- Add VAD-based auto-stop.
- Add history (SQLite).
- Add fully local formatter model.
- Move API key storage from `.env` to macOS Keychain.
- Re-evaluate formatter lifecycle (`warm persistent`, `hybrid`).
- Evaluate diarization-to-transcript alignment in a follow-on WI after CLI-only experimentation (WI-010).
- Evaluate promotion path of CLI speaker-attributed output into app runtime mode after pipeline quality stabilizes (post WI-011).

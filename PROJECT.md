# PROJECT.md — DictateMD (macOS Menu Bar Dictation → Parakeet → DSPy Markdown → Paste)

## Goal (MVP)
A macOS menu bar app that toggles recording with **Option+Space**:
1) Record audio (toggle start/stop)
2) Transcribe locally with **Parakeet (offline)**
3) Send transcript to **DSPy** (hosted LLM for now) to produce **Markdown**
4) **Auto-paste** into the focused app if Accessibility is granted, else copy to clipboard
5) Menu actions: Copy last Markdown / Copy last Transcript

Non-goals (MVP): shipping/signing/notarization, history DB, streaming partial transcription.

---

## Key UX decisions (locked)
- Hotkey: Option+Space
- Recording: press once to start, press again to stop
- Output: auto-paste if Accessibility granted; always also set clipboard
- Formatting: DSPy with a simple signature
- Hardware: Apple Silicon (M3 Pro)

---

## Architecture overview
Keep macOS integration native (Swift), isolate AI pieces behind interfaces.

### Modules (Swift)
- HotkeyManager
  - registers global hotkey and triggers toggleRecording()
- AudioRecorder
  - records to WAV/PCM in temp
  - provides live level metering for HUD (waveform/levels)
- OverlayHUD
  - small bottom-center overlay (like Handy)
  - states: Idle / Recording / Transcribing / Formatting / Done / Error
- TranscriptionEngine (protocol)
  - transcribe(audioURL) async -> String
  - MVP impl: ParakeetCLIEngine (Path A: subprocess call)
- FormatterEngine (protocol)
  - format(transcript) async -> (markdown: String, debug_transcript: String)
  - MVP impl: DSPySubprocessFormatter (python module via stdio JSONL)
- OutputSink
  - deliver(markdown)
  - always set clipboard
  - if Accessibility granted: paste (Cmd+V) into focused app; else clipboard-only

### Modules (Python)
- formatter/ (DSPy)
  - stdin/stdout JSONL protocol
  - reads { dictation: "...", preset?: "auto" }
  - writes { markdown: "...", debug_transcript: "...", meta?: {...} }

---

## Why Path A for transcription (MVP)
Use Parakeet via an external CLI invoked by Swift:
- Swift spawns a process, passes the WAV path, reads stdout transcript.

Pros:
- Fastest time-to-first-working build
- Avoids Swift ↔ ORT linking complexity

Cons:
- Not self-contained; relies on local CLI + model files
- Later can be swapped for embedded runtime (Path B) without changing the rest of the app

---

## IPC protocols

### Swift → Python (DSPy) (stdin/stdout)
JSON Lines (one JSON per line)

Request:
{ "dictation": "<transcript>", "preset": "auto" }

Response:
{
  "markdown": "<markdown-only output>",
  "debug_transcript": "<original or lightly cleaned transcript>",
  "meta": { "model": "...", "latency_ms": 1234 }
}

Notes:
- No FastAPI in MVP (avoid ports & daemon lifecycle).
- Swift spawns the python process on demand (or keeps one warm later).

### Swift → Parakeet CLI
Process invocation with args:
parakeet_cli --model <path> --audio <wav_path> [--lang auto]

Read stdout for transcript (single line or JSON, depending on CLI).

---

## Permissions & fallback behavior

### Microphone
- Request on first record attempt.
- If denied: HUD Error + menu item “Open System Settings”.

### Accessibility (auto-paste)
- On first paste attempt:
  - If not granted: fallback to clipboard, HUD toast: “Copied (enable Accessibility for auto-paste)”
- Never block the workflow on permission.

---

## State machine (deterministic)
- Idle
  - Hotkey → Recording (start AudioRecorder, show HUD)
- Recording
  - Hotkey → stop recording → (optional trim) → Transcribing
- Transcribing
  - transcript = TranscriptionEngine.transcribe(wav)
  - success → Formatting
  - fail → Error (clipboard unchanged)
- Formatting
  - (markdown, debug) = FormatterEngine.format(transcript)
  - success → Delivering
  - fail → DeliveringFallback (deliver raw transcript as markdown code block)
- Delivering
  - OutputSink delivers markdown (paste if possible else clipboard)
  - store lastMarkdown + lastTranscript
  - HUD “Done” briefly → Idle

---

## Audio handling (MVP)
- Record WAV/PCM at a fixed sample rate expected by the Parakeet pipeline
- Live level meter for HUD
- Optional: trim leading/trailing silence after stop (simple RMS threshold)
- No VAD in MVP (manual stop); add VAD later only if needed

---

## Repo layout
DictateMD/
  app/
    DictateMD.xcodeproj
    Sources/
      App/
      UI/OverlayHUD/
      Hotkey/
      Audio/
      Engines/
        Transcription/
          TranscriptionEngine.swift
          ParakeetCLIEngine.swift
        Formatting/
          FormatterEngine.swift
          DSPySubprocessFormatter.swift
      Output/
      Utils/
  formatter/
    pyproject.toml
    formatter/
      __main__.py
      dspy_program.py
  scripts/
    setup_local_parakeet.sh
  PROJECT.md
  README.md

---

## Milestones

### M0 — App shell + hotkey + HUD
- Menu bar icon with dropdown
- Option+Space toggles recording state
- HUD with recording indicator + level meter

### M1 — Audio capture
- Save WAV/PCM to temp reliably
- “Play last recording” debug menu item

### M2 — Parakeet transcription (Path A)
- Implement ParakeetCLIEngine (subprocess)
- HUD “Transcribing…”
- Store lastTranscript

### M3 — DSPy formatting (hosted LLM)
- Python formatter subprocess via JSONL
- DSPy signature:
  - input: dictation: str
  - output: markdown: str, debug_transcript: str
- HUD “Formatting…”
- Store lastMarkdown

### M4 — Output delivery
- Always set clipboard to lastMarkdown
- If Accessibility granted: auto-paste into focused app
- Menu items:
  - Copy last Markdown
  - Copy last Transcript

### M5 — Polish
- Settings UI (hotkey, formatter model/api_base/api_key, paste mode toggle)
- Better HUD visuals; optional waveform (nice-to-have)

---

## Next upgrade paths (post-MVP)
- Replace Parakeet CLI with embedded ORT/sherpa-onnx (Path B)
- Add true VAD (auto-stop on silence) if desired
- Add history (SQLite) if you start relying on it
- Add local LLM formatter for fully offline pipeline

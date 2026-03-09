from dataclasses import dataclass
import json
import os
from pathlib import Path
import shutil
from statistics import median
import subprocess
import time


@dataclass(frozen=True)
class TranscriptionResult:
    engine: str
    audio_path: str
    transcript: str
    duration_ms: int
    segments: list[TranscriptSegment]
    words: list[TranscriptWord]
    has_timestamps: bool


@dataclass(frozen=True)
class TranscriptSegment:
    id: int
    start: float
    end: float
    duration: float
    text: str
    source: str
    confidence: float | None = None


@dataclass(frozen=True)
class TranscriptWord:
    id: int
    start: float
    end: float
    duration: float
    text: str
    source: str


@dataclass(frozen=True)
class TranscriptionFailure(Exception):
    code: str
    message: str
    detail: str | None = None

    def __str__(self) -> str:
        if self.detail:
            return f"{self.message} ({self.detail})"
        return self.message


def _resolve_executable(value: str | None, fallbacks: list[str]) -> str | None:
    candidates: list[str] = []
    if value:
        normalized = value.strip()
        if normalized:
            candidates.append(normalized)
    candidates.extend(fallbacks)

    for candidate in candidates:
        if "/" in candidate:
            expanded = str(Path(candidate).expanduser())
            if os.access(expanded, os.X_OK):
                return expanded
            continue

        resolved = shutil.which(candidate)
        if resolved:
            return resolved

    for candidate in candidates:
        if "/" in candidate:
            continue
        for prefix in ("/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"):
            path = f"{prefix}/{candidate}"
            if os.access(path, os.X_OK):
                return path
    return None


def _parse_json_line(line: str) -> str | None:
    normalized = line.strip()
    if not normalized.startswith("{"):
        return None
    try:
        payload = json.loads(normalized)
    except json.JSONDecodeError:
        return None
    if not isinstance(payload, dict):
        return None
    for key in ("transcript", "text"):
        value = payload.get(key)
        if isinstance(value, str):
            cleaned = value.strip()
            if cleaned:
                return cleaned
    return None


def _parse_json_object_line(line: str) -> dict[str, object] | None:
    normalized = line.strip()
    if not normalized.startswith("{"):
        return None
    try:
        payload = json.loads(normalized)
    except json.JSONDecodeError:
        return None
    if isinstance(payload, dict):
        return payload
    return None


def _extract_json_payload(stdout: str, stderr: str) -> dict[str, object] | None:
    for payload in (stdout, stderr):
        normalized = payload.strip()
        if not normalized:
            continue

        whole = _parse_json_object_line(normalized)
        if whole is not None:
            return whole

        lines = [line.strip() for line in normalized.splitlines() if line.strip()]
        for line in reversed(lines):
            parsed = _parse_json_object_line(line)
            if parsed is not None:
                return parsed
    return None


def _parse_transcript(stdout: str, stderr: str) -> str | None:
    for payload in (stdout, stderr):
        normalized = payload.strip()
        if not normalized:
            continue

        whole = _parse_json_line(normalized)
        if whole:
            return whole

        lines = [line.strip() for line in normalized.splitlines() if line.strip()]
        for line in reversed(lines):
            parsed = _parse_json_line(line)
            if parsed:
                return parsed

        # If there are no JSON lines, use full stdout as plain transcript.
        # Avoid using stderr plain text because it often contains command logs.
        if payload is stdout and normalized:
            return normalized

    return None


def _build_segments_from_sherpa_payload(
    payload: dict[str, object],
) -> tuple[list[TranscriptSegment], list[TranscriptWord]]:
    timestamps_raw = payload.get("timestamps")
    tokens_raw = payload.get("tokens")

    if not isinstance(timestamps_raw, list) or not isinstance(tokens_raw, list):
        return [], []
    if len(timestamps_raw) != len(tokens_raw) or len(timestamps_raw) == 0:
        return [], []

    def _as_float(value: object) -> float | None:
        if isinstance(value, (float, int)):
            return float(value)
        return None

    def _as_token(value: object) -> str | None:
        if isinstance(value, str):
            return value if value.strip() else None
        return None

    def _normalize_text(text: str) -> str:
        output = " ".join(text.split())
        punctuation_no_space_before = [",", ".", "!", "?", ";", ":", "%", ")", "]", "}"]
        punctuation_no_space_after = ["(", "[", "{", "$", "#"]

        for token in punctuation_no_space_before:
            output = output.replace(f" {token}", token)
        for token in punctuation_no_space_after:
            output = output.replace(f"{token} ", token)

        # common contraction fixes
        output = output.replace(" ' ", "'")
        output = output.replace(" n ' t", "n't")
        output = output.replace(" 's", "'s")
        output = output.replace(" 're", "'re")
        output = output.replace(" 've", "'ve")
        output = output.replace(" 'll", "'ll")
        output = output.replace(" 'd", "'d")
        output = output.replace(" 'm", "'m")
        return output.strip()

    word_items: list[tuple[float, str]] = []
    for ts_raw, token_raw in zip(timestamps_raw, tokens_raw, strict=False):
        ts = _as_float(ts_raw)
        token = _as_token(token_raw)
        if ts is None or token is None:
            continue
        word_items.append((ts, token))

    if not word_items:
        return [], []

    def _payload_end_seconds() -> float | None:
        for key in ("duration", "duration_seconds", "audio_duration", "end", "end_time"):
            value = payload.get(key)
            if isinstance(value, (int, float)):
                resolved = float(value)
                if resolved > 0:
                    return resolved
        return None

    # Final token boundary policy:
    # 1) Use explicit payload end/duration when present.
    # 2) Else use bounded median token gap estimate.
    # 3) Bound estimate to avoid pathological tails.
    payload_end = _payload_end_seconds()
    token_gaps = [
        max(0.0, word_items[i + 1][0] - word_items[i][0])
        for i in range(len(word_items) - 1)
        if (word_items[i + 1][0] - word_items[i][0]) > 0
    ]
    estimated_tail = median(token_gaps) if token_gaps else 0.12
    estimated_tail = max(0.08, min(0.2, estimated_tail))

    words: list[TranscriptWord] = []
    for index, (start_ts, token) in enumerate(word_items):
        if index < len(word_items) - 1:
            next_ts = max(start_ts, word_items[index + 1][0])
            end_ts = next_ts
        else:
            if payload_end is not None and payload_end > start_ts:
                end_ts = payload_end
            else:
                end_ts = start_ts + estimated_tail
        duration = round(max(0.001, end_ts - start_ts), 3)
        words.append(
            TranscriptWord(
                id=index,
                start=round(start_ts, 3),
                end=round(start_ts + duration, 3),
                duration=duration,
                text=token,
                source="sherpa",
            )
        )

    segments: list[TranscriptSegment] = []
    current_tokens: list[str] = []
    current_start = words[0].start
    previous_end = words[0].end
    punctuation_endings = (".", "!", "?", ";", ":")

    def _flush(end_time: float) -> None:
        nonlocal current_tokens, current_start
        # Preserve token boundaries for payloads that emit plain tokens without leading spaces.
        text = _normalize_text(" ".join(current_tokens))
        if not text:
            current_tokens = []
            return
        start = round(float(current_start), 3)
        end = round(float(max(end_time, start)), 3)
        duration = round(max(0.0, end - start), 3)
        if duration <= 0.0:
            duration = 0.001
        segments.append(
            TranscriptSegment(
                id=len(segments),
                start=start,
                end=end,
                duration=duration,
                text=text,
                source="sherpa",
                confidence=None,
            )
        )
        current_tokens = []

    for index, word in enumerate(words):
        ts = word.start
        token = word.text
        if index > 0 and not current_tokens:
            current_start = ts

        if index > 0:
            silence_gap = ts - previous_end
            if silence_gap >= 0.85 and current_tokens:
                _flush(previous_end)
                current_start = ts

        current_tokens.append(token)
        previous_end = word.end

        should_end = token.endswith(punctuation_endings)
        if should_end and len(current_tokens) >= 2:
            _flush(word.end)
            current_start = word.end

    if current_tokens:
        _flush(previous_end)

    if not segments:
        transcript = str(payload.get("text") or "").strip()
        if transcript:
            start = round(float(word_items[0][0]), 3)
            end = round(float(words[-1].end), 3)
            duration = round(max(0.001, end - start), 3)
            segments = [
                TranscriptSegment(
                    id=0,
                    start=start,
                    end=end,
                    duration=duration,
                    text=transcript,
                    source="sherpa",
                    confidence=None,
                )
            ]

    return segments, words


def _bounded_detail(text: str, max_chars: int = 280) -> str:
    compact = " ".join(text.split())
    if len(compact) <= max_chars:
        return compact
    return f"{compact[:max_chars]}..."


def _run_subprocess(
    executable: str,
    args: list[str],
    timeout_seconds: int,
    env: dict[str, str],
) -> tuple[int, str, str, int]:
    started = time.perf_counter()
    try:
        completed = subprocess.run(  # noqa: S603
            [executable, *args],
            capture_output=True,
            text=True,
            timeout=timeout_seconds,
            env=env,
            check=False,
        )
    except subprocess.TimeoutExpired as exc:
        raise TranscriptionFailure(
            code="timeout",
            message=f"transcription process exceeded {timeout_seconds}s",
            detail=_bounded_detail(str(exc)),
        ) from exc
    except OSError as exc:
        raise TranscriptionFailure(
            code="cli-missing",
            message="configured transcription CLI was not found or is not executable",
            detail=_bounded_detail(str(exc)),
        ) from exc

    duration_ms = int((time.perf_counter() - started) * 1000)
    return completed.returncode, completed.stdout or "", completed.stderr or "", duration_ms


def _resolve_model_path(environment: dict[str, str]) -> str:
    for key in ("SHERPA_ONNX_MODEL_PATH", "PARAKEET_MODEL_PATH"):
        value = environment.get(key, "").strip()
        if value:
            path = Path(value).expanduser()
            if path.exists():
                return str(path)

    app_models_root = Path.home() / "Library/Application Support/DictateMD/Models"
    preferred = app_models_root / "parakeet-v3-int8"
    if preferred.exists() and preferred.is_dir():
        return str(preferred)

    if app_models_root.exists() and app_models_root.is_dir():
        candidates = sorted(
            [entry for entry in app_models_root.iterdir() if entry.is_dir()],
            key=lambda item: item.stat().st_mtime,
            reverse=True,
        )
        for candidate in candidates:
            tokens = candidate / "tokens.txt"
            encoder = _find_prefixed_model(candidate, "encoder")
            decoder = _find_prefixed_model(candidate, "decoder")
            joiner = _find_prefixed_model(candidate, "joiner")
            if tokens.exists() and encoder and decoder and joiner:
                return str(candidate)

    expected = (
        environment.get("SHERPA_ONNX_MODEL_PATH")
        or environment.get("PARAKEET_MODEL_PATH")
        or "SHERPA_ONNX_MODEL_PATH"
    )
    raise TranscriptionFailure(
        code="model-missing",
        message="sherpa model path is not configured or does not exist",
        detail=expected,
    )


def _find_prefixed_model(dir_path: Path, prefix: str) -> str | None:
    for child in sorted(dir_path.iterdir(), key=lambda item: item.name.lower()):
        if (
            child.is_file()
            and child.suffix.lower() == ".onnx"
            and child.name.lower().startswith(prefix.lower())
        ):
            return str(child)
    return None


def _build_sherpa_args(model_path: str, audio_path: str) -> list[str]:
    model = Path(model_path).expanduser()
    if not model.exists():
        raise TranscriptionFailure(
            code="model-missing",
            message="configured sherpa model path does not exist",
            detail=model_path,
        )

    if model.is_file():
        if model.suffix.lower() != ".onnx":
            raise TranscriptionFailure(
                code="model-missing",
                message="single-file sherpa model must be .onnx",
                detail=model_path,
            )
        return [f"--nemo-ctc-model={model}", audio_path]

    tokens = model / "tokens.txt"
    encoder = _find_prefixed_model(model, "encoder")
    decoder = _find_prefixed_model(model, "decoder")
    joiner = _find_prefixed_model(model, "joiner")
    if tokens.exists() and encoder and decoder and joiner:
        return [
            f"--tokens={tokens}",
            f"--encoder={encoder}",
            f"--decoder={decoder}",
            f"--joiner={joiner}",
            audio_path,
        ]

    if tokens.exists():
        for child in sorted(model.iterdir(), key=lambda item: item.name.lower()):
            if child.is_file() and child.suffix.lower() == ".onnx":
                return [f"--tokens={tokens}", f"--nemo-ctc-model={child}", audio_path]

    raise TranscriptionFailure(
        code="model-missing",
        message="unable to derive sherpa model args from configured model path",
        detail=model_path,
    )


def transcribe_audio(
    audio_path: str,
    engine: str = "sherpa",
    timeout_seconds: int = 60,
    environment: dict[str, str] | None = None,
) -> TranscriptionResult:
    env = dict(os.environ if environment is None else environment)
    normalized_engine = engine.strip().lower()
    audio = Path(audio_path).expanduser()
    if not audio.exists() or not audio.is_file():
        raise TranscriptionFailure(
            code="audio-invalid",
            message="audio file does not exist or is not a file",
            detail=audio_path,
        )

    started = time.perf_counter()
    if normalized_engine == "whisperkit":
        executable = _resolve_executable(env.get("WHISPERKIT_CLI_PATH"), ["whisperkit-cli"])
        if not executable:
            raise TranscriptionFailure(
                code="cli-missing",
                message="whisperkit CLI not found",
                detail="configure WHISPERKIT_CLI_PATH or install whisperkit-cli",
            )
        model = (env.get("WHISPERKIT_MODEL") or "").strip() or "large-v3"
        args = ["transcribe", "--model", model, "--audio-path", str(audio)]
        exit_code, stdout, stderr, duration_ms = _run_subprocess(
            executable=executable,
            args=args,
            timeout_seconds=timeout_seconds,
            env=env,
        )
    elif normalized_engine == "sherpa":
        app_runtime_bin = Path.home() / "Library/Application Support/DictateMD/SherpaRuntime/bin"
        executable = _resolve_executable(
            env.get("SHERPA_ONNX_CLI_PATH") or env.get("PARAKEET_CLI_PATH"),
            [
                str(app_runtime_bin / "sherpa-onnx-offline"),
                str(app_runtime_bin / "sherpa-onnx"),
                str(app_runtime_bin / "sherpa-onnx-offline-cli"),
                "sherpa-onnx-offline",
                "sherpa-onnx",
                "sherpa-onnx-offline-cli",
            ],
        )
        if not executable:
            raise TranscriptionFailure(
                code="cli-missing",
                message="sherpa CLI not found",
                detail="configure SHERPA_ONNX_CLI_PATH or install sherpa-onnx binaries",
            )
        model_path = _resolve_model_path(env)
        args = _build_sherpa_args(model_path=model_path, audio_path=str(audio))
        exit_code, stdout, stderr, duration_ms = _run_subprocess(
            executable=executable,
            args=args,
            timeout_seconds=timeout_seconds,
            env=env,
        )
    else:
        raise TranscriptionFailure(
            code="runtime-failure",
            message="unsupported transcription engine",
            detail=f"supported engines: whisperkit, sherpa; got '{engine}'",
        )

    if exit_code != 0:
        detail = _bounded_detail(stderr or stdout or f"exit code {exit_code}")
        if "not found" in detail.lower():
            code = "cli-missing"
        elif "no such file" in detail.lower():
            code = "model-missing"
        else:
            code = "runtime-failure"
        raise TranscriptionFailure(
            code=code,
            message=f"transcription command failed with exit {exit_code}",
            detail=detail,
        )

    parsed_payload = _extract_json_payload(stdout=stdout, stderr=stderr)
    transcript = _parse_transcript(stdout=stdout, stderr=stderr)
    if not transcript:
        raise TranscriptionFailure(
            code="malformed-output",
            message="transcription CLI output was empty or invalid",
            detail=_bounded_detail(stderr or stdout or ""),
        )

    segments: list[TranscriptSegment] = []
    words: list[TranscriptWord] = []
    if normalized_engine == "sherpa" and parsed_payload is not None:
        segments, words = _build_segments_from_sherpa_payload(parsed_payload)

    elapsed_ms = int((time.perf_counter() - started) * 1000)
    return TranscriptionResult(
        engine=normalized_engine,
        audio_path=str(audio),
        transcript=transcript,
        duration_ms=max(duration_ms, elapsed_ms),
        segments=segments,
        words=words,
        has_timestamps=len(segments) > 0,
    )

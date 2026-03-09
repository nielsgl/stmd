import json
from pathlib import Path
import time
from types import SimpleNamespace

import stmd.attributed_transcript_test as cli
from stmd.attribution import AttributedSegment
from stmd.diarization import SpeakerTurn
from stmd.transcription_cli import (
    TranscriptionFailure,
    TranscriptionResult,
    TranscriptSegment,
    TranscriptWord,
)


def _sample_transcription(*, with_words: bool) -> TranscriptionResult:
    segments = [
        TranscriptSegment(
            id=0,
            start=0.0,
            end=1.0,
            duration=1.0,
            text="hello world",
            source="sherpa",
            confidence=None,
        )
    ]
    words = (
        [
            TranscriptWord(id=0, start=0.0, end=0.5, duration=0.5, text="hello", source="sherpa"),
            TranscriptWord(id=1, start=0.5, end=1.0, duration=0.5, text="world", source="sherpa"),
        ]
        if with_words
        else []
    )
    return TranscriptionResult(
        engine="sherpa",
        audio_path="/tmp/input.wav",
        transcript="hello world",
        duration_ms=12,
        segments=segments,
        words=words,
        has_timestamps=True,
    )


def _sample_diarization() -> tuple[SimpleNamespace, object]:
    return (
        SimpleNamespace(model_id="pyannote/test", speaker_count=1, duration_ms=7),
        object(),
    )


def _sample_turns() -> list[SpeakerTurn]:
    return [SpeakerTurn(id=0, start=0.0, end=1.2, duration=1.2, speaker="SPEAKER_00", source="pyannote")]


def _sample_attributed() -> list[AttributedSegment]:
    return [
        AttributedSegment(
            id=0,
            start=0.0,
            end=1.0,
            duration=1.0,
            text="hello world",
            speaker="SPEAKER_00",
            score=0.95,
            overlap_ratio=0.95,
            boundary_gap_ms=20,
            candidates=[],
            smoothed=False,
        )
    ]


def test_cli_help_includes_attribution_and_progress_flags() -> None:
    help_text = cli._build_parser().format_help()
    assert "--attribution-mode" in help_text
    assert "--progress" in help_text
    assert "--word-mode-strict" in help_text
    assert "--device" in help_text
    assert "--benchmark-devices" in help_text


def test_segment_mode_emits_schema_and_timings(
    monkeypatch, tmp_path, capsys
) -> None:
    monkeypatch.setattr(cli, "transcribe_audio", lambda **_: _sample_transcription(with_words=True))
    monkeypatch.setattr(cli, "run_diarization", lambda **_: _sample_diarization())
    monkeypatch.setattr(cli, "extract_speaker_turns", lambda *_args, **_kwargs: _sample_turns())
    monkeypatch.setattr(cli, "attribute_transcript_segments", lambda **_: _sample_attributed())

    rc = cli.run(
        [
            "--audio",
            str(tmp_path / "input.wav"),
            "--out-dir",
            str(tmp_path),
            "--json",
            "--progress",
            "off",
        ]
    )
    out = capsys.readouterr()
    payload = json.loads(out.out.strip())

    assert rc == 0
    assert payload["schema_version"] == "1.2.0"
    assert payload["requested_attribution_mode"] == "segment"
    assert payload["attribution_mode"] == "segment"
    assert payload["fallback_applied"] is False
    assert payload["device_requested"] == "auto"
    assert payload["device_effective"] == "auto"
    assert set(payload["stage_timings_ms"].keys()) == {
        "transcription",
        "diarization",
        "attribution",
        "render",
        "total",
    }


def test_word_mode_strict_returns_timestamps_missing_when_prereqs_absent(
    monkeypatch, tmp_path, capsys
) -> None:
    monkeypatch.setattr(cli, "transcribe_audio", lambda **_: _sample_transcription(with_words=False))

    rc = cli.run(
        [
            "--audio",
            str(tmp_path / "input.wav"),
            "--out-dir",
            str(tmp_path),
            "--json",
            "--attribution-mode",
            "word",
            "--word-mode-strict",
            "--progress",
            "off",
        ]
    )
    out = capsys.readouterr()
    payload = json.loads(out.out.strip())

    assert rc == 1
    assert payload["code"] == "timestamps-missing"
    assert payload["requested_attribution_mode"] == "word"
    assert payload["attribution_mode"] == "word"
    assert payload["fallback_applied"] is False
    assert payload["fallback_reason"] == ""


def test_word_mode_non_strict_falls_back_with_explicit_markers(
    monkeypatch, tmp_path, capsys
) -> None:
    flags = {"segment_called": False}

    monkeypatch.setattr(cli, "transcribe_audio", lambda **_: _sample_transcription(with_words=False))
    monkeypatch.setattr(cli, "run_diarization", lambda **_: _sample_diarization())
    monkeypatch.setattr(cli, "extract_speaker_turns", lambda *_args, **_kwargs: _sample_turns())

    def _segment_attr(**_kwargs):
        flags["segment_called"] = True
        return _sample_attributed()

    monkeypatch.setattr(cli, "attribute_transcript_segments", _segment_attr)

    rc = cli.run(
        [
            "--audio",
            str(tmp_path / "input.wav"),
            "--out-dir",
            str(tmp_path),
            "--json",
            "--attribution-mode",
            "word",
            "--progress",
            "off",
        ]
    )
    out = capsys.readouterr()
    payload = json.loads(out.out.strip())

    assert rc == 0
    assert flags["segment_called"] is True
    assert payload["requested_attribution_mode"] == "word"
    assert payload["attribution_mode"] == "segment"
    assert payload["fallback_applied"] is True
    assert payload["fallback_reason"] == "word-prerequisites-missing"


def test_progress_plain_emits_stage_lines_to_stderr_only(
    monkeypatch, tmp_path, capsys
) -> None:
    monkeypatch.setattr(cli, "transcribe_audio", lambda **_: _sample_transcription(with_words=True))
    monkeypatch.setattr(cli, "run_diarization", lambda **_: _sample_diarization())
    monkeypatch.setattr(cli, "extract_speaker_turns", lambda *_args, **_kwargs: _sample_turns())
    monkeypatch.setattr(cli, "attribute_transcript_segments", lambda **_: _sample_attributed())

    rc = cli.run(
        [
            "--audio",
            str(tmp_path / "input.wav"),
            "--out-dir",
            str(tmp_path),
            "--json",
            "--progress",
            "plain",
        ]
    )
    out = capsys.readouterr()

    assert rc == 0
    assert "[progress] stage=transcription status=start percent=0" in out.err
    assert "[progress] stage=transcription status=done" in out.err
    assert "percent=25" in out.err
    assert out.out.strip().startswith("{")


def test_progress_off_suppresses_progress_output(
    monkeypatch, tmp_path, capsys
) -> None:
    monkeypatch.setattr(cli, "transcribe_audio", lambda **_: _sample_transcription(with_words=True))
    monkeypatch.setattr(cli, "run_diarization", lambda **_: _sample_diarization())
    monkeypatch.setattr(cli, "extract_speaker_turns", lambda *_args, **_kwargs: _sample_turns())
    monkeypatch.setattr(cli, "attribute_transcript_segments", lambda **_: _sample_attributed())

    rc = cli.run(
        [
            "--audio",
            str(tmp_path / "input.wav"),
            "--out-dir",
            str(tmp_path),
            "--json",
            "--progress",
            "off",
        ]
    )
    out = capsys.readouterr()

    assert rc == 0
    assert out.err.strip() == ""


def test_progress_auto_uses_rich_mode_on_tty(monkeypatch, capsys) -> None:
    import io

    class _TTY(io.StringIO):
        def isatty(self):
            return True

    monkeypatch.setattr(cli.sys, "stderr", _TTY())
    reporter = cli.ProgressReporter("auto")
    assert reporter._effective == "rich"
    reporter.stage_start("transcription")
    reporter.stage_end("transcription", 10)
    reporter.finalize()
    out = capsys.readouterr()
    assert out.out == ""


def test_error_payload_contains_partial_stage_timings(
    monkeypatch, tmp_path, capsys
) -> None:
    def _raise_failure(**_kwargs):
        time.sleep(0.01)
        raise TranscriptionFailure(code="runtime-failure", message="boom", detail="fail")

    monkeypatch.setattr(cli, "transcribe_audio", _raise_failure)

    rc = cli.run(
        [
            "--audio",
            str(tmp_path / "input.wav"),
            "--out-dir",
            str(tmp_path),
            "--json",
            "--progress",
            "off",
        ]
    )
    out = capsys.readouterr()
    payload = json.loads(out.out.strip())

    assert rc == 1
    assert payload["code"] == "runtime-failure"
    assert payload["requested_attribution_mode"] == "segment"
    assert payload["device_requested"] == "auto"
    assert "stage_timings_ms" in payload
    assert payload["stage_timings_ms"]["transcription"] > 0
    assert set(payload["stage_timings_ms"].keys()) == {
        "transcription",
        "diarization",
        "attribution",
        "render",
        "total",
    }


def test_device_flag_is_forwarded_to_diarization(monkeypatch, tmp_path, capsys) -> None:
    captured: dict[str, object] = {}

    def _run_diarization(**kwargs):
        captured.update(kwargs)
        return (
            SimpleNamespace(
                model_id="pyannote/test",
                speaker_count=1,
                duration_ms=7,
                device_effective="cpu",
                fallback_applied=False,
                fallback_reason="",
            ),
            object(),
        )

    monkeypatch.setattr(cli, "transcribe_audio", lambda **_: _sample_transcription(with_words=True))
    monkeypatch.setattr(cli, "run_diarization", _run_diarization)
    monkeypatch.setattr(cli, "extract_speaker_turns", lambda *_args, **_kwargs: _sample_turns())
    monkeypatch.setattr(cli, "attribute_transcript_segments", lambda **_: _sample_attributed())

    rc = cli.run(
        [
            "--audio",
            str(tmp_path / "input.wav"),
            "--out-dir",
            str(tmp_path),
            "--json",
            "--progress",
            "off",
            "--device",
            "cpu",
        ]
    )
    out = capsys.readouterr()
    payload = json.loads(out.out.strip())

    assert rc == 0
    assert captured["requested_device"] == "cpu"
    assert payload["device_requested"] == "cpu"
    assert payload["device_effective"] == "cpu"


def test_benchmark_devices_writes_schema_artifact(monkeypatch, tmp_path, capsys) -> None:
    def _run_diarization(**kwargs):
        requested_device = kwargs.get("requested_device", "auto")
        return (
            SimpleNamespace(
                model_id="pyannote/test",
                speaker_count=1,
                duration_ms=7,
                device_effective=requested_device,
                fallback_applied=requested_device == "mps",
                fallback_reason="mps-runtime-failure"
                if requested_device == "mps"
                else "",
            ),
            object(),
        )

    monkeypatch.setattr(cli, "transcribe_audio", lambda **_: _sample_transcription(with_words=True))
    monkeypatch.setattr(cli, "run_diarization", _run_diarization)
    monkeypatch.setattr(cli, "extract_speaker_turns", lambda *_args, **_kwargs: _sample_turns())
    monkeypatch.setattr(cli, "attribute_transcript_segments", lambda **_: _sample_attributed())

    rc = cli.run(
        [
            "--audio",
            str(tmp_path / "input.wav"),
            "--out-dir",
            str(tmp_path),
            "--json",
            "--progress",
            "off",
            "--benchmark-devices",
            "cpu,mps",
        ]
    )
    out = capsys.readouterr()
    payload = json.loads(out.out.strip())

    assert rc == 0
    assert "benchmark_path" in payload
    benchmark_payload = json.loads(
        Path(payload["benchmark_path"]).read_text(encoding="utf-8")
    )
    assert benchmark_payload["schema_version"] == "1.0.0"
    assert len(benchmark_payload["runs"]) == 2
    assert benchmark_payload["runs"][0]["device_requested"] == "cpu"
    assert benchmark_payload["runs"][1]["device_requested"] == "mps"
    assert "summary" in benchmark_payload

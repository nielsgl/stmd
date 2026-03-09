import hashlib
import json
from pathlib import Path
import wave

import stmd.speaker_map_apply as map_apply_cli
import stmd.speaker_map_init as map_init_cli
import stmd.speaker_snippets as snippets_cli


def _write_silence_wav(path: Path, *, seconds: float = 3.0, sample_rate: int = 16_000) -> None:
    frame_count = int(seconds * sample_rate)
    with wave.open(str(path), "wb") as wav_out:
        wav_out.setnchannels(1)
        wav_out.setsampwidth(2)
        wav_out.setframerate(sample_rate)
        wav_out.writeframes(b"\x00\x00" * frame_count)


def _sample_attributed_payload() -> dict[str, object]:
    return {
        "ok": True,
        "schema_version": "1.2.0",
        "audio_path": "/tmp/sample.wav",
        "segments": [
            {
                "id": 0,
                "start": 0.0,
                "end": 0.8,
                "duration": 0.8,
                "text": "hello",
                "speaker": "SPEAKER_01",
                "score": 0.8,
                "overlap_ratio": 0.8,
                "boundary_gap_ms": 40,
                "smoothed": False,
                "candidates": [],
            },
            {
                "id": 1,
                "start": 1.0,
                "end": 2.2,
                "duration": 1.2,
                "text": "world",
                "speaker": "SPEAKER_00",
                "score": 0.9,
                "overlap_ratio": 0.9,
                "boundary_gap_ms": 20,
                "smoothed": False,
                "candidates": [],
            },
            {
                "id": 2,
                "start": 2.3,
                "end": 2.8,
                "duration": 0.5,
                "text": "again",
                "speaker": "SPEAKER_00",
                "score": 0.6,
                "overlap_ratio": 0.6,
                "boundary_gap_ms": 15,
                "smoothed": False,
                "candidates": [],
            },
        ],
    }


def test_help_texts_include_expected_flags() -> None:
    assert "--input" in map_init_cli._build_parser().format_help()
    assert "--max-snippets-per-speaker" in snippets_cli._build_parser().format_help()
    assert "--map" in map_apply_cli._build_parser().format_help()


def test_speaker_map_init_scaffolds_deterministic_order(tmp_path, capsys) -> None:
    attributed_path = tmp_path / "meeting.attributed.json"
    map_path = tmp_path / "speaker-map.json"
    attributed_path.write_text(json.dumps(_sample_attributed_payload()), encoding="utf-8")

    rc = map_init_cli.run([
        "--input",
        str(attributed_path),
        "--out",
        str(map_path),
        "--json",
    ])
    out = capsys.readouterr()
    payload = json.loads(out.out.strip())
    speaker_map = json.loads(map_path.read_text(encoding="utf-8"))

    assert rc == 0
    assert payload["ok"] is True
    assert speaker_map["schema_version"] == "1.0.0"
    assert [row["speaker_id"] for row in speaker_map["mappings"]] == ["SPEAKER_01", "SPEAKER_00"]


def test_speaker_map_apply_writes_named_artifacts_and_preserves_input(tmp_path, capsys) -> None:
    attributed_path = tmp_path / "meeting.attributed.json"
    map_path = tmp_path / "speaker-map.json"
    out_dir = tmp_path / "out"

    attributed_payload = _sample_attributed_payload()
    original_bytes = json.dumps(attributed_payload, sort_keys=True).encode("utf-8")
    original_checksum = hashlib.sha256(original_bytes).hexdigest()
    attributed_path.write_text(json.dumps(attributed_payload), encoding="utf-8")

    map_payload = {
        "schema_version": "1.0.0",
        "source_artifact": str(attributed_path),
        "mappings": [
            {"speaker_id": "SPEAKER_00", "display_name": "Alex", "notes": "host"},
            {"speaker_id": "SPEAKER_01", "display_name": "", "notes": ""},
        ],
    }
    map_path.write_text(json.dumps(map_payload), encoding="utf-8")

    rc = map_apply_cli.run([
        "--input",
        str(attributed_path),
        "--map",
        str(map_path),
        "--out-dir",
        str(out_dir),
        "--json",
    ])
    out = capsys.readouterr()
    payload = json.loads(out.out.strip())

    named_json = Path(payload["json_path"])
    named_txt = Path(payload["txt_path"])
    named_srt = Path(payload["srt_path"])
    named_payload = json.loads(named_json.read_text(encoding="utf-8"))

    assert rc == 0
    assert named_json.name == "meeting.named.json"
    assert named_txt.name == "meeting.named.txt"
    assert named_srt.name == "meeting.named.srt"
    assert named_payload["mapped_ratio"] == 0.5
    assert named_payload["unmapped_speakers"] == ["SPEAKER_01"]
    assert named_payload["segments"][1]["speaker"] == "Alex"
    assert named_payload["segments"][0]["speaker"] == "SPEAKER_01"

    current_payload = json.loads(attributed_path.read_text(encoding="utf-8"))
    current_checksum = hashlib.sha256(
        json.dumps(current_payload, sort_keys=True).encode("utf-8")
    ).hexdigest()
    assert current_checksum == original_checksum


def test_speaker_map_apply_flags_duplicate_display_name(tmp_path, capsys) -> None:
    attributed_path = tmp_path / "meeting.attributed.json"
    map_path = tmp_path / "speaker-map.json"
    out_dir = tmp_path / "out"

    attributed_path.write_text(json.dumps(_sample_attributed_payload()), encoding="utf-8")
    map_path.write_text(
        json.dumps(
            {
                "schema_version": "1.0.0",
                "source_artifact": str(attributed_path),
                "mappings": [
                    {"speaker_id": "SPEAKER_00", "display_name": "Morgan", "notes": ""},
                    {"speaker_id": "SPEAKER_01", "display_name": "Morgan", "notes": ""},
                ],
            }
        ),
        encoding="utf-8",
    )

    rc = map_apply_cli.run([
        "--input",
        str(attributed_path),
        "--map",
        str(map_path),
        "--out-dir",
        str(out_dir),
        "--json",
    ])
    out = capsys.readouterr()
    payload = json.loads(out.out.strip())

    assert rc == 0
    assert any("duplicate-display-name" in warning for warning in payload["warnings"])


def test_speaker_map_apply_rejects_mismatched_source_artifact(tmp_path, capsys) -> None:
    attributed_path = tmp_path / "meeting.attributed.json"
    map_path = tmp_path / "speaker-map.json"
    out_dir = tmp_path / "out"

    attributed_path.write_text(json.dumps(_sample_attributed_payload()), encoding="utf-8")
    map_path.write_text(
        json.dumps(
            {
                "schema_version": "1.0.0",
                "source_artifact": str(tmp_path / "other.attributed.json"),
                "mappings": [
                    {"speaker_id": "SPEAKER_00", "display_name": "Alex", "notes": ""},
                ],
            }
        ),
        encoding="utf-8",
    )

    rc = map_apply_cli.run(
        [
            "--input",
            str(attributed_path),
            "--map",
            str(map_path),
            "--out-dir",
            str(out_dir),
            "--json",
        ]
    )
    out = capsys.readouterr()
    payload = json.loads(out.out.strip())

    assert rc == 1
    assert payload["code"] == "speaker-map-apply-failed"
    assert "source_artifact does not match" in payload["message"]


def test_speaker_snippets_exports_ranked_and_capped_wavs(tmp_path, capsys) -> None:
    audio_path = tmp_path / "meeting.wav"
    attributed_path = tmp_path / "meeting.attributed.json"
    out_dir = tmp_path / "snippets"

    _write_silence_wav(audio_path, seconds=3.0)
    attributed_path.write_text(json.dumps(_sample_attributed_payload()), encoding="utf-8")

    rc = snippets_cli.run([
        "--audio",
        str(audio_path),
        "--input",
        str(attributed_path),
        "--out-dir",
        str(out_dir),
        "--max-snippets-per-speaker",
        "1",
        "--json",
    ])
    out = capsys.readouterr()
    payload = json.loads(out.out.strip())

    assert rc == 0
    assert payload["snippet_count"] == 2
    first = payload["snippets"][0]
    second = payload["snippets"][1]
    assert first["speaker_id"] == "SPEAKER_00"
    assert second["speaker_id"] == "SPEAKER_01"
    assert first["rank"] == 1
    assert second["rank"] == 1
    for snippet in payload["snippets"]:
        clip_path = Path(snippet["path"])
        assert clip_path.exists()
        with wave.open(str(clip_path), "rb") as wav_in:
            assert wav_in.getnframes() > 0


def test_speaker_snippets_skips_segments_starting_past_eof(tmp_path, capsys) -> None:
    audio_path = tmp_path / "meeting.wav"
    attributed_path = tmp_path / "meeting.attributed.json"
    out_dir = tmp_path / "snippets"

    _write_silence_wav(audio_path, seconds=3.0)
    payload = _sample_attributed_payload()
    payload["segments"] = [
        {
            "id": 9,
            "start": 5.0,
            "end": 6.0,
            "duration": 1.0,
            "text": "too late",
            "speaker": "SPEAKER_00",
            "score": 0.99,
            "overlap_ratio": 0.99,
            "boundary_gap_ms": 0,
            "smoothed": False,
            "candidates": [],
        }
    ]
    attributed_path.write_text(json.dumps(payload), encoding="utf-8")

    rc = snippets_cli.run(
        [
            "--audio",
            str(audio_path),
            "--input",
            str(attributed_path),
            "--out-dir",
            str(out_dir),
            "--max-snippets-per-speaker",
            "1",
            "--json",
        ]
    )
    out = capsys.readouterr()
    result = json.loads(out.out.strip())

    assert rc == 0
    assert result["snippet_count"] == 0
    assert result["snippets"] == []

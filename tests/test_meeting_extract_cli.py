import json
from pathlib import Path

import stmd.meeting_extract as cli
import stmd.meeting_extract_core as core


def _sample_payload() -> dict[str, object]:
    return {
        "schema_version": "1.2.0",
        "audio_path": "/tmp/meeting.wav",
        "segments": [
            {
                "id": 1,
                "start": 0.0,
                "end": 4.0,
                "text": "We decided to ship WI-015 this week.",
                "speaker": "SPEAKER_00",
                "score": 0.92,
            },
            {
                "id": 2,
                "start": 4.0,
                "end": 8.0,
                "text": "Action item: Alex will update the docs and tests.",
                "speaker": "SPEAKER_01",
                "score": 0.88,
            },
            {
                "id": 3,
                "start": 8.0,
                "end": 11.0,
                "text": "Risk: model latency may increase on long meetings.",
                "speaker": "SPEAKER_00",
                "score": 0.75,
            },
            {
                "id": 4,
                "start": 11.0,
                "end": 14.0,
                "text": "Can we reduce retries to keep the flow deterministic?",
                "speaker": "SPEAKER_01",
                "score": 0.83,
            },
        ],
    }


def test_help_includes_expected_flags() -> None:
    help_text = cli._build_parser().format_help()
    assert "--input" in help_text
    assert "--out-dir" in help_text
    assert "--json" in help_text


def test_cli_happy_path_writes_schema_valid_output(tmp_path, monkeypatch, capsys) -> None:
    input_path = tmp_path / "meeting.attributed.json"
    out_dir = tmp_path / "out"
    input_path.write_text(json.dumps(_sample_payload()), encoding="utf-8")

    monkeypatch.setattr(
        core,
        "_extract_llm_candidates",
        lambda _segments: core.LLMExtractionOutcome(candidates=(), status="ok", error=""),
    )

    rc = cli.run(["--input", str(input_path), "--out-dir", str(out_dir), "--json"])
    assert rc == 0

    payload = json.loads(capsys.readouterr().out.strip())
    assert payload["ok"] is True

    meeting_path = Path(payload["meeting_path"])
    artifact = json.loads(meeting_path.read_text(encoding="utf-8"))
    assert artifact["schema_version"] == "1.0.0"
    assert set(artifact["sections"].keys()) == {
        "use_cases",
        "decisions",
        "actions",
        "questions",
        "risks",
    }


def test_all_emitted_items_include_evidence_fields(tmp_path, monkeypatch, capsys) -> None:
    input_path = tmp_path / "meeting.named.json"
    out_dir = tmp_path / "out"
    input_path.write_text(json.dumps(_sample_payload()), encoding="utf-8")

    def _fake_llm(_segments: list[core.SegmentRecord]) -> core.LLMExtractionOutcome:
        return core.LLMExtractionOutcome(
            candidates=(
            core.CandidateItem(
                section="decisions",
                text="We decided to ship WI-015 this week.",
                confidence_hint=0.8,
                evidence=(core.EvidenceClaim(segment_id=1, quote="ship WI-015"),),
            ),
            # This candidate should be suppressed by evidence gate.
            core.CandidateItem(
                section="decisions",
                text="Unsupported claim without references",
                confidence_hint=0.9,
                evidence=(),
            ),
            ),
            status="ok",
            error="",
        )

    monkeypatch.setattr(core, "_extract_llm_candidates", _fake_llm)

    rc = cli.run(["--input", str(input_path), "--out-dir", str(out_dir), "--json"])
    assert rc == 0

    payload = json.loads(capsys.readouterr().out.strip())
    artifact = json.loads(Path(payload["meeting_path"]).read_text(encoding="utf-8"))

    for section_rows in artifact["sections"].values():
        for item in section_rows:
            evidence = item["evidence"]
            assert evidence
            for entry in evidence:
                assert set(entry.keys()) == {"segment_id", "speaker", "start", "end", "quote"}

    decision_texts = [item["text"] for item in artifact["sections"]["decisions"]]
    assert "Unsupported claim without references" not in decision_texts


def test_insufficient_evidence_emits_empty_sections(tmp_path, monkeypatch, capsys) -> None:
    input_path = tmp_path / "meeting.attributed.json"
    out_dir = tmp_path / "out"
    input_path.write_text(json.dumps(_sample_payload()), encoding="utf-8")

    monkeypatch.setattr(
        core,
        "_extract_llm_candidates",
        lambda _segments: core.LLMExtractionOutcome(candidates=(), status="ok", error=""),
    )
    monkeypatch.setattr(core, "_extract_rule_candidates", lambda _segments: [])

    rc = cli.run(["--input", str(input_path), "--out-dir", str(out_dir), "--json"])
    assert rc == 0

    payload = json.loads(capsys.readouterr().out.strip())
    artifact = json.loads(Path(payload["meeting_path"]).read_text(encoding="utf-8"))
    assert artifact["status"] == "insufficient_evidence"
    assert all(rows == [] for rows in artifact["sections"].values())


def test_dedupe_and_contradiction_annotations_present(tmp_path, monkeypatch, capsys) -> None:
    input_path = tmp_path / "meeting.attributed.json"
    out_dir = tmp_path / "out"
    input_path.write_text(json.dumps(_sample_payload()), encoding="utf-8")

    def _fake_llm(_segments: list[core.SegmentRecord]) -> core.LLMExtractionOutcome:
        return core.LLMExtractionOutcome(
            candidates=(
            core.CandidateItem(
                section="decisions",
                text="We should roll out to all users.",
                confidence_hint=0.8,
                evidence=(core.EvidenceClaim(segment_id=1, quote="roll out to all users"),),
            ),
            core.CandidateItem(
                section="decisions",
                text="We should not roll out to all users.",
                confidence_hint=0.8,
                evidence=(core.EvidenceClaim(segment_id=1, quote="not roll out to all users"),),
            ),
            ),
            status="ok",
            error="",
        )

    monkeypatch.setattr(core, "_extract_llm_candidates", _fake_llm)
    monkeypatch.setattr(core, "_extract_rule_candidates", lambda _segments: [])

    rc = cli.run(["--input", str(input_path), "--out-dir", str(out_dir), "--json"])
    assert rc == 0

    payload = json.loads(capsys.readouterr().out.strip())
    artifact = json.loads(Path(payload["meeting_path"]).read_text(encoding="utf-8"))
    decisions = artifact["sections"]["decisions"]
    assert len(decisions) == 2
    assert all(item["dedupe_group"] for item in decisions)
    assert all(item["contradiction_note"] for item in decisions)


def test_output_is_deterministic_for_identical_input(tmp_path, monkeypatch, capsys) -> None:
    input_path = tmp_path / "meeting.attributed.json"
    out_a = tmp_path / "out-a"
    out_b = tmp_path / "out-b"
    input_path.write_text(json.dumps(_sample_payload()), encoding="utf-8")

    monkeypatch.setattr(
        core,
        "_extract_llm_candidates",
        lambda _segments: core.LLMExtractionOutcome(candidates=(), status="ok", error=""),
    )

    rc_first = cli.run(["--input", str(input_path), "--out-dir", str(out_a), "--json"])
    assert rc_first == 0
    first_payload = json.loads(capsys.readouterr().out.strip())

    rc_second = cli.run(["--input", str(input_path), "--out-dir", str(out_b), "--json"])
    assert rc_second == 0
    second_payload = json.loads(capsys.readouterr().out.strip())

    first_bytes = Path(first_payload["meeting_path"]).read_bytes()
    second_bytes = Path(second_payload["meeting_path"]).read_bytes()
    assert first_bytes == second_bytes


def test_llm_failure_telemetry_is_surfaced(tmp_path, monkeypatch, capsys) -> None:
    input_path = tmp_path / "meeting.attributed.json"
    out_dir = tmp_path / "out"
    input_path.write_text(json.dumps(_sample_payload()), encoding="utf-8")

    monkeypatch.setattr(
        core,
        "_extract_llm_candidates",
        lambda _segments: core.LLMExtractionOutcome(
            candidates=(),
            status="runtime-failure",
            error="determinism-seed-not-supported",
        ),
    )
    monkeypatch.setattr(core, "_extract_rule_candidates", lambda _segments: [])

    rc = cli.run(["--input", str(input_path), "--out-dir", str(out_dir), "--json"])
    assert rc == 0

    payload = json.loads(capsys.readouterr().out.strip())
    artifact = json.loads(Path(payload["meeting_path"]).read_text(encoding="utf-8"))
    assert artifact["status"] == "insufficient_evidence"
    assert artifact["meta"]["llm_status"] == "runtime-failure"
    assert artifact["meta"]["llm_error"] == "determinism-seed-not-supported"

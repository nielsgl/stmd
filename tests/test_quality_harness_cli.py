import json
from pathlib import Path

import stmd.quality_harness as cli


def _sample_attributed_payload() -> dict[str, object]:
    return {
        "schema_version": "1.2.0",
        "audio_path": "/tmp/meeting.wav",
        "segments": [
            {
                "id": 1,
                "start": 0.0,
                "end": 4.0,
                "duration": 4.0,
                "text": "We decided to ship WI-016 this week.",
                "speaker": "SPEAKER_00",
                "score": 0.91,
            },
            {
                "id": 2,
                "start": 4.0,
                "end": 8.0,
                "duration": 4.0,
                "text": "Action item: Alex will update the docs and tests.",
                "speaker": "SPEAKER_01",
                "score": 0.88,
            },
            {
                "id": 3,
                "start": 8.0,
                "end": 12.0,
                "duration": 4.0,
                "text": "Risk: model latency may increase on long meetings.",
                "speaker": "SPEAKER_00",
                "score": 0.84,
            },
        ],
    }


def _write_config(tmp_path: Path, payload_path: Path, *, include_missing: bool = False) -> Path:
    fixtures = [{"id": "fixture-a", "input": str(payload_path)}]
    if include_missing:
        fixtures.append({"id": "fixture-missing", "input": str(tmp_path / "missing.attributed.json")})

    config = {
        "schema_version": "1.0.0",
        "run_id": "wi016-test-run",
        "dataset": "test-set",
        "fixtures": fixtures,
        "thresholds": {
            "unknown_speaker_ratio": 0.50,
            "attribution_score_mean": 0.40,
            "attribution_score_p50": 0.40,
            "evidence_coverage_ratio": 0.40,
            "dedupe_collapse_rate": 0.95,
            "pipeline_success_rate": 0.50 if include_missing else 1.0,
            "p95_duration_ms": 20_000,
        },
        "reliability": {
            "long_meeting_target_seconds": 7200,
            "synthetic_expand_factor": 4,
        },
    }
    config_path = tmp_path / "quality-config.json"
    config_path.write_text(json.dumps(config, indent=2), encoding="utf-8")
    return config_path


def test_help_includes_expected_flags() -> None:
    help_text = cli._build_parser().format_help()
    assert "--config" in help_text
    assert "--out-dir" in help_text
    assert "--json" in help_text


def test_quality_harness_happy_path_writes_required_schema(tmp_path, capsys) -> None:
    input_path = tmp_path / "meeting.attributed.json"
    out_dir = tmp_path / "out"
    input_path.write_text(json.dumps(_sample_attributed_payload()), encoding="utf-8")
    config_path = _write_config(tmp_path, input_path)

    rc = cli.run(["--config", str(config_path), "--out-dir", str(out_dir), "--json"])
    assert rc == 0

    response = json.loads(capsys.readouterr().out.strip())
    assert response["ok"] is True

    quality_path = Path(response["quality_path"])
    artifact = json.loads(quality_path.read_text(encoding="utf-8"))
    assert artifact["schema_version"] == "1.0.0"
    assert artifact["run_id"] == "wi016-test-run"
    assert artifact["dataset"] == "test-set"
    assert set(artifact["metrics"].keys()) == {
        "unknown_speaker_ratio",
        "attribution_score_mean",
        "attribution_score_p50",
        "evidence_coverage_ratio",
        "dedupe_collapse_rate",
        "pipeline_success_rate",
        "p95_duration_ms",
    }
    assert isinstance(artifact["pass"], bool)
    assert isinstance(artifact["regressions"], list)


def test_threshold_violation_flips_pass_false_and_populates_regressions(tmp_path, capsys) -> None:
    input_path = tmp_path / "meeting.attributed.json"
    out_dir = tmp_path / "out"
    input_path.write_text(json.dumps(_sample_attributed_payload()), encoding="utf-8")
    config_path = _write_config(tmp_path, input_path, include_missing=True)

    config_payload = json.loads(config_path.read_text(encoding="utf-8"))
    config_payload["thresholds"]["pipeline_success_rate"] = 1.0
    config_path.write_text(json.dumps(config_payload, indent=2), encoding="utf-8")

    rc = cli.run(["--config", str(config_path), "--out-dir", str(out_dir), "--json"])
    assert rc == 0

    response = json.loads(capsys.readouterr().out.strip())
    artifact = json.loads(Path(response["quality_path"]).read_text(encoding="utf-8"))

    assert artifact["pass"] is False
    assert artifact["regressions"]
    pipeline_regressions = [row for row in artifact["regressions"] if row["metric"] == "pipeline_success_rate"]
    assert pipeline_regressions


def test_induced_failure_fixture_is_classified(tmp_path, capsys) -> None:
    input_path = tmp_path / "meeting.attributed.json"
    out_dir = tmp_path / "out"
    input_path.write_text(json.dumps(_sample_attributed_payload()), encoding="utf-8")
    config_path = _write_config(tmp_path, input_path, include_missing=True)

    rc = cli.run(["--config", str(config_path), "--out-dir", str(out_dir), "--json"])
    assert rc == 0

    response = json.loads(capsys.readouterr().out.strip())
    artifact = json.loads(Path(response["quality_path"]).read_text(encoding="utf-8"))

    missing_fixture = next(row for row in artifact["fixture_results"] if row["fixture_id"] == "fixture-missing")
    assert missing_fixture["pipeline_ok"] is False
    assert missing_fixture["error_code"] == "fixture-missing"


def test_long_meeting_reliability_synthetic_fallback_is_reported(tmp_path, capsys) -> None:
    input_path = tmp_path / "meeting.attributed.json"
    out_dir = tmp_path / "out"
    input_path.write_text(json.dumps(_sample_attributed_payload()), encoding="utf-8")
    config_path = _write_config(tmp_path, input_path)

    rc = cli.run(["--config", str(config_path), "--out-dir", str(out_dir), "--json"])
    assert rc == 0

    response = json.loads(capsys.readouterr().out.strip())
    artifact = json.loads(Path(response["quality_path"]).read_text(encoding="utf-8"))
    reliability = artifact["long_meeting_reliability"]

    assert reliability["fixtures_evaluated"] >= 1
    assert reliability["status"] == "ok"
    synthetic_rows = [row for row in reliability["fixtures"] if row["source"] == "synthetic"]
    assert synthetic_rows
    assert all(row["duration_target_met"] is True for row in synthetic_rows)
    assert all(row["effective_duration_seconds"] >= reliability["target_duration_seconds"] for row in synthetic_rows)


def test_long_meeting_status_not_ok_when_duration_target_not_met() -> None:
    summary = cli._build_long_reliability_summary(
        fixture_results=[
            {
                "fixture_id": "short-long",
                "long_meeting": True,
                "pipeline_ok": True,
                "long_source": "synthetic",
                "effective_duration_seconds": 600.0,
                "segments_count": 10,
                "speaker_count": 2,
            }
        ],
        reliability_target_seconds=7200,
    )
    assert summary["status"] == "duration-target-not-met"
    assert summary["duration_target_success_rate"] == 0.0


def test_synthetic_expand_factor_is_derived_from_target_duration(tmp_path) -> None:
    payload_path = tmp_path / "short.attributed.json"
    payload_path.write_text(json.dumps(_sample_attributed_payload()), encoding="utf-8")

    factor = cli._derive_synthetic_expand_factor(
        fixture_path=payload_path,
        target_duration_seconds=7200,
        configured_floor=2,
    )
    # base payload duration is 12s => factor must scale to at least 7200s.
    assert factor >= 600


def test_baseline_deltas_are_advisory_by_default(tmp_path, capsys) -> None:
    input_path = tmp_path / "meeting.attributed.json"
    out_dir = tmp_path / "out"
    input_path.write_text(json.dumps(_sample_attributed_payload()), encoding="utf-8")
    config_path = _write_config(tmp_path, input_path)

    baseline_path = tmp_path / "baseline.quality.json"
    baseline_path.write_text(
        json.dumps(
            {
                "schema_version": "1.0.0",
                "metrics": {
                    "unknown_speaker_ratio": 0.0,
                    "attribution_score_mean": 0.70,
                    "attribution_score_p50": 0.70,
                    "evidence_coverage_ratio": 0.70,
                    "dedupe_collapse_rate": 0.10,
                    "pipeline_success_rate": 1.0,
                    "p95_duration_ms": 1.0,
                },
            },
            indent=2,
        ),
        encoding="utf-8",
    )

    config_payload = json.loads(config_path.read_text(encoding="utf-8"))
    config_payload["baseline_path"] = str(baseline_path)
    config_path.write_text(json.dumps(config_payload, indent=2), encoding="utf-8")

    rc = cli.run(["--config", str(config_path), "--out-dir", str(out_dir), "--json"])
    assert rc == 0

    response = json.loads(capsys.readouterr().out.strip())
    artifact = json.loads(Path(response["quality_path"]).read_text(encoding="utf-8"))

    assert artifact["baseline_deltas"]
    assert artifact["advisory_regressions"]


def test_output_is_deterministic_for_identical_inputs(tmp_path, capsys) -> None:
    input_path = tmp_path / "meeting.attributed.json"
    out_a = tmp_path / "out-a"
    out_b = tmp_path / "out-b"
    input_path.write_text(json.dumps(_sample_attributed_payload()), encoding="utf-8")
    config_path = _write_config(tmp_path, input_path)

    rc_first = cli.run(["--config", str(config_path), "--out-dir", str(out_a), "--json"])
    assert rc_first == 0
    payload_first = json.loads(capsys.readouterr().out.strip())

    rc_second = cli.run(["--config", str(config_path), "--out-dir", str(out_b), "--json"])
    assert rc_second == 0
    payload_second = json.loads(capsys.readouterr().out.strip())

    artifact_first = json.loads(Path(payload_first["quality_path"]).read_text(encoding="utf-8"))
    artifact_second = json.loads(Path(payload_second["quality_path"]).read_text(encoding="utf-8"))

    p95_first = float(artifact_first["metrics"]["p95_duration_ms"])
    p95_second = float(artifact_second["metrics"]["p95_duration_ms"])
    assert abs(p95_first - p95_second) <= 500

    artifact_first["metrics"]["p95_duration_ms"] = 0
    artifact_second["metrics"]["p95_duration_ms"] = 0
    for row in artifact_first["fixture_results"]:
        row["duration_ms"] = 0
    for row in artifact_second["fixture_results"]:
        row["duration_ms"] = 0

    assert artifact_first == artifact_second

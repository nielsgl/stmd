import argparse
import json
from pathlib import Path
import statistics
import sys
import time
from typing import Any

from .meeting_extract_core import extract_meeting_payload

QUALITY_SCHEMA_VERSION = "1.0.0"
REQUIRED_METRICS = (
    "unknown_speaker_ratio",
    "attribution_score_mean",
    "attribution_score_p50",
    "evidence_coverage_ratio",
    "dedupe_collapse_rate",
    "pipeline_success_rate",
    "p95_duration_ms",
)


class QualityHarnessError(ValueError):
    pass


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="stmd-quality-harness",
        description="Run deterministic quality and reliability checks for meeting pipeline artifacts.",
    )
    parser.add_argument("--config", required=True, help="Path to quality harness config JSON.")
    parser.add_argument(
        "--out-dir", required=True, help="Directory where <run-id>.quality.json is written."
    )
    parser.add_argument("--json", action="store_true", help="Emit compact JSON response to stdout.")
    return parser


def _read_json_object(path: Path) -> dict[str, Any]:
    payload = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(payload, dict):
        raise QualityHarnessError(f"{path} must contain a JSON object")
    return payload


def _resolve_path(config_dir: Path, raw_path: str) -> Path:
    path = Path(raw_path).expanduser()
    if not path.is_absolute():
        path = (config_dir / path).resolve()
    return path


def _float_list(values: list[Any]) -> list[float]:
    output: list[float] = []
    for value in values:
        if isinstance(value, (int, float)):
            output.append(float(value))
    return output


def _safe_float(value: Any, default: float = 0.0) -> float:
    if isinstance(value, (int, float)):
        return float(value)
    return default


def _percentile(values: list[float], percentile: float) -> float:
    if not values:
        return 0.0
    ordered = sorted(values)
    if len(ordered) == 1:
        return round(ordered[0], 6)
    rank = max(0, min(len(ordered) - 1, int(round((percentile / 100.0) * (len(ordered) - 1)))))
    return round(ordered[rank], 6)


def _normalize_segment(segment: dict[str, Any], *, seg_id: int, offset: float) -> dict[str, Any]:
    start = _safe_float(segment.get("start")) + offset
    end = _safe_float(segment.get("end")) + offset
    if end < start:
        end = start
    normalized = dict(segment)
    normalized["id"] = seg_id
    normalized["start"] = round(start, 6)
    normalized["end"] = round(end, 6)
    normalized["duration"] = round(max(0.0, end - start), 6)
    return normalized


def _expand_payload_segments(payload: dict[str, Any], repeat_count: int) -> dict[str, Any]:
    if repeat_count <= 1:
        return payload

    raw_segments = payload.get("segments")
    if not isinstance(raw_segments, list) or not raw_segments:
        return payload

    segments: list[dict[str, Any]] = [item for item in raw_segments if isinstance(item, dict)]
    if not segments:
        return payload

    max_end = max(
        _safe_float(segment.get("end"), _safe_float(segment.get("start"))) for segment in segments
    )
    if max_end <= 0:
        max_end = 1.0

    expanded: list[dict[str, Any]] = []
    next_id = 0
    for repeat in range(repeat_count):
        offset = repeat * max_end
        for segment in segments:
            expanded.append(_normalize_segment(segment, seg_id=next_id, offset=offset))
            next_id += 1

    expanded_payload = dict(payload)
    expanded_payload["segments"] = expanded
    expanded_payload["metrics"] = dict(payload.get("metrics", {}))
    expanded_payload["metrics"]["segments_count"] = len(expanded)
    expanded_payload["metrics"]["synthetic_expand_factor"] = repeat_count
    return expanded_payload


def _extract_items(meeting_payload: dict[str, Any]) -> list[dict[str, Any]]:
    sections = meeting_payload.get("sections")
    if not isinstance(sections, dict):
        return []
    items: list[dict[str, Any]] = []
    for rows in sections.values():
        if isinstance(rows, list):
            for row in rows:
                if isinstance(row, dict):
                    items.append(row)
    return items


def _dedupe_key(item: dict[str, Any]) -> str:
    group = str(item.get("dedupe_group", "")).strip()
    if group:
        return f"group:{group}"
    item_id = str(item.get("id", "")).strip()
    if item_id:
        return f"id:{item_id}"
    return f"text:{str(item.get('text', '')).strip().lower()}"


def _compute_fixture_metrics(
    *, fixture_id: str, payload: dict[str, Any], meeting_payload: dict[str, Any], duration_ms: int
) -> dict[str, Any]:
    raw_segments = payload.get("segments")
    segments = (
        [item for item in raw_segments if isinstance(item, dict)]
        if isinstance(raw_segments, list)
        else []
    )
    segment_count = len(segments)

    unknown_segments = 0
    scores: list[float] = []
    for segment in segments:
        speaker = str(segment.get("speaker", "UNKNOWN")).strip().upper()
        if speaker in {"", "UNKNOWN", "UNK"}:
            unknown_segments += 1
        score = segment.get("score")
        if isinstance(score, (int, float)):
            scores.append(float(score))

    items = _extract_items(meeting_payload)
    emitted_items = len(items)
    evidence_items = 0
    dedupe_keys: set[str] = set()
    for item in items:
        evidence = item.get("evidence")
        if isinstance(evidence, list) and evidence:
            evidence_items += 1
        dedupe_keys.add(_dedupe_key(item))

    unknown_ratio = (unknown_segments / segment_count) if segment_count else 0.0
    evidence_ratio = (evidence_items / emitted_items) if emitted_items else 1.0
    dedupe_rate = ((emitted_items - len(dedupe_keys)) / emitted_items) if emitted_items else 0.0

    return {
        "fixture_id": fixture_id,
        "segments_count": segment_count,
        "unknown_segments_count": unknown_segments,
        "unknown_speaker_ratio": round(unknown_ratio, 6),
        "scores": [round(score, 6) for score in scores],
        "attribution_score_mean": round(statistics.fmean(scores), 6) if scores else 0.0,
        "attribution_score_p50": _percentile(scores, 50),
        "emitted_items": emitted_items,
        "evidence_items": evidence_items,
        "evidence_coverage_ratio": round(evidence_ratio, 6),
        "dedupe_unique_keys": len(dedupe_keys),
        "dedupe_collapse_rate": round(dedupe_rate, 6),
        "duration_ms": max(0, int(duration_ms)),
        "meeting_status": str(meeting_payload.get("status", "")),
    }


def _required_thresholds(thresholds: dict[str, Any]) -> dict[str, float]:
    missing = [metric for metric in REQUIRED_METRICS if metric not in thresholds]
    if missing:
        raise QualityHarnessError(f"thresholds missing required metrics: {', '.join(missing)}")
    normalized: dict[str, float] = {}
    for metric in REQUIRED_METRICS:
        value = thresholds.get(metric)
        if not isinstance(value, (int, float)):
            raise QualityHarnessError(f"threshold for {metric} must be numeric")
        normalized[metric] = float(value)
    return normalized


def _evaluate_thresholds(
    metrics: dict[str, float], thresholds: dict[str, float]
) -> list[dict[str, Any]]:
    regressions: list[dict[str, Any]] = []
    bounds: dict[str, tuple[str, str]] = {
        "unknown_speaker_ratio": ("max", "<="),
        "attribution_score_mean": ("min", ">="),
        "attribution_score_p50": ("min", ">="),
        "evidence_coverage_ratio": ("min", ">="),
        "dedupe_collapse_rate": ("max", "<="),
        "pipeline_success_rate": ("min", ">="),
        "p95_duration_ms": ("max", "<="),
    }
    for metric in REQUIRED_METRICS:
        threshold = thresholds[metric]
        observed = float(metrics[metric])
        bound, relation = bounds[metric]
        breach = observed > threshold if bound == "max" else observed < threshold
        if breach:
            regressions.append(
                {
                    "category": "threshold",
                    "metric": metric,
                    "observed": round(observed, 6),
                    "threshold": round(threshold, 6),
                    "comparison": relation,
                    "impact": "pass-fail",
                }
            )
    return regressions


def _baseline_advisories(
    metrics: dict[str, float], baseline_path: Path | None
) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
    if baseline_path is None or not baseline_path.exists():
        return [], []

    payload = _read_json_object(baseline_path)
    baseline_metrics_obj = payload.get("metrics")
    if not isinstance(baseline_metrics_obj, dict):
        return [], []

    deltas: list[dict[str, Any]] = []
    advisories: list[dict[str, Any]] = []
    for metric in REQUIRED_METRICS:
        baseline_value = baseline_metrics_obj.get(metric)
        if not isinstance(baseline_value, (int, float)):
            continue
        current = float(metrics[metric])
        baseline = float(baseline_value)
        delta = round(current - baseline, 6)
        direction = "neutral"
        if delta > 0:
            direction = "up"
        elif delta < 0:
            direction = "down"

        deltas.append(
            {
                "metric": metric,
                "baseline": round(baseline, 6),
                "current": round(current, 6),
                "delta": delta,
                "direction": direction,
            }
        )
        if delta != 0:
            advisories.append(
                {
                    "category": "baseline-delta",
                    "metric": metric,
                    "observed": round(current, 6),
                    "baseline": round(baseline, 6),
                    "delta": delta,
                    "impact": "advisory",
                }
            )

    return deltas, advisories


def _aggregate_metrics(results: list[dict[str, Any]]) -> dict[str, float]:
    total_segments = sum(int(item["segments_count"]) for item in results)
    unknown_segments = sum(int(item["unknown_segments_count"]) for item in results)

    scores: list[float] = []
    for item in results:
        scores.extend(_float_list(list(item["scores"])))

    total_emitted = sum(int(item["emitted_items"]) for item in results)
    total_evidence_items = sum(int(item["evidence_items"]) for item in results)
    dedupe_losses = sum(
        int(item["emitted_items"]) - int(item["dedupe_unique_keys"]) for item in results
    )

    durations = [int(item["duration_ms"]) for item in results]
    success_count = sum(1 for item in results if bool(item.get("pipeline_ok", False)))

    return {
        "unknown_speaker_ratio": round(
            (unknown_segments / total_segments) if total_segments else 0.0, 6
        ),
        "attribution_score_mean": round(statistics.fmean(scores), 6) if scores else 0.0,
        "attribution_score_p50": _percentile(scores, 50),
        "evidence_coverage_ratio": round(
            (total_evidence_items / total_emitted) if total_emitted else 1.0, 6
        ),
        "dedupe_collapse_rate": round((dedupe_losses / total_emitted) if total_emitted else 0.0, 6),
        "pipeline_success_rate": round((success_count / len(results)) if results else 0.0, 6),
        "p95_duration_ms": round(_percentile([float(value) for value in durations], 95), 6)
        if durations
        else 0.0,
    }


def _fixture_duration_seconds(payload: dict[str, Any]) -> float:
    raw_segments = payload.get("segments")
    if not isinstance(raw_segments, list) or not raw_segments:
        return 0.0
    max_end = 0.0
    for segment in raw_segments:
        if isinstance(segment, dict):
            max_end = max(
                max_end, _safe_float(segment.get("end"), _safe_float(segment.get("start")))
            )
    return round(max_end, 3)


def _build_long_reliability_summary(
    fixture_results: list[dict[str, Any]], reliability_target_seconds: int
) -> dict[str, Any]:
    entries = [row for row in fixture_results if bool(row.get("long_meeting", False))]
    if not entries:
        return {
            "target_duration_seconds": reliability_target_seconds,
            "fixtures_evaluated": 0,
            "long_fixture_ids": [],
            "status": "no-long-fixtures",
            "pipeline_success_rate": 0.0,
        }

    success_count = sum(1 for row in entries if row.get("pipeline_ok", False))
    duration_met_count = sum(
        1
        for row in entries
        if float(row.get("effective_duration_seconds", 0.0)) >= reliability_target_seconds
    )
    all_ok = success_count == len(entries)
    all_duration_met = duration_met_count == len(entries)
    if all_ok and all_duration_met:
        status = "ok"
    elif all_ok and not all_duration_met:
        status = "duration-target-not-met"
    else:
        status = "degraded"
    return {
        "target_duration_seconds": reliability_target_seconds,
        "fixtures_evaluated": len(entries),
        "long_fixture_ids": [str(row["fixture_id"]) for row in entries],
        "pipeline_success_rate": round(success_count / len(entries), 6),
        "duration_target_success_rate": round(duration_met_count / len(entries), 6),
        "status": status,
        "fixtures": [
            {
                "fixture_id": str(row["fixture_id"]),
                "source": str(row.get("long_source", "real")),
                "effective_duration_seconds": round(
                    float(row.get("effective_duration_seconds", 0.0)), 3
                ),
                "segments_count": int(row.get("segments_count", 0)),
                "speaker_count": int(row.get("speaker_count", 0)),
                "pipeline_ok": bool(row.get("pipeline_ok", False)),
                "duration_target_met": float(row.get("effective_duration_seconds", 0.0))
                >= reliability_target_seconds,
            }
            for row in entries
        ],
    }


def _fixture_speaker_count(payload: dict[str, Any]) -> int:
    speakers: set[str] = set()
    raw_segments = payload.get("segments")
    if isinstance(raw_segments, list):
        for segment in raw_segments:
            if isinstance(segment, dict):
                speaker = str(segment.get("speaker", "")).strip()
                if speaker:
                    speakers.add(speaker)
    return len(speakers)


def _coerce_fixtures(config: dict[str, Any]) -> list[dict[str, Any]]:
    raw_fixtures = config.get("fixtures")
    if not isinstance(raw_fixtures, list) or not raw_fixtures:
        raise QualityHarnessError("config requires non-empty fixtures[]")

    fixtures: list[dict[str, Any]] = []
    for row in raw_fixtures:
        if not isinstance(row, dict):
            continue
        fixture_id = str(row.get("id", "")).strip()
        input_path = str(row.get("input", "")).strip()
        if not fixture_id or not input_path:
            raise QualityHarnessError("each fixture requires id and input")
        fixture = dict(row)
        fixture["id"] = fixture_id
        fixture["input"] = input_path
        fixtures.append(fixture)

    fixtures.sort(key=lambda row: row["id"])
    return fixtures


def _derive_synthetic_expand_factor(
    *, fixture_path: Path, target_duration_seconds: int, configured_floor: int
) -> int:
    try:
        payload = _read_json_object(fixture_path)
    except Exception:
        return max(2, configured_floor)

    base_seconds = _fixture_duration_seconds(payload)
    if base_seconds <= 0:
        return max(2, configured_floor)

    # Ensure synthetic fallback reaches target duration, with a minimum floor for stress coverage.
    required = int((target_duration_seconds + base_seconds - 1) // base_seconds)
    return max(2, configured_floor, required)


def _run_quality(config_path: Path, out_dir: Path) -> dict[str, Any]:
    config = _read_json_object(config_path)
    config_dir = config_path.parent

    run_id = str(config.get("run_id", "")).strip() or str(int(time.time()))
    dataset = str(config.get("dataset", "")).strip() or "default"
    thresholds_obj = config.get("thresholds")
    if not isinstance(thresholds_obj, dict):
        raise QualityHarnessError("config requires thresholds object")
    thresholds = _required_thresholds(thresholds_obj)

    reliability_obj = config.get("reliability")
    reliability = reliability_obj if isinstance(reliability_obj, dict) else {}
    reliability_target_seconds = int(reliability.get("long_meeting_target_seconds", 7200))
    fallback_factor = int(reliability.get("synthetic_expand_factor", 240))

    fixtures = _coerce_fixtures(config)

    has_long = any(bool(row.get("long_meeting", False)) for row in fixtures)
    if not has_long and fixtures:
        synthetic_fixture = dict(fixtures[0])
        synthetic_base_path = _resolve_path(config_dir, str(synthetic_fixture["input"]))
        derived_factor = _derive_synthetic_expand_factor(
            fixture_path=synthetic_base_path,
            target_duration_seconds=reliability_target_seconds,
            configured_floor=max(2, fallback_factor),
        )
        synthetic_fixture["id"] = f"{synthetic_fixture['id']}-synthetic-long"
        synthetic_fixture["long_meeting"] = True
        synthetic_fixture["synthetic_expand_factor"] = derived_factor
        synthetic_fixture["long_source"] = "synthetic"
        fixtures.append(synthetic_fixture)

    fixture_results: list[dict[str, Any]] = []
    for fixture in fixtures:
        fixture_id = str(fixture["id"])
        input_path = _resolve_path(config_dir, str(fixture["input"]))
        long_meeting = bool(fixture.get("long_meeting", False))
        expand_factor = int(fixture.get("synthetic_expand_factor", 1))
        long_source = str(fixture.get("long_source", "real" if expand_factor <= 1 else "synthetic"))

        started = time.perf_counter()
        try:
            payload = _read_json_object(input_path)
            payload_for_run = _expand_payload_segments(payload, max(1, expand_factor))
            meeting_payload = extract_meeting_payload(
                input_path=str(input_path),
                input_payload=payload_for_run,
            )
            duration_ms = int((time.perf_counter() - started) * 1000)

            metrics = _compute_fixture_metrics(
                fixture_id=fixture_id,
                payload=payload_for_run,
                meeting_payload=meeting_payload,
                duration_ms=duration_ms,
            )
            metrics["pipeline_ok"] = True
            metrics["error_code"] = ""
            metrics["long_meeting"] = long_meeting
            metrics["long_source"] = long_source
            metrics["effective_duration_seconds"] = _fixture_duration_seconds(payload_for_run)
            metrics["speaker_count"] = _fixture_speaker_count(payload_for_run)
            fixture_results.append(metrics)
        except FileNotFoundError:
            duration_ms = int((time.perf_counter() - started) * 1000)
            fixture_results.append(
                {
                    "fixture_id": fixture_id,
                    "segments_count": 0,
                    "unknown_segments_count": 0,
                    "unknown_speaker_ratio": 0.0,
                    "scores": [],
                    "attribution_score_mean": 0.0,
                    "attribution_score_p50": 0.0,
                    "emitted_items": 0,
                    "evidence_items": 0,
                    "evidence_coverage_ratio": 0.0,
                    "dedupe_unique_keys": 0,
                    "dedupe_collapse_rate": 0.0,
                    "duration_ms": duration_ms,
                    "meeting_status": "fixture-missing",
                    "pipeline_ok": False,
                    "error_code": "fixture-missing",
                    "long_meeting": long_meeting,
                    "long_source": long_source,
                    "effective_duration_seconds": 0.0,
                    "speaker_count": 0,
                }
            )
        except Exception as exc:
            duration_ms = int((time.perf_counter() - started) * 1000)
            fixture_results.append(
                {
                    "fixture_id": fixture_id,
                    "segments_count": 0,
                    "unknown_segments_count": 0,
                    "unknown_speaker_ratio": 0.0,
                    "scores": [],
                    "attribution_score_mean": 0.0,
                    "attribution_score_p50": 0.0,
                    "emitted_items": 0,
                    "evidence_items": 0,
                    "evidence_coverage_ratio": 0.0,
                    "dedupe_unique_keys": 0,
                    "dedupe_collapse_rate": 0.0,
                    "duration_ms": duration_ms,
                    "meeting_status": "pipeline-failed",
                    "pipeline_ok": False,
                    "error_code": f"pipeline-failed:{exc.__class__.__name__}",
                    "long_meeting": long_meeting,
                    "long_source": long_source,
                    "effective_duration_seconds": 0.0,
                    "speaker_count": 0,
                }
            )

    metrics = _aggregate_metrics(fixture_results)
    regressions = _evaluate_thresholds(metrics, thresholds)

    baseline_path_raw = str(config.get("baseline_path", "")).strip()
    baseline_path = _resolve_path(config_dir, baseline_path_raw) if baseline_path_raw else None
    baseline_deltas, advisory_regressions = _baseline_advisories(metrics, baseline_path)

    for regression in regressions:
        impacted = [
            row["fixture_id"]
            for row in fixture_results
            if (
                regression["metric"] == "pipeline_success_rate"
                and not bool(row.get("pipeline_ok", False))
            )
        ]
        regression["impacted_fixture_ids"] = impacted

    long_meeting_summary = _build_long_reliability_summary(
        fixture_results=fixture_results,
        reliability_target_seconds=reliability_target_seconds,
    )

    quality_payload: dict[str, Any] = {
        "schema_version": QUALITY_SCHEMA_VERSION,
        "run_id": run_id,
        "dataset": dataset,
        "metrics": metrics,
        "thresholds": thresholds,
        "pass": len(regressions) == 0,
        "regressions": regressions,
        "advisory_regressions": advisory_regressions,
        "baseline_deltas": baseline_deltas,
        "long_meeting_reliability": long_meeting_summary,
        "fixture_results": fixture_results,
    }

    out_dir.mkdir(parents=True, exist_ok=True)
    quality_path = out_dir / f"{run_id}.quality.json"
    quality_path.write_text(
        json.dumps(quality_payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )

    return {
        "ok": True,
        "quality_path": str(quality_path),
        "schema_version": QUALITY_SCHEMA_VERSION,
        "pass": quality_payload["pass"],
        "regression_count": len(regressions),
        "advisory_count": len(advisory_regressions),
        "metrics": metrics,
    }


def run(argv: list[str] | None = None) -> int:
    parser = _build_parser()
    args = parser.parse_args(argv)

    try:
        config_path = Path(args.config).expanduser()
        out_dir = Path(args.out_dir).expanduser()
        response = _run_quality(config_path=config_path, out_dir=out_dir)
        if args.json:
            print(json.dumps(response, separators=(",", ":"), ensure_ascii=False))
        else:
            print(json.dumps(response, indent=2, ensure_ascii=False))
        return 0
    except Exception as exc:
        error = {
            "ok": False,
            "code": "quality-harness-failed",
            "message": "quality harness failed",
            "detail": str(exc),
        }
        if args.json:
            print(json.dumps(error, separators=(",", ":"), ensure_ascii=False))
        else:
            print(f"{error['code']}: {error['message']}", file=sys.stderr)
            if error["detail"]:
                print(error["detail"], file=sys.stderr)
        return 1


def main() -> None:
    raise SystemExit(run())


if __name__ == "__main__":
    main()

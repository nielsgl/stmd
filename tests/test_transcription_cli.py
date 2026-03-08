from stmd.transcription_cli import _build_segments_from_sherpa_payload


def test_segment_flush_uses_next_token_boundary_for_end_time() -> None:
    payload = {
        "timestamps": [0.0, 0.5, 1.0],
        "tokens": ["hello", "world.", "again"],
        "text": "hello world. again",
    }

    segments, words = _build_segments_from_sherpa_payload(payload)

    assert len(words) == 3
    assert len(segments) >= 2
    assert segments[0].start == 0.0
    assert segments[0].end == 1.0
    assert segments[0].duration == 1.0


def test_final_token_uses_payload_end_when_available() -> None:
    payload = {
        "timestamps": [0.0, 0.8, 1.2],
        "tokens": ["hello", "world.", "tail"],
        "text": "hello world. tail",
        "duration": 1.6,
    }

    segments, words = _build_segments_from_sherpa_payload(payload)

    assert len(words) == 3
    assert words[-1].end == 1.6
    assert segments[-1].end == 1.6
    assert segments[-1].duration >= 0.3


def test_final_token_uses_bounded_tail_estimate_without_payload_end() -> None:
    payload = {
        "timestamps": [0.0, 0.1, 0.2],
        "tokens": ["one", "two", "three"],
        "text": "one two three",
    }

    segments, words = _build_segments_from_sherpa_payload(payload)

    assert len(words) == 3
    assert 0.08 <= words[-1].duration <= 0.2
    assert segments[-1].duration >= 0.08

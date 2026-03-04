from stmd.attribution import AttributedSegment
from stmd.renderers import format_srt, format_txt


def _sample_segments() -> list[AttributedSegment]:
    return [
        AttributedSegment(
            id=0,
            start=0.031,
            end=1.027,
            duration=0.996,
            text="Hello there.",
            speaker="SPEAKER_00",
            score=0.91,
            overlap_ratio=0.9,
            boundary_gap_ms=12,
            candidates=[],
            smoothed=False,
        ),
        AttributedSegment(
            id=1,
            start=2.022,
            end=2.849,
            duration=0.827,
            text="General Kenobi.",
            speaker="SPEAKER_01",
            score=0.88,
            overlap_ratio=0.85,
            boundary_gap_ms=15,
            candidates=[],
            smoothed=False,
        ),
    ]


def test_format_txt() -> None:
    output = format_txt(_sample_segments())
    lines = output.strip().splitlines()
    assert lines[0].startswith("[00:00.031-00:01.027] SPEAKER_00: ")
    assert lines[1].startswith("[00:02.022-00:02.849] SPEAKER_01: ")


def test_format_srt() -> None:
    output = format_srt(_sample_segments())
    assert "1\n00:00:00,031 --> 00:00:01,027\nSPEAKER_00: Hello there." in output
    assert "2\n00:00:02,022 --> 00:00:02,849\nSPEAKER_01: General Kenobi." in output

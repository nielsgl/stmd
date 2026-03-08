from stmd.attribution import (
    attribute_transcript_segments,
    attribute_transcript_words,
    attribute_transcript_words_as_segments,
)
from stmd.diarization import SpeakerTurn
from stmd.transcription_cli import TranscriptSegment, TranscriptWord


def test_attribute_assigns_dominant_overlap() -> None:
    transcript_segments = [
        TranscriptSegment(
            id=0,
            start=0.0,
            end=2.0,
            duration=2.0,
            text="hello world",
            source="sherpa",
            confidence=None,
        ),
        TranscriptSegment(
            id=1,
            start=2.0,
            end=4.0,
            duration=2.0,
            text="second sentence",
            source="sherpa",
            confidence=None,
        ),
    ]
    speaker_turns = [
        SpeakerTurn(id=0, start=0.0, end=2.1, duration=2.1, speaker="SPEAKER_00", source="pyannote"),
        SpeakerTurn(id=1, start=2.0, end=4.1, duration=2.1, speaker="SPEAKER_01", source="pyannote"),
    ]

    attributed = attribute_transcript_segments(
        transcript_segments=transcript_segments,
        speaker_turns=speaker_turns,
        min_overlap_ratio=0.1,
        smoothing_enabled=True,
    )

    assert len(attributed) == 2
    assert attributed[0].speaker == "SPEAKER_00"
    assert attributed[1].speaker == "SPEAKER_01"


def test_attribute_marks_unknown_when_no_overlap() -> None:
    transcript_segments = [
        TranscriptSegment(
            id=0,
            start=10.0,
            end=12.0,
            duration=2.0,
            text="off timeline",
            source="sherpa",
            confidence=None,
        )
    ]
    speaker_turns = [
        SpeakerTurn(id=0, start=0.0, end=1.0, duration=1.0, speaker="SPEAKER_00", source="pyannote")
    ]

    attributed = attribute_transcript_segments(
        transcript_segments=transcript_segments,
        speaker_turns=speaker_turns,
        min_overlap_ratio=0.1,
        smoothing_enabled=True,
    )

    assert len(attributed) == 1
    assert attributed[0].speaker == "UNKNOWN"
    assert attributed[0].score == 0.0


def test_attribute_smoothing_relables_short_low_confidence_segment() -> None:
    transcript_segments = [
        TranscriptSegment(id=0, start=0.0, end=1.0, duration=1.0, text="a", source="sherpa", confidence=None),
        TranscriptSegment(id=1, start=1.0, end=1.4, duration=0.4, text="b", source="sherpa", confidence=None),
        TranscriptSegment(id=2, start=1.4, end=2.4, duration=1.0, text="c", source="sherpa", confidence=None),
    ]
    speaker_turns = [
        SpeakerTurn(id=0, start=0.0, end=1.05, duration=1.05, speaker="SPEAKER_00", source="pyannote"),
        SpeakerTurn(id=1, start=1.35, end=2.5, duration=1.15, speaker="SPEAKER_00", source="pyannote"),
    ]

    attributed = attribute_transcript_segments(
        transcript_segments=transcript_segments,
        speaker_turns=speaker_turns,
        min_overlap_ratio=0.6,
        smoothing_enabled=True,
    )

    assert attributed[1].speaker == "SPEAKER_00"
    assert attributed[1].smoothed


def test_attribute_words_assigns_expected_speaker() -> None:
    transcript_words = [
        TranscriptWord(id=0, start=0.0, end=0.5, duration=0.5, text="hello", source="sherpa"),
        TranscriptWord(id=1, start=0.5, end=1.0, duration=0.5, text="world", source="sherpa"),
    ]
    speaker_turns = [
        SpeakerTurn(id=0, start=0.0, end=1.1, duration=1.1, speaker="SPEAKER_00", source="pyannote")
    ]

    attributed = attribute_transcript_words(
        transcript_words=transcript_words,
        speaker_turns=speaker_turns,
        min_overlap_ratio=0.1,
    )

    assert len(attributed) == 2
    assert attributed[0].speaker == "SPEAKER_00"
    assert attributed[1].speaker == "SPEAKER_00"


def test_word_mode_preserves_segment_granularity() -> None:
    transcript_segments = [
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
    transcript_words = [
        TranscriptWord(id=0, start=0.0, end=0.5, duration=0.5, text="hello", source="sherpa"),
        TranscriptWord(id=1, start=0.5, end=1.0, duration=0.5, text="world", source="sherpa"),
    ]
    speaker_turns = [
        SpeakerTurn(id=0, start=0.0, end=1.1, duration=1.1, speaker="SPEAKER_00", source="pyannote")
    ]

    attributed = attribute_transcript_words_as_segments(
        transcript_segments=transcript_segments,
        transcript_words=transcript_words,
        speaker_turns=speaker_turns,
        min_overlap_ratio=0.1,
        smoothing_enabled=False,
    )

    assert len(attributed) == 1
    assert attributed[0].speaker == "SPEAKER_00"
    assert attributed[0].text == "hello world"

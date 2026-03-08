from dataclasses import dataclass
from statistics import mean, median

from .diarization import SpeakerTurn
from .transcription_cli import TranscriptSegment, TranscriptWord


@dataclass(frozen=True)
class CandidateScore:
    speaker: str
    overlap_ratio: float
    boundary_gap_ms: int
    score: float


@dataclass(frozen=True)
class AttributedSegment:
    id: int
    start: float
    end: float
    duration: float
    text: str
    speaker: str
    score: float
    overlap_ratio: float
    boundary_gap_ms: int
    candidates: list[CandidateScore]
    smoothed: bool = False


@dataclass(frozen=True)
class AttributionResult:
    audio_path: str
    engine: str
    diarization_model: str
    speaker_count: int
    segments: list[AttributedSegment]
    full_text: str
    duration_ms: int
    metrics: dict[str, float | int | str | bool]


def _collapse_micro_gaps(
    turns: list[SpeakerTurn], max_gap_seconds: float = 0.12
) -> list[SpeakerTurn]:
    if not turns:
        return []
    ordered = sorted(turns, key=lambda turn: (turn.start, turn.end, turn.id))
    merged: list[SpeakerTurn] = [ordered[0]]

    for turn in ordered[1:]:
        prev = merged[-1]
        gap = turn.start - prev.end
        if prev.speaker == turn.speaker and gap <= max_gap_seconds:
            merged[-1] = SpeakerTurn(
                id=prev.id,
                start=prev.start,
                end=max(prev.end, turn.end),
                duration=round(max(0.001, max(prev.end, turn.end) - prev.start), 3),
                speaker=prev.speaker,
                source=prev.source,
            )
            continue
        merged.append(turn)
    return merged


def _score_candidate(segment: TranscriptSegment, turn: SpeakerTurn) -> CandidateScore | None:
    overlap_sec = max(0.0, min(segment.end, turn.end) - max(segment.start, turn.start))
    if overlap_sec <= 0.0 or segment.duration <= 0.0:
        return None
    overlap_ratio = overlap_sec / segment.duration
    boundary_gap_sec = min(abs(segment.start - turn.start), abs(segment.end - turn.end))
    boundary_component = max(0.0, 1.0 - (boundary_gap_sec / 1.0))
    score = (0.85 * overlap_ratio) + (0.15 * boundary_component)
    return CandidateScore(
        speaker=turn.speaker,
        overlap_ratio=round(overlap_ratio, 6),
        boundary_gap_ms=int(round(boundary_gap_sec * 1000)),
        score=round(score, 6),
    )


def _apply_smoothing(segments: list[AttributedSegment]) -> list[AttributedSegment]:
    if len(segments) < 3:
        return segments
    output = list(segments)
    for i in range(1, len(segments) - 1):
        current = output[i]
        previous = output[i - 1]
        next_seg = output[i + 1]
        if current.duration >= 0.6:
            continue
        if previous.speaker != next_seg.speaker:
            continue
        if current.speaker != "UNKNOWN" and current.score >= 0.25:
            continue
        output[i] = AttributedSegment(
            id=current.id,
            start=current.start,
            end=current.end,
            duration=current.duration,
            text=current.text,
            speaker=previous.speaker,
            score=current.score,
            overlap_ratio=current.overlap_ratio,
            boundary_gap_ms=current.boundary_gap_ms,
            candidates=current.candidates,
            smoothed=True,
        )
    return output


def _score_word_candidate(word: TranscriptWord, turn: SpeakerTurn) -> CandidateScore | None:
    overlap_sec = max(0.0, min(word.end, turn.end) - max(word.start, turn.start))
    if overlap_sec <= 0.0 or word.duration <= 0.0:
        return None
    overlap_ratio = overlap_sec / word.duration
    boundary_gap_sec = min(abs(word.start - turn.start), abs(word.end - turn.end))
    boundary_component = max(0.0, 1.0 - (boundary_gap_sec / 1.0))
    score = (0.85 * overlap_ratio) + (0.15 * boundary_component)
    return CandidateScore(
        speaker=turn.speaker,
        overlap_ratio=round(overlap_ratio, 6),
        boundary_gap_ms=int(round(boundary_gap_sec * 1000)),
        score=round(score, 6),
    )


def _pick_best_candidate(
    candidates: list[CandidateScore], *, min_overlap_ratio: float
) -> CandidateScore | None:
    filtered = [
        candidate for candidate in candidates if candidate.overlap_ratio >= min_overlap_ratio
    ]
    if not filtered:
        return None
    filtered.sort(
        key=lambda candidate: (
            candidate.score,
            candidate.overlap_ratio,
            -candidate.boundary_gap_ms,
            candidate.speaker,
        ),
        reverse=True,
    )
    return filtered[0]


def attribute_transcript_words(
    transcript_words: list[TranscriptWord],
    speaker_turns: list[SpeakerTurn],
    *,
    min_overlap_ratio: float = 0.10,
) -> list[AttributedSegment]:
    turns = _collapse_micro_gaps(
        [turn for turn in speaker_turns if turn.duration > 0.0],
        max_gap_seconds=0.12,
    )
    words = sorted(
        [word for word in transcript_words if word.duration > 0.0 and word.text.strip()],
        key=lambda word: (word.start, word.end, word.id),
    )

    attributed: list[AttributedSegment] = []
    for index, word in enumerate(words):
        candidates: list[CandidateScore] = []
        for turn in turns:
            scored = _score_word_candidate(word, turn)
            if scored is not None:
                candidates.append(scored)

        best = _pick_best_candidate(candidates, min_overlap_ratio=min_overlap_ratio)
        if best is None:
            speaker = "UNKNOWN"
            score = 0.0
            overlap_ratio = 0.0
            boundary_gap_ms = 0
            top_candidates: list[CandidateScore] = []
        else:
            speaker = best.speaker
            score = best.score
            overlap_ratio = best.overlap_ratio
            boundary_gap_ms = best.boundary_gap_ms
            top_candidates = sorted(
                [
                    candidate
                    for candidate in candidates
                    if candidate.overlap_ratio >= min_overlap_ratio
                ],
                key=lambda candidate: (
                    candidate.score,
                    candidate.overlap_ratio,
                    -candidate.boundary_gap_ms,
                    candidate.speaker,
                ),
                reverse=True,
            )[:5]

        attributed.append(
            AttributedSegment(
                id=index,
                start=word.start,
                end=word.end,
                duration=word.duration,
                text=word.text,
                speaker=speaker,
                score=score,
                overlap_ratio=overlap_ratio,
                boundary_gap_ms=boundary_gap_ms,
                candidates=top_candidates,
                smoothed=False,
            )
        )

    return attributed


def attribute_transcript_words_as_segments(
    transcript_segments: list[TranscriptSegment],
    transcript_words: list[TranscriptWord],
    speaker_turns: list[SpeakerTurn],
    *,
    min_overlap_ratio: float = 0.10,
    smoothing_enabled: bool = False,
) -> list[AttributedSegment]:
    word_level = attribute_transcript_words(
        transcript_words=transcript_words,
        speaker_turns=speaker_turns,
        min_overlap_ratio=min_overlap_ratio,
    )
    segments = sorted(
        [
            segment
            for segment in transcript_segments
            if segment.duration > 0.0 and segment.text.strip()
        ],
        key=lambda segment: (segment.start, segment.end, segment.id),
    )

    attributed: list[AttributedSegment] = []
    for index, segment in enumerate(segments):
        overlapping_words = [
            word
            for word in word_level
            if max(0.0, min(word.end, segment.end) - max(word.start, segment.start)) > 0.0
        ]
        if not overlapping_words:
            attributed.append(
                AttributedSegment(
                    id=index,
                    start=segment.start,
                    end=segment.end,
                    duration=segment.duration,
                    text=segment.text,
                    speaker="UNKNOWN",
                    score=0.0,
                    overlap_ratio=0.0,
                    boundary_gap_ms=0,
                    candidates=[],
                    smoothed=False,
                )
            )
            continue

        aggregate: dict[str, dict[str, float | int]] = {}
        for word in overlapping_words:
            candidates = word.candidates[:3] or [
                CandidateScore(
                    speaker=word.speaker,
                    overlap_ratio=word.overlap_ratio,
                    boundary_gap_ms=word.boundary_gap_ms,
                    score=word.score,
                )
            ]
            for candidate in candidates:
                speaker = candidate.speaker
                if speaker not in aggregate:
                    aggregate[speaker] = {
                        "score_sum": 0.0,
                        "overlap_sum": 0.0,
                        "count": 0,
                        "boundary_min": candidate.boundary_gap_ms,
                    }
                stats = aggregate[speaker]
                stats["score_sum"] = float(stats["score_sum"]) + candidate.score
                stats["overlap_sum"] = float(stats["overlap_sum"]) + candidate.overlap_ratio
                stats["count"] = int(stats["count"]) + 1
                stats["boundary_min"] = min(int(stats["boundary_min"]), candidate.boundary_gap_ms)

        merged_candidates: list[CandidateScore] = []
        for speaker, stats in aggregate.items():
            count = max(1, int(stats["count"]))
            merged_candidates.append(
                CandidateScore(
                    speaker=speaker,
                    score=round(float(stats["score_sum"]) / count, 6),
                    overlap_ratio=round(float(stats["overlap_sum"]) / count, 6),
                    boundary_gap_ms=int(stats["boundary_min"]),
                )
            )

        best = _pick_best_candidate(merged_candidates, min_overlap_ratio=min_overlap_ratio)
        if best is None:
            speaker = "UNKNOWN"
            score = 0.0
            overlap_ratio = 0.0
            boundary_gap_ms = 0
            top_candidates: list[CandidateScore] = []
        else:
            speaker = best.speaker
            score = best.score
            overlap_ratio = best.overlap_ratio
            boundary_gap_ms = best.boundary_gap_ms
            top_candidates = sorted(
                [
                    candidate
                    for candidate in merged_candidates
                    if candidate.overlap_ratio >= min_overlap_ratio
                ],
                key=lambda candidate: (
                    candidate.score,
                    candidate.overlap_ratio,
                    -candidate.boundary_gap_ms,
                    candidate.speaker,
                ),
                reverse=True,
            )[:5]

        attributed.append(
            AttributedSegment(
                id=index,
                start=segment.start,
                end=segment.end,
                duration=segment.duration,
                text=segment.text,
                speaker=speaker,
                score=score,
                overlap_ratio=overlap_ratio,
                boundary_gap_ms=boundary_gap_ms,
                candidates=top_candidates,
                smoothed=False,
            )
        )

    if smoothing_enabled:
        attributed = _apply_smoothing(attributed)
    return attributed


def attribute_transcript_segments(
    transcript_segments: list[TranscriptSegment],
    speaker_turns: list[SpeakerTurn],
    *,
    min_overlap_ratio: float = 0.10,
    smoothing_enabled: bool = True,
) -> list[AttributedSegment]:
    turns = _collapse_micro_gaps(
        [turn for turn in speaker_turns if turn.duration > 0.0],
        max_gap_seconds=0.12,
    )
    segments = sorted(
        [
            segment
            for segment in transcript_segments
            if segment.duration > 0.0 and segment.text.strip()
        ],
        key=lambda segment: (segment.start, segment.end, segment.id),
    )

    attributed: list[AttributedSegment] = []
    for index, segment in enumerate(segments):
        candidates: list[CandidateScore] = []
        for turn in turns:
            scored = _score_candidate(segment, turn)
            if scored is None:
                continue
            if scored.overlap_ratio < min_overlap_ratio:
                continue
            candidates.append(scored)

        best = _pick_best_candidate(candidates, min_overlap_ratio=min_overlap_ratio)
        if best is not None:
            speaker = best.speaker
            score = best.score
            overlap_ratio = best.overlap_ratio
            boundary_gap_ms = best.boundary_gap_ms
            top_candidates = sorted(
                [
                    candidate
                    for candidate in candidates
                    if candidate.overlap_ratio >= min_overlap_ratio
                ],
                key=lambda candidate: (
                    candidate.score,
                    candidate.overlap_ratio,
                    -candidate.boundary_gap_ms,
                    candidate.speaker,
                ),
                reverse=True,
            )[:5]
        else:
            speaker = "UNKNOWN"
            score = 0.0
            overlap_ratio = 0.0
            boundary_gap_ms = 0
            top_candidates = []

        attributed.append(
            AttributedSegment(
                id=index,
                start=segment.start,
                end=segment.end,
                duration=segment.duration,
                text=segment.text,
                speaker=speaker,
                score=score,
                overlap_ratio=overlap_ratio,
                boundary_gap_ms=boundary_gap_ms,
                candidates=top_candidates,
                smoothed=False,
            )
        )

    if smoothing_enabled:
        attributed = _apply_smoothing(attributed)
    return attributed


def build_attribution_result(
    *,
    audio_path: str,
    engine: str,
    diarization_model: str,
    speaker_count: int,
    segments: list[AttributedSegment],
    duration_ms: int,
    smoothing_enabled: bool,
) -> AttributionResult:
    full_text = "\n".join(f"{segment.speaker}: {segment.text}" for segment in segments)
    unknown_count = sum(1 for segment in segments if segment.speaker == "UNKNOWN")
    scores = [segment.score for segment in segments]
    overlaps = [segment.overlap_ratio for segment in segments]
    metrics: dict[str, float | int | str | bool] = {
        "segments_count": len(segments),
        "unknown_segments_count": unknown_count,
        "unknown_ratio": round((unknown_count / len(segments)) if segments else 0.0, 6),
        "mean_score": round(mean(scores), 6) if scores else 0.0,
        "median_overlap_ratio": round(median(overlaps), 6) if overlaps else 0.0,
        "smoothing_enabled": smoothing_enabled,
    }
    return AttributionResult(
        audio_path=audio_path,
        engine=engine,
        diarization_model=diarization_model,
        speaker_count=speaker_count,
        segments=segments,
        full_text=full_text,
        duration_ms=duration_ms,
        metrics=metrics,
    )

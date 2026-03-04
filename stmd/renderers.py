from .attribution import AttributedSegment


def format_txt(segments: list[AttributedSegment]) -> str:
    lines: list[str] = []
    for segment in segments:
        start = _format_mmss_millis(segment.start)
        end = _format_mmss_millis(segment.end)
        lines.append(f"[{start}-{end}] {segment.speaker}: {segment.text}")
    return "\n".join(lines) + ("\n" if lines else "")


def format_srt(segments: list[AttributedSegment]) -> str:
    lines: list[str] = []
    for index, segment in enumerate(segments, start=1):
        lines.append(str(index))
        lines.append(
            f"{_format_srt_timestamp(segment.start)} --> {_format_srt_timestamp(segment.end)}"
        )
        lines.append(f"{segment.speaker}: {segment.text}")
        lines.append("")
    return "\n".join(lines)


def _format_mmss_millis(value: float) -> str:
    total_ms = int(round(max(0.0, value) * 1000))
    minutes = total_ms // 60000
    seconds = (total_ms % 60000) // 1000
    millis = total_ms % 1000
    return f"{minutes:02d}:{seconds:02d}.{millis:03d}"


def _format_srt_timestamp(value: float) -> str:
    total_ms = int(round(max(0.0, value) * 1000))
    hours = total_ms // 3_600_000
    minutes = (total_ms % 3_600_000) // 60_000
    seconds = (total_ms % 60_000) // 1000
    millis = total_ms % 1000
    return f"{hours:02d}:{minutes:02d}:{seconds:02d},{millis:03d}"

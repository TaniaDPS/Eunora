"""Deterministic interval planning in a single local date and IANA zone."""

from dataclasses import dataclass
from datetime import time
from typing import Literal
from uuid import UUID


def ticks(value: time) -> int:
    return ((value.hour * 60 + value.minute) * 60 + value.second) * 1_000_000 + value.microsecond


def local_time(value: int) -> time:
    seconds, microseconds = divmod(value, 1_000_000)
    minutes, second = divmod(seconds, 60)
    hour, minute = divmod(minutes, 60)
    return time(hour, minute, second, microseconds)


@dataclass(frozen=True)
class Interval:
    kind: Literal["agenda_item", "habit"]
    id: UUID
    start: int
    end: int


def overlaps(first: Interval, second: Interval) -> bool:
    # Half-open intervals: adjacent endpoints are available.
    return first.start < second.end and second.start < first.end


def conflicts(intervals: list[Interval]) -> list[tuple[Interval, Interval]]:
    ordered = sorted(intervals, key=lambda i: (i.start, i.end, i.kind, i.id))
    return [
        (first, second)
        for index, first in enumerate(ordered)
        for second in ordered[index + 1 :]
        if overlaps(first, second)
    ]


def first_fit(start: int, end: int, duration: int, occupied: list[Interval]) -> int | None:
    candidate = start
    for block in sorted(occupied, key=lambda i: (i.start, i.end, i.kind, i.id)):
        if block.end <= candidate:
            continue
        if candidate + duration <= block.start:
            break
        candidate = max(candidate, block.end)
    return candidate if candidate + duration <= end else None


def recommend(
    movable: list[Interval],
    fixed: list[Interval],
    window_start: int,
    window_end: int,
    earliest_future: int,
    preferred: dict[UUID, int],
    step: int,
    limit: int,
) -> list[list[Interval]]:
    """Greedy first-fit; alternatives advance the first item, never silently move fixed items."""
    ordered = sorted(movable, key=lambda i: (i.start, i.id))
    alternatives: list[list[Interval]] = []
    next_start = max(window_start, earliest_future, ordered[0].start)
    while len(alternatives) < limit:
        occupied = list(fixed)
        placements: list[Interval] = []
        for index, item in enumerate(ordered):
            minimum = max(
                window_start,
                earliest_future,
                item.start,
                next_start if index == 0 else window_start,
            )
            duration = item.end - item.start
            if item.id in preferred:
                minimum = max(window_start, earliest_future)
                chosen = preferred[item.id]
                placed = Interval(item.kind, item.id, chosen, chosen + duration)
                if (
                    chosen < minimum
                    or placed.end > window_end
                    or any(overlaps(placed, block) for block in occupied)
                ):
                    break
            else:
                available = first_fit(minimum, window_end, duration, occupied)
                if available is None:
                    break
                placed = Interval(item.kind, item.id, available, available + duration)
            occupied.append(placed)
            placements.append(placed)
        if len(placements) == len(ordered):
            alternatives.append(placements)
        # An explicit choice returns one exact plan. Otherwise advance the search monotonically.
        if preferred or not placements:
            break
        next_start = placements[0].start + step
        if next_start >= window_end:
            break
    return alternatives

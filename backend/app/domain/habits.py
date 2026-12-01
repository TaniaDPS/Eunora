from enum import StrEnum


class HabitLabelKind(StrEnum):
    PRESET = "preset"
    CUSTOM_LOCAL = "custom_local"


class HabitFrequency(StrEnum):
    DAILY = "daily"
    SPECIFIC_DAYS = "specific_days"
    TIMES_PER_WEEK = "times_per_week"


class HabitFilter(StrEnum):
    ACTIVE = "active"
    INACTIVE = "inactive"
    ALL = "all"

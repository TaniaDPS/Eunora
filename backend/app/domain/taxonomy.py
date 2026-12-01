from enum import StrEnum


class ActivityCategory(StrEnum):
    """Provisional categories; this is not an approved final taxonomy."""

    STUDY = "study"
    WORK = "work"
    SOCIAL = "social"
    VIDEO = "video"
    ENTERTAINMENT = "entertainment"
    COMMUNICATION = "communication"
    WELLBEING = "wellbeing"
    REST = "rest"
    OTHER = "other"
    UNKNOWN = "unknown"


class CategoryTaxonomyVersion(StrEnum):
    PROVISIONAL_V1 = "categories-provisional-v1"


CURRENT_CATEGORY_TAXONOMY = CategoryTaxonomyVersion.PROVISIONAL_V1

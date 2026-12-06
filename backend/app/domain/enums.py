from enum import StrEnum


class ImprovementArea(StrEnum):
    FOCUS = "focus"
    WELLBEING = "wellbeing"
    REST = "rest"
    PRESENCE = "presence"
    SOCIAL_MEDIA_RELATIONSHIP = "social_media_relationship"
    SELF_RELATIONSHIP = "self_relationship"


class IntentionStatus(StrEnum):
    PLANNED = "planned"
    COMPLETED = "completed"
    CANCELLED = "cancelled"


class FocusOutcome(StrEnum):
    ACTIVE = "active"
    COMPLETED = "completed"
    ABANDONED = "abandoned"


class InterventionStatus(StrEnum):
    PENDING = "pending"
    ACCEPTED = "accepted"
    POSTPONED = "postponed"
    DISMISSED = "dismissed"
    REJECTED = "rejected"
    INTENTIONAL_USE = "intentional_use"


class FeedbackRating(StrEnum):
    USEFUL = "useful"
    NOT_USEFUL = "not_useful"
    INCORRECT = "incorrect"


class ConsentAction(StrEnum):
    GRANTED = "granted"
    REVOKED = "revoked"
    ACKNOWLEDGED = "acknowledged"


class ConsentType(StrEnum):
    PRIVACY_NOTICE = "privacy_notice"
    USAGE_METRICS_PROCESSING = "usage_metrics_processing"
    MODEL_TRAINING = "model_training"
    WELLBEING_HISTORY = "wellbeing_history"


class DetectionContextType(StrEnum):
    NONE = "none"
    INTENTION = "intention"
    FOCUS_SESSION = "focus_session"
    GENERAL_USAGE_V1 = "general_usage_v1"


class GuidingIntentionArea(StrEnum):
    SOCIAL_MEDIA = "social_media"
    FOCUS_STUDY = "focus_study"
    REST = "rest"
    ORGANIZATION_GOALS = "organization_goals"
    EMOTIONAL_WELLBEING = "emotional_wellbeing"
    OTHER = "other"


class GuidingStatementKind(StrEnum):
    PRESET = "preset"
    CUSTOM_LOCAL = "custom_local"


class SuggestionFrequency(StrEnum):
    FREQUENT = "frequent"
    BALANCED = "balanced"
    CALM = "calm"

from typing import Annotated, Self

from pydantic import Field, model_validator

from app.domain.habits import HabitLabelKind
from app.schemas.mvp import ApiSchema

type LabelKey = Annotated[
    str, Field(min_length=1, max_length=64, pattern=r"^[a-z][a-z0-9]*(?:[._-][a-z0-9]+)*$")
]


class LocalLabelConfig(ApiSchema):
    """Shared private label vocabulary; custom text stays on the device."""

    label_kind: HabitLabelKind
    label_key: LabelKey | None = None

    @model_validator(mode="after")
    def consistent_label(self) -> Self:
        if (self.label_kind == HabitLabelKind.PRESET) != (self.label_key is not None):
            raise ValueError("preset requires label_key; custom_local requires null label_key")
        return self

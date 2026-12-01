from enum import StrEnum


class MessageTrigger(StrEnum):
    START = "start"
    INTENTION_DEVIATION = "intention_deviation"
    INTERVENTION = "intervention"


TRIGGER_BITS = {
    MessageTrigger.START: 1,
    MessageTrigger.INTENTION_DEVIATION: 2,
    MessageTrigger.INTERVENTION: 4,
}

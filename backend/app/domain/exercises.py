"""Stable exercise identifiers; legacy entries keep their original durations."""

from app.schemas.mvp import ExerciseRead

_CATALOG = [
    ("breathing", "Respiración guiada", 120),
    ("meditation", "Meditación breve", 300),
    ("sensory", "Pausa sensorial", 180),
    ("mentalDump", "Descarga mental", 180),
    ("stretch", "Estiramiento suave", 180),
    ("walk", "Caminar conscientemente", 600),
    ("emotion", "Identificar mi emoción", 60),
    ("situation", "Entender la situación", 180),
    ("screenBreak", "Pausa sin pantalla", 300),
    ("environment", "Cambiar de ambiente", 300),
]

LEGACY_EXERCISES = [
    ExerciseRead(
        id="breathing-60",
        title="Pausa de respiración",
        duration_seconds=60,
        instructions=[
            "Adopta una postura cómoda.",
            "Inhala suavemente y exhala sin forzar.",
            "Vuelve a tu actividad cuando quieras.",
        ],
        disclaimer="Ejercicio voluntario de bienestar; no constituye tratamiento clínico.",
    ),
    ExerciseRead(
        id="pause-30",
        title="Pausa consciente",
        duration_seconds=30,
        instructions=[
            "Aparta la mirada de la pantalla.",
            "Observa cómo te sientes sin evaluarte.",
            "Decide conscientemente qué deseas hacer después.",
        ],
        disclaimer="Ejercicio voluntario de bienestar; no constituye tratamiento clínico.",
    ),
]

EXERCISES = LEGACY_EXERCISES + [
    ExerciseRead(
        id=identifier,
        title=title,
        duration_seconds=seconds,
        instructions=["Realiza la pausa a tu ritmo. Puedes terminarla cuando quieras."],
        disclaimer="Ejercicio voluntario de bienestar; no constituye tratamiento clínico.",
    )
    for identifier, title, seconds in _CATALOG
]
EXERCISE_IDS = frozenset(exercise.id for exercise in EXERCISES)

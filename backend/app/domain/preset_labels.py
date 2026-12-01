"""Public preset vocabulary. Personal text continues to stay on the device."""

PRESET_LABELS: dict[str, dict[str, str]] = {
    "demo.goal.projects": {"title": "Avanzar con constancia en mis proyectos", "category": "work"},
    "demo.goal.balance": {"title": "Cuidar mi energía y mi bienestar", "category": "wellbeing"},
    "demo.task.outline": {"title": "Preparar el esquema del proyecto", "kind": "work"},
    "demo.task.prototype": {"title": "Completar un primer prototipo", "kind": "study"},
    "demo.task.review": {"title": "Revisar el siguiente avance", "kind": "work"},
    "demo.task.pause": {"title": "Practicar una pausa consciente", "kind": "wellbeing"},
    "demo.task.walk": {"title": "Salir a caminar y descansar", "kind": "wellbeing"},
    "demo.task.balance": {"title": "Revisar mi balance semanal", "kind": "wellbeing"},
    "demo.habit.pause": {"title": "Pausa consciente", "category": "Bienestar"},
    "demo.habit.read": {"title": "Lectura técnica", "category": "Estudio"},
    "demo.habit.walk": {"title": "Caminar 15 min", "category": "Bienestar"},
    "demo.agenda.plan": {"title": "Planificar mi día", "kind": "personal"},
    "demo.agenda.read": {"title": "Lectura técnica", "kind": "study"},
    "demo.agenda.walk": {"title": "Caminar 15 min", "kind": "wellbeing"},
    "demo.intention.constancy": {"title": "Mantener constancia en mis proyectos sin sobrecargarme"},
}

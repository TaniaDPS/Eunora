from fastapi import APIRouter

from app.api.routes.accounts import router as accounts_router
from app.api.routes.agenda import router as agenda_router
from app.api.routes.agenda_planning import router as agenda_planning_router
from app.api.routes.analytics import router as analytics_router
from app.api.routes.catalog import router as catalog_router
from app.api.routes.exercise_executions import router as exercise_executions_router
from app.api.routes.exercises import router as exercises_router
from app.api.routes.focus import router as focus_router
from app.api.routes.goals import router as goals_router
from app.api.routes.guiding_intentions import router as guiding_intentions_router
from app.api.routes.habits import router as habits_router
from app.api.routes.health import router as health_router
from app.api.routes.intentions import router as intentions_router
from app.api.routes.interventions import router as interventions_router
from app.api.routes.personal_messages import router as personal_messages_router
from app.api.routes.preferences import router as preferences_router
from app.api.routes.privacy import router as privacy_router
from app.api.routes.profiles import router as profiles_router
from app.api.routes.sessions import router as sessions_router
from app.api.routes.summaries import router as summaries_router
from app.api.routes.support import router as support_router
from app.api.routes.usage import router as usage_router
from app.api.routes.wellbeing import router as wellbeing_router

api_router = APIRouter()
api_router.include_router(catalog_router)
api_router.include_router(accounts_router)
api_router.include_router(analytics_router)
api_router.include_router(support_router)
api_router.include_router(wellbeing_router)
api_router.include_router(exercise_executions_router)
api_router.include_router(personal_messages_router)
api_router.include_router(agenda_router)
api_router.include_router(agenda_planning_router)
api_router.include_router(health_router, tags=["health"])
api_router.include_router(habits_router)
api_router.include_router(goals_router)
api_router.include_router(sessions_router, tags=["anonymous sessions"])
api_router.include_router(profiles_router, tags=["profiles"])
api_router.include_router(intentions_router, tags=["intentions"])
api_router.include_router(guiding_intentions_router, tags=["guiding intentions"])
api_router.include_router(focus_router, tags=["focus"])
api_router.include_router(usage_router, tags=["aggregated usage"])
api_router.include_router(interventions_router, tags=["interventions"])
api_router.include_router(preferences_router, tags=["intervention preferences"])
api_router.include_router(privacy_router, tags=["privacy"])
api_router.include_router(summaries_router, tags=["summaries"])
api_router.include_router(exercises_router, tags=["exercises"])

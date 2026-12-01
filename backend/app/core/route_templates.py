from starlette.routing import Route
from starlette.types import Scope


def safe_route_template(scope: Scope) -> str:
    """Resolve the framework-matched route, never a client-supplied URL."""
    fastapi_state = scope.get("fastapi")

    if isinstance(fastapi_state, dict):
        context = fastapi_state.get("effective_route_context")
        template = getattr(context, "path_format", None)

        if isinstance(template, str) and template.startswith("/"):
            return template

    route = scope.get("route")

    if isinstance(route, Route):
        return route.path_format

    return "unmatched"

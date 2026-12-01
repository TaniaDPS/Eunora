import asyncio
import os
import socket
import sys
from pathlib import Path

import uvicorn
from starlette.responses import JSONResponse

from app.main import app


def serve(port_file: Path) -> None:
    identity = os.environ["EUNORA_RUN_ID"]

    async def runner(scope, receive, send):
        if scope["type"] == "http" and scope["path"] == "/_local/identity":
            await JSONResponse({"run": identity})(scope, receive, send)
        else:
            await app(scope, receive, send)

    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        listener.listen()
        port_file.write_text(str(listener.getsockname()[1]), encoding="ascii")
        uvicorn.Server(uvicorn.Config(runner)).run(sockets=[listener])


if __name__ == "__main__":
    if sys.platform == "win32":
        asyncio.set_event_loop_policy(asyncio.WindowsSelectorEventLoopPolicy())
    if len(sys.argv) == 2:
        serve(Path(sys.argv[1]))
    else:
        uvicorn.run(app, host="127.0.0.1", port=8000)

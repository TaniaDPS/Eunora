import functools
import json
import shutil
import subprocess
import tempfile
import threading
import time
import uuid
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.request import HTTPRedirectHandler, ProxyHandler, build_opener

from playwright.sync_api import sync_playwright


class RejectRedirects(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        fp.close()
        raise RuntimeError("Unexpected redirect from local API")


def open_probe(url, timeout):
    opener = build_opener(ProxyHandler({}), RejectRedirects())
    return opener.open(url, timeout=timeout)


def run(python, backend, env):
    root = Path(backend).parent
    assets = root / "frontend/build/web"
    if not (assets / "main.dart.js").exists():
        raise RuntimeError("Compila Flutter web antes de ejecutar la prueba")
    handler = functools.partial(SimpleHTTPRequestHandler, directory=str(assets))
    env = {**env, "EUNORA_RUN_ID": uuid.uuid4().hex}
    with (
        tempfile.TemporaryDirectory(dir=root / "frontend/.dart_tool") as runtime,
        ThreadingHTTPServer(("127.0.0.1", 5173), handler) as server,
    ):
        threading.Thread(target=server.serve_forever, daemon=True).start()
        port_file = Path(runtime) / "api-port"
        api = subprocess.Popen(
            [str(python), "-m", "scripts.serve_local", str(port_file)], cwd=backend, env=env
        )
        try:
            for _ in range(45):
                if api.poll() is not None:
                    raise RuntimeError("API exited during startup")
                if port_file.exists() and (port := port_file.read_text(encoding="ascii")).isdigit():
                    base = f"http://127.0.0.1:{port}"
                    try:
                        with open_probe(base + "/_local/identity", timeout=2) as response:
                            if json.load(response) != {"run": env["EUNORA_RUN_ID"]}:
                                raise RuntimeError("Unexpected API identity")
                        with open_probe(base + "/api/v1/ready", timeout=2) as response:
                            if json.load(response) == {"status": "ready"}:
                                break
                    except OSError:
                        pass
                time.sleep(1)
            else:
                raise RuntimeError("API readiness failed")
            with sync_playwright() as playwright:
                browser = playwright.chromium.launch(channel="msedge")
                page = browser.new_page(viewport={"width": 400, "height": 850})

                def local_route(route):
                    url = route.request.url
                    if url.startswith("http://127.0.0.1:8000/api/v1/"):
                        response = route.fetch(
                            url=base + url.removeprefix("http://127.0.0.1:8000"), max_redirects=0
                        )
                        route.fulfill(response=response)
                    elif url.startswith(("http://127.0.0.1:5173/", base + "/", "data:", "blob:")):
                        route.continue_()
                    else:
                        route.abort()

                page.route("**/*", local_route)
                page.goto("http://127.0.0.1:5173")
                ready = page.evaluate(
                    "url => fetch(url).then(r => r.json())", base + "/api/v1/ready"
                )
                if ready != {"status": "ready"}:
                    raise RuntimeError("Browser could not confirm API readiness")
                page.locator("flt-semantics-placeholder").evaluate("(node) => node.click()")
                page.get_by_text("Eunora", exact=False).first.wait_for(state="attached")
                page.wait_for_load_state("networkidle")
                page.screenshot(path=str(root / "docs/smoke-welcome.png"))
                print(page.locator("flt-semantics-host").inner_text()[:400])
                page.get_by_role("button", name="Comenzar").click()
                page.get_by_role("button", name="Continuar").wait_for()
                print("Onboarding: Comenzar -> Continuar")
                browser.close()
            subprocess.run(
                [str(python), "-m", "scripts.demo.seed_demo_account"],
                cwd=backend,
                env=env,
                check=True,
                stdout=subprocess.DEVNULL,
            )
            frontend = root / "frontend"
            with tempfile.TemporaryDirectory(dir=frontend / ".dart_tool") as temp:
                defines = Path(temp) / "defines.json"
                defines.write_text(
                    json.dumps(
                        {
                            "DEMO_ACCOUNT_PASSWORD": env["DEMO_ACCOUNT_PASSWORD"],
                            "EUNORA_API_BASE_URL": base + "/api/v1",
                            "EUNORA_RUN_ID": env["EUNORA_RUN_ID"],
                            "EUNORA_DEMO_LIVE_API": "true",
                            "EUNORA_LIVE_API": "true",
                        }
                    ),
                    encoding="utf8",
                )
                subprocess.run(
                    [
                        shutil.which("flutter") or "flutter",
                        "test",
                        "--no-pub",
                        "--reporter",
                        "expanded",
                        "--dart-define-from-file",
                        str(defines),
                        "test/integration",
                    ],
                    cwd=frontend,
                    check=True,
                )
        finally:
            api.terminate()
            api.wait(timeout=15)
            server.shutdown()

import io
import unittest
from email.message import Message
from unittest.mock import patch
from urllib.request import HTTPHandler
from urllib.response import addinfourl

import browser_smoke


class Probe(unittest.TestCase):
    def request(self, path, handler):
        url = "http://127.0.0.1:32123" + path
        with (
            patch.dict("os.environ", {"http_proxy": "http://proxy.invalid:9999"}, clear=True),
            patch("urllib.request.proxy_bypass", return_value=False),
            patch("urllib.request._opener", None),
            patch.object(HTTPHandler, "http_open", handler),
            patch("socket.socket.connect", side_effect=AssertionError("Unexpected socket")),
        ):
            with browser_smoke.open_probe(url, timeout=2) as response:
                return response.read()

    def test_environment_proxy_is_bypassed(self):
        def direct(handler, request):
            self.assertEqual(request.host, "127.0.0.1:32123")
            result = addinfourl(io.BytesIO(b"local"), Message(), request.full_url, 200)
            result.msg = "OK"
            return result

        for path in ("/_local/identity", "/api/v1/ready"):
            with self.subTest(path=path):
                self.assertEqual(self.request(path, direct), b"local")

    def test_redirect_stops_before_followup(self):
        for path in ("/_local/identity", "/api/v1/ready"):
            calls = []

            def redirect(handler, request, calls=calls):
                calls.append(request.full_url)
                self.assertEqual(len(calls), 1)
                headers = Message()
                headers["Location"] = "http://foreign.invalid/next"
                result = addinfourl(io.BytesIO(), headers, request.full_url, 302)
                result.msg = "Found"
                return result

            with self.subTest(path=path), self.assertRaisesRegex(RuntimeError, "redirect"):
                self.request(path, redirect)


if __name__ == "__main__":
    unittest.main()

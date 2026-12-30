"""PragueAfterDark local server, with saved progression.

Usage: python server.py [port]

Answers the game in place of the official servers (responses.py) and keeps
progress in a database (profiles.py).
Our own routes, for the mod and for testing:
    GET  /local/profile
    POST /local/match   {"id": "...", "seconds": 600, "kills": 3}
"""
import json
import re
import socket
import ssl
import sys
import threading
import time
import traceback
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import certificate
import qos
from profiles import Profiles
from responses import PLAYER, QOS_PORT, respond

FOLDER = Path(__file__).resolve().parent
MAX_LOG = 20 * 1024 * 1024
SECRETS = {"authorization", "cookie"}
SECRET_VALUES = re.compile(
    r"""((?:password|passwd|pwd|ticket|token|e?mail|account|phone)\w*["']?\s*[=:]\s*["']?)[^"'&,}\s]+""", re.I)


def hide_secrets(text):
    return SECRET_VALUES.sub(r"\1(hidden)", text)


class Log:
    """File log. Once it passes the limit, one previous file (.1) is kept."""

    def __init__(self, path):
        self.path = Path(path)
        self.lock = threading.Lock()
        if self.path.exists() and self.path.stat().st_size > MAX_LOG:
            self.path.replace(self.path.with_name(self.path.name + ".1"))

    def __call__(self, text):
        with self.lock, open(self.path, "a", encoding="utf-8") as f:
            f.write(text + "\n")


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def route(self, path, query, body):
        profiles = self.server.profiles
        if path == "/local/profile" and self.command == "GET":
            return 200, profiles.get(PLAYER)
        if path == "/local/match" and self.command == "POST":
            # Requiring JSON keeps any random web page from adding XP through the browser.
            if self.headers.get_content_type() != "application/json":
                return 415, {"error": "use Content-Type: application/json"}
            try:
                return 200, profiles.record_match(PLAYER, json.loads(body))
            except ValueError as e:
                return 400, {"error": str(e)}
        if path.startswith("/local/"):
            return 404, {"error": "unknown route"}
        response, known = respond(path, query, profiles.get(PLAYER))
        if not known:
            self.server.log(f"NO RULE: {self.command} {path}")
        return 200, response

    def handle_request(self):
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        path, _, query = self.path.partition("?")
        try:
            status, response = self.route(path, query, body)
        except Exception:
            self.server.log(traceback.format_exc())
            status, response = 500, {"Ok": False, "Retryable": False, "Error": "internal error"}
        if isinstance(response, str):
            kind, data = "text/plain; charset=utf-8", response.encode()
        else:
            kind, data = "application/json", json.dumps(response, ensure_ascii=False).encode()
        headers = {k: "(hidden)" if k.lower() in SECRETS else v for k, v in self.headers.items()}
        self.server.log(
            f"\n=== {time.strftime('%Y-%m-%d %H:%M:%S')} {self.command} {hide_secrets(self.path)}\n"
            f"    headers: {json.dumps(headers)}\n"
            f"    body: {hide_secrets(body.decode('utf-8', 'replace'))}\n"
            f"    <- {status} {data.decode('utf-8', 'replace')}")
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)

    do_GET = do_HEAD = do_POST = do_PUT = do_PATCH = do_DELETE = handle_request

    def log_message(self, *_):
        pass


class Server(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = False  # on Windows, True would let two servers share the port

    def __init__(self, port, data_folder):
        data_folder = Path(data_folder)
        data_folder.mkdir(parents=True, exist_ok=True)
        self.log = Log(data_folder / "requests.log")
        self.profiles = Profiles(data_folder / "progress.db")
        self.tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        self.tls.load_cert_chain(*certificate.ensure(data_folder))
        super().__init__(("127.0.0.1", port), Handler)

    def finish_request(self, request, client_address):
        """Accept HTTP and HTTPS on the same port: a TLS connection starts with byte 0x16."""
        try:
            if request.recv(1, socket.MSG_PEEK) != b"\x16":
                return super().finish_request(request, client_address)
            try:
                secure = self.tls.wrap_socket(request, server_side=True)
            except OSError as e:
                return self.log(f"HTTPS refused: {e}")
            with secure:
                super().finish_request(secure, client_address)
        except ConnectionError:
            pass  # the game closed the connection


def main():
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8080
    server = Server(port, FOLDER / "data")
    qos.start(QOS_PORT, server.log)
    print(f"Server running at http://127.0.0.1:{port} (Ctrl+C to stop)", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()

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
import sys
import tempfile
import threading
import time
import traceback
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import push
import qos
from profiles import level_table, Profiles
from responses import character_update, last_character, PLAYER, QOS_PORT, respond, TOKEN

FOLDER = Path(__file__).resolve().parent
MAX_LOG = 20 * 1024 * 1024
# The mod reads this file and opens the map: there is no match server to send the game to.
TRAVEL_FILE = Path(tempfile.gettempdir()) / "PragueAfterDark-travel.txt"
# The mod cannot open connections: it leaves the numbers of the match here and reads the summary back.
MATCH_FILE = Path(tempfile.gettempdir()) / "PragueAfterDark-match.txt"
SUMMARY_FILE = Path(tempfile.gettempdir()) / "PragueAfterDark-summary.txt"
MAX_LEVEL = 200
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
        if self.command == "POST" and path.startswith("/session/sessions/placements"):
            self.server.travel(None if path.endswith("/cancel") else json.loads(body))
        change = character_update(path, body) if self.command in ("POST", "PUT", "PATCH") else None
        if change:
            number, action, data = change
            if action == "data":
                profiles.save_character(PLAYER, number, data)
            else:
                profiles.use_character(PLAYER, number)
        response, known = respond(path, query, profiles.get(PLAYER))
        if not known:
            self.server.log(f"NO RULE: {self.command} {path}")
        return 200, response

    def open_push_channel(self):
        self.close_connection = True
        self.send_response(101)
        self.send_header("Upgrade", "websocket")
        self.send_header("Connection", "Upgrade")
        self.send_header("Sec-WebSocket-Accept", push.accept_key(self.headers["Sec-WebSocket-Key"]))
        self.end_headers()
        self.server.log(f"\n=== {time.strftime('%Y-%m-%d %H:%M:%S')} push channel open")
        try:
            push.serve(self.rfile, self.wfile.write, lambda text: self.server.log(hide_secrets(text)))
        except OSError as e:
            self.server.log(f"PUSH: {e}")
        self.server.log("push channel closed")

    def handle_request(self):
        if (self.path.partition("?")[0] == "/push/ws" and self.headers.get("Sec-WebSocket-Key")
                and self.headers.get("Upgrade", "").lower() == "websocket"):
            return self.open_push_channel()
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        path, _, query = self.path.partition("?")
        try:
            status, response = self.route(path, query, body)
        except Exception:
            self.server.log(traceback.format_exc())
            status, response = 500, {"Ok": False, "Retryable": False, "Error": "internal error"}
        if isinstance(response, str):
            kind, data = "text/plain; charset=utf-8", response.encode()
        elif isinstance(response, bytes):
            kind, data = "image/png", response
        else:
            kind, data = "application/json", json.dumps(response, ensure_ascii=False).encode()
        headers = {k: "(hidden)" if k.lower() in SECRETS else v for k, v in self.headers.items()}
        shown = f"({len(data)} bytes)" if kind == "image/png" else data.decode("utf-8", "replace")
        self.server.log(
            f"\n=== {time.strftime('%Y-%m-%d %H:%M:%S')} {self.command} {hide_secrets(self.path)}\n"
            f"    headers: {json.dumps(headers)}\n"
            f"    body: {hide_secrets(body.decode('utf-8', 'replace'))}\n"
            f"    <- {status} {shown}")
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

    def __init__(self, port, data_folder, travel_file=TRAVEL_FILE, match_file=MATCH_FILE, summary_file=SUMMARY_FILE):
        self.travel_file, self.match_file, self.summary_file = Path(travel_file), Path(match_file), Path(summary_file)
        data_folder = Path(data_folder)
        data_folder.mkdir(parents=True, exist_ok=True)
        self.log = Log(data_folder / "requests.log")
        self.profiles = Profiles(data_folder / "progress.db")
        super().__init__(("127.0.0.1", port), Handler)
        self.travel(None)  # forget a request left by an earlier run

    def service_actions(self):
        """Runs twice a second while the server waits for requests."""
        if self.match_file.exists():
            try:
                self.end_match()
            except (OSError, ValueError):
                self.log(traceback.format_exc())

    def end_match(self):
        """Keep the match the mod reported and answer with the numbers of its summary."""
        report = self.match_file.read_text("ascii")
        self.match_file.unlink()
        lines = dict(line.split("=", 1) for line in report.splitlines() if "=" in line)
        match = {name: value if name == "id" else int(value) for name, value in lines.items()}
        result = self.profiles.record_match(PLAYER, match)
        before, archetype = result["before"], match.get("archetype", 0)
        answer = {"id": match["id"], "gained": result["xp_gained"], "before": before["total_xp"],
                  "archetype_before": before["archetype_xp"].get(archetype, 0),
                  "levels": ",".join(map(str, level_table(MAX_LEVEL)))}
        for name, number in result["highlights"].items():
            answer[name] = f"{number['value']},{number['average']},{int(number['record'])}"
        draft = self.summary_file.with_suffix(".tmp")
        draft.write_text("".join(f"{name}={value}\n" for name, value in answer.items()), "ascii")
        draft.replace(self.summary_file)
        self.log(f"MATCH: {report.split()} -> {result['xp_gained']} XP")

    def travel(self, request):
        """Ask the mod to open the map for a matchmaking request; None cancels."""
        if request is None:
            self.travel_file.unlink(missing_ok=True)
            return
        # The game calls the hub a "party session"; anything else is a match.
        kind = next((v for k, v in request.items() if k.lower() == "sessiontype"), "")
        name = "hub" if kind == "partysession" else "prague"
        # With these options the game loads and saves this character; without them, it plays
        # with a temporary one, always in the starter look.
        character = last_character(self.profiles.get(PLAYER))
        self.travel_file.write_text(f"{name}?Ticket={TOKEN}?CharId={character}", encoding="ascii")


def main():
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8080
    server = Server(port, sys.argv[2] if len(sys.argv) > 2 else FOLDER / "data")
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

"""Loopback recorder for the silent XCTest. Run in a scratch directory with a guest bridge."""
import hashlib
import json
import sys
import threading
import time
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

cache = Path("frozen")
cache.mkdir(exist_ok=True)
slots = threading.BoundedSemaphore(4)
locks = {}
mode = sys.argv[1]
assert mode in ("record", "instant", "timed")


class Search(BaseHTTPRequestHandler):
    def do_GET(self):
        path = urllib.parse.urlsplit(self.path)
        if path.scheme or path.netloc or not (path.path in ("/search", "/album", "/artist", "/explore/new") or path.path.startswith("/related/")):
            return self.send_error(404)
        key = hashlib.sha256(self.path.encode()).hexdigest()
        file = cache / (key + ".json")
        replay = False
        with locks.setdefault(key, threading.Lock()):
            if file.exists():
                hit = json.loads(file.read_text())
                replay = mode != "instant"
            elif mode == "record":
                with slots:
                    start = time.monotonic()
                    try:
                        with urllib.request.urlopen("http://127.0.0.1:18766" + self.path, timeout=16) as response:
                            body = json.load(response)
                    except OSError as error:
                        return self.send_error(502, str(error))
                    hit = dict(path=self.path, seconds=time.monotonic() - start, response=body)
                    file.write_text(json.dumps(hit))
            else:
                return self.send_error(404)
        if replay:
            time.sleep(hit["seconds"])
        body = json.dumps(hit["response"]).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass


ThreadingHTTPServer(("127.0.0.1", 18796), Search).serve_forever()

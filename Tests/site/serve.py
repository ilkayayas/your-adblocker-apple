#!/usr/bin/env python3
"""Serves the local test page and records what the page reports.

Usage: serve.py [port]   (default 8765). Reports are appended to
Tests/site/reports.jsonl and printed, one JSON object per page load.
"""
import http.server
import json
import os
import sys

ROOT = os.path.dirname(os.path.abspath(__file__))
REPORTS = os.path.join(ROOT, "reports.jsonl")


class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=ROOT, **kwargs)

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def do_POST(self):
        length = int(self.headers.get("Content-Length", 0))
        body = self.rfile.read(length)
        try:
            report = json.loads(body)
        except ValueError:
            self.send_error(400)
            return
        with open(REPORTS, "a", encoding="utf-8") as file:
            file.write(json.dumps(report) + "\n")
        print("REPORT", json.dumps(report), flush=True)
        self.send_response(204)
        self.end_headers()

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8765
    http.server.ThreadingHTTPServer(("0.0.0.0", port), Handler).serve_forever()

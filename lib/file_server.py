#!/usr/bin/env python3
"""Minimal media server with HLS MIME types, byte ranges, and no listing."""

import os
import re
import socketserver
import sys
from http.server import BaseHTTPRequestHandler


TYPES = {
    ".html": "text/html; charset=utf-8",
    ".m3u8": "application/vnd.apple.mpegurl",
    ".m4s": "video/iso.segment",
    ".mp4": "video/mp4",
    ".mov": "video/quicktime",
    ".png": "image/png",
    ".jpg": "image/jpeg",
    ".jpeg": "image/jpeg",
}


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *_):
        pass

    def _resolve(self):
        path = self.path.split("?", 1)[0]
        full = os.path.abspath(os.path.join(self.server.root, path.lstrip("/")))
        if not full.startswith(self.server.root + os.sep) and full != self.server.root:
            return None
        return full if os.path.isfile(full) else None

    def do_HEAD(self):
        self._serve(head=True)

    def do_GET(self):
        self._serve(head=False)

    def _serve(self, head):
        full = self._resolve()
        if not full:
            self.send_error(404)
            return

        content_type = TYPES.get(os.path.splitext(full)[1].lower(), "application/octet-stream")
        size = os.path.getsize(full)
        start, end, partial = 0, size - 1, False
        requested_range = self.headers.get("Range")
        if requested_range:
            match = re.fullmatch(r"bytes=(\d*)-(\d*)", requested_range.strip())
            if match:
                first, last = match.groups()
                if first:
                    start = int(first)
                    if last:
                        end = min(int(last), size - 1)
                elif last:
                    start = max(0, size - int(last))
                if start > end or start >= size:
                    self.send_response(416)
                    self.send_header("Content-Range", f"bytes */{size}")
                    self.end_headers()
                    return
                partial = True

        length = end - start + 1
        self.send_response(206 if partial else 200)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(length))
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("X-Content-Type-Options", "nosniff")
        if partial:
            self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
        if full.endswith((".m3u8", ".html")):
            self.send_header("Cache-Control", "no-cache, no-store, must-revalidate")
        self.end_headers()
        if head:
            return

        with open(full, "rb") as source:
            source.seek(start)
            remaining = length
            while remaining:
                chunk = source.read(min(65536, remaining))
                if not chunk:
                    break
                try:
                    self.wfile.write(chunk)
                except (BrokenPipeError, ConnectionResetError):
                    return
                remaining -= len(chunk)


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


def create_server(bind, port, root):
    server = Server((bind, port), Handler)
    server.root = os.path.abspath(root)
    return server


def main():
    if len(sys.argv) != 4:
        raise SystemExit("usage: file_server.py <bind-ip> <port> <directory>")
    with create_server(sys.argv[1], int(sys.argv[2]), sys.argv[3]) as server:
        server.serve_forever()


if __name__ == "__main__":
    main()


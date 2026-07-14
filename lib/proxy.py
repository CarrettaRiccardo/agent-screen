#!/usr/bin/env python3
"""Tailnet-only TCP proxy to a loopback-bound development server."""

import socket
import socketserver
import sys
import threading


def pipe(source, destination):
    try:
        while True:
            data = source.recv(65536)
            if not data:
                break
            destination.sendall(data)
    except OSError:
        pass
    finally:
        for stream in (source, destination):
            try:
                stream.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass


class Handler(socketserver.BaseRequestHandler):
    def handle(self):
        try:
            upstream = socket.create_connection(("127.0.0.1", self.server.target_port))
        except OSError:
            return
        thread = threading.Thread(target=pipe, args=(self.request, upstream), daemon=True)
        thread.start()
        pipe(upstream, self.request)


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


def main():
    if len(sys.argv) != 4:
        raise SystemExit("usage: proxy.py <bind-ip> <listen-port> <target-port>")
    bind, listen, target = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
    with Server((bind, listen), Handler) as server:
        server.target_port = target
        server.serve_forever()


if __name__ == "__main__":
    main()


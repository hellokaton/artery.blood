#!/usr/bin/env python3
"""Synthetic mihomo `/connections` controller for the benchmark suite.

Serves N connections whose upload/download counters grow on every request,
so a poller observes realistic per-connection deltas.
"""
import argparse
import json
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


def make_handler(n: int):
    conns = [
        {
            "id": f"conn-{i:05d}",
            "metadata": {
                "network": "tcp",
                "type": "HTTP",
                "destinationIP": f"10.{(i >> 8) & 255}.{i & 255}.1",
                "destinationPort": "443",
                "host": f"host-{i % max(1, n // 2):04d}.example.com",
                "process": "bench",
                "processPath": "/usr/bin/bench",
            },
            "upload": 1000 + i,
            "download": 5000 + i * 2,
            "chains": ["HK-AUTO", "HK-01"],
            "rule": "DomainSuffix",
            "start": "2026-01-01T00:00:00Z",
        }
        for i in range(n)
    ]

    class Handler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def do_GET(self):
            if self.path != "/connections":
                self.send_response(404)
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
            for i, c in enumerate(conns):
                c["upload"] += 16 + (i % 7)
                c["download"] += 512 + (i % 13) * 64
            body = json.dumps(
                {
                    "downloadTotal": sum(c["download"] for c in conns),
                    "uploadTotal": sum(c["upload"] for c in conns),
                    "connections": conns,
                },
                separators=(",", ":"),
            ).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *args):
            pass

    return Handler


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=19190)
    ap.add_argument("--connections", type=int, default=500)
    args = ap.parse_args()
    srv = ThreadingHTTPServer(("127.0.0.1", args.port), make_handler(args.connections))
    print(f"mock controller on http://127.0.0.1:{args.port} ({args.connections} connections)", flush=True)
    srv.serve_forever()


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Compare bloodflow (release binary) with the Python reference poller.

Usage: python3 bench/bench.py [--binary /tmp/bloodflow] [--connections 500 --ticks 200]
Starts a local synthetic mihomo controller, runs both pollers sequentially, prints a table.
"""
import argparse
import json
import os
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def run(cmd, timeout=120):
    t0 = time.perf_counter()
    out = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, timeout=timeout)
    if out.returncode != 0:
        sys.stderr.write(out.stdout + out.stderr)
        raise SystemExit(f"command failed: {' '.join(cmd)}")
    return time.perf_counter() - t0, out.stdout


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--binary", default=os.environ.get("BLOODFLOW_BIN", "/tmp/bloodflow"))
    ap.add_argument("--connections", type=int, default=500)
    ap.add_argument("--ticks", type=int, default=200)
    ap.add_argument("--port", type=int, default=19190)
    args = ap.parse_args()

    srv = subprocess.Popen(
        [sys.executable, os.path.join(ROOT, "bench/mock_controller.py"), "--port", str(args.port), "--connections", str(args.connections)],
        stdout=subprocess.PIPE,
        text=True,
    )
    try:
        line = srv.stdout.readline().strip()
        print(line)
        api = f"http://127.0.0.1:{args.port}"

        # warm-up server route + clients
        import urllib.request
        payload_size = len(urllib.request.urlopen(api + "/connections", timeout=3).read())

        ref_db = "/tmp/bloodflow_bench_ref.tsv"
        _, py_out = run(
            [sys.executable, os.path.join(ROOT, "bench/ref_poller.py"), "--api", api, "--db", ref_db, "--ticks", str(args.ticks)]
        )
        py = json.loads(py_out)
        os.path.exists(ref_db) and os.remove(ref_db)

        bf_db = "/tmp/bloodflow_bench_bf.tsv"
        if os.path.exists(bf_db):
            os.remove(bf_db)
        bf_time, bf_out = run(
            [args.binary, "watch", "--api", api, "--db", bf_db, "--interval-ms", "0", "--ticks", str(args.ticks), "--print-every", str(args.ticks + 1)]
        )
        os.path.exists(bf_db) and os.remove(bf_db)

        print(f"\nconnections={args.connections}, ticks={args.ticks}, response={payload_size} bytes")
        print(f"{'poller':<14}{'ticks':>7}{'seconds':>10}{'ticks/s':>10}{'ms/tick':>10}")
        print(f"{'bloodflow':<14}{args.ticks:>7}{bf_time:>10.3f}{args.ticks / bf_time:>10.1f}{bf_time * 1000 / args.ticks:>10.2f}")
        print(f"{'python-ref':<14}{args.ticks:>7}{py['seconds']:>10.3f}{py['ticks_per_sec']:>10.1f}{py['ms_per_tick']:>10.2f}")
        print(f"\nspeedup: {py['seconds'] / bf_time:.2f}x")
        print("bloodflow last line:", bf_out.strip().splitlines()[-1] if bf_out.strip() else "(no output)")
    finally:
        srv.terminate()
        try:
            srv.wait(timeout=3)
        except subprocess.TimeoutExpired:
            srv.kill()


if __name__ == "__main__":
    main()

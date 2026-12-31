#!/usr/bin/env python3
"""Reference Python poller with the same accounting semantics as bloodflow.

Used only by `bench/bench.py`: polls `/connections` T times, attributes byte
deltas to `day|host|chain|process|rule`, persists a snapshot atomically each
tick, and reports wall-clock throughput.
"""
import argparse
import json
import os
import time
import urllib.request


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--api", default="http://127.0.0.1:19190")
    ap.add_argument("--db", default="/tmp/bench_ref.json")
    ap.add_argument("--ticks", type=int, default=200)
    args = ap.parse_args()

    rows = {}
    active = {}
    seeded = False
    t0 = time.perf_counter()
    for _ in range(args.ticks):
        with urllib.request.urlopen(args.api + "/connections", timeout=3) as r:
            data = json.loads(r.read())
        nxt = {}
        for c in data.get("connections") or []:
            cid = c.get("id", "")
            m = c.get("metadata") or {}
            up = int(c.get("upload", 0))
            down = int(c.get("download", 0))
            prev = active.get(cid)
            if prev is not None:
                du = max(0, up - prev[0])
                dd = max(0, down - prev[1])
            elif seeded:
                du, dd = up, down
            else:
                du, dd = 0, 0
            nxt[cid] = (up, down)
            if du or dd:
                host = m.get("host") or m.get("destinationIP") or "unknown"
                chains = c.get("chains") or []
                chain = chains[0] if chains else "DIRECT"
                process = m.get("process") or ""
                rule = c.get("rule") or ""
                day = int((time.time() + 8 * 3600) // 86400)
                key = f"{day}|{host}|{chain}|{process}|{rule}"
                pu, pd = rows.get(key, (0, 0))
                rows[key] = (pu + du, pd + dd)
        active = nxt
        seeded = True
        tmp = args.db + ".tmp"
        with open(tmp, "w") as f:
            for k, (u, d) in rows.items():
                f.write(f"{k}\t{u}\t{d}\n")
        os.replace(tmp, args.db)
    elapsed = time.perf_counter() - t0
    print(json.dumps({"ticks": args.ticks, "seconds": elapsed, "ticks_per_sec": args.ticks / elapsed, "ms_per_tick": elapsed * 1000 / args.ticks}))


if __name__ == "__main__":
    main()

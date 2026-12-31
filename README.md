# bloodflow

**Per-domain Mihomo traffic accounting in a single tiny binary — written in [Blood](https://github.com/anomalyco/blood).**

bloodflow answers the question proxy providers never answer: *which domain used
the traffic today?* It polls mihomo's `/connections` endpoint, records byte
deltas per **host × chain × process × rule × day**, and keeps the result in a
compact TSV snapshot. No packet capture, no root, no Prometheus stack, no
runtime dependencies.

> Status: v0.2 alpha. Core engine, CLI, embedded HTTP API + dashboard,
> multi-controller polling, quota webhooks and a benchmark suite are implemented.

## Why it is fast / different

| | bloodflow | Typical poller |
|---|---|---|
| Language / binary | Blood, native, ~0.9 MB | Python/Node/Go + runtime |
| Sampling | 1 s (configurable down to 100 ms) | 30 s – 5 min |
| Delta safety | First snapshot baseline; per-connection deltas | Often re-counts on restart |
| Attribution | host, chain, process, rule, day | usually host only |
| Storage | atomic TSV snapshot with active markers | SQLite + Docker + Prometheus |
| Dashboard | embedded single-page UI + JSON API | separate container |
| Multi-controller | yes, in one process | usually one instance each |
| Quota alerts | webhook + Bark on daily threshold | usually external rules |
| Resource use | one small process, no GC runtime | container stack |

The engine does no network I/O in tests and has deterministic unit tests for
baseline seeding, per-connection deltas, new-connection after seed, day filters,
and persistence format.

## Build & run

Requires [Blood](https://github.com/anomalyco/blood) 0.0.28+.

```sh
blood pkg fetch
blood test
blood build --release bloodflow.main -o bloodflow
```

Start with mihomo's external controller on `127.0.0.1:9090` (Sparkle exposes a
Unix socket on macOS; point `socat` at `/tmp/sparkle-mihomo-api.sock` for local
Mac use):

```sh
./bloodflow watch --api http://127.0.0.1:9090 --db usage.tsv --interval-ms 1000
```

Run the embedded API + dashboard (polls and serves in one process):

```sh
./bloodflow serve --api http://127.0.0.1:9090 --db usage.tsv --listen 127.0.0.1:8787
# open http://127.0.0.1:8787
```

Endpoints:

- `GET /` — single-page dashboard (auto-refresh every 5 s, no build step, no CDN)
- `GET /api/health` — liveness + today's totals + active connections
- `GET /api/report?day=today|all|<day>&top=50` — per-controller and combined top hosts

Multi-controller (each controller gets `BASE.<name>.tsv`; the dashboard/API aggregates them):

```sh
./bloodflow serve \
  --controller x1=http://127.0.0.1:19090 \
  --controller mac=http://127.0.0.1:19091 \
  --db usage.tsv --listen 127.0.0.1:8787
```

Daily quota alert (edge-triggered once per crossing, webhook JSON + optional Bark push):

```sh
./bloodflow watch --api http://127.0.0.1:9090 --db usage.tsv \
  --quota 10GiB --webhook https://example.com/hook --bark-key YOUR_KEY
```

Webhook payload:

```json
{"event":"quota_exceeded","controller":"default","up":0,"down":0,"total":10737418240,"quota":10737418240,"message":"..."}
```

Show today's top hosts:

```sh
./bloodflow report --db usage.tsv --today --top 20
```

All-time:

```sh
./bloodflow report --db usage.tsv --top 20
```

`--day DAY` accepts a UTC+8 day number (days since Unix epoch).

### systemd user service

See [`deploy/bloodflow.service`](deploy/bloodflow.service). Copy the binary to
`~/.local/bin/bloodflow`, copy the unit to `~/.config/systemd/user/`, then:

```sh
systemctl --user daemon-reload
systemctl --user enable --now bloodflow.service
```

## Benchmark

`bench/bench.py` starts a synthetic mihomo controller (growing per-connection
counters), then runs the release `bloodflow` binary and the Python reference
poller (`bench/ref_poller.py`, same delta semantics, atomic snapshot per tick)
on the same machine:

```sh
python3 bench/bench.py --binary ./bloodflow --connections 500 --ticks 150
```

Measured on an Apple Silicon Mac (2026-12-31, Python 3, mock controller on
loopback, 2000 connections / ~615 KB `/connections` payload, 100 ticks):

| Poller | ticks | seconds | ticks/s | ms/tick |
|---|---:|---:|---:|---:|
| bloodflow (release) | 100 | 0.54 | 186 | 5.4 |
| Python reference | 100 | 0.91 | 110 | 9.1 |

The mock controller runs in Python and is a large share of the wall time, so
this measures end-to-end poll cost, not just the parser. Typical production use
is 1 tick/second with <100 connections, far below this benchmark's load.

## Example output

```
bloodflow (day 20818): up 1.2 MiB, down 18.4 MiB, total 19.6 MiB
HOST                             UP          DOWN        TOTAL
video.twimg.com                  0 B         12.1 MiB    12.1 MiB
api.github.com                   1.1 MiB     2.3 MiB     3.4 MiB
```

## How it works

See [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md). In short:

1. Poll `GET /connections` on the mihomo controller.
2. Compare each connection's `upload`/`download` with the previous snapshot.
3. Add only the delta to `day|host|chain|process|rule`.
4. Atomically rewrite the TSV snapshot including active connection markers, so restarts and ticks continue from exact per-connection counters.

The first poll ever is a baseline (zero bytes counted); after that, active
markers are persisted and reloaded across ticks/restarts, so existing
connections only count their growth. A brand-new connection counts from zero.
This avoids the classic restart spike without losing bytes on long-lived
connections.

## License

MIT © 2026 bloodflow contributors

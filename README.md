# bloodflow

**Per-domain Mihomo traffic accounting in a single tiny binary — written in [Blood](https://github.com/anomalyco/blood).**

bloodflow answers the question proxy providers never answer: *which domain used
the traffic today?* It polls mihomo's `/connections` endpoint, records byte
deltas per **host × chain × process × rule × day**, embeds a JSON API and a
single-page dashboard, aggregates multiple controllers, and sends quota alerts
to webhooks or Bark. No packet capture, no root, no Prometheus stack, no runtime
dependencies.

> Status: v0.3 alpha, built as a layered single-writer system: pure engine →
> state store → background poller → HTTP adapter (see
> [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)).

## Why it is different

|  | bloodflow | Typical poller |
|---|---|---|
| Language / binary | Blood, native, ~1.9 MB | Python/Node/Go + runtime |
| Sampling | 1 s (configurable to 100 ms) | 30 s – 5 min |
| Delta safety | Baseline + persisted active markers; restart/ticks continue exact deltas | Often re-counts on restart |
| Attribution | host, chain, process, rule, day | usually host only |
| Storage | atomic TSV snapshot + `.bak` + fail-closed recovery | SQLite + Docker + Prometheus |
| Dashboard | embedded single-page UI + JSON API, in-memory read model | separate container |
| Multi-controller | yes, one process, per-controller snapshots + combined view | usually one instance each |
| Quota alerts | webhook JSON + Bark, dedup persisted across restarts | external rules |
| Resource use | measured ~6.9 MB RSS at 2000 connections / 300 ticks | container stack |

## Build & run

Requires [Blood](https://github.com/anomalyco/blood) 0.0.28+.

```sh
blood pkg fetch
blood test
blood build --release bloodflow.main -o bloodflow
```

Poll a mihomo controller (Sparkle on macOS exposes a Unix socket at
`/tmp/sparkle-mihomo-api.sock`; bridge it with `socat` for local use):

```sh
./bloodflow watch --api http://127.0.0.1:9090 --db usage.tsv --interval-ms 1000
```

Run the poller + API + dashboard in one process:

```sh
./bloodflow serve --api http://127.0.0.1:9090 --db usage.tsv --listen 127.0.0.1:8787
# open http://127.0.0.1:8787
```

For remote exposure, enable token auth (loopback remains the default bind):

```sh
./bloodflow serve --api http://127.0.0.1:9090 --db usage.tsv \
  --listen 0.0.0.0:8787 --token "$BLOODFLOW_TOKEN"
# BLOODFLOW_TOKEN env var is used when --token is omitted
```

Endpoints:

- `GET /` — dashboard (auto-refresh 5 s, token prompt on 401, no CDN/build step)
- `GET /api/health` — `ok`, `controllers`, `degraded`, today's totals, active connections
- `GET /api/report?day=today|all|<day>&top=50` — per-controller + combined top hosts

Multi-controller (each controller persists to `BASE.<name>.tsv`; API/dashboard aggregate):

```sh
./bloodflow serve \
  --controller x1=http://127.0.0.1:19090 \
  --controller mac=http://127.0.0.1:19091 \
  --db usage.tsv --listen 127.0.0.1:8787
```

Daily quota alert (fires once per controller per day; retries failed delivery after 60 s):

```sh
./bloodflow watch --api http://127.0.0.1:9090 --db usage.tsv \
  --quota 10GiB --webhook https://example.com/hook --bark-key YOUR_KEY
```

Webhook payload:

```json
{"event":"quota_exceeded","controller":"default","up":0,"down":0,"total":10737418240,"quota":10737418240,"message":"..."}
```

Report from the snapshot:

```sh
./bloodflow report --db usage.tsv --today --top 20
```

### Tuning & safety flags

- `--save-every-ms 2000` — snapshot cadence (ticks stay in memory at `--interval-ms`)
- `--keep-days 90` — prune old rows daily (`0` keeps forever)
- `--ticks N` — bounded run (cron-style sampling / benchmarks)
- One process per database: a second writer exits because `<db>.lock` is held
- Corrupt snapshot: loads `.bak` and heals; if both are unreadable the
  controller is marked degraded and history is **never overwritten**
- systemd units: [`deploy/bloodflow.service`](deploy/bloodflow.service) (watch)
  and [`deploy/bloodflow-serve.service`](deploy/bloodflow-serve.service) (serve)

## Benchmark

`bench/bench.py` starts a synthetic mihomo controller (growing per-connection
counters) and runs the release binary and a Python reference poller with the
same delta semantics on the same machine:

```sh
python3 bench/bench.py --binary ./bloodflow --connections 500 --ticks 150
```

Apple Silicon, 2026-12-31, Python 3, loopback mock controller:

| Connections / payload | Poller | ticks | seconds | ticks/s | ms/tick |
|---|---|---:|---:|---:|---:|
| 500 / 154 KB, 150 ticks | bloodflow | 150 | 0.195 | 768 | 1.3 |
| 500 / 154 KB, 150 ticks | Python ref | 150 | 0.316 | 475 | 2.1 |
| 2000 / 615 KB, 100 ticks | bloodflow | 100 | 0.458 | 218 | 4.6 |
| 2000 / 615 KB, 100 ticks | Python ref | 100 | 0.825 | 121 | 8.3 |

The mock controller runs in Python and is a large share of wall time, so this
measures end-to-end poll cost; typical production use is 1 tick/s with far
fewer connections.

## How it works

See [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md). In short:

1. A background poller task fetches `GET /connections` from each controller.
2. It locks the shared `Store`, applies per-connection deltas into each
   controller's in-memory engine, and unlocks.
3. Snapshots are published atomically at `--save-every-ms` (backup rotated
   first); HTTP handlers read the same in-memory store with no disk I/O.
4. The first poll ever is a baseline (zero bytes); active markers are persisted
   so restarts and ticks count only growth. A brand-new connection counts from
   zero.

## Tests

`blood test` covers decoding, delta accounting, baseline restart, marker
persistence, malformed-file rejection, backup decode, retention pruning, API
token enforcement, report/health routing and dashboard serving. Live E2E has
been verified against the `x1-dev` mihomo controller.

## License

MIT © 2026 bloodflow contributors

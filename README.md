# bloodflow

**Per-domain Mihomo traffic accounting in a single tiny binary — written in [Blood](https://github.com/anomalyco/blood).**

bloodflow answers the question proxy providers never answer: *which domain used
the traffic today?* It polls mihomo's `/connections` endpoint, records byte
deltas per **host × chain × process × rule × day**, and keeps the result in a
compact TSV snapshot. No packet capture, no root, no Prometheus stack, no
runtime dependencies.

> Status: early alpha. Core engine + CLI are implemented and tested; an HTTP
> dashboard and multi-controller UI are next (see [roadmap](docs/ARCHITECTURE.md#roadmap-v02)).

## Why it is fast / different

| | bloodflow | Typical poller |
|---|---|---|
| Language / binary | Blood, native, ~0.9 MB | Python/Node/Go + runtime |
| Sampling | 1 s (configurable down to 100 ms) | 30 s – 5 min |
| Delta safety | First snapshot baseline; per-connection deltas | Often re-counts on restart |
| Attribution | host, chain, process, rule, day | usually host only |
| Storage | zero-dependency text snapshot | SQLite + Docker + Prometheus |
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
4. Atomically rewrite the TSV snapshot; never persist active connection marks.

The first poll after start is a baseline (zero bytes counted); a connection
created after the baseline counts from zero. This avoids the classic restart
spike.

## License

MIT © 2026 bloodflow contributors

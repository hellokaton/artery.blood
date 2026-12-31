# Architecture

bloodflow is a small, dependency-free traffic accounting daemon for mihomo
(Clash Meta). It has no packet capture, no root requirement, and no database
server: it polls mihomo's external controller and records only byte *deltas*.

```
mihomo /connections ──HTTP──▶ poller ──▶ Engine.apply_sample ──▶ atomic TSV snapshot
   (1..N controllers)                        │                         │
                                             │                         ├─▶ CLI report
                                             ├─▶ quota edge alert ──▶ webhook / Bark
                                             └─▶ HTTP API + dashboard (serve)
```

## Correctness model

- `Engine.apply_sample(resp, day)` keeps the previous `upload`/`download` counter
  for every active connection id.
- Each poll adds only `new - old`; a connection that disappears is simply removed.
- The first sample is a **baseline** and counts zero, so restarting bloodflow does
  not re-bill bytes already served by long-lived connections.
- A connection first seen after the baseline counts its full counters (it started
  after the baseline in normal operation).
- Attribution key: `day|host|chain|process|rule`. `host` falls back to
  `destinationIP`; `chain[0]` is the selected strategy group.
- Days use UTC+8 (Beijing time), so daily rollover matches China users.

## Why Blood

- Native single binary: no runtime, no Python/Node/Go toolchain on the host.
- Value types and explicit ownership keep the hot sample loop allocation-light.
- Built-in `@derive(std.Json)` decodes mihomo's payload directly into typed structs.
- The binary is under 1 MB in release mode.

## Data file

`usage.tsv` is a tab-separated snapshot rewritten with `std.sys.Fs.write_atomic`:

```
V<TAB>2
S<TAB>1                      # baseline has been observed
A<TAB>id<TAB>up<TAB>down    # active connection marker
A<TAB>id<TAB>up<TAB>down
day|host|chain|process|rule<TAB>up_bytes<TAB>down_bytes
```

Active markers make every `serve` tick and every restart continue from exact
per-connection counters. v0.1 files (row lines only) still load and start
unseeded. Fields in the row key are sanitized (`TAB`, newline, `|` -> space).

## v0.2 components

- `api.blood` — embedded `http.App` routes: `/`, `/api/health`, `/api/report`;
  single-page dashboard (no CDN/build step); aggregates multiple controllers.
- `serve` command — binds an HTTP listener and polls controllers on the same
  reactor tick (`http.serve_with` + `tick_ms`), so one process does both.
- Multi-controller — repeated `--controller name=url`, persisted per controller
  in `BASE.<name>.tsv`; `watch` also accepts the same flag.
- Quota alerts — `--quota SIZE` edge-triggers when today's total crosses the
  threshold; POST JSON to `--webhook URL` and/or Bark (`--bark-key`).
- HTTPS — outbound client uses `tls.Unaudited` with system roots, so HTTPS
  controllers, webhooks and Bark work without extra setup.
- `--ticks N` — finite run useful for cron-style sampling and benchmarks.
- `bench/` — synthetic controller + Python reference poller + comparison script.

## Known limits / next

- Storage is still a TSV snapshot (no SQLite/WAL yet); long-lived history grows
  with unique `day|host|chain|process|rule` keys and the whole file is rewritten
  per tick. SQLite or rolling hourly buckets are the next storage step.
- Unix-socket controllers (macOS Sparkle `/tmp/sparkle-mihomo-api.sock`) need a
  TCP bridge such as `socat` for now.
- Dashboard auth: binds loopback by default; `--listen 0.0.0.0:8787` exposes
  it without authentication, so put it behind a reverse proxy with auth.
- No per-host alert rules yet; quota alerts are per controller per day.

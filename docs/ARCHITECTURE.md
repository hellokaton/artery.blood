# Architecture

artery is a single-binary traffic accounting daemon for mihomo (Clash Meta).
It polls the external controller and records byte *deltas* per
`day × host × chain × process × rule`. No packet capture, no root, no database
server, no runtime.

```
                ┌──────────────────────────── one process ───────────────────────────┐
mihomo (/connections) ◀──HTTP── poller task ──▶ Shared<Mutex<Store>> ──▶ API adapter ──▶ /, /api/*
   (1..N controllers)              │                    │
                                   │                    └─ Engine (pure accounting, in memory)
                                   ▼
                    atomic snapshots + .bak + .lock + .alert files
```

## Layers (each with one responsibility)

| File | Role | I/O? |
|---|---|---|
| `model.blood` | mihomo `/connections` JSON structs + decode | no |
| `engine.blood` | Pure delta engine: apply sample, attribute, top hosts, summary, prune, strict encode/decode | no |
| `storage.blood` | Snapshot load policy (primary → `.bak` → fail closed), atomic write with backup, lock file, alert-day file | Fs |
| `state.blood` | `Store`: owns all controller `Slot`s (engines, poll health, alert state, config); applies samples, builds `Report`/`Health`, retention | no |
| `poller.blood` | Background poll loop: fetch → lock store → apply → unlock → encode/save outside lock; quota alert edge with retry + persisted day | HTTP, Fs, Clock |
| `api.blood` | HTTP adapter over `Shared<Mutex<Store>>`, token auth, embedded dashboard | Clock only |
| `main.blood` | Composition root: CLI parsing, locks, store creation, `watch` / `serve` / `report` | all |

## Why this shape

- **Single writer, shared read model.** The poller task is the only mutator of
  `Store`. HTTP handlers never touch disk and never aggregate controller files:
  they lock the in-memory store, build a report, unlock.
- **HTTP reactor never blocks on polling.** `serve` runs the poller in a scoped
  background task (`std.tasks` + `Shared<Mutex<Store>>`); a slow mihomo
  controller or slow webhook cannot stall dashboard/API requests.
- **Dirty-state accounting stays correct across restarts.** Active connection
  markers (`A` rows) and the baseline flag (`S` row) are snapshot state, so a
  restart or an in-memory tick both continue from exact per-connection counters.
- **Fail closed on unreadable history.** `Engine.load` is strict (any malformed
  line fails). `storage.load_engine` falls back to `.bak`; if neither decodes,
  the slot is marked degraded and the poller **refuses to overwrite** it.
  Saves rotate a decodable previous snapshot into `.bak` before atomic replace.
- **Persistence cadence decoupled from tick rate.** Ticks update memory at
  `--interval-ms`; snapshots are written at `--save-every-ms` (default 2 s) and
  on the final tick of a bounded run. One process per database via advisory
  `flock` on `<db>.lock`.
- **Bounded history.** `--keep-days N` (default 90) prunes rows older than the
  retention window once per civil day.
- **Reliable alerts.** Quota crossing fires when `today_total >= quota` and the
  controller/day has not been notified; notified day is persisted in
  `<db>.alert`, so restarts do not duplicate and already-over-quota restarts
  still notify once. Failed delivery retries after 60 s.

## Data file

`usage.tsv` is a tab-separated snapshot rewritten with `std.sys.Fs.write_atomic`:

```
V<TAB>2
S<TAB>1                      # baseline has been observed
A<TAB>id<TAB>up<TAB>down    # active connection marker
day|host|chain|process|rule<TAB>up_bytes<TAB>down_bytes
```

Companion files: `<db>.bak` (last decodable snapshot), `<db>.lock` (process
lock), `<db>.alert` (last alerted UTC+8 day). v0.1 row-only files still load.
Row key fields are sanitized (`TAB`, newline, `|` → space).

## Operations

- `--token TOKEN` (or `ARTERY_TOKEN`) requires `X-Artery-Token` or
  `Authorization: Bearer` on `/api/*`; `/` serves only the static dashboard
  shell. Bind loopback by default; use `--listen 0.0.0.0:8787` plus `--token`
  behind a TLS reverse proxy for remote access.
- `GET /api/health` → `{ ok, controllers, degraded, today_up/down, active_connections }`
- `GET /api/report?day=today|all|<day>&top=N` → combined + per-controller hosts,
  with `load_ok`, `error`, `last_poll_ms`, `rows` per controller.
- `GET /api/history?days=14&controller=<name>` → per-day totals for the
  dashboard chart, optionally scoped to one named machine.
- Dashboard: responsive light/dark themes, English/中文, machine filter bar,
  per-host machine attribution chips, host search/sort, traffic split donut,
  14-day history chart; all assets are embedded in the binary.

## Known limits (honest)

- Storage is still a snapshot file, not SQLite/WAL: each save rewrites the full
  remaining history, and a crash can lose up to `--save-every-ms`.
- Controller fetches are sequential inside the poller task (each with a 3 s
  timeout); one slow controller delays the others but not HTTP responses.
- Unix-socket controllers (macOS Sparkle) still need a TCP bridge such as
  `socat`.
- TLS client uses Blood's `tls.Unaudited` implementation (works with system
  roots, not independently audited).
- Outbound quota alerts are per controller per day; no per-host rules and no
  dead-letter queue (failed deliveries retry while the process is running).
- Graceful SIGTERM drain is not wired yet; final seconds may be lost on kill.

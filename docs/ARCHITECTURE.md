# Architecture

bloodflow is a small, dependency-free traffic accounting daemon for mihomo
(Clash Meta). It has no packet capture, no root requirement, and no database
server: it polls mihomo's external controller and records only byte *deltas*.

```
mihomo /connections ──HTTP──▶ poller ──▶ Engine.apply_sample ──▶ TSV snapshot
                                             │
                                             └─▶ report (top hosts / day / all)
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

`usage.tsv` is intentionally a simple tab-separated snapshot:
`day|host|chain|process|rule<TAB>up_bytes<TAB>down_bytes`. It is rewritten with
`std.sys.Fs.write_atomic`; active connection markers are not persisted, so a
restart re-seeds from the live snapshot.

## Roadmap (v0.2+)

- embedded HTTP JSON API + dashboard (single process, shared state)
- SQLite/WAL storage and 30-day hourly aggregation
- multi-controller inventory (Mac + x1-dev + phone) in one binary
- per-host alert thresholds (daily quota, spikes) with webhooks
- benchmark suite against Python/Go pollers

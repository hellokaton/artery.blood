<div align="center">

# Artery.blood

**Per-domain Mihomo (Clash Meta) traffic accounting in a single ~2 MB binary — written in [Blood](https://github.com/anomalyco/blood).**

**macOS · Linux · Windows** — one static binary, no runtime, no root.

[![CI](https://github.com/hellokaton/artery.blood/actions/workflows/ci.yml/badge.svg)](https://github.com/hellokaton/artery.blood/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Blood 0.0.28+](https://img.shields.io/badge/Blood-0.0.28%2B-purple.svg)](https://github.com/anomalyco/blood)
[![Single binary](https://img.shields.io/badge/binary-~1.9%20MB-success.svg)](#benchmark)
[![Release](https://img.shields.io/github/v/release/hellokaton/artery.blood)](https://github.com/hellokaton/artery.blood/releases)

English · [简体中文](README.zh-CN.md)

</div>

---

**Artery.blood** (`artery`) answers the question your proxy provider never answers: **which domain used the traffic today?**

It polls mihomo's `/connections` endpoint, records byte deltas per `day × host × chain × process × rule`, embeds a JSON API and single-page dashboard, aggregates multiple controllers, and alerts you when a daily quota is crossed — with no packet capture, no root, no Prometheus stack, and no runtime dependencies.

```text
artery (day 20818): up 248 B, down 881 B, total 1.1 KiB
HOST                         UP        DOWN      TOTAL
msg-frontier.feishu.cn       53 B      524 B     577 B
play.googleapis.com          39 B      279 B     318 B
```

## Highlights

- **Accurate delta accounting.** The first sample is a baseline; persisted active-connection markers keep every tick and every restart counting only real growth. No restart spikes, no re-billed bytes.
- **Rich attribution.** Every byte is attributed to host, selected chain, process, rule and UTC+8 day — not just a total counter.
- **Modern embedded dashboard + JSON API.** Light/dark themes, English/中文, machine filter chips, per-host machine attribution chips, host search/sort, 14-day history chart, traffic split donut — all in one process, with an in-memory read path and no CDN/build step.
- **Multi-controller in one process.** Poll local mihomo and remote servers side by side; each is a named machine (`--controller mac=… --controller x1=…`), snapshots stay separate, and the dashboard lets you filter by machine or see combined attribution chips per host.
- **Quota alerts that survive restarts.** Edge-triggered webhook JSON and Bark push, deduplicated per controller per day, with retry on failed delivery.
- **Fail-closed storage.** Strict decoding, atomic snapshots, automatic `.bak` recovery, advisory process lock, and a hard refusal to overwrite history it cannot read.
- **Tiny footprint.** Native single binary, zero runtime; measured **~6.9 MB RSS** at 2,000 connections.

## Install

### Prebuilt binaries (recommended)

Download the binary for your platform from [GitHub Releases](https://github.com/hellokaton/artery.blood/releases):

| Platform | Asset |
|---|---|
| macOS Apple Silicon | `artery-macos-arm64` |
| macOS Intel | `artery-macos-x64` |
| Linux x86_64 | `artery-linux-x64` |
| Linux ARM64 | `artery-linux-arm64` |
| Windows x86_64 | `artery-windows-x64.exe` |

macOS / Linux one-liner (verifies `SHA256SUMS`, installs to `~/.local/bin/artery`):

```sh
curl -fsSL https://raw.githubusercontent.com/hellokaton/artery.blood/main/install.sh | sh
```

Windows PowerShell one-liner (verifies `SHA256SUMS`, installs to `%LOCALAPPDATA%\Programs\Artery\artery.exe` and adds it to your user PATH):

```powershell
irm https://raw.githubusercontent.com/hellokaton/artery.blood/main/install.ps1 | iex
```

Both installers honour `ARTERY_VERSION=v0.3.0` (`-Version v0.3.0` on Windows) and a custom install directory (`ARTERY_INSTALL_DIR` / `-InstallDir`).

### Build from source

Requires [Blood](https://github.com/anomalyco/blood) 0.0.28+.

```sh
git clone https://github.com/hellokaton/artery.blood.git
cd artery.blood
blood pkg fetch
blood test
blood build --release artery.main -o artery
```

Point it at mihomo's external controller (`127.0.0.1:9090`):

```sh
# Terminal 1 — poller + dashboard + API
./artery serve --api http://127.0.0.1:9090 --db usage.tsv --listen 127.0.0.1:8787

# Terminal 2 — or just poll and print a summary line
./artery watch --api http://127.0.0.1:9090 --db usage.tsv --interval-ms 1000
```

Open <http://127.0.0.1:8787> for the dashboard, or query the API:

```sh
curl http://127.0.0.1:8787/api/health
curl 'http://127.0.0.1:8787/api/report?day=today&top=20'
```

> **macOS / Sparkle:** Sparkle's mihomo controller listens on a Unix socket (`/tmp/sparkle-mihomo-api.sock`). Bridge it to TCP with `socat TCP-LISTEN:9090,bind=127.0.0.1,reuseaddr,fork UNIX-CONNECT:/tmp/sparkle-mihomo-api.sock`, then use `--api http://127.0.0.1:9090`.

## Usage

```text
artery watch  --api URL --db FILE [--interval-ms 1000] [--print-every 60] [--ticks N]
artery watch  --controller NAME=URL [--controller NAME=URL ...] --db BASE.tsv
artery serve  [--listen 127.0.0.1:8787] [--token TOKEN] [--api URL --db FILE | --controller ...]
artery report --db FILE [--top 20] [--today | --day DAY]
```

### Multi-controller

Each controller gets its own snapshot (`BASE.<name>.tsv`); the dashboard and API combine their views:

```sh
./artery serve \
  --controller x1=http://127.0.0.1:19090 \
  --controller mac=http://127.0.0.1:19091 \
  --db usage.tsv --listen 127.0.0.1:8787
```

### Daily quota alerts

Fires when a controller's UTC+8 daily total reaches `--quota`; delivered once per controller per day (state persisted in `<db>.alert`), failed webhooks retry every 60 s:

```sh
./artery watch --api http://127.0.0.1:9090 --db usage.tsv \
  --quota 10GiB \
  --webhook https://example.com/hooks/artery \
  --bark-key YOUR_BARK_KEY
```

<details>
<summary><b>Webhook payload</b></summary>

```json
{
  "event": "quota_exceeded",
  "controller": "default",
  "up": 0,
  "down": 10737418240,
  "total": 10737418240,
  "quota": 10737418240,
  "message": "controller default used 10.0 GiB today (up 0 B, down 10.0 GiB), quota 10.0 GiB"
}
```

Bark sends `POST https://api.day.app/push` with `device_key`, `title`, `body`, `group`.
</details>

### Securing the dashboard

The server binds loopback by default. Before exposing it beyond loopback, set a token:

```sh
export ARTERY_TOKEN="$(openssl rand -hex 24)"
./artery serve --api http://127.0.0.1:9090 --db usage.tsv \
  --listen 0.0.0.0:8787 --token "$ARTERY_TOKEN"
```

`/api/*` then requires `X-Artery-Token: <token>` or `Authorization: Bearer <token>`; the dashboard prompts for it on first 401. `/` only serves the static HTML shell. Put it behind a TLS reverse proxy for remote access — and consider using a controller secret (`secret:` in mihomo) rather than exposing port 9090.

### Tuning & data safety

| Flag | Default | Purpose |
|---|---|---|
| `--interval-ms` | `1000` | Tick cadence (min 100 ms for live serving; `0` allowed with `--ticks`) |
| `--save-every-ms` | `2000` | Snapshot persistence cadence; ticks stay in memory |
| `--keep-days` | `90` | Daily pruning of rows older than N days (`0` = forever) |
| `--ticks N` | `0` | Bounded run (cron-style sampling, benchmarks) |
| `--quota SIZE` | off | Daily quota threshold, accepts `B/KiB/MiB/GiB/TiB` |
| `--token TOKEN` | `ARTERY_TOKEN` | Protect `/api/*` |

Operational guarantees:

- **One writer per database.** A second `watch`/`serve` on the same `--db` exits; `<db>.lock` is held with a non-blocking `flock`.
- **Corrupt snapshot recovery.** If `<db>` fails strict validation, artery resumes from `<db>.bak` and heals the primary on the next save. If both are unreadable the controller is marked **degraded** and its files are **never overwritten**.
- **Atomic snapshots.** Writes go through `write_atomic`; the preceding decodable snapshot is rotated to `<db>.bak` first.
- **Alert dedup.** `notified_day` lives in `<db>.alert`, so restarts neither duplicate nor forget an already-crossed quota.

## HTTP API

| Method & path | Description |
|---|---|
| `GET /` | Embedded dashboard (auto-refresh every 5 s, no CDN, no build step) |
| `GET /api/health` | `ok`, controller/degraded counts, today's up/down, active connections |
| `GET /api/report?day=today\|all\|<day>&top=N` | Combined + per-controller summary and top hosts |
| `GET /api/history?days=14&controller=<name>` | Per-day up/down totals for the dashboard history chart (optional machine filter) |

`/api/report` response (abridged):

```json
{
  "day": "20818",
  "today_day": 20818,
  "up": 13228,
  "down": 41112,
  "total": 54340,
  "controllers": [
    {
      "name": "default",
      "api": "http://127.0.0.1:9090",
      "up": 13228, "down": 41112, "total": 54340,
      "active": 39, "seeded": true,
      "error": "", "load_ok": true, "last_poll_ms": 129902255, "rows": 8,
      "hosts": [
        { "host": "aicode.googleapis.com", "up": 0, "down": 16336, "total": 16336 }
      ]
    }
  ],
  "hosts": [
    { "host": "aicode.googleapis.com", "up": 0, "down": 16336, "total": 16336 }
  ]
}
```

## Architecture

```text
               ┌──────────────────────────── one process ────────────────────────────┐
mihomo (/connections) ◀──HTTP── poller task ──▶ Shared<Mutex<Store>> ──▶ HTTP adapter ──▶ /, /api/*
   (1..N controllers)              │                    │
                                   │                    └─ Engine (pure accounting, in memory)
                                   ▼
                     atomic snapshots + .bak + .lock + .alert files
```

| File | Responsibility | I/O |
|---|---|---|
| [`model.blood`](model.blood) | mihomo `/connections` JSON types and decoding | — |
| [`engine.blood`](engine.blood) | Pure delta engine: apply, attribute, top hosts, summary, prune, strict codec | — |
| [`storage.blood`](storage.blood) | Snapshot load policy, backup rotation, atomic writes, process lock, alert-day state | Fs |
| [`state.blood`](state.blood) | `Store`: slots, engines, poll health, config, reports, health, retention | — |
| [`poller.blood`](poller.blood) | Background poll task: fetch → lock → apply → unlock → persist/alert | HTTP, Fs, Clock |
| [`api.blood`](api.blood) | HTTP adapter over the shared store, token auth, embedded dashboard | Clock |
| [`main.blood`](main.blood) | Composition root: CLI, locks, store wiring, `watch`/`serve`/`report` | all |

Design notes and invariants live in [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md).

### Data file

`usage.tsv` is a tab-separated snapshot:

```text
V	2
S	1                      # baseline observed
A	<id>	<up>	<down>   # active connection marker
<day>|<host>|<chain>|<process>|<rule>	<up>	<down>
```

v0.1 row-only files still load. Row key fields are sanitized (`TAB`, newline, `|` → space).

## Benchmark

[`bench/bench.py`](bench/bench.py) starts a synthetic mihomo controller with growing per-connection counters, then runs the release binary and a Python reference poller with identical delta and snapshot semantics on the same machine:

```sh
python3 bench/bench.py --binary ./artery --connections 500 --ticks 150
```

Apple Silicon, 2026-12-31, Python 3, loopback mock controller:

| Connections / payload | Poller | Ticks | Seconds | Ticks/s | ms/tick |
|---|---|---:|---:|---:|---:|
| 500 / 154 KB | artery | 150 | 0.195 | 768 | 1.3 |
| 500 / 154 KB | Python ref | 150 | 0.316 | 475 | 2.1 |
| 2,000 / 615 KB | artery | 100 | 0.458 | 218 | 4.6 |
| 2,000 / 615 KB | Python ref | 100 | 0.825 | 121 | 8.3 |

The mock controller itself runs in Python and accounts for much of the wall time; this is an end-to-end ceiling check, not the engine's raw throughput. Typical production use is one tick per second with far fewer connections.

## Deployment

- **Windows:** run `artery.exe serve --api http://127.0.0.1:9090 --db usage.tsv --listen 127.0.0.1:8787` (use `artery.exe report`, or build a Scheduled Task for autostart). Install to a path without spaces if you wrap it in scripts.
- **Linux (systemd user):** [`deploy/artery-serve.service`](deploy/artery-serve.service) runs `serve` with the dashboard; [`deploy/artery.service`](deploy/artery.service) runs `watch` only.
- **macOS (launchd):** run the release binary with `nohup`/`launchd`; bridge Sparkle's Unix socket with `socat` as shown above.
- **Remote controllers:** `--controller name=https://host:9090` works with HTTPS; outbound TLS uses Blood's `tls.Unaudited` implementation with system roots.

## Tests

```sh
blood test
```

Covered: JSON decoding, per-connection deltas, baseline restart semantics, active-marker persistence, strict malformed-file rejection, backup recovery, retention pruning, `Store` report/health, API token enforcement, routing and dashboard serving.

## Limitations

Honest boundaries of the current release:

- Storage is a snapshot file, not SQLite/WAL. Each save rewrites remaining history, and a crash can lose up to `--save-every-ms` of accounting.
- Controller fetches are sequential inside the poller task (3 s timeout each); one slow controller delays the others, though never HTTP responses.
- Unix-socket controllers need a TCP bridge such as `socat`.
- Outbound TLS is not independently audited (`tls.Unaudited`); webhook URLs containing credentials should be treated accordingly.
- No SIGTERM graceful drain yet; a few seconds may be lost when stopped mid-interval.
- Quota alerts are per controller per day; there are no per-host rules or dead-letter queue.

See [`CHANGELOG.md`](CHANGELOG.md) for version history and [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) for design details.

## Contributing

Issues and pull requests are welcome — see [`CONTRIBUTING.md`](CONTRIBUTING.md). For security reports, see [`SECURITY.md`](SECURITY.md).

## License

[MIT](LICENSE) © 2026 artery contributors

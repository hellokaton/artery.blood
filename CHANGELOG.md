# Changelog

## v0.3.1 — 2026-12-31

### Dashboard
- Modern UI refresh: light/dark themes (follows system preference, persisted), English/简体中文 switch (persisted), responsive layout, traffic-split donut, iconography, empty/error/degraded states.
- Machine-aware view: named controllers appear as machine filter chips; selecting a machine scopes totals, top hosts, split and history; combined host rows show which machines contributed to each host.
- Host search and sort (total/upload/download/name).
- Last 14 days history chart backed by new `GET /api/history?days=14&controller=<name>` endpoint.

## v0.3.0 — 2026-12-31

> Renamed from `bloodflow` to **Artery.blood** (`artery` binary/CLI, repo `hellokaton/artery.blood`).

### Architecture
- Split the binary into single-responsibility layers: pure `engine`, `state.Store`, `storage` policy, background `poller`, HTTP `api` adapter, and composition-root `main`.
- Single-writer shared state: the poller task is the only mutator of `Shared<Mutex<Store>>`; HTTP handlers read the in-memory store with no disk I/O.
- Polling runs in a scoped background task for `serve`, so slow controllers or alert endpoints cannot block the HTTP reactor.
- Ticks update memory; snapshots persist on a separate cadence (`--save-every-ms`, default 2000 ms) and on the final tick of bounded runs.

### Correctness and safety
- Strict snapshot decoding: malformed content fails instead of producing an empty engine.
- Fail-closed load policy: primary → `.bak` recovery → degraded slot that is never overwritten.
- Atomic snapshots rotate only a decodable previous file into `.bak` before replace.
- Advisory `flock` per database (`<db>.lock`); a second writer exits.
- Daily retention pruning (`--keep-days`, default 90).
- Token auth for `/api/*` (`--token` / `ARTERY_TOKEN`); dashboard prompts on 401 and displays controller errors.
- Quota alerts now deduplicate per controller per day across restarts (`<db>.alert`) and retry failed delivery after 60 s.

### Added
- Prebuilt release binaries for macOS (ARM64/x64), Linux (x64/ARM64) and Windows (x64), `SHA256SUMS`, GitHub Release workflow, `install.sh` and `install.ps1`.
- Embedded dashboard + API: `GET /`, `GET /api/health`, `GET /api/report?day=today|all|<day>&top=N`.
- Multi-controller polling with per-controller snapshots and combined report.
- `serve` command, `--token`, `--save-every-ms`, `--keep-days`, `--ticks N`.
- Benchmark suite (`bench/bench.py`, synthetic controller, Python reference poller).
- CI workflow, `CONTRIBUTING.md`, `SECURITY.md`, Chinese README.

## v0.2.0 — 2026-12-31
- Embedded HTTP API + dashboard, multi-controller CLI flags, quota webhook/Bark alerts, benchmark suite.
- Active connection markers persisted in the snapshot so restarts and ticks resume exact deltas.
- Outbound HTTPS via `tls.Unaudited` with system roots.

## v0.1.0 — 2026-12-31
- Initial delta-safe mihomo `/connections` engine in Blood.
- `watch` and `report` CLI, atomic TSV snapshots, UTC+8 day boundaries.
- MIT license, systemd unit example.

<div align="center">

# Artery.blood

**用单个 ~2 MB 原生二进制实现 Mihomo（Clash Meta）按域名流量统计 —— 使用 [Blood](https://github.com/anomalyco/blood) 编写。**

**macOS · Linux · Windows** —— 一个静态二进制，无运行时、无需 root。

[![CI](https://github.com/hellokaton/artery.blood/actions/workflows/ci.yml/badge.svg)](https://github.com/hellokaton/artery.blood/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Blood 0.0.28+](https://img.shields.io/badge/Blood-0.0.28%2B-purple.svg)](https://github.com/anomalyco/blood)
[![Single binary](https://img.shields.io/badge/binary-~1.9%20MB-success.svg)](#基准测试)
[![Release](https://img.shields.io/github/v/release/hellokaton/artery.blood)](https://github.com/hellokaton/artery.blood/releases)

[English](README.md) · 简体中文

</div>

---

**Artery.blood**（命令 `artery`）回答代理服务商永远不会回答的问题：**今天到底是哪些域名吃掉了流量？**

它轮询 mihomo 的 `/connections` 接口，把每条连接的字节增量归因到 `日期 × 域名 × 策略链 × 进程 × 规则`，内置 JSON API 与单页仪表盘，支持多 controller 聚合与每日配额告警。无需抓包、无需 root、无需 Prometheus，也没有任何运行时依赖。

```text
artery (day 20818): up 248 B, down 881 B, total 1.1 KiB
HOST                         UP        DOWN      TOTAL
msg-frontier.feishu.cn       53 B      524 B     577 B
play.googleapis.com          39 B      279 B     318 B
```

## 特性

- **精确增量记账**：首次采样作为基线，活跃连接标记持久化，tick 和重启都只统计真实增长，不会把历史字节重新计费。
- **多维归因**：按域名、策略链、进程、规则和 UTC+8 自然日归因，而不只是看总量。
- **现代化内置仪表盘 + JSON API**：深浅色主题、中英文切换、机器筛选、按域名机器归属标签、域名搜索/排序、14 天历史柱状图、流量占比环图；同一进程完成轮询与展示，读路径直接读共享内存 `Store`，不碰磁盘，无 CDN、无构建步骤。
- **多机器/多 controller**：一个进程同时轮询本机与远程 mihomo，命名为不同机器（`--controller mac=… --controller x1=…`），快照分开保存；仪表盘可按机器筛选查看，也能在合并视图中看到每个域名来自哪台机器。
- **重启不丢告警**：每日配额跨阈值触发 webhook JSON / Bark，按 controller 按天去重，投递失败 60 秒后重试。
- **失败封闭的存储**：严格解码、原子写、自动 `.bak` 恢复、进程文件锁；读不出来的历史文件绝不覆盖。
- **极小占用**：原生单二进制，无运行时；2,000 连接实测 RSS 约 **6.9 MB**。

## 安装

### 预编译二进制（推荐）

从 [GitHub Releases](https://github.com/hellokaton/artery.blood/releases) 下载对应平台的二进制：

| 平台 | 文件 |
|---|---|
| macOS Apple Silicon | `artery-macos-arm64` |
| macOS Intel | `artery-macos-x64` |
| Linux x86_64 | `artery-linux-x64` |
| Linux ARM64 | `artery-linux-arm64` |
| Windows x86_64 | `artery-windows-x64.exe` |

macOS / Linux 一键安装（校验 `SHA256SUMS`，安装到 `~/.local/bin/artery`）：

```sh
curl -fsSL https://raw.githubusercontent.com/hellokaton/artery.blood/main/install.sh | sh
```

Windows PowerShell 一键安装（校验 `SHA256SUMS`，安装到 `%LOCALAPPDATA%\Programs\Artery\artery.exe` 并加入用户 PATH）：

```powershell
irm https://raw.githubusercontent.com/hellokaton/artery.blood/main/install.ps1 | iex
```

两个安装脚本均支持指定版本（`ARTERY_VERSION=v0.3.0` / `-Version v0.3.0`）与自定义安装目录（`ARTERY_INSTALL_DIR` / `-InstallDir`）。

### 从源码构建

需要 [Blood](https://github.com/anomalyco/blood) 0.0.28+。

```sh
git clone https://github.com/hellokaton/artery.blood.git
cd artery.blood
blood pkg fetch
blood test
blood build --release artery.main -o artery
```

连接 mihomo 外部控制器（默认 `127.0.0.1:9090`）：

```sh
# 终端 1：轮询 + 仪表盘 + API
./artery serve --api http://127.0.0.1:9090 --db usage.tsv --listen 127.0.0.1:8787

# 终端 2：或者只轮询并打印
./artery watch --api http://127.0.0.1:9090 --db usage.tsv --interval-ms 1000

# 命令行报表
./artery report --db usage.tsv --today --top 20
```

打开 <http://127.0.0.1:8787> 查看仪表盘，或访问 API：

```sh
curl http://127.0.0.1:8787/api/health
curl 'http://127.0.0.1:8787/api/report?day=today&top=20'
```

> **macOS / Sparkle**：Sparkle 的 mihomo 控制器监听 Unix socket（`/tmp/sparkle-mihomo-api.sock`），可先用 `socat TCP-LISTEN:9090,bind=127.0.0.1,reuseaddr,fork UNIX-CONNECT:/tmp/sparkle-mihomo-api.sock` 桥接到 TCP。

## 用法

```text
artery watch  --api URL --db FILE [--interval-ms 1000] [--print-every 60] [--ticks N]
artery watch  --controller NAME=URL [--controller NAME=URL ...] --db BASE.tsv
artery serve  [--listen 127.0.0.1:8787] [--token TOKEN] [--api URL --db FILE | --controller ...]
artery report --db FILE [--top 20] [--today | --day DAY]
```

### 多 controller

每个 controller 独立写入 `BASE.<name>.tsv`，仪表盘与 API 聚合展示：

```sh
./artery serve \
  --controller x1=http://127.0.0.1:19090 \
  --controller mac=http://127.0.0.1:19091 \
  --db usage.tsv --listen 127.0.0.1:8787
```

### 每日配额告警

当日累计流量达到 `--quota` 时触发；每个 controller 每天只投递一次（状态保存在 `<db>.alert`），失败的 webhook 每 60 秒重试：

```sh
./artery watch --api http://127.0.0.1:9090 --db usage.tsv \
  --quota 10GiB \
  --webhook https://example.com/hooks/artery \
  --bark-key YOUR_BARK_KEY
```

<details>
<summary><b>Webhook 负载</b></summary>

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

Bark 使用 `POST https://api.day.app/push`，字段为 `device_key`、`title`、`body`、`group`。
</details>

### 仪表盘安全

默认只绑定 loopback。对外暴露前请设置 token：

```sh
export ARTERY_TOKEN="$(openssl rand -hex 24)"
./artery serve --api http://127.0.0.1:9090 --db usage.tsv \
  --listen 0.0.0.0:8787 --token "$ARTERY_TOKEN"
```

启用后 `/api/*` 需要 `X-Artery-Token: <token>` 或 `Authorization: Bearer <token>`，仪表盘在首次 401 时提示输入；`/` 仅提供静态 HTML 外壳。公网访问请放在 TLS 反向代理之后，并给 mihomo 控制器自身配置 `secret`。

### 调优与数据安全

| 参数 | 默认值 | 作用 |
|---|---|---|
| `--interval-ms` | `1000` | 轮询间隔（实时服务最小 100ms；配合 `--ticks` 可为 `0`） |
| `--save-every-ms` | `2000` | 快照落盘周期；tick 之间只更新内存 |
| `--keep-days` | `90` | 每日裁剪超过 N 天的历史行（`0` 为永久保留） |
| `--ticks N` | `0` | 有限次运行（cron 采样、基准测试） |
| `--quota SIZE` | 关闭 | 每日配额阈值，支持 `B/KiB/MiB/GiB/TiB` |
| `--token TOKEN` | `ARTERY_TOKEN` | 保护 `/api/*` |

运行保证：

- **同一数据库单写者**：第二个使用相同 `--db` 的 `watch`/`serve` 会直接退出（`<db>.lock` 非阻塞独占 `flock`）。
- **快照损坏恢复**：主文件严格校验失败时从 `<db>.bak` 恢复，并在下次保存时自愈主文件；两者都坏则标记 **degraded**，**绝不覆盖原文件**。
- **原子快照**：通过 `write_atomic` 写入；替换前仅当旧快照可解码才轮转到 `<db>.bak`。
- **告警去重**：`notified_day` 持久化在 `<db>.alert`，重启不会重复或丢失当日已超额告警。

## HTTP API

| 方法与路径 | 说明 |
|---|---|
| `GET /` | 内置单页仪表盘（5 秒自动刷新，无 CDN、无构建步骤） |
| `GET /api/health` | `ok`、controller/degraded 计数、今日上下行、活跃连接数 |
| `GET /api/report?day=today\|all\|<day>&top=N` | 合并与按 controller 的汇总及 Top 域名 |
| `GET /api/history?days=14&controller=<name>` | 仪表盘历史柱状图的按天上下行汇总（可按机器过滤） |

## 架构

```text
               ┌──────────────────────────── one process ────────────────────────────┐
mihomo (/connections) ◀──HTTP── poller task ──▶ Shared<Mutex<Store>> ──▶ HTTP adapter ──▶ /, /api/*
   (1..N controllers)              │                    │
                                   │                    └─ Engine (pure accounting, in memory)
                                   ▼
                     atomic snapshots + .bak + .lock + .alert files
```

| 文件 | 职责 | I/O |
|---|---|---|
| [`model.blood`](model.blood) | mihomo `/connections` JSON 类型与解码 | — |
| [`engine.blood`](engine.blood) | 纯增量引擎：apply、归因、Top、汇总、裁剪、严格编解码 | — |
| [`storage.blood`](storage.blood) | 快照加载策略、备份轮转、原子写、进程锁、告警日状态 | Fs |
| [`state.blood`](state.blood) | `Store`：slots、engines、轮询健康、配置、报表、保留期 | — |
| [`poller.blood`](poller.blood) | 后台轮询：拉取 → 加锁 → 更新 → 解锁 → 落盘/告警 | HTTP, Fs, Clock |
| [`api.blood`](api.blood) | 共享 Store 上的 HTTP 适配器、token 鉴权、内置仪表盘 | Clock |
| [`main.blood`](main.blood) | 组合根：CLI、锁、装配、`watch`/`serve`/`report` | all |

详细设计与不变量见 [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)。

## 基准测试

[`bench/bench.py`](bench/bench.py) 启动一个持续增长计数器的合成 mihomo controller，在同一台机器上对比 release 二进制与具有相同差值/快照语义的 Python 参考实现：

```sh
python3 bench/bench.py --binary ./artery --connections 500 --ticks 150
```

Apple Silicon，2026-12-31，Python 3，loopback 模拟 controller：

| 连接数 / 负载 | 轮询器 | ticks | 秒 | ticks/s | ms/tick |
|---|---|---:|---:|---:|---:|
| 500 / 154 KB | artery | 150 | 0.195 | 768 | 1.3 |
| 500 / 154 KB | Python 参考 | 150 | 0.316 | 475 | 2.1 |
| 2,000 / 615 KB | artery | 100 | 0.458 | 218 | 4.6 |
| 2,000 / 615 KB | Python 参考 | 100 | 0.825 | 121 | 8.3 |

模拟 controller 由 Python 运行，本身占用了相当一部分墙钟时间；该结果衡量端到端轮询成本，不代表引擎裸吞吐。实际生产通常是 1 秒一次、连接数远小于此。

## 部署

- **Windows**：直接运行 `artery.exe serve --api http://127.0.0.1:9090 --db usage.tsv --listen 127.0.0.1:8787`（报表用 `artery.exe report`，自启动可创建计划任务）。
- **Linux（systemd user）**：[`deploy/artery-serve.service`](deploy/artery-serve.service) 运行 `serve` 与仪表盘；[`deploy/artery.service`](deploy/artery.service) 仅运行 `watch`。
- **macOS（launchd）**：直接运行 release 二进制，Sparkle 的 Unix socket 用 `socat` 桥接。
- **远程 controller**：支持 `--controller name=https://host:9090`；出站 TLS 使用 Blood 的 `tls.Unaudited` 实现和系统根证书。

## 测试

```sh
blood test
```

覆盖：JSON 解码、按连接差值、基线重启语义、活跃标记持久化、严格拒绝损坏文件、备份恢复、保留期裁剪、`Store` 报表/健康检查、API token 鉴权、路由与仪表盘。

## 已知限制

- 存储目前是快照文件而非 SQLite/WAL：每次保存会重写剩余历史，崩溃最多丢失 `--save-every-ms` 窗口的数据。
- poller 内多 controller 拉取是串行的（每个超时 3 秒）；慢 controller 会延迟其他 controller，但不会阻塞 HTTP。
- Unix socket controller 需要 `socat` 等 TCP 桥接。
- 出站 TLS 使用未经独立审计的 `tls.Unaudited`；包含凭据的 webhook URL 请自行权衡。
- 尚未接入 SIGTERM 优雅退出；进程被终止时可能丢失最后几秒数据。
- 配额告警按 controller 按天触发，暂不支持按域名规则或死信队列。

版本历史见 [`CHANGELOG.md`](CHANGELOG.md)，设计细节见 [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)。

## 参与贡献

欢迎提交 Issue 与 Pull Request，请先阅读 [`CONTRIBUTING.md`](CONTRIBUTING.md)。安全问题请按 [`SECURITY.md`](SECURITY.md) 私下报告。

## 许可证

[MIT](LICENSE) © 2026 artery contributors

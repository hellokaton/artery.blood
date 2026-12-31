# Security Policy

## Reporting a vulnerability

Please **do not** open a public issue for security problems. Report them privately to the repository owner via GitHub's [private vulnerability reporting](../../security/advisories/new) or a direct contact listed on the GitHub profile. Include reproduction steps, impact, and the affected version/commit.

## Deployment notes

- `bloodflow serve` binds `127.0.0.1` by default. If you listen on another interface, set `BLOODFLOW_TOKEN` / `--token` and terminate TLS in a reverse proxy. The dashboard shell at `/` is always public; `/api/*` is protected when a token is configured.
- The token check is a plain string comparison over HTTP headers. Do not send it over plaintext networks.
- Protect the mihomo controller itself with its `secret` setting and never expose port 9090 publicly. bloodflow supports the controller URL only; provide a secret-bearing proxy or local tunnel as needed.
- Snapshot files (`*.tsv`, `*.bak`, `*.alert`) contain domain names and process names from your traffic. Store them with appropriate file permissions and exclude them from backups you share.
- Outbound HTTPS (controllers, webhook, Bark) uses Blood's `tls.Unaudited` layer with system trust roots. It is not independently audited; avoid putting long-lived secrets in webhook URLs where that matters.
- bloodflow does not execute external commands, does not require root, and makes no network requests except to the configured controller and alert endpoints.

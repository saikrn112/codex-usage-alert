# AIUsage for macOS

The native menu-bar app monitors Codex, Claude Desktop cached plan usage, Claude Code local token totals, and live Antigravity quotas. See [native setup and source limitations](NATIVE.md).

# Codex Usage Alert

Experimental macOS monitor for included Codex usage. Uses the local authenticated Codex app-server, not inference requests. Sends a Pushover alert after a confirmed blocked-to-allowed transition for the same account.

## Setup

Install a recent Codex CLI and sign in with ChatGPT. Install Pushover on your iPhone and obtain a user key and application token from https://pushover.net/.

```sh
git clone https://github.com/saikrn112/codex-usage-alert.git
cd codex-usage-alert
python3 codex_alert.py setup
python3 codex_alert.py status
python3 codex_alert.py test
python3 codex_alert.py install
```

Check logs: `tail -f ~/.config/codex-alert/monitor.log`

Stop service: `python3 codex_alert.py uninstall`

Keep this checkout at the same path after installation. Configuration is stored locally with restricted permissions; credentials are not committed. The Mac must be awake and online. No alert is sent on the first observation or when the server does not provide an authoritative availability flag and account ID. Older CLI versions may not expose these fields. Model-specific limits may differ from ordinary usage. Failed delivery is retried; a crash after successful delivery but before state persistence can cause a duplicate. Log rotation is not implemented yet.

Protocol: https://github.com/openai/codex/blob/main/codex-rs/app-server-protocol/schema/json/v2/GetAccountRateLimitsResponse.json

Run unit tests: `python3 -m unittest discover -s tests`.

Initial MVP; live macOS and Pushover testing not yet performed.

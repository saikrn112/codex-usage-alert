# Native AIUsage

Run `bash scripts/install.sh` on macOS 14+ with Swift and system Python 3 available. It builds and installs `~/Applications/AIUsage.app`, including its collector resource bundle. Quit the previous AIUsage instance before reinstalling.

- **Codex:** authenticated local app-server rate limits.
- **Claude Desktop (personal plan):** reads the latest sample from Desktop's `plan-usage-history.json` (v1/v2). This is cached history, not a live API. The original sample timestamp is displayed and samples older than five minutes are marked stale. Desktop does not always update this file when its Usage page refreshes; consult that page for current limits. History does not contain reset times. No Desktop cookies or OAuth credentials are extracted.
- **Claude Code:** optional official status-line quota snapshots, plus rolling five-hour/seven-day token totals from local transcripts. Tokens include input, output, cache creation and cache reads. Repeated content blocks and copied messages are deduplicated by message ID. These local totals can combine personal and managed sessions and are not subscription quotas or billing estimates. `CLAUDE_CONFIG_DIR` is respected when set in the app's environment.
- **Antigravity:** live per-model quotas and reset times from the running standalone macOS app's loopback `GetUserStatus` service. Uses its local CSRF authentication in memory and verifies TLS with the certificate bundled in the installed app. Proxies and redirects are disabled. No prompts, inference calls, cloud credentials or account details are exported. Tested with standalone 2.35.2; older VS Code-based releases are not supported by this collector.

Claude Code's statusLine command can invoke `bash /absolute/path/to/scripts/claude-status.sh`, forwarding its JSON stdin. Preserve any existing status-line output. Managed/API sessions often have no `rate_limits`; those leave the previous valid quota snapshot unchanged. Snapshots older than five minutes are labeled stale. The app does not invent percentages from token counts.

All sources refresh every minute. Antigravity must be running and signed in. Source failures do not block Codex updates. Phone notifications are not implemented; Mac notification transition state is in memory only.

Validation: `swift test` and `python3 -B -m unittest discover -s tests -v`.

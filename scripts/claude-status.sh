#!/bin/bash
# Reads Claude Code status-line JSON on stdin and stores only its rate_limits.
# Sessions without rate_limits (e.g. Bedrock/API-key logins) are ignored so they
# don't overwrite the last snapshot from a subscription session.
set -euo pipefail
umask 077
dir="$HOME/Library/Application Support/AIUsage"
mkdir -p "$dir"
tmp="$(mktemp "$dir/claude.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
if /usr/bin/python3 -c '
import sys, json
r = json.load(sys.stdin).get("rate_limits")
if not r:
    sys.exit(1)
json.dump({"rate_limits": r}, sys.stdout)
' > "$tmp"; then
    mv "$tmp" "$dir/claude.json"
fi

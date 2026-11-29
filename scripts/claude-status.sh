#!/bin/bash
set -euo pipefail
umask 077
dir="$HOME/Library/Application Support/AIUsage"
mkdir -p "$dir"
tmp="$(mktemp "$dir/claude.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
/usr/bin/python3 -c 'import sys,json; d=json.load(sys.stdin); json.dump({"rate_limits":d.get("rate_limits")},sys.stdout)' > "$tmp"
mv "$tmp" "$dir/claude.json"

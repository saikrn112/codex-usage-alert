"""Read local usage only; never emit credentials, prompts, or account identifiers."""
import datetime
import json
import math
import os
from pathlib import Path
import re
import ssl
import struct
import subprocess
import time
import urllib.request


def number(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value)


def timestamp(value):
    if number(value):
        return value
    if isinstance(value, str):
        try:
            return datetime.datetime.fromisoformat(value.replace('Z', '+00:00')).timestamp()
        except ValueError:
            pass
    return None


def claude_tokens(root, now):
    # A message may occur once per content block, and in multiple transcripts.
    # Merge cumulative counters by message ID instead of counting each occurrence.
    messages = {}
    fields = ('input_tokens', 'output_tokens', 'cache_creation_input_tokens', 'cache_read_input_tokens')
    files = 0
    for path in root.rglob('*.jsonl'):
        try:
            if path.stat().st_mtime < now - 7 * 86400:
                continue
            files += 1
            with path.open(errors='replace') as stream:
                for line in stream:
                    try:
                        row = json.loads(line)
                        if not isinstance(row, dict) or row.get('type') != 'assistant':
                            continue
                        message = row.get('message') or {}
                        usage = message.get('usage')
                        at = timestamp(row.get('timestamp'))
                        key = message.get('id') or row.get('uuid')
                        if not key or not isinstance(usage, dict) or at is None or not now - 7 * 86400 <= at <= now:
                            continue
                        counts = [int(usage.get(k, 0)) if number(usage.get(k, 0)) and usage.get(k, 0) >= 0 else 0 for k in fields]
                        old = messages.get(key)
                        messages[key] = (min(at, old[0]), [max(a, b) for a, b in zip(counts, old[1])]) if old else (at, counts)
                    except (ValueError, TypeError, AttributeError):
                        continue
        except OSError:
            continue
    return {'fiveHourTokens': sum(sum(c) for t, c in messages.values() if t >= now - 5 * 3600),
            'sevenDayTokens': sum(sum(c) for _, c in messages.values()), 'filesScanned': files}


def claude_desktop(path):
    """Desktop's own quota history; cached, never presented as a live reading."""
    empty = {'models': [], 'status': 'No Desktop quota history available'}
    try:
        data = json.loads(path.read_text())
        if data.get('version') not in (1, 2):
            return empty
        samples = [x for x in data.get('samples', []) if isinstance(x, dict) and number(x.get('t'))]
        if not samples:
            return empty
        sample = max(samples, key=lambda x: x['t'])
        usage = sample.get('u', sample)
        labels = {'fh': 'Five hour', 'sd': 'Seven day', 'so': 'Weekly Opus',
                  'sn': 'Weekly Sonnet', 'oa': 'Weekly OAuth apps', 'cw': 'Weekly Cowork'}
        models = [{'name': label, 'window': {'usedPercent': usage[key], 'resetsAt': None}}
                  for key, label in labels.items() if number(usage.get(key)) and 0 <= usage[key] <= 100]
        return {'models': models, 'status': 'Cached Desktop plan usage', 'checkedAt': sample['t'] / 1000}
    except (OSError, ValueError, TypeError, AttributeError):
        return empty


def run(args):
    return subprocess.run(args, capture_output=True, text=True, timeout=5, check=True).stdout


def bundled_certificate(app):
    # Trust the same bundled certificate as this installed Antigravity version.
    with (app / 'Contents/Resources/app.asar').open('rb') as stream:
        _, header_size, _, json_size = struct.unpack('<4I', stream.read(16))
        if json_size > 32_000_000:
            raise ValueError('Invalid application archive')
        header = json.loads(stream.read(json_size))
        entry = header['files']['dist']['files']['actuator']['files']['pinnedLsCert.js']
        stream.seek(8 + header_size + int(entry['offset']))
        source = stream.read(entry['size']).decode()
    return '\n'.join(re.findall(r'-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----', source, re.S))


def model_quotas(response):
    configs = response.get('userStatus', {}).get('cascadeModelConfigData', {}).get('clientModelConfigs', [])
    result = []
    for config in configs:
        quota = config.get('quotaInfo')
        if not isinstance(quota, dict):
            continue
        # Protobuf JSON omits a scalar at its default (zero) value.
        fraction = quota.get('remainingFraction', 0)
        if not number(fraction) or not 0 <= fraction <= 1:
            continue
        reset = timestamp(quota.get('resetTime'))
        if 'remainingFraction' not in quota and reset is None:
            continue
        result.append({'name': config.get('label') or config.get('modelId') or 'Model',
                       'window': {'usedPercent': (1 - fraction) * 100, 'resetsAt': reset}})
    return result


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def antigravity():
    listing = run(['/bin/ps', '-axo', 'pid=,comm='])
    candidates = []
    for line in listing.splitlines():
        parts = line.strip().split(None, 1)
        if len(parts) == 2 and parts[1].endswith('/Antigravity.app/Contents/Resources/bin/language_server'):
            candidates.append((parts[0], Path(parts[1].split('/Contents/')[0])))
    if not candidates:
        return {'models': [], 'status': 'Open Antigravity to read its quotas'}
    for pid, app in candidates:
        # Read only the selected local server's auth. Never persist it or print ps output.
        command = run(['/bin/ps', 'eww', '-p', pid, '-o', 'command='])
        match = re.search(r'(?:^|\s)ANTIGRAVITY_SERVER_CSRF_TOKEN=([^\s]+)', command)
        if not match:
            match = re.search(r'--csrf_token(?:=|\s+)([^\s]+)', command)
        if not match:
            continue
        token = match[1]
        listeners = run(['/usr/sbin/lsof', '-nP', '-a', '-p', pid, '-iTCP', '-sTCP:LISTEN', '-Fn'])
        ports = sorted(set(re.findall(r':(\d+)\s*$', listeners, re.M)))
        context = ssl.create_default_context(cadata=bundled_certificate(app))
        opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect(), urllib.request.HTTPSHandler(context=context))
        for port in ports:
            try:
                request = urllib.request.Request(
                    'https://127.0.0.1:' + port + '/exa.language_server_pb.LanguageServerService/GetUserStatus',
                    data=b'{}', headers={'Content-Type': 'application/json', 'Connect-Protocol-Version': '1', 'x-codeium-csrf-token': token})
                with opener.open(request, timeout=2) as response:
                    data = json.loads(response.read(4_000_001))
                models = model_quotas(data)
                if models:
                    return {'models': models, 'status': 'Live local quotas', 'checkedAt': time.time()}
            except (OSError, ValueError, KeyError, TypeError, AttributeError):
                continue
    return {'models': [], 'status': 'Quota service unavailable; check Antigravity sign-in'}


def collect():
    home = Path.home()
    config = Path(os.environ.get('CLAUDE_CONFIG_DIR', str(home / '.claude')))
    result = {'claudeTokens': claude_tokens(config / 'projects', time.time()),
              'claudeDesktop': claude_desktop(home / 'Library/Application Support/Claude/plan-usage-history.json')}
    try:
        result['antigravity'] = antigravity()
    except Exception:
        # Exception details can contain process arguments. Keep UI diagnostics sanitized.
        result['antigravity'] = {'models': [], 'status': 'Cannot read local Antigravity service'}
    return result


if __name__ == '__main__':
    print(json.dumps(collect(), allow_nan=False))

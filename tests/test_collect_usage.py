import importlib.util
import json
import os
from pathlib import Path
import tempfile
import unittest

spec = importlib.util.spec_from_file_location('collector', Path(__file__).parents[1] / 'Sources/AIUsageCore/Resources/collect_usage.py')
collector = importlib.util.module_from_spec(spec)
spec.loader.exec_module(collector)


class CollectorTests(unittest.TestCase):
    def test_transcript_duplicates_and_windows(self):
        now = 1800000000
        def row(key, at, output):
            return {'type': 'assistant', 'timestamp': at, 'message': {'id': key, 'usage': {
                'input_tokens': 10, 'output_tokens': output, 'cache_read_input_tokens': 20}}}
        with tempfile.TemporaryDirectory() as root:
            p = Path(root)
            rows = [row('a', now - 60, 2), row('a', now - 59, 5), row('b', now - 86400, 3),
                    row('old', now - 8 * 86400, 100), row('future', now + 60, 100)]
            (p / 'one.jsonl').write_text('\n'.join(map(json.dumps, rows)) + '\n{truncated')
            (p / 'copy.jsonl').write_text(json.dumps(rows[0]))
            for file in p.iterdir(): os.utime(file, (now, now))
            result = collector.claude_tokens(p, now)
            self.assertEqual(result['fiveHourTokens'], 35)
            self.assertEqual(result['sevenDayTokens'], 68)

    def test_quota_zero_and_missing(self):
        models = [{'label': 'Half', 'quotaInfo': {'remainingFraction': .5, 'resetTime': '2026-12-01T00:00:00Z'}},
                  {'label': 'Exhausted', 'quotaInfo': {'resetTime': '2026-12-01T00:00:00Z'}},
                  {'label': 'Unknown', 'quotaInfo': {}},
                  {'label': 'Invalid', 'quotaInfo': {'remainingFraction': -1}},
                  {'label': 'Missing'}]
        result = collector.model_quotas({'userStatus': {'cascadeModelConfigData': {'clientModelConfigs': models}}})
        self.assertEqual([m['window']['usedPercent'] for m in result], [50, 100])
        self.assertIsNotNone(result[0]['window']['resetsAt'])

    def test_desktop_history_uses_sample_date_and_latest_sample(self):
        with tempfile.TemporaryDirectory() as root:
            path = Path(root) / 'history.json'
            path.write_text(json.dumps({'version': 2, 'samples': [
                {'t': 2000, 'org': 'private', 'u': {'fh': 25, 'sd': 60}},
                {'t': 1000, 'u': {'fh': 0}}]}))
            result = collector.claude_desktop(path)
            self.assertEqual(result['checkedAt'], 2)
            self.assertEqual(result['models'][0]['window']['usedPercent'], 25)
            self.assertNotIn('private', json.dumps(result))
            self.assertIsNone(result['models'][0]['window']['resetsAt'])

    def test_redirects_do_not_forward_local_auth(self):
        self.assertIsNone(collector.NoRedirect().redirect_request(None, None, 302, '', {}, 'https://example.com'))


if __name__ == '__main__':
    unittest.main()

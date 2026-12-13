"""Offline unit tests for dev-setup/scan.py: settings, skip patterns and reports.

No network and no detect-secrets install needed; the end-to-end tests (test-dev-setup.sh and
test-dev-setup.ps1) cover real scans.
"""
import importlib.util
import json
import re
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('scan_engine', ROOT / 'dev-setup' / 'scan.py')
scan = importlib.util.module_from_spec(spec)
spec.loader.exec_module(scan)


def write(directory, name, text):
    path = Path(directory) / name
    path.write_text(text, encoding='utf-8')
    return path


class SettingsTests(unittest.TestCase):
    def test_shipped_settings_parse(self):
        args = scan.parse_settings(ROOT / 'dev-setup' / 'scan-settings.txt')
        self.assertIn('--disable-filter', args)
        self.assertEqual(args.count('--exclude-lines'), 3)

    def test_comments_and_blank_lines_are_ignored(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = write(tmp, 's.txt', '# comment\n\n  exclude-files   ^vendor/  \n')
            self.assertEqual(scan.parse_settings(path), ['--exclude-files', '^vendor/'])

    def test_missing_file_means_no_settings(self):
        self.assertEqual(scan.parse_settings(Path('does-not-exist.txt')), [])

    def test_unknown_option_is_refused(self):
        with tempfile.TemporaryDirectory() as tmp:
            for bad in ('baseline evil.json', 'no-verify yes', 'exclude_lines x'):
                with self.subTest(bad=bad), self.assertRaises(scan.UsageError):
                    scan.parse_settings(write(tmp, 's.txt', bad + '\n'))

    def test_invalid_regex_and_missing_value_are_refused(self):
        with tempfile.TemporaryDirectory() as tmp:
            for bad in ('exclude-lines (unclosed', 'exclude-lines', 'disable-plugin '):
                with self.subTest(bad=bad), self.assertRaises(scan.UsageError):
                    scan.parse_settings(write(tmp, 's.txt', bad + '\n'))


def checksum_rules():
    args = scan.parse_settings(ROOT / 'dev-setup' / 'scan-settings.txt')
    return [re.compile(value) for option, value in zip(args[::2], args[1::2], strict=True) if option == '--exclude-lines']


class ChecksumRuleTests(unittest.TestCase):
    """The shipped line rules skip checksum lines, and nothing that could hold a credential."""

    SKIPPED = [
        '      "integrity": "sha512-XI5MPzVNApjAyhQzphX8BkmKsKUxD4LdyK24iZeQEGHHnuEnaG+XuN6HZMG0hGzAwG9KkWQ5wHbUo2zyc+lA4yQ==",',
        '  integrity sha512-XI5MPzVNApjAyhQzphX8BkmKsKUxD4LdyK24iZeQEGHHnuEnaG==',
        '    resolution: {integrity: sha512-XI5MPzVNApjAyhQzphX8BkmKsKUxD4LdyK24iZeQEGHHnuEnaG==}',
        '        "contentHash": "Vfz8pPEg8xk8Q5bHzT7WnUr1RPNEIoX7DpQDzE5xh1eFj1H1QwSQ0h9nqiDUCwIEkLtpVWqUNi4w==",',
        '        "revision" : "5d5c2c9a1a73b4f66d2e71fc0bbbd9c4a0e2c4d1",',
    ]
    # Deliberate fake credentials; the pragma tells detect-secrets so (this repository scans itself).
    SCANNED = [
        '      "resolved": "https://ci-bot:token-value@registry.example.com/left-pad/-/left-pad-1.3.0.tgz",',  # pragma: allowlist secret
        '  password: "integrity-is-not-a-checksum"',  # pragma: allowlist secret
        'aws_secret_access_key = "contentHash"',  # pragma: allowlist secret
        '    "token": "5d5c2c9a1a73b4f66d2e71fc0bbbd9c4a0e2c4d1",',  # pragma: allowlist secret
    ]

    def test_checksum_lines_are_skipped(self):
        for line in self.SKIPPED:
            with self.subTest(line=line):
                self.assertTrue(any(rule.search(line) for rule in checksum_rules()))

    def test_lines_that_may_hold_credentials_are_still_scanned(self):
        for line in self.SCANNED:
            with self.subTest(line=line):
                self.assertFalse(any(rule.search(line) for rule in checksum_rules()))


class SkipOriginTests(unittest.TestCase):
    def test_normalize_forms(self):
        expected = 'github.com/example-archive/repo'
        for url in ('https://github.com/Example-Archive/repo.git',
                    'https://user@github.com/example-archive/repo',
                    'git@github.com:example-archive/repo.git',
                    'ssh://git@github.com/example-archive/repo.git',
                    'ssh://git@github.com:22/example-archive/repo.git',
                    'HTTPS://GITHUB.COM/example-archive/repo/'):
            with self.subTest(url=url):
                self.assertEqual(scan.normalize_origin(url), expected)

    def test_matching(self):
        patterns = ['github.com/example-archive/*']
        self.assertEqual(scan.skipped_origin('git@github.com:Example-Archive/x.git', patterns), patterns[0])
        self.assertIsNone(scan.skipped_origin('https://github.com/example-archived/x', patterns))
        self.assertIsNone(scan.skipped_origin('https://github.com/acme/x', patterns))
        self.assertIsNone(scan.skipped_origin('', patterns))

    def test_shipped_skip_list_is_empty(self):
        self.assertEqual(scan.skip_patterns(ROOT / 'dev-setup' / 'skip-origins.txt'), [])


BASELINE = {
    'version': '1.5.0',
    'results': {
        'config\\app.ini': [
            {'type': 'Secret Keyword', 'filename': 'config\\app.ini', 'hashed_secret': 'a' * 40,
             'is_verified': False, 'line_number': 7},
        ],
        'deploy/keys.txt': [
            {'type': 'AWS Access Key', 'filename': 'deploy/keys.txt', 'hashed_secret': 'b' * 40,
             'is_verified': True, 'line_number': 2},
        ],
    },
}


class ReportTests(unittest.TestCase):
    def test_findings_are_sorted_with_forward_slashes(self):
        self.assertEqual(scan.findings(BASELINE), [
            ('config/app.ini', 7, 'Secret Keyword', False),
            ('deploy/keys.txt', 2, 'AWS Access Key', True),
        ])

    def test_reports_never_include_hashes(self):
        rows = scan.findings(BASELINE)
        for text in (scan.render_report(rows), scan.render_report(rows, as_json=True), scan.render_summary(rows)):
            self.assertNotIn('a' * 40, text)
            self.assertNotIn('b' * 40, text)
            self.assertNotIn('hashed_secret', text)

    def test_text_report(self):
        text = scan.render_report(scan.findings(BASELINE))
        self.assertIn('2 possible secret(s)', text)
        self.assertIn('deploy/keys.txt:2  [VERIFIED LIVE', text)

    def test_json_report(self):
        data = json.loads(scan.render_report(scan.findings(BASELINE), as_json=True))
        self.assertEqual(data['total'], 2)
        self.assertEqual(data['findings'][1], {'file': 'deploy/keys.txt', 'line': 2,
                                               'type': 'AWS Access Key', 'verified_live': True})

    def test_empty(self):
        self.assertEqual(scan.render_report([]), 'No possible secrets found.')
        self.assertEqual(json.loads(scan.render_report([], as_json=True))['total'], 0)


class CommandTests(unittest.TestCase):
    def test_repo_refuses_a_folder_that_is_not_a_clone(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.assertEqual(scan.main(['repo', tmp]), 2)

    def test_summary(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = write(tmp, 'b.json', json.dumps(BASELINE))
            self.assertEqual(scan.main(['summary', str(path)]), 0)


if __name__ == '__main__':
    unittest.main()

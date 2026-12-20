import contextlib
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import capture
import files
import snapshot
from test_capture import DAYS, FOODS, Workspace
from test_convert import SOURCE

ROOT = Path(__file__).resolve().parent
PRIVATE = 'fixture-sensitive-marker'


class FileTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)
        self.output = self.folder / 'test.json'

    def run_cli(self, *args, script='convert.py'):
        return subprocess.run([sys.executable, '-B', str(ROOT / script), *args], capture_output=True,
                              env={'PATH': str(self.folder), 'HOME': str(self.folder)}, timeout=10, check=False)

    def test_offline_command(self):
        proc = self.run_cli('--input', SOURCE, '--output', self.output)
        self.assertEqual(proc.returncode, 0)
        self.assertTrue(self.output.is_file())
        data = json.loads(self.output.read_bytes())
        self.assertEqual(len(data['entries']), 3)
        self.assertEqual(self.output.stat().st_mode & 0o777, 0o600)
        self.assertNotIn(b'2026-', proc.stdout + proc.stderr)
        self.assertNotIn(str(self.folder).encode(), proc.stdout + proc.stderr)

    def test_no_overwrite(self):
        self.output.write_bytes(b'original')
        source = self.folder / 'input.json'
        source.write_bytes(SOURCE.read_bytes())
        for target in (self.output, source, self.folder / 'link'):
            if target.name == 'link':
                target.symlink_to(self.output)
            proc = self.run_cli('--input', source, '--output', target)
            self.assertNotEqual(proc.returncode, 0)
        self.assertEqual(source.read_bytes(), SOURCE.read_bytes())
        self.assertEqual(self.output.read_bytes(), b'original')
        self.output.unlink()
        link = os.link

        def race(temp, target):
            self.output.write_bytes(b'other process')
            link(temp, target)

        with patch('files.os.link', side_effect=race), self.assertRaises(FileExistsError):
            files.publish(self.output, {'data': 1})
        self.assertEqual(self.output.read_bytes(), b'other process')

    def test_no_partial_output(self):
        for action in (patch('files.os.fsync', side_effect=OSError('disk full')),
                       patch('files.os.link', side_effect=OSError('write failed')),
                       patch('files.Path.read_bytes', return_value=b'{}')):
            with action, self.assertRaises((OSError, snapshot.Invalid)):
                files.publish(self.output, {'data': 7})
            self.assertEqual(list(self.folder.iterdir()), [])
        with patch('files.REPO', self.folder.resolve()), self.assertRaises(snapshot.Invalid):
            files.publish(self.output, {'data': 1})

    def test_redacted_errors(self):
        invalid = self.folder / (PRIVATE + '.json')
        for content in (b'{', SOURCE.read_bytes().replace(b'"totalKcal":150', b'"totalKcal":99')):
            invalid.write_bytes(content)
            proc = self.run_cli('--input', invalid, '--output', self.output)
            self.assertNotEqual(proc.returncode, 0)
            self.assertNotIn(PRIVATE.encode(), proc.stderr + proc.stdout)
            self.assertNotIn(b'Traceback', proc.stderr)
            self.assertFalse(self.output.exists())
        proc = self.run_cli('--invalid-' + PRIVATE)
        self.assertNotEqual(proc.returncode, 0)
        self.assertNotIn(PRIVATE.encode(), proc.stderr)

    def test_capture_fails_closed(self):
        proc = self.run_cli('--days-source', DAYS, '--foods-source', FOODS, '--output', self.output,
                            script='capture.py')
        self.assertNotEqual(proc.returncode, 0)
        self.assertFalse(self.output.exists())
        fake = self.folder / 'ntn'
        fake.write_text('#!/bin/sh\necho ' + PRIVATE + ' >&2\nexit 2\n')
        fake.chmod(0o700)
        proc = self.run_cli('--confirm-read', '--days-source', DAYS, '--foods-source', FOODS,
                            '--output', self.output, script='capture.py')
        self.assertNotEqual(proc.returncode, 0)
        for marker in (PRIVATE, DAYS, FOODS, str(self.folder), 'Traceback'):
            self.assertNotIn(marker.encode(), proc.stdout + proc.stderr)
        self.assertFalse(self.output.exists())

    def test_transport_timeout(self):
        stderr = io.StringIO()
        with patch('capture.subprocess.run', side_effect=subprocess.TimeoutExpired(PRIVATE, 60)), \
                patch('capture.time.sleep'), contextlib.redirect_stderr(stderr):
            code = capture.main(['--confirm-read', '--days-source', DAYS, '--foods-source', FOODS,
                                 '--output', str(self.output)])
        self.assertNotEqual(code, 0)
        self.assertIn('timeout', stderr.getvalue())
        self.assertNotIn(PRIVATE, stderr.getvalue())
        self.assertFalse(self.output.exists())

    def test_ntn_transport(self):
        workspace = Workspace()

        def fake(cmd, **kwargs):
            self.assertEqual(cmd[:2], ['ntn', 'api'])
            self.assertIn('2026-12-01', cmd)
            body = json.loads(kwargs['input']) if kwargs['input'] else None
            self.assertEqual(cmd[cmd.index('-X') + 1], 'POST' if body else 'GET')
            params = [tuple(v.split('==', 1)) for v in cmd if '==' in v]
            data = workspace(cmd[2], params, body)
            return subprocess.CompletedProcess(cmd, 0, snapshot.encode(data), b'')

        with patch('capture.subprocess.run', side_effect=fake), patch('capture.time.sleep'), \
                contextlib.redirect_stdout(io.StringIO()):
            code = capture.main(['--confirm-read', '--days-source', DAYS, '--foods-source', FOODS,
                                 '--output', str(self.output)])
        self.assertEqual(code, 0)
        result = snapshot.read_snapshot(self.output)
        self.assertEqual(result['coverage']['linkCount'], 3)
        self.assertNotIn(DAYS.encode(), self.output.read_bytes())
        self.assertNotIn(b'unlinked private text', self.output.read_bytes())

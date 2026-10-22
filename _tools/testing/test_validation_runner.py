"""Regression for process evidence, timeout handling and suite selection."""
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import validation_runner as runner
from validation_suites import SUITES


class ValidationRunnerTests(unittest.TestCase):
    def test_explicit_completion_required(self):
        self.assertFalse(runner.assess('startup only', 0))
        self.assertFalse(runner.assess('checks=0 failures=0', 0))
        self.assertTrue(runner.assess('POOL_CHECKS=12 FAILURES=0', 0))
        self.assertFalse(runner.assess('checks=12 failures=1', 0))
        self.assertFalse(runner.assess('checks=12 failures=0', 1))
        self.assertFalse(runner.assess('other PASS', 0, 'REQUIRED_PASS:'))
        self.assertTrue(runner.assess('MUSIC: 291 checks, 0 failures', 0))
        self.assertFalse(runner.assess('MUSIC: 291 checks, 1 failures', 0, 'MUSIC:'))
        self.assertTrue(runner.assess('DRAGON_PATH_CHECKS 3656 failures=0', 0))
        self.assertFalse(runner.assess('DRAGON_PATH_CHECKS 3656 failures=1', 0))

    def test_silent_errors_reject_pass(self):
        for error in ['SCRIPT ERROR: bad call', 'ERROR: missing', 'THING_FAIL: bad', 'Invalid call']:
            self.assertFalse(runner.assess('DONE\n' + error, 0, 'DONE'))
        self.assertTrue(runner.assess('DONE checks=5 failures=0', 0, 'DONE'))
        self.assertFalse(runner.assess('DONE checks=5 failures=1', 0, 'DONE'))

    def test_timeout_keeps_partial_evidence(self):
        error = subprocess.TimeoutExpired(['godot'], 1, output=b'partial stdout', stderr=b'partial stderr')
        with tempfile.TemporaryDirectory() as target, patch.object(runner.subprocess, 'run', side_effect=error):
            self.assertFalse(runner.run_case(runner.Case('timeout', 'dummy.gd'), 'godot', Path(target)))
            output = (Path(target) / 'timeout.log').read_text(encoding='utf-8')
            self.assertIn('partial stdout', output)
            self.assertIn('partial stderr', output)
            self.assertIn('VALIDATION_TIMEOUT', output)

    def test_render_arguments_and_logs(self):
        case = runner.Case('render', 'dummy.gd', marker='DONE', render=True, user_args=('grown',))
        with tempfile.TemporaryDirectory() as target, patch.object(runner.subprocess, 'run') as run:
            run.return_value = subprocess.CompletedProcess([], 0, 'DONE', '')
            self.assertTrue(runner.run_case(case, 'godot', Path(target)))
            command = run.call_args.args[0]
            self.assertNotIn('--headless', command)
            self.assertEqual(command[-2:], ['--', 'grown'])
            self.assertIn('gl_compatibility', command)

    def test_empty_filter_is_failure_and_list_never_launches(self):
        with patch.object(runner.subprocess, 'run') as run:
            self.assertEqual(runner.main(['effects', 'impossible-case']), 2)
            self.assertEqual(runner.main(['effects', '--list']), 0)
            run.assert_not_called()

    def test_registered_scripts_exist(self):
        for cases in SUITES.values():
            for case in cases:
                self.assertTrue((runner.ROOT / '_tools' / case.script).is_file(), case.script)
                self.assertGreater(case.timeout, 0)


if __name__ == '__main__':
    unittest.main()

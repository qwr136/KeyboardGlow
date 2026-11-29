"""A skipped test must not be reported as passed; a failure must fail CI."""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


class RunnerReportTests(unittest.TestCase):
    def probe(self, source=None, arguments=()):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            shutil.copyfile(Path(__file__).with_name('run_tests.py'), root/'run_tests.py')
            if source is not None:
                (root/'test_sample.py').write_text('import unittest\n'+source)
            result = subprocess.run([sys.executable, str(root/'run_tests.py'), *arguments],
                                    capture_output=True, text=True, timeout=30)
            return result, (root/'report.txt').read_text()

    def test_empty_suite_fails(self):
        result, report = self.probe()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('总计 0, 通过 0', result.stdout)
        self.assertIn('不得作为有效验收', report)

    def test_all_skipped_fails(self):
        result, report = self.probe('@unittest.skip("fixture")\nclass Sample(unittest.TestCase):\n def test_skip(self): pass\n')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('通过 0', result.stdout)
        self.assertIn('跳过 1', result.stdout)

    def test_multiple_failing_subtests_count_one_failed_case(self):
        result, _ = self.probe('class Sample(unittest.TestCase):\n def test_subcases(self):\n  for i in range(3):\n   with self.subTest(i=i): self.fail("fixture")\n')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('总计 1, 通过 0, 失败 1', result.stdout)
        self.assertIn('失败事件 3', result.stdout)
        self.assertNotIn('通过 -', result.stdout)

    def test_success_with_optional_skip_is_valid(self):
        result, _ = self.probe('class Sample(unittest.TestCase):\n def test_pass(self): pass\n @unittest.skip("optional")\n def test_skip(self): pass\n')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('总计 2, 通过 1, 失败 0, 跳过 1', result.stdout)

    def test_pattern_cannot_hide_an_empty_subset(self):
        result, report = self.probe('class Sample(unittest.TestCase):\n def test_pass(self): pass\n', ['--pattern', 'test_missing.py'])
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('局部预检，非全量', report)

    def test_distinguishes_pass_failure_and_skip(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            shutil.copyfile(Path(__file__).with_name('run_tests.py'), root/'run_tests.py')
            (root/'test_sample.py').write_text(
                'import unittest\nclass Sample(unittest.TestCase):\n'
                '    def test_pass(self): self.assertTrue(True)\n'
                '    @unittest.skip("optional")\n'
                '    def test_skip(self): pass\n'
                '    def test_fail(self): self.fail("expected fixture failure")\n')
            result = subprocess.run([sys.executable, str(root/'run_tests.py')],
                                    capture_output=True, text=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn('总计 3, 通过 1, 失败 1, 跳过 1', result.stdout)
            report = (root/'report.txt').read_text()
            self.assertIn('只代表源码层', report)
            self.assertIn('expected fixture failure', report)


if __name__ == '__main__':
    unittest.main()

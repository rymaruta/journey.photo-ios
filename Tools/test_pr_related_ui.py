#!/usr/bin/env python3
"""PR関連UIテスト選別の回帰テスト。macOS/Xcode不要。"""
import contextlib
import io
import pathlib
import tempfile
import unittest
from unittest.mock import patch
import sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import importlib.util
spec = importlib.util.spec_from_file_location("picker", pathlib.Path(__file__).with_name("pick-ui-tests.py"))
picker = importlib.util.module_from_spec(spec)
spec.loader.exec_module(picker)


def diff(path, line='changed'):
    return f'diff --git a/{path} b/{path}\n--- a/{path}\n+++ b/{path}\n@@ -1 +1 @@\n-old\n+{line}\n'


class RelatedTests(unittest.TestCase):
    def run_related(self, patch_text, matches, pr=False, times=None):
        with tempfile.TemporaryDirectory() as d:
            path = pathlib.Path(d) / 'changes.diff'
            path.write_text(patch_text)
            out, err = io.StringIO(), io.StringIO()
            with patch.object(picker, 'read_index', return_value=({'SmokeTests/testLaunch': {}, 'ScreenshotTests/testHome': {}}, {})), \
                 patch.object(picker, 'tests_for_diff', side_effect=lambda text, *args: matches.get(next((p for p in matches if p in text), ''), {})), \
                 patch.object(picker, 'read_times', return_value=times or {}), \
                 contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
                code = picker.main_related([str(path)] + (['--pr'] if pr else []))
            self.assertEqual(code, 0)
            self.notes = err.getvalue()
            return out.getvalue()

    # ---- PR の検証（`--pr`・札 #847）: 全部に倒さず、時間の枠に詰める ----
    def test_pr_unknown_file_keeps_related_without_full_suite(self):
        result = self.run_related(diff('Sources/Home.swift') + diff('Sources/Other.swift'),
                                  {'Sources/Home.swift': {'ScreenshotTests/testHome': 'matched'}}, pr=True)
        self.assertNotIn('-only-testing:JourneyPhotoUITests\n', result)
        self.assertIn('-only-testing:JourneyPhotoUITests/SmokeTests', result)
        self.assertIn('ScreenshotTests/testHome', result)
        self.assertIn('Sources/Other.swift', self.notes)

    def test_pr_package_change_runs_smoke_only(self):
        for text in (diff('Package.swift'), diff('project.yml'), 'unrecognized diff content'):
            result = self.run_related(text, {}, pr=True)
            self.assertEqual(result.strip(), '-only-testing:JourneyPhotoUITests/SmokeTests')

    def test_pr_budget_drops_long_tests_and_names_them(self):
        found = {f'ScreenshotTests/t{i}': 'a.swift の x' for i in range(5)}
        times = {'SmokeTests/testLaunch': 60.0, **{t: 200.0 for t in found}}
        result = self.run_related(diff('Sources/Home.swift'), {'Sources/Home.swift': found}, pr=True, times=times)
        kept = [t for t in found if t in result]
        # 60 + 200 × 2 = 460 ≤ 600、3本目で 660 > 600
        self.assertEqual(len(kept), 2)
        self.assertIn('時間の枠', self.notes)
        for t in found:
            if t not in kept:
                self.assertIn(t, self.notes)

    def test_pr_budget_runs_changed_ui_tests_first(self):
        chosen = {'ScreenshotTests/short': 'Home.swift の x', 'ScreenshotTests/edited': 'テストの ScreenshotTests.swift'}
        times = {'SmokeTests/testLaunch': 60.0, 'ScreenshotTests/short': 100.0, 'ScreenshotTests/edited': 500.0}
        kept, dropped = picker.fit_pr_budget(chosen, times=times, budget=600)
        self.assertEqual(kept, ['ScreenshotTests/edited'])
        self.assertEqual(dropped, ['ScreenshotTests/short'])

    def test_pr_budget_fits_every_short_test(self):
        chosen = {f'ScreenshotTests/t{i}': 'x' for i in range(3)}
        times = {'SmokeTests/testLaunch': 60.0, **{t: 30.0 for t in chosen}}
        self.assertEqual(picker.fit_pr_budget(chosen, times=times, budget=600), (sorted(chosen), []))

    def test_times_from_log_merges_with_table(self):
        log = "Test Case '-[JourneyPhotoUITests.ScreenshotTests testNew]' passed (12.3 seconds).\n"
        with tempfile.TemporaryDirectory() as d, \
             contextlib.redirect_stdout(io.StringIO()):
            table = pathlib.Path(d) / 'times.json'
            table.write_text('{"source": "old", "seconds": {"ScreenshotTests/testOld": 40.0, "ScreenshotTests/testNew": 99.0}}')
            log_path = pathlib.Path(d) / 'log.txt'
            log_path.write_text(log)
            with patch.object(picker, 'TIMES', table), patch.object(sys, 'argv', ['x', '--times-from-log', str(log_path), 'new']):
                self.assertEqual(picker.main(), 0)
            got = __import__('json').loads(table.read_text())
        self.assertEqual(got['seconds'], {'ScreenshotTests/testNew': 12.3, 'ScreenshotTests/testOld': 40.0})
        self.assertEqual(got['source'], 'old・new')

    def test_related_selection(self):
        result = self.run_related(diff('Sources/Home.swift'), {'Sources/Home.swift': {'ScreenshotTests/testHome': 'matched'}})
        self.assertIn('ScreenshotTests/testHome', result)
        self.assertIn('SmokeTests', result)
        self.assertNotIn('-only-testing:JourneyPhotoUITests\n', result)

    def test_unknown_file_forces_full_suite(self):
        result = self.run_related(diff('Sources/Home.swift') + diff('Sources/Other.swift'), {'Sources/Home.swift': {'ScreenshotTests/testHome': 'matched'}})
        self.assertEqual(result.strip(), '-only-testing:JourneyPhotoUITests')

    def test_workflow_only_runs_smoke(self):
        result = self.run_related(diff('.github/workflows/ios-pr.yml'), {})
        self.assertIn('SmokeTests', result)

    def test_two_related_files_select_union(self):
        result = self.run_related(diff('Sources/Home.swift') + diff('Sources/Photo.swift'), {
            'Sources/Home.swift': {'ScreenshotTests/testHome': 'home'},
            'Sources/Photo.swift': {'ScreenshotTests/testPhoto': 'photo'},
        })
        self.assertIn('ScreenshotTests/testHome', result)
        self.assertIn('ScreenshotTests/testPhoto', result)

    def test_project_configuration_forces_full_suite(self):
        result = self.run_related(diff('project.yml'), {})
        self.assertEqual(result.strip(), '-only-testing:JourneyPhotoUITests')

    def test_changed_ui_test_without_match_forces_full_suite(self):
        result = self.run_related(diff('UITests/JourneyPhotoUITests/ScreenshotTests.swift'), {})
        self.assertEqual(result.strip(), '-only-testing:JourneyPhotoUITests')

    def test_deleted_source_forces_full_suite(self):
        deleted = 'diff --git a/Sources/Old.swift b/Sources/Old.swift\n--- a/Sources/Old.swift\n+++ /dev/null\n@@ -1 +0,0 @@\n-old\n'
        result = self.run_related(deleted, {})
        self.assertEqual(result.strip(), '-only-testing:JourneyPhotoUITests')

    def test_shared_test_runner_forces_full_suite(self):
        result = self.run_related(diff('Tools/xcode-test.sh'), {})
        self.assertEqual(result.strip(), '-only-testing:JourneyPhotoUITests')

    def test_resources_force_full_suite(self):
        result = self.run_related(diff('Resources/Assets.xcassets/Contents.json'), {})
        self.assertEqual(result.strip(), '-only-testing:JourneyPhotoUITests')

    def test_package_change_forces_full_suite(self):
        result = self.run_related(diff('Package.swift'), {})
        self.assertEqual(result.strip(), '-only-testing:JourneyPhotoUITests')

    def test_unknown_ui_support_file_forces_full_suite(self):
        result = self.run_related(diff('UITests/SharedHelper.txt'), {})
        self.assertEqual(result.strip(), '-only-testing:JourneyPhotoUITests')

    def test_binary_asset_forces_full_suite(self):
        binary = 'diff --git a/Resources/cover.png b/Resources/cover.png\nindex 123..456 100644\nBinary files a/Resources/cover.png and b/Resources/cover.png differ\n'
        self.assertEqual(self.run_related(binary, {}).strip(), '-only-testing:JourneyPhotoUITests')

    def test_rename_forces_full_suite(self):
        renamed = 'diff --git a/Sources/Old.swift b/Sources/New.swift\nsimilarity index 100%\nrename from Sources/Old.swift\nrename to Sources/New.swift\n'
        self.assertEqual(self.run_related(renamed, {}).strip(), '-only-testing:JourneyPhotoUITests')

    def test_no_app_changes_uses_smoke_only(self):
        result = self.run_related(diff('docs/README.md'), {})
        self.assertEqual(result.strip(), '-only-testing:JourneyPhotoUITests/SmokeTests')

    def test_shared_card_renderer_uses_smoke_and_unit_coverage(self):
        result = self.run_related(diff('Sources/JourneyPhoto/Services/SignatureShareCardRenderer.swift'), {})
        self.assertEqual(result.strip(), '-only-testing:JourneyPhotoUITests/SmokeTests')

    def test_unparseable_nonempty_diff_forces_full_suite(self):
        result = self.run_related('unrecognized diff content', {})
        self.assertEqual(result.strip(), '-only-testing:JourneyPhotoUITests')

    def test_diff_filter_is_per_file(self):
        combined = diff('Sources/Home.swift') + diff('Sources/Other.swift')
        self.assertIn('Sources/Home.swift', picker.diff_text_for_path(combined, 'Sources/Home.swift'))
        self.assertNotIn('Sources/Other.swift', picker.diff_text_for_path(combined, 'Sources/Home.swift'))


if __name__ == '__main__':
    unittest.main()

"""功能回归测试。

迭代纪律：每新增或修复一个功能，必须在本文件追加对应断言，
防止旧功能在后续迭代中被无意破坏。
"""

import json
import plistlib
import re
import unittest
from pathlib import Path
from source_checks import check_sources, strip_comments

PROJECT = Path(__file__).resolve().parent.parent
META = json.loads((PROJECT / "tweak.json").read_text(encoding="utf-8"))
PREFIX = META["class_prefix"]
DOMAIN = META["package"]
HOOK = PROJECT / "Hooks" / (PREFIX + "Main.xm")
PREFS = PROJECT / (PREFIX + "Prefs")


def hook_source():
    return strip_comments(HOOK.read_text(encoding="utf-8"))


class CoreFeatureTests(unittest.TestCase):
    def test_active_hook_and_preferences_contract(self):
        self.assertEqual(check_sources(PROJECT, META), [])

    def test_hook_targets_declared_process(self):
        if META["bundle"] == "com.apple.springboard":
            self.assertRegex(hook_source(), r"%hook\s+SpringBoard\b")
        else:
            self.assertNotRegex(hook_source(), r"%hook\s+SpringBoard\b",
                                "Replace the sample hook for the custom target")

    def test_hook_calls_enabled_check(self):
        self.assertIn("_isEnabled", hook_source())

    def test_observer_registered(self):
        self.assertIn("PreferencesChanged", hook_source())

    def test_logging_helpers_present(self):
        header = strip_comments((PROJECT / "Sources" / (PREFIX + "Logging.h")).read_text(encoding="utf-8"))
        self.assertIn("_log(", header)
        self.assertIn("_logOnce(", header)


@unittest.skipUnless(META.get("preferences"), "本项目未启用设置面板")
class PreferencesTests(unittest.TestCase):
    def root_plist(self):
        path = PREFS / "Resources" / (PREFIX + "Root.plist")
        return plistlib.loads(path.read_bytes())

    def test_preference_domain_matches(self):
        for item in self.root_plist().get("items", []):
            if item.get("key"):
                self.assertEqual(item.get("defaults"), DOMAIN,
                                 "配置键使用了错误的偏好域: " + str(item.get("key")))

    def test_no_promotion_blocks(self):
        labels = [str(i.get("label", "")) for i in self.root_plist().get("items", [])]
        for banned in ("关于我们", "Sileo 越狱源", "TG分享频道", "QQ交流群组"):
            self.assertFalse(any(banned in label for label in labels),
                             "面板不应包含推广区块: " + banned)

    def test_every_switch_has_sf_icon(self):
        for item in self.root_plist().get("items", []):
            if item.get("cell") == "PSSwitchCell":
                self.assertTrue(item.get("sfIcon"), "开关缺少 sfIcon: " + str(item.get("label")))

    def test_controller_card_style(self):
        source = strip_comments((PREFS / (PREFIX + "RootListController.m")).read_text(encoding="utf-8"))
        self.assertIn("applyCardStyle", source)
        self.assertIn("applySwitchTint", source)
        self.assertIn("applySFIcon", source)

    def test_cell_type_uses_enum_comparison(self):
        source = strip_comments((PREFS / (PREFIX + 'RootListController.m')).read_text())
        self.assertNotRegex(source, r'\[\s*\w+\.cellType\s+isEqualToString:')
        self.assertIn('spec.cellType == PSGroupCell', source)
        self.assertIn('spec.cellType == PSSwitchCell', source)

    def test_preference_write_is_atomic(self):
        header = strip_comments((PROJECT / "Sources" / (PREFIX + "Preferences.h")).read_text(encoding="utf-8"))
        self.assertIn('writeToFile:path options:NSDataWritingAtomic', header)
        self.assertIn('keyboardglow_writeSharedSnapshot(values, &localError)', header)
        self.assertIn('keyboardglow_sharedSnapshotPath()', header)


@unittest.skipUnless(META.get("slider"), "本项目未启用滑条")
class SliderTests(unittest.TestCase):
    def test_slider_cell_exists(self):
        for ext in (".h", ".m"):
            self.assertTrue((PREFS / (PREFIX + "SliderCell" + ext)).is_file())

    def test_slider_has_icon_indent(self):
        source = strip_comments((PREFS / (PREFIX + "SliderCell.m")).read_text(encoding="utf-8"))
        self.assertIn("sfIcon", source)
        self.assertIn("minimumTrackTintColor", source)

    def test_slider_handler_is_inside_display_callback(self):
        source = strip_comments((PREFS / (PREFIX + 'RootListController.m')).read_text())
        start = source.index('willDisplayCell:')
        brace = source.index('{', start)
        depth, end = 1, brace + 1
        while depth and end < len(source):
            depth += (source[end] == '{') - (source[end] == '}')
            end += 1
        body = source[brace + 1:end - 1]
        self.assertIn('sliderCell.handler = self;', body)
        self.assertIn('sliderCell ' + META['symbol_prefix'] + '_reloadState', body)
        self.assertEqual(source.count('sliderCell.handler = self;'), 1)

    def test_slider_specifier_declared(self):
        for item in plistlib.loads((PREFS / "Resources" / (PREFIX + "Root.plist")).read_bytes())["items"]:
            if item.get("cellClass") == PREFIX + "SliderCell":
                return
        self.fail("面板缺少滑条 specifier")


if __name__ == "__main__":
    unittest.main()

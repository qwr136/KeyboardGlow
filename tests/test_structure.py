"""工程结构、命名与元数据测试（源码层，不需要编译）。"""

import json
import plistlib
import re
import unittest
from pathlib import Path
from source_checks import dependency_names, strip_comments

PROJECT = Path(__file__).resolve().parent.parent
META = json.loads((PROJECT / "tweak.json").read_text(encoding="utf-8"))
PREFIX = META["class_prefix"]
SYMBOL = META["symbol_prefix"]
DOMAIN = META["package"]

SCHEME_ARCH = {
    "rootful": "iphoneos-arm",
    "rootless": "iphoneos-arm64",
    "roothide": "iphoneos-arm64e",
}


def control_values():
    values = {}
    for line in (PROJECT / "control").read_text(encoding="utf-8").splitlines():
        if line and not line[0].isspace():
            key, value = line.split(":", 1)
            values[key] = value.strip()
    return values
REQUIRED = [
    "control", "Makefile", "build.sh", PREFIX + "Build.mk", PREFIX + ".plist",
    "Hooks/" + PREFIX + "Main.xm",
    "Headers/" + PREFIX + "Private.h",
    "Sources/" + PREFIX + "Config.h", "Sources/" + PREFIX + "Config.m",
    "Sources/" + PREFIX + "Logging.h", "Sources/" + PREFIX + "Logging.m",
    "Sources/" + PREFIX + "Preferences.h", "Sources/" + PREFIX + "Paths.h",
]


class StructureTests(unittest.TestCase):
    def test_new_identity_and_effective_minimum_ios(self):
        self.assertEqual(DOMAIN, 'com.minis.'+META['id'])
        self.assertGreaterEqual(tuple(map(int, META['minimum_ios'].split('.'))), (15, 0))
        from source_checks import check_deployment
        self.assertEqual(check_deployment(PROJECT, META), [])

    def test_required_files(self):
        for name in REQUIRED:
            self.assertTrue((PROJECT / name).is_file(), "缺少文件: " + name)

    def test_control_metadata(self):
        values = {}
        for line in (PROJECT / "control").read_text(encoding="utf-8").splitlines():
            if line and not line[0].isspace():
                key, value = line.split(":", 1)
                values[key] = value.strip()
        self.assertEqual(values.get("Package"), DOMAIN)
        dependencies = dependency_names(values.get("Depends", ""))
        self.assertIn("mobilesubstrate", dependencies)
        if META.get("preferences"):
            self.assertIn("preferenceloader", dependencies)
        self.assertRegex(values.get("Version", ""), r"^\d")

    def test_control_architecture_matches_scheme(self):
        # Architecture 必须与 tweak.json 记录的打包环境一致：
        # roothide 包写成 iphoneos-arm 会被 dpkg 当作别的架构，注入器也不认。
        expected = SCHEME_ARCH.get(META.get("scheme"))
        self.assertIsNotNone(expected, "tweak.json 缺少合法 scheme")
        actual = control_values().get("Architecture")
        self.assertEqual(actual, expected,
                         "control Architecture=%s，%s 应为 %s"
                         % (actual, META.get("scheme"), expected))

    def test_depends_matches_scheme(self):
        depends = dependency_names(control_values().get("Depends", ""))
        if META.get("scheme") == "roothide":
            self.assertIn("roothide", depends,
                          "roothide 包缺 roothide 依赖，注入器可能不认")
        else:
            self.assertNotIn("roothide", depends,
                             "非 roothide 包不能依赖 roothide")

    def test_makefile_links_scheme_libraries(self):
        makefile = strip_comments((PROJECT / "Makefile").read_text(encoding="utf-8"))
        makefile = "\n".join(line.split("#", 1)[0] for line in makefile.splitlines())
        self.assertIn("THEOS_PACKAGE_SCHEME", makefile,
                      "Makefile 必须按 scheme 切换链接库")
        if META.get("scheme") == "roothide":
            self.assertRegex(makefile, r"_LIBRARIES\s*=\s*substrate roothide",
                             "roothide 需要显式链 libroothide，否则加载找不到符号")
            self.assertRegex(makefile, r"ifneq \(\$\(filter roothide,")

    def test_release_targets_optimize_for_size(self):
        targets = [PROJECT / "Makefile"]
        preferences = PROJECT / (PREFIX + "Prefs") / "Makefile"
        if preferences.is_file():
            targets.append(preferences)
        for path in targets:
            text = strip_comments(path.read_text(encoding="utf-8"))
            self.assertRegex(text, r"(?m)^ifneq\s*\(\$\(DEBUG\),\s*1\)",
                             "仅非 Debug 构建启用体积优化: " + str(path))
            self.assertRegex(text, r"(?m)^[A-Za-z0-9_]+_CFLAGS\s*\+=\s*-Oz\s*$",
                             "Release 编译必须传入 -Oz: " + str(path))

    def test_injection_filter(self):
        data = plistlib.loads((PROJECT / (PREFIX + ".plist")).read_bytes())
        self.assertIn("Filter", data, "缺少 Filter 字典")
        entry = data["Filter"]
        self.assertIsInstance(entry, dict)
        if entry == {}:
            self.assertIs(META.get("allow_all_processes"), True,
                          "全进程注入需要 manifest 显式声明 allow_all_processes=true")
            return
        bundles = entry.get("Bundles")
        self.assertIsInstance(bundles, list)
        self.assertTrue(bundles, "注入过滤器不能为空")
        self.assertTrue(all(isinstance(item, str) and item for item in bundles))
        self.assertEqual(set(entry), {'Bundles'})
        self.assertEqual(bundles, [META['bundle']], '额外或重复注入目标必须显式扩展 manifest 和门禁，不能直接加入 Filter')

    def test_makefile_hook_library(self):
        makefile = strip_comments((PROJECT / "Makefile").read_text(encoding="utf-8"))
        makefile = "\n".join(line.split("#", 1)[0] for line in makefile.splitlines())
        self.assertIn("_LIBRARIES", makefile)
        self.assertRegex(makefile, r"_LIBRARIES\s*=\s*(ellekit|substrate)")
        # roothide/theos 不带 ellekit 库，默认必须是 substrate
        self.assertNotIn("_LIBRARIES = ellekit", makefile,
                         "roothide 工具链无 ellekit，链接会失败")

    def test_no_template_tokens(self):
        token = re.compile(r"__[A-Z][A-Z0-9_]*__")
        for path in PROJECT.rglob("*"):
            if not path.is_file():
                continue
            if path.suffix not in {".h", ".m", ".xm", ".plist", ".mk", ".sh",
                                   ".json", ".yml", ".yaml"}:
                continue
            if any(part in {".git", ".theos", "packages", "tests"} for part in path.parts):
                continue
            text = path.read_text(encoding="utf-8", errors="ignore")
            self.assertIsNone(token.search(text), "未替换的模板 token: " + str(path))

    def test_source_names_are_namespaced(self):
        for path in list((PROJECT / "Sources").glob("*.m")) + list((PROJECT / "Sources").glob("*.h")):
            self.assertTrue(path.stem.startswith(PREFIX),
                            "源文件名缺插件前缀: " + path.name)

    def test_main_imports_preferences_when_needed(self):
        """Main.xm 使用 PreferencesChanged 时必须 import Preferences.h，否则编译失败。"""
        main = strip_comments((PROJECT / "Hooks" / (PREFIX + "Main.xm")).read_text(encoding="utf-8"))
        if "PreferencesChanged" in main:
            self.assertIn("Preferences.h", main,
                          "使用 PreferencesChanged 却未 import Preferences.h")

    def test_custom_functions_are_namespaced(self):
        pattern = re.compile(r"^[ \t]*(?:static|inline|extern)\s+[\w\s\*<>]+?(\w+)\s*\(", re.M)
        for path in PROJECT.rglob("*.m"):
            if any(part in {"tests", ".theos"} for part in path.parts):
                continue
            for name in pattern.findall(strip_comments(path.read_text(encoding="utf-8"))):
                if name in {"main"}:
                    continue
                self.assertTrue(name.startswith(SYMBOL + "_"),
                                f"{path.name}: 自定义函数未加前缀: {name}")


if __name__ == "__main__":
    unittest.main()

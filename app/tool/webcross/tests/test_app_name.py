import json
import plistlib
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from ..build.app_name import _inject_android_downloads, _inject_android_strings, _inject_flutter_names, _inject_ios_names


class AppNameTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.stage = Path(temporary.name)

    def write(self, rel: str, content: str) -> Path:
        path = self.stage / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")
        return path

    def test_replaces_standalone_dsh_in_l10n_and_preserves_technical_tokens(self):
        self.write(
            "app/lib/state/app_info.dart",
            "class AppInfo { static const name = 'DSH Go'; static const wordmark = 'DSH'; }\n",
        )
        artifacts = self.write("app/lib/state/artifacts.dart", "return 'Download/DSH-Go/$name';")
        self.write("app/lib/share_code/conversation_html.dart", "const t = '${_escape(title)} · DSH Go';\n")
        self.write("app/tool/l10n_merge.py", "import json\ndef load(p): return json.loads(p.read_text())\n")
        zh_arb = self.write(
            "app/lib/l10n/parts/chat_zh.arb",
            json.dumps(
                {
                    "chatComposerHint": "给 DSH 发消息…",
                    "chatDownloadsFolderHint": "下载/DSH-Go 文件夹",
                    "technicalPath": "org/DSH-Go",
                    "chatImageOffline": "未连接 DSH",
                    "featuresSkillsSourceHint": "来自 ~/.dsh 和 $DSH_HOME/skills 的技能",
                    "featuresCordisRemoteUnavailable": "经 DSH Remote 中转时不可用",
                    "engineSettingsVersionRequired": "需要 DSH 0.2.1 或更新版本",
                    "viewShareInstallCommand": "安装：dsh plugin add {value}",
                    "viewUiResendMessage": "上一个 dsh-ui 视图无法显示",
                    "webCrossAboutUpstream": "DSH Go 源码",
                    "hubAboutAuthor": "DSH Go 原作者",
                },
                ensure_ascii=False,
            ),
        )
        en_arb = self.write(
            "app/lib/l10n/parts/chat_en.arb",
            json.dumps(
                {
                    "chatComposerHint": "Message DSH…",
                    "hubInterfaceWebHint": "DSH's own web app",
                    "usageStatsFooter": "Covers only dsh-go feature counts.",
                },
                ensure_ascii=False,
            ),
        )
        star_arb = self.write(
            "app/lib/l10n/parts/star_zh.arb",
            json.dumps({"starSettingsTitle": "给 DSH Go 点个 star"}, ensure_ascii=False),
        )

        with mock.patch("subprocess.run"):
            _inject_flutter_names(self.stage / "app")

        zh_out = json.loads(zh_arb.read_text(encoding="utf-8"))
        self.assertEqual(zh_out["chatComposerHint"], "给 WebCross 发消息…")
        self.assertEqual(zh_out["chatImageOffline"], "未连接 WebCross")
        self.assertIn("Download/WebCross/$name", artifacts.read_text())
        self.assertEqual(zh_out["chatDownloadsFolderHint"], "下载/WebCross 文件夹")
        self.assertEqual(zh_out["technicalPath"], "org/DSH-Go")
        self.assertEqual(zh_out["featuresSkillsSourceHint"], "来自 ~/.dsh 和 $DSH_HOME/skills 的技能")
        self.assertEqual(zh_out["featuresCordisRemoteUnavailable"], "经 DSH Remote 中转时不可用")
        self.assertEqual(zh_out["engineSettingsVersionRequired"], "需要 DSH 0.2.1 或更新版本")
        self.assertEqual(zh_out["viewShareInstallCommand"], "安装：dsh plugin add {value}")
        self.assertEqual(zh_out["viewUiResendMessage"], "上一个 dsh-ui 视图无法显示")
        self.assertEqual(zh_out["webCrossAboutUpstream"], "DSH Go 源码")
        self.assertEqual(zh_out["hubAboutAuthor"], "DSH Go 原作者")

        en_out = json.loads(en_arb.read_text(encoding="utf-8"))
        self.assertEqual(en_out["chatComposerHint"], "Message WebCross…")
        self.assertEqual(en_out["hubInterfaceWebHint"], "WebCross's own web app")
        self.assertEqual(en_out["usageStatsFooter"], "Covers only WebCross feature counts.")

        star_out = json.loads(star_arb.read_text(encoding="utf-8"))
        self.assertEqual(star_out["starSettingsTitle"], "给 DSH Go 点个 star")

    def test_download_folder_keeps_previous_files_visible(self):
        path = "android/app/src/main/kotlin/io/github/ccch1mneyyy/dsh_app/files/FilesPlugin.kt"
        self.write(f"app/{path}", (Path(__file__).resolve().parents[3] / path).read_text())
        plugin = _inject_android_downloads(self.stage / "app").read_text()
        self.assertIn('private const val SUBDIR = "WebCross"', plugin)
        self.assertIn('listOf(SUBDIR, "DSH-Go", LEGACY_SUBDIR)', plugin)

    def test_leaves_permissions_to_privacy_injection_and_updates_android_strings(self):
        runner_plist = self.stage / "app/ios/Runner/Info.plist"
        runner_plist.parent.mkdir(parents=True, exist_ok=True)
        runner_plist.write_bytes(
            plistlib.dumps(
                {
                    "CFBundleDisplayName": "DSH Go",
                    "CFBundleName": "dsh_app",
                    "CFBundleDocumentTypes": [{"CFBundleTypeName": "DSH Go share"}],
                    "UTExportedTypeDeclarations": [{"UTTypeDescription": "DSH Go share"}],
                    "NSLocalNetworkUsageDescription": "Connects to DSH hosts you choose.",
                }
            )
        )
        zh_strings = self.write(
            "app/ios/Runner/zh-Hans.lproj/InfoPlist.strings",
            '"NSLocalNetworkUsageDescription" = "连接你选择的 DSH 主机。";\n',
        )
        for target in ("ShareExtension", "CompanionWidget"):
            p = self.stage / f"app/ios/{target}/Info.plist"
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_bytes(plistlib.dumps({"CFBundleDisplayName": "DSH Go"}))
        self.write("app/ios/Runner/ContinuedRun.swift", 'let t = String(localized: "DSH Go is working")\n')
        self.write("app/ios/Runner/DshPlugin.swift", 'result("DSH Go/1.0")\n')
        launch_channel = self.write(
            "app/ios/Runner/LaunchChannel.swift",
            '"DSH Go is stuck starting. Please send a photo of this.",\n',
        )
        self.write("app/ios/Runner/SiriIntents.swift", 'let a = "Ask DSH Go"\nlet b = Summary("Ask DSH Go \\(x)")\n')
        self.write(
            "app/ios/Runner/zh-Hans.lproj/Localizable.strings",
            '"DSH Go is working" = "DSH Go 正在运行";\n"Ask DSH Go" = "问 DSH Go";\n"Ask DSH Go ${text}" = "问 DSH Go ${text}";\n',
        )
        self.write("app/ios/CompanionWidget/CompanionWidget.swift", 'Text("DSH Go")\n')
        self.write("app/ios/CompanionWidget/LiveActivityWidget.swift", 'let s = state.staleLabel : "DSH Go"\n')

        _inject_ios_names(self.stage / "app/ios")

        plist_out = plistlib.loads(runner_plist.read_bytes())
        self.assertEqual(plist_out["NSLocalNetworkUsageDescription"], "Connects to DSH hosts you choose.")
        self.assertIn("连接你选择的 DSH 主机。", zh_strings.read_text(encoding="utf-8"))
        self.assertIn('"WebCross is stuck starting.', launch_channel.read_text(encoding="utf-8"))

        xml = self.write(
            "app/android/app/src/main/res/values-zh/i18n_strings.xml",
            '<resources>\n  <string name="overlay_dsh_working">DSH 正在操作</string>\n  <string name="path_dsh">.dsh/skills</string>\n</resources>\n',
        )
        _inject_android_strings(self.stage / "app/android/app/src/main/res")
        xml_out = xml.read_text(encoding="utf-8")
        self.assertIn('<string name="overlay_dsh_working">WebCross 正在操作</string>', xml_out)
        self.assertIn('<string name="path_dsh">.dsh/skills</string>', xml_out)

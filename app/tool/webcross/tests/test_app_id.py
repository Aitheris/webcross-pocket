import json
import tempfile
import unittest
from pathlib import Path

from ..build.app_id import ANDROID_ID, APP_ID, IOS_ID, OHOS_ID, apply_app_id


class AppIdTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.stage = Path(temporary.name)

    def write(self, relative, content):
        path = self.stage / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")
        return path

    def test_discovers_new_sources_and_preserves_related_identifiers(self):
        gradle = self.write("app/android/new-module/settings.gradle.kts", f'''android {{
    namespace =
        "{ANDROID_ID}"
    defaultConfig {{
        applicationId   =
            "{ANDROID_ID}"
    }}
}}
''')
        project = self.write("app/ios/New.xcodeproj/project.pbxproj", f'''
    PRODUCT_BUNDLE_IDENTIFIER = "{IOS_ID}";
    PRODUCT_BUNDLE_IDENTIFIER   =
        "{IOS_ID}.ExtraExtension";
''')
        ohos = self.write("app/ohos/AppScope/app.json5", f'{{"app": {{"bundleName": "{OHOS_ID}"}}}}')
        plist = self.write("app/ios/ExtraExtension/Info.plist", f'''<dict>
    <key>CFBundleIdentifier</key>
    <string>{IOS_ID}.ExtraExtension</string>
    <key>AccessGroup</key>
    <string>$(AppIdentifierPrefix){IOS_ID}.extra</string>
    <key>ShortcutType</key>
    <string>{IOS_ID}.voice</string>
</dict>
''')
        consumer = self.write("added/code/NewConsumer.kt", f'''package {ANDROID_ID}
val namespacePrefix = "{ANDROID_ID}"
val widget = "$namespacePrefix.ui.ExtraWidget"
val bundle = "{ANDROID_ID}"
val side = "{ANDROID_ID}.test"
val channel = "{ANDROID_ID}/remote_background"
val settings = "/data/user/0/{ANDROID_ID}.test/files/settings"
val file = "file://{ANDROID_ID}/files/settings"
''')
        group = self.write("app/ios/ExtraExtension/Access.swift", f'let group = "group.{IOS_ID}.extra"')

        self.assertEqual(apply_app_id(self.stage), 6)
        self.assertIn(f'namespace =\n        "{ANDROID_ID}"', gradle.read_text())
        self.assertIn(f'applicationId   =\n            "{APP_ID}"', gradle.read_text())
        self.assertIn('buildConfigField("String", "PRIMARY_APPLICATION_ID",', gradle.read_text())
        self.assertIn(f'"{APP_ID}";', project.read_text())
        self.assertIn(f'"{APP_ID}.ExtraExtension";', project.read_text())
        self.assertIn(f'"bundleName": "{APP_ID}"', ohos.read_text())
        self.assertIn(f'<string>{APP_ID}.ExtraExtension</string>', plist.read_text())
        self.assertIn(f'<string>$(AppIdentifierPrefix){APP_ID}.extra</string>', plist.read_text())
        self.assertIn(f'<string>{IOS_ID}.voice</string>', plist.read_text())
        self.assertIn(f'"group.{APP_ID}.extra"', group.read_text())
        self.assertIn(f'package {ANDROID_ID}\n', consumer.read_text())
        self.assertIn(f'namespacePrefix = "{ANDROID_ID}"', consumer.read_text())
        self.assertIn(f'bundle = "{APP_ID}"', consumer.read_text())
        self.assertIn(f'side = "{APP_ID}.test"', consumer.read_text())
        self.assertIn(f'"{ANDROID_ID}/remote_background"', consumer.read_text())
        self.assertIn(f'"/data/user/0/{APP_ID}.test/files/settings"', consumer.read_text())
        self.assertIn(f'"file://{APP_ID}/files/settings"', consumer.read_text())
        report = json.loads((self.stage / "webcross-app-id.json").read_text())
        self.assertEqual(report["appId"], APP_ID)
        self.assertIn("added/code/NewConsumer.kt", report["files"])

    def test_android_guards_use_the_correct_identity_in_a_shared_source(self):
        self.write("app/android/app/build.gradle.kts", f'''android {{
    defaultConfig {{
        applicationId = "{ANDROID_ID}"
    }}
}}
''')
        self.write("app/ios/Extra.xcconfig", f'PRODUCT_BUNDLE_IDENTIFIER = {IOS_ID}\n')
        self.write("app/ohos/AppScope/app.json5", f'{{"app": {{"bundleName": "{OHOS_ID}"}}}}')
        source = self.write("app/android/bridge/Relocated.kt", f'''package {ANDROID_ID}.bridge

internal object SystemImeEvidence {{
    const val APP_PACKAGE = "{ANDROID_ID}"
}}

object Proto {{
    const val APP_PACKAGE = "{ANDROID_ID}"
}}

internal object ProbeActivityContract {{
    const val PACKAGE = "{ANDROID_ID}"
    const val ACTIVITY = "$PACKAGE.phone.background.BackgroundProbeActivity"
}}
''')

        apply_app_id(self.stage)
        updated = source.read_text()
        self.assertIn(f'import {ANDROID_ID}.BuildConfig\n', updated)
        self.assertIn('const val APP_PACKAGE = BuildConfig.APPLICATION_ID\n', updated)
        self.assertIn('const val APP_PACKAGE = BuildConfig.PRIMARY_APPLICATION_ID\n', updated)
        self.assertIn('const val PACKAGE = BuildConfig.APPLICATION_ID\n', updated)
        self.assertIn(f'const val ACTIVITY = "{ANDROID_ID}.phone.background.BackgroundProbeActivity"', updated)

    def test_missing_identity_does_not_publish_a_partial_transformation(self):
        source = self.write("added/PackageId.properties", f'appId={ANDROID_ID}\n')

        with self.assertRaisesRegex(ValueError, "未找到目标应用标识配置"):
            apply_app_id(self.stage)

        self.assertEqual(source.read_text(), f'appId={ANDROID_ID}\n')
        self.assertFalse((self.stage / "webcross-app-id.json").exists())

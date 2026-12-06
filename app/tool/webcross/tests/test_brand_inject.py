import json
from pathlib import Path
import re
import shutil
import tempfile
import unittest

from ..build.brand_inject import ASSETS_REL, apply_brand_bundle
from ..build.icon_rules import decode_rgba_png, encode_rgba_png, read_png_size

REPO_ROOT = Path(__file__).resolve().parents[4]
REAL_ASSETS = REPO_ROOT / ASSETS_REL


def _stub_png(width: int, height: int, rgba: tuple[int, int, int, int] = (10, 20, 30, 255)) -> bytes:
    return encode_rgba_png(width, height, bytes(rgba) * (width * height))


class BrandInjectTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.stage = Path(temporary.name)
        shutil.copytree(REAL_ASSETS, self.stage / ASSETS_REL)

    def write(self, rel: str, content: str) -> Path:
        path = self.stage / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")
        return path

    def write_bytes(self, rel: str, data: bytes) -> Path:
        path = self.stage / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        return path

    def _seed_minimal_stage(self) -> None:
        # Android adaptive manifests + standard + synthetic future `mipmap-xxxxhdpi` density.
        self.write(
            "app/android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml",
            """<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
  <background android:drawable="@drawable/ic_launcher_background" />
  <foreground android:drawable="@mipmap/ic_launcher_foreground" />
  <monochrome android:drawable="@drawable/ic_launcher_monochrome" />
</adaptive-icon>
""",
        )
        self.write(
            "app/android/app/src/main/res/mipmap-anydpi-v26/ic_launcher_night.xml",
            """<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
  <background android:drawable="@drawable/ic_launcher_night_background" />
  <foreground android:drawable="@mipmap/ic_launcher_night_foreground" />
  <monochrome android:drawable="@drawable/ic_launcher_monochrome" />
</adaptive-icon>
""",
        )
        self.write("app/android/app/src/main/res/drawable/ic_launcher_background.xml", "<vector/>")
        self.write("app/android/app/src/main/res/drawable/ic_launcher_night_background.xml", "<vector/>")
        self.write("app/android/app/src/main/res/drawable/ic_launcher_monochrome.xml", "<vector/>")
        self.write_bytes("app/android/app/src/main/res/mipmap-mdpi/ic_launcher.png", _stub_png(48, 48))
        self.write_bytes("app/android/app/src/main/res/mipmap-xxxxhdpi/ic_launcher.png", _stub_png(256, 256))
        self.write_bytes("app/android/app/src/main/res/mipmap-xxxxhdpi/ic_launcher_round.png", _stub_png(256, 256))
        self.write_bytes("app/android/app/src/main/res/mipmap-xxxxhdpi/ic_launcher_foreground.png", _stub_png(576, 576))
        self.write_bytes("app/android/app/src/main/res/mipmap-xxxxhdpi/ic_launcher_night.png", _stub_png(256, 256))
        self.write_bytes("app/android/app/src/main/res/mipmap-mdpi/unrelated_badge.png", _stub_png(32, 32))

        # Android launch colours.
        self.write(
            "app/android/app/src/main/res/values/colors.xml",
            """<resources>
  <color name="launch_background_top">#FFEBF1FE</color>
  <color name="launch_background_bottom">#FFF6F7FC</color>
  <color name="launch_icon_ground">#FFEBF1FF</color>
</resources>
""",
        )
        self.write(
            "app/android/app/src/main/res/values-night/colors.xml",
            """<resources>
  <color name="launch_background_top">#FF1D222C</color>
  <color name="launch_background_bottom">#FF1B1C23</color>
  <color name="launch_icon_ground">#FF1D222D</color>
</resources>
""",
        )

        # Check the Android splash injection anchors against the source Android project.
        for path in (
            "app/android/app/src/main/res/values-v31/styles.xml",
            "app/android/app/src/main/kotlin/io/github/ccch1mneyyy/dsh_app/launch/LaunchScreen.kt",
        ):
            self.write(path, (REPO_ROOT / path).read_text())

        # iOS catalogs (includes a brand-new 60x60@3x entry with no pre-existing PNG + 1x1 LaunchImage).
        self.write(
            "app/ios/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json",
            json.dumps(
                {
                    "images": [
                        {"filename": "AppIcon-1024.png", "size": "1024x1024", "scale": "1x"},
                        {"filename": "AppIcon-60@3x.png", "size": "60x60", "scale": "3x"},
                    ]
                }
            ),
        )
        self.write_bytes("app/ios/Runner/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png", _stub_png(1024, 1024))
        self.write(
            "app/ios/Runner/Assets.xcassets/LaunchIconFrost.imageset/Contents.json",
            json.dumps({"images": [{"filename": "LaunchIconFrost.png"}]}),
        )
        self.write_bytes("app/ios/Runner/Assets.xcassets/LaunchIconFrost.imageset/LaunchIconFrost.png", _stub_png(512, 512))
        self.write(
            "app/ios/Runner/Assets.xcassets/LaunchImage.imageset/Contents.json",
            json.dumps({"images": [{"filename": "LaunchImage.png"}]}),
        )
        self.write_bytes("app/ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage.png", _stub_png(1, 1, (0, 0, 0, 0)))

        # Check the injection anchors against the source Xcode project.
        for path in ("app/ios/Runner/Base.lproj/LaunchScreen.storyboard", "app/ios/Runner/LaunchChannel.swift"):
            self.write(path, (REPO_ROOT / path).read_text())

        # HarmonyOS manifests + layered custom resolution (768x768) + unrelated shortcut/widget assets.
        self.write(
            "app/ohos/AppScope/app.json5",
            """{
  // comment allowed in JSON5
  "app": {
    "icon": "$media:layered_image",
    "alternateIcons": [{ "name": "ink", "icon": "$media:icon_ink", }],
  }
}
""",
        )
        self.write(
            "app/ohos/entry/src/main/module.json5",
            """{
  "module": {
    "abilities": [{
      "icon": "$media:layered_image",
      "startWindowIcon": "$media:start_icon",
      "skills": [{ "uris": [{ "type": "image/*" }] }],
    }],
    /* "extensionAbilities": [{ "name": "CompanionFormAbility" }], */
  }
}
""",
        )
        self.write(
            "app/ohos/AppScope/resources/base/media/layered_image.json",
            json.dumps({"layered-image": {"background": "$media:background", "foreground": "$media:foreground"}}),
        )
        self.write(
            "app/ohos/AppScope/resources/base/media/icon_ink.json",
            json.dumps({"layered-image": {"background": "$media:ink_background", "foreground": "$media:ink_foreground"}}),
        )
        self.write_bytes("app/ohos/AppScope/resources/base/media/background.png", _stub_png(768, 768))
        self.write_bytes("app/ohos/AppScope/resources/base/media/foreground.png", _stub_png(768, 768))
        self.write_bytes("app/ohos/AppScope/resources/base/media/ink_background.png", _stub_png(512, 512))
        self.write_bytes("app/ohos/AppScope/resources/base/media/ink_foreground.png", _stub_png(512, 512))
        self.write_bytes("app/ohos/entry/src/main/resources/base/media/start_icon.png", _stub_png(648, 648))
        self.write_bytes("app/ohos/entry/src/main/resources/base/media/icon.png", _stub_png(192, 192))
        self.write_bytes("app/ohos/entry/src/main/resources/base/media/shortcut_background.png", _stub_png(128, 128))
        self.write(
            "app/ohos/entry/src/main/resources/base/element/color.json",
            json.dumps({"color": [{"name": "start_window_background", "value": "#EBF1FE"}]}),
        )
        self.write(
            "app/ohos/entry/src/main/resources/dark/element/color.json",
            json.dumps({"color": [{"name": "start_window_background", "value": "#1D222C"}]}),
        )

        # Flutter targets.
        self.write("app/lib/launch/whale_motion.dart", "// upstream\n")
        self.write("app/lib/ui/launch/whale_painter.dart", "// upstream\n")
        self.write(
            "app/lib/ui/launch/launch_preview_page.dart",
            "class LaunchPreviewPage { static const rest = Duration(milliseconds: 4800); }\n",
        )
        self.write(
            "app/lib/launch/custom_launch.dart",
            "abstract final class LaunchColors { static const mistTop = Color(0xFFEBF1FE); }\n",
        )
        self.write("app/lib/ui/shell/brand_glyph.g.dart", "// upstream\n")
        self.write(
            "app/lib/ui/settings/appearance/app_icon_picker.dart",
            "class AppIconArt {\n"
            "  static AppIconArt of(AppIcon icon) => switch (icon) {\n"
            "    AppIcon.mist => const AppIconArt._(Color(0xFF9AB0E8), Color(0xFF405AAD), AppIconGlyph.glassDark),\n"
            "  };\n"
            "}\n",
        )
        self.write("app/assets/sounds/launch.wav", "old")
        self.write(
            "app/lib/feel/feel.dart",
            "abstract final class Feel {\n"
            "  static Future<void> launch() async {\n"
            "    haptic(Haptic.launch);\n"
            "    final ready = prefs.value.launchSound && await settled(_launchReady);\n"
            "    if (!identical(pending, _pendingLaunch)) return;\n"
            "    _pendingLaunch = null;\n"
            "    if (ready && _launchLoaded && prefs.value.launchSound) cue(Cue.launch);\n"
            "  }\n"
            "}\n",
        )
        self.write("app/pubspec.yaml", "flutter:\n  assets:\n    - assets/whale/\n    - assets/webcross/guide/\n")
        self.write("app/assets/whale/whale.json", "{}")
        self.write_bytes("app/assets/whale/whale_1.png", _stub_png(8, 8))
        self.write("app/lib/ui/chat/widgets/whale_tail.dart", "// upstream\n")
        self.write(
            "app/lib/feel/feel_patterns.dart",
            "enum Haptic {\n  launch([\n    Beat(430, .32, .30),\n  ]),\n}\n",
        )

    def test_discovers_future_resolutions_and_injects_complete_brand_bundle(self):
        self._seed_minimal_stage()
        unrelated_android = (self.stage / "app/android/app/src/main/res/mipmap-mdpi/unrelated_badge.png").read_bytes()
        unrelated_ohos = (self.stage / "app/ohos/entry/src/main/resources/base/media/shortcut_background.png").read_bytes()

        count = apply_brand_bundle(self.stage, [])
        self.assertGreater(count, 20)

        # Android discovered synthetic `mipmap-xxxxhdpi` and matched exact dimensions.
        self.assertEqual(
            read_png_size(self.stage / "app/android/app/src/main/res/mipmap-xxxxhdpi/ic_launcher.png"), (256, 256)
        )
        self.assertEqual(
            read_png_size(self.stage / "app/android/app/src/main/res/mipmap-xxxxhdpi/ic_launcher_foreground.png"),
            (576, 576),
        )
        self.assertIn(
            'android:fillType="evenOdd"',
            (self.stage / "app/android/app/src/main/res/drawable/ic_launcher_monochrome.xml").read_text(),
        )
        self.assertEqual(
            (self.stage / "app/android/app/src/main/res/mipmap-mdpi/unrelated_badge.png").read_bytes(), unrelated_android
        )
        # Android splash marks use plain transparent vectors:
        # 240dp / viewport 108 for the system splash 2/3 mask, and 160dp / viewport 72 for LaunchScreen.kt handoff.
        self.assertFalse((self.stage / "app/android/app/src/main/res/drawable-v26/launch_splash_icon.xml").exists())
        self.assertFalse(
            (self.stage / "app/android/app/src/main/res/drawable/launch_splash_icon_foreground.xml").exists()
        )
        light_splash = (self.stage / "app/android/app/src/main/res/drawable/launch_splash_icon.xml").read_text()
        dark_splash = (self.stage / "app/android/app/src/main/res/drawable-night/launch_splash_icon.xml").read_text()
        for xml_text, fill in ((light_splash, "#FF0A0A0A"), (dark_splash, "#FFF5F5F4")):
            self.assertNotIn("<adaptive-icon", xml_text)
            self.assertIn('android:width="240dp"', xml_text)
            self.assertIn('android:viewportWidth="108"', xml_text)
            self.assertIn('android:fillType="evenOdd"', xml_text)
            self.assertIn(f'android:fillColor="{fill}"', xml_text)
        light_handoff = (
            self.stage / "app/android/app/src/main/res/drawable/launch_splash_icon_handoff.xml"
        ).read_text()
        dark_handoff = (
            self.stage / "app/android/app/src/main/res/drawable-night/launch_splash_icon_handoff.xml"
        ).read_text()
        for xml_text, fill in ((light_handoff, "#FF0A0A0A"), (dark_handoff, "#FFF5F5F4")):
            self.assertNotIn("<adaptive-icon", xml_text)
            self.assertIn('android:width="160dp"', xml_text)
            self.assertIn('android:viewportWidth="72"', xml_text)
            self.assertIn('android:fillType="evenOdd"', xml_text)
            self.assertIn(f'android:fillColor="{fill}"', xml_text)
        path_match = re.search(r'android:pathData="([^"]+)"', light_splash)
        self.assertIsNotNone(path_match)
        nums = [float(n) for n in re.findall(r"-?\d+(?:\.\d+)?", path_match.group(1))]
        self.assertGreater(len(nums), 0)
        self.assertEqual(len(nums) % 2, 0)
        for coord in nums:
            self.assertGreaterEqual(coord, 18.0)
            self.assertLessEqual(coord, 90.0)
        styles_v31 = (self.stage / "app/android/app/src/main/res/values-v31/styles.xml").read_text()
        self.assertEqual(styles_v31.count("@drawable/launch_splash_icon"), 4)
        self.assertIn("@drawable/launch_icon_none", styles_v31)
        self.assertNotIn("@mipmap/ic_launcher", styles_v31)
        launch_kt = (
            self.stage / "app/android/app/src/main/kotlin/io/github/ccch1mneyyy/dsh_app/launch/LaunchScreen.kt"
        ).read_text()
        self.assertIn("R.drawable.launch_splash_icon_handoff", launch_kt)
        self.assertNotIn("R.mipmap.ic_launcher", launch_kt)

        # iOS synthesizes both the missing launcher icon and the storyboard mark.
        self.assertEqual(
            read_png_size(self.stage / "app/ios/Runner/Assets.xcassets/AppIcon.appiconset/AppIcon-60@3x.png"), (180, 180)
        )
        launch_set = self.stage / "app/ios/Runner/Assets.xcassets/LaunchImage.imageset"
        entries = json.loads((launch_set / "Contents.json").read_text())["images"]
        self.assertEqual(len(entries), 6)
        self.assertEqual(
            {(entry["scale"], bool(entry.get("appearances"))) for entry in entries},
            {(scale, dark) for scale in ("1x", "2x", "3x") for dark in (False, True)},
        )
        for entry in entries:
            scale = int(entry["scale"][0])
            size = 160 * scale
            width, height, rgba = decode_rgba_png(launch_set / entry["filename"])
            self.assertEqual((width, height), (size, size))
            alpha = rgba[3::4]
            self.assertEqual(alpha[0], 0)
            peak = alpha.index(max(alpha))
            self.assertEqual(alpha[peak], 255)
            tint = (245, 245, 244) if entry.get("appearances") else (10, 10, 10)
            self.assertEqual(rgba[peak * 4 : peak * 4 + 3], bytes(tint))
            ys, xs = zip(*(divmod(i, width) for i, pixel in enumerate(alpha) if pixel > 127))
            self.assertAlmostEqual((min(xs) + max(xs)) / 2, (size - 1) / 2, delta=scale)
            self.assertAlmostEqual((min(ys) + max(ys)) / 2, (size - 1) / 2, delta=scale)
            self.assertAlmostEqual(max(xs) - min(xs) + 1, size * 64 / 72, delta=scale)
        storyboard = (self.stage / "app/ios/Runner/Base.lproj/LaunchScreen.storyboard").read_text()
        self.assertIn('<image name="LaunchImage" width="160" height="160"/>', storyboard)
        channel = (self.stage / "app/ios/Runner/LaunchChannel.swift").read_text()
        self.assertIn("let iconPoints: CGFloat = 160", channel)
        self.assertIn("0xFFF7_F7F8", channel)
        self.assertIn('UIImage(named: "LaunchImage", in: .main, compatibleWith: traits)', channel)
        self.assertIn('"systemIcon": pixels != nil', channel)
        self.assertIn('"systemSplash": false', channel)

        # HarmonyOS matched custom 768x768 layered icons and skipped unrelated shortcut png.
        self.assertEqual(
            read_png_size(self.stage / "app/ohos/AppScope/resources/base/media/background.png"), (768, 768)
        )
        self.assertEqual(
            read_png_size(self.stage / "app/ohos/entry/src/main/resources/base/media/start_icon.png"), (648, 648)
        )
        self.assertEqual(
            (self.stage / "app/ohos/entry/src/main/resources/base/media/shortcut_background.png").read_bytes(),
            unrelated_ohos,
        )

        # Launch animation shims, colours, haptics (no launch audio), and report.
        self.assertIn("WebCrossMotion.total", (self.stage / "app/lib/launch/whale_motion.dart").read_text())
        self.assertIn("WebCrossLaunchPainter", (self.stage / "app/lib/ui/launch/whale_painter.dart").read_text())
        self.assertIn("milliseconds: 3400", (self.stage / "app/lib/ui/launch/launch_preview_page.dart").read_text())
        self.assertIn("Color(0xFFF7F7F8)", (self.stage / "app/lib/launch/custom_launch.dart").read_text())
        self.assertIn("Beat(1320, .66, .62)", (self.stage / "app/lib/feel/feel_patterns.dart").read_text())
        feel_dart = (self.stage / "app/lib/feel/feel.dart").read_text()
        self.assertIn("haptic(Haptic.launch);", feel_dart)
        self.assertNotIn("cue(Cue.launch)", feel_dart)
        self.assertEqual((self.stage / "app/assets/sounds/launch.wav").read_text(), "old")
        self.assertFalse((self.stage / "app/assets/whale").exists())
        pubspec = (self.stage / "app/pubspec.yaml").read_text()
        self.assertNotIn("assets/whale/", pubspec)
        self.assertIn("assets/webcross/guide/", pubspec)
        whale_tail = (self.stage / "app/lib/ui/chat/widgets/whale_tail.dart").read_text()
        self.assertNotIn("assets/whale/", whale_tail)
        self.assertIn("WebCrossGlyph.mark", whale_tail)
        report = json.loads((self.stage / "webcross-brand.json").read_text())
        self.assertEqual(report["launchDurationMs"], 2900)
        self.assertGreaterEqual(report["counts"]["icons"], 16)
        self.assertEqual(sum(item.get("role") == "android_launch_mark" for item in report["files"]), 2)
        self.assertEqual(sum(item.get("role") == "android_launch_handoff" for item in report["files"]), 2)
        self.assertEqual(sum(item.get("role") == "ios_launch_mark" for item in report["files"]), 7)

    def test_fails_loudly_when_upstream_anchor_drifts(self):
        self._seed_minimal_stage()
        self.write("app/lib/ui/launch/launch_preview_page.dart", "class LaunchPreviewPage {}\n")

        with self.assertRaisesRegex(ValueError, "LaunchPreviewPage.rest"):
            apply_brand_bundle(self.stage, [])

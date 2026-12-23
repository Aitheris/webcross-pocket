import json
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import xml.etree.ElementTree as ET
from pathlib import Path

from ..build.ios_signing import CONFIG_PATH, PROJECT_PATH, SIGNING_TARGETS

ROOT = Path(__file__).resolve().parents[4]
BUILDER = Path("app/tool/webcross/build/with-app-id.py")
LAUNCHER = Path("app/tool/webcross/dev/run-pocket.sh")


def read_settings(project_path):
    data = subprocess.check_output(["plutil", "-convert", "xml1", "-o", "-", "--", project_path])
    project = plistlib.loads(data)
    objects = project["objects"]
    return {
        (target["name"], config["name"]): config["buildSettings"]
        for target_id in objects[project["rootObject"]]["targets"]
        for target in [objects[target_id]]
        for config_id in objects[target["buildConfigurationList"]]["buildConfigurations"]
        for config in [objects[config_id]]
    }


@unittest.skipUnless(sys.platform == "darwin", "requires macOS plutil")
class IosSigningTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.project = self.root / ".webcross-build/project"
        subprocess.run(["git", "init", "-q", self.root], check=True)
        for path in (
            PROJECT_PATH,
            BUILDER,
            "app/tool/webcross/build/remote_android.py",
            "app/tool/webcross/build/NoPhoneOcr.kt.in",
            "app/android/app/src/main/kotlin/io/github/ccch1mneyyy/dsh_app/phone/PhoneControl.kt",
            "app/android/app/src/main/kotlin/io/github/ccch1mneyyy/dsh_app/phone/a11y/MlKitSession.kt",
            "app/android/app/src/main/kotlin/io/github/ccch1mneyyy/dsh_app/phone/a11y/MlKitLocalOcr.kt",
            "app/tool/webcross/build/app_links.py",
            "app/tool/webcross/config/config_prod_cn.json",
            "app/tool/webcross/config/config_prod_global.json",
            "app/android/app/src/main/AndroidManifest.xml",
            "app/tool/webcross/build/ios_privacy.py",
            "app/tool/webcross/config/ios_permissions.json",
            "app/tool/webcross/config/PrivacyInfo.xcprivacy",
            "app/tool/webcross/ios/IOSSystemTools.swift",
            "app/tool/webcross/ios/IOSBackgroundProtection.swift",
            "app/tool/webcross/ios/IOSLiveActivity.swift",
            "app/ios/Runner/zh-Hans.lproj/InfoPlist.strings",
            "app/ios/Runner/DiagnosticsChannel.swift",
            "app/ios/Runner/IOSPhoneActions.swift",
            "app/ios/Runner/IOSPhoneSelfRunner.swift",
            "app/lib/ui/share_code/share_out.dart",
            "app/lib/ui/share/share_export.dart",
            "app/lib/ui/share_code/share_code_host.dart",
            "app/lib/links/share_intake.dart",
            "app/lib/links/link_router.dart",
            "app/lib/forum/forum_config.dart",
            "app/tool/make_replay_viewer.py",
            "app/lib/share_code/share_codec.dart",
            "app/lib/share_code/conversation_share.dart",
            "app/lib/share_code/share_net.dart",
            "app/lib/companion/social/social_invite_code.dart",
            "app/tool/webcross/build/app_id.py",
            "app/tool/webcross/build/app_name.py",
            "app/tool/webcross/build/ios_signing.py",
            "app/android/app/build.gradle.kts",
            "app/android/app/src/main/kotlin/io/github/ccch1mneyyy/dsh_app/MainActivity.kt",
            "app/android/app/src/main/kotlin/io/github/ccch1mneyyy/dsh_app/files/FilesPlugin.kt",
            "app/ohos/AppScope/app.json5",
            "app/ohos/AppScope/resources/base/element/string.json",
            "app/lib/state/app_info.dart",
            "app/lib/state/artifacts.dart",
            "app/lib/share_code/conversation_html.dart",
            "app/tool/l10n_merge.py",
            "app/ios/Runner/Info.plist",
            "app/ios/Runner/Runner.entitlements",
            "app/ios/Runner/ContinuedRun.swift",
            "app/ios/Runner/DshPlugin.swift",
            "app/ios/Runner/AppDelegate.swift",
            "app/ios/Runner/LaunchChannel.swift",
            "app/ios/Runner/SiriIntents.swift",
            "app/ios/Runner/zh-Hans.lproj/Localizable.strings",
            "app/ios/ShareExtension/Info.plist",
            "app/ios/ShareExtension/ShareViewController.swift",
            "app/ios/CompanionWidget/Info.plist",
            "app/ios/CompanionWidget/CompanionWidget.swift",
            "app/ios/CompanionWidget/LiveActivityWidget.swift",
            *(f"app/ohos/entry/src/main/resources/{locale}/element/string.json" for locale in ("base", "zh_CN", "en_US")),
            *(f"app/lib/l10n/parts/{part}_{locale}.arb"
              for part in ("chat", "hub", "ios", "star", "usage", "webcross") for locale in ("en", "zh", "ja", "ru", "es", "ko")),
        ):
            target = self.root / path
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / path, target)

        shutil.copytree(ROOT / "site/share", self.root / "site/share")
        (self.root / ".gitignore").write_text(f"/.webcross-build/\n/{CONFIG_PATH}\n")
        self.source = self.root / PROJECT_PATH
        self.original = self.source.read_bytes()
        self.debug_team = "TESTTEAM01"

    def test_release_preserves_running_debug_project(self):
        self.project.mkdir(parents=True)
        marker = self.project / "debug"
        marker.touch()
        result = self.generate("--release", "--", "touch", "built")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(marker.exists())
        self.assertTrue((self.root / ".webcross-build/release/project/built").exists())

    def generate(self, *args):
        return subprocess.run(
            [sys.executable, BUILDER, *(args or ("--ios-debug-signing",))],
            cwd=self.root,
            capture_output=True,
            text=True,
        )

    def write_config(self, team):
        (self.root / CONFIG_PATH).parent.mkdir(parents=True, exist_ok=True)
        (self.root / CONFIG_PATH).write_text(json.dumps({"teamId": team}))

    def test_repeated_generation_applies_the_local_team_to_debug_only(self):
        self.write_config(self.debug_team)
        original = read_settings(self.source)
        for _ in range(2):
            result = self.generate()
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(self.source.read_bytes(), self.original)
            self.assertFalse((self.project / CONFIG_PATH).exists())
            config = read_settings(self.project / PROJECT_PATH)
            bundle_ids = {
                "Runner": "cn.webcrossai.mobile",
                "ShareExtension": "cn.webcrossai.mobile.ShareExtension",
                "CompanionWidget": "cn.webcrossai.mobile.HomeWidget",
            }
            for target in SIGNING_TARGETS:
                with self.subTest(target=target):
                    debug = config[target, "Debug"]
                    self.assertEqual(debug["DEVELOPMENT_TEAM"], self.debug_team)
                    self.assertEqual(debug["CODE_SIGN_STYLE"], "Automatic")
                    self.assertEqual(debug["PRODUCT_BUNDLE_IDENTIFIER"], bundle_ids[target])
                    for variant in ("Profile", "Release"):
                        self.assertEqual(
                            config[target, variant].get("DEVELOPMENT_TEAM"),
                            original[target, variant].get("DEVELOPMENT_TEAM"),
                        )
                        self.assertEqual(
                            config[target, variant]["PRODUCT_BUNDLE_IDENTIFIER"], bundle_ids[target]
                        )
            for target in ("RunnerTests", "PhoneRunnerUITests"):
                self.assertEqual(
                    config[target, "Debug"].get("DEVELOPMENT_TEAM"),
                    original[target, "Debug"].get("DEVELOPMENT_TEAM"),
                )

    def test_release_applies_the_local_team_to_release_only(self):
        self.write_config(self.debug_team)
        original = read_settings(self.source)
        keychain = "/Users/build user/Library/Keychains/webcross-ios-build.keychain-db"
        with patch.dict(os.environ, {"POCKET_IOS_BUILD_NUMBER": "17", "POCKET_IOS_KEYCHAIN": keychain}):
            result = self.generate("--ios-release-signing")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse((self.project / CONFIG_PATH).exists())
        config = read_settings(self.project / PROJECT_PATH)
        profiles = {
            "cn.webcrossai.mobile": "WebCross Pocket Distribution",
            "cn.webcrossai.mobile.ShareExtension": "WebCross Pocket Share Distribution",
            "cn.webcrossai.mobile.HomeWidget": "WebCross Pocket Widget Distribution",
        }
        options = plistlib.loads((self.project / "app/ios/PocketExport.plist").read_bytes())
        self.assertEqual(options["provisioningProfiles"], profiles)
        self.assertEqual(options["signingStyle"], "manual")
        self.assertEqual(options["signingCertificate"], "Apple Distribution")
        self.assertEqual(options["teamID"], self.debug_team)
        self.assertFalse(options["manageAppVersionAndBuildNumber"])
        for target in SIGNING_TARGETS:
            with self.subTest(target=target):
                release = config[target, "Release"]
                self.assertEqual(release["DEVELOPMENT_TEAM"], self.debug_team)
                self.assertEqual(release["CODE_SIGN_STYLE"], "Manual")
                self.assertEqual(release["OTHER_CODE_SIGN_FLAGS"], f'$(inherited) --keychain "{keychain}"')
                self.assertEqual(release["CODE_SIGN_IDENTITY[sdk=iphoneos*]"], "Apple Distribution")
                self.assertEqual(release["PROVISIONING_PROFILE_SPECIFIER"], profiles[release["PRODUCT_BUNDLE_IDENTIFIER"]])
                for variant in ("Debug", "Profile"):
                    self.assertEqual(
                        config[target, variant].get("DEVELOPMENT_TEAM"),
                        original[target, variant].get("DEVELOPMENT_TEAM"),
                    )

    def test_release_without_remote_keychain(self):
        self.write_config(self.debug_team)
        with patch.dict(os.environ):
            os.environ.pop("POCKET_IOS_KEYCHAIN", None)
            result = self.generate("--ios-release-signing")
        self.assertEqual(result.returncode, 0, result.stderr)
        config = read_settings(self.project / PROJECT_PATH)
        for target in SIGNING_TARGETS:
            self.assertNotIn("--keychain", config[target, "Release"].get("OTHER_CODE_SIGN_FLAGS", ""))

    def test_missing_release_team_prevents_running_the_build(self):
        self.project.mkdir(parents=True)
        previous = self.project / "previous"
        previous.touch()
        result = self.generate("--ios-release-signing", "--", "touch", "build-started")
        self.assertEqual(result.returncode, 1)
        self.assertIn("Team ID", result.stderr)
        self.assertTrue(previous.is_file())
        self.assertFalse((self.project / "build-started").exists())

    def test_invalid_configuration_or_missing_target_preserves_the_previous_project(self):
        self.project.mkdir(parents=True)
        marker = self.project / "previous"
        marker.touch()

        for team in (None, "YOURTEAMID", "bad"):
            if team is not None:
                self.write_config(team)
            result = self.generate()
            self.assertEqual(result.returncode, 1)
            self.assertIn("Team ID", result.stderr)
            self.assertTrue(marker.exists())

        self.write_config(self.debug_team)
        source = self.original.decode()
        self.source.write_text(source.replace("name = ShareExtension;", "name = RenamedShareExtension;"))
        result = self.generate()
        self.assertEqual(result.returncode, 1)
        self.assertIn("ShareExtension", result.stderr)
        self.assertTrue(marker.exists())

    def test_preparation_injects_names_into_the_copy_and_rejects_a_missing_field(self):
        self.write_config(self.debug_team)
        runner = Path("app/ios/Runner/Info.plist")
        localized = self.root / "app/ios/Runner/zh-Hans.lproj/InfoPlist.strings"
        localized.write_text('"CFBundleDisplayName" = "上游名称";\n', encoding="utf-8")
        parts = self.root / "app/lib/l10n/parts"
        for locale in ("en", "zh", "ja", "ru", "es", "ko"):
            (parts / f"sample_{locale}.arb").write_text(json.dumps({
                "sampleBrandText": "DSH GO · dsh-go · https://github.com/ccch1mneyyy/dsh-go · /dsh-go/v1/run",
            }), encoding="utf-8")

        result = self.generate()
        self.assertEqual(result.returncode, 0, result.stderr)
        upstream = plistlib.loads((self.root / runner).read_bytes())
        staged_info = plistlib.loads((self.project / runner).read_bytes())
        self.assertEqual(upstream["CFBundleDisplayName"], "DSH Go")
        self.assertEqual(staged_info["CFBundleDisplayName"], "WebCross")
        self.assertEqual(staged_info["CFBundleName"], "WebCross")
        self.assertEqual(staged_info["CFBundleIdentifier"], upstream["CFBundleIdentifier"])
        self.assertEqual(staged_info["CFBundleDocumentTypes"][0]["CFBundleTypeName"], "WebCross share")
        self.assertIn(
            '"CFBundleDisplayName" = "WebCross";',
            (self.project / localized.relative_to(self.root)).read_text(encoding="utf-8"),
        )
        for target in ("ShareExtension", "CompanionWidget"):
            info = plistlib.loads((self.project / f"app/ios/{target}/Info.plist").read_bytes())
            self.assertEqual(info["CFBundleDisplayName"], "WebCross")
        gradle = (self.project / "app/android/app/build.gradle.kts").read_text(encoding="utf-8")
        self.assertNotIn("text-recognition-chinese", gradle)
        self.assertIn("com.google.mlkit:common:", gradle)
        main = self.project / "app/android/app/src/main"
        manifest = (main / "AndroidManifest.xml").read_text()
        self.assertNotIn("PhoneA11yService", manifest)
        self.assertNotIn("VoiceCallService", manifest)
        for removed in (
            "MANAGE_EXTERNAL_STORAGE",
            "WRITE_SECURE_SETTINGS",
            "PACKAGE_USAGE_STATS",
            "SET_ALARM",
        ):
            self.assertNotIn(removed, manifest)
        self.assertIn("READ_EXTERNAL_STORAGE", manifest)
        self.assertIn("WRITE_EXTERNAL_STORAGE", manifest)
        self.assertIn("RemoteBackgroundService", manifest)
        self.assertFalse((self.project / "runtime/out").exists())
        self.assertIn('runBuild -> "DSH Run"', gradle)
        self.assertIn('sideBuild -> "WebCross 测试"', gradle)
        self.assertIn('else -> "WebCross"', gradle)
        for locale in ("base", "zh_CN", "en_US"):
            entry = self.project / f"app/ohos/entry/src/main/resources/{locale}/element/string.json"
            labels = {item["name"]: item["value"] for item in json.loads(entry.read_text())["string"]}
            self.assertEqual(labels["EntryAbility_label"], "WebCross")
        app_info = (self.project / "app/lib/state/app_info.dart").read_text(encoding="utf-8")
        self.assertIn("static const name = 'WebCross';", app_info)
        self.assertIn("static const wordmark = 'WebCross';", app_info)
        for locale in ("en", "zh", "ja", "ru", "es", "ko"):
            catalog = self.project / f"app/lib/l10n/app_{locale}.arb"
            messages = json.loads(catalog.read_text())
            self.assertIn("WebCross", messages["hubAbout"])
            self.assertIn("WebCross", messages["iosFilesFolderHint"])
            self.assertIn("WebCross", messages["chatDownloadsFolderHint"])
            self.assertIn("DSH Go", messages["hubAboutAuthor"])
            self.assertIn("WebCross", messages["usageStatsSection"])
            self.assertEqual(messages["usageStatsFooter"], messages["webCrossUsageDisclosure"])
            self.assertEqual(messages["usageV4Welcome"], messages["webCrossUsageDisclosure"])
            for part, key in (
                ("webcross", "webCrossAboutUpstream"),
                ("star", "starSettingsTitle"),
            ):
                source = json.loads((parts / f"{part}_{locale}.arb").read_text(encoding="utf-8"))
                self.assertEqual(messages[key], source[key])
            self.assertEqual(
                messages["sampleBrandText"],
                "WebCross · WebCross · https://github.com/ccch1mneyyy/dsh-go · /dsh-go/v1/run",
            )

        del upstream["CFBundleDisplayName"]
        (self.root / runner).write_bytes(plistlib.dumps(upstream))
        result = self.generate()
        self.assertEqual(result.returncode, 1)
        self.assertIn("CFBundleDisplayName", result.stderr)
        self.assertEqual(plistlib.loads((self.project / runner).read_bytes()), staged_info)

    def test_ide_launch_builds_before_running_flutter_from_the_generated_project(self):
        self.write_config(self.debug_team)
        for path in (
            LAUNCHER,
            Path("app/.run/dev.run.xml"),
            Path("app/.run/prod.run.xml"),
            Path("app/.run/prepare-dev.run.xml"),
        ):
            target = self.root / path
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / path, target)
        binaries = self.root / "bin"
        binaries.mkdir()
        for name in ("dart", "flutter"):
            command = binaries / name
            command.write_text(
                f"#!{sys.executable}\n"
                "import json, os, sys\n"
                "print(json.dumps([os.path.basename(sys.argv[0]), os.getcwd(), sys.argv[1:]]))\n"
            )
            command.chmod(0o700)

        for mode in ("dev", "prod"):
            config_path = Path(f"app/.run/{mode}.run.xml")
            config = ET.parse(self.root / config_path).getroot().find("configuration")
            self.assertEqual(config.get("type"), "ShConfigurationType")
            self.assertEqual(config.find("./option[@name='SCRIPT_OPTIONS']").get("value"), mode)
            self.assertEqual(config.find("./option[@name='SCRIPT_PATH']").get("value"), "$PROJECT_DIR$/" + str(LAUNCHER.relative_to("app")))
            self.assertEqual(len(config.find("method")), 0)

            result = subprocess.run(
                ["bash", self.root / LAUNCHER, mode, "-d", "Test Phone"],
                cwd=binaries,
                env={**os.environ, "PATH": f"{binaries}:{os.environ['PATH']}"},
                capture_output=True,
                text=True,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            calls = [json.loads(line) for line in result.stdout.splitlines()]
            self.assertEqual([call[0] for call in calls], ["dart", "flutter"] if mode == "dev" else ["flutter"])
            config_name = "config_dev.json" if mode == "dev" else "config_prod_cn.json"
            generated = ET.parse(self.project / config_path).getroot()
            arguments = generated.find("./configuration/option[@name='additionalArgs']")
            self.assertEqual(
                arguments.get("value"), f"--dart-define-from-file=tool/webcross/config/{config_name}",
            )
            self.assertEqual(
                calls[-1],
                ["flutter", str(self.project.resolve() / "app"), [
                    "run", f"--dart-define-from-file=tool/webcross/config/{config_name}", "-d", "Test Phone",
                ]],
            )
            generated = ET.parse(self.project / config_path).getroot().find("configuration")
            self.assertEqual(generated.get("type"), "FlutterRunConfigurationType")
            self.assertEqual(generated.find("./option[@name='filePath']").get("value"), "$PROJECT_DIR$/lib/main.dart")
            self.assertEqual(
                [task.get("run_configuration_name") for task in generated.find("method")],
                ["Pocket Prepare Dev Config"] if mode == "dev" else [],
            )

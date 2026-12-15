import json
import plistlib
import shutil
import tempfile
import unittest
from pathlib import Path

from ..build.app_id import APP_ID, IOS_ID
from ..build.app_links import inject_app_links
from ..build.ios_privacy import inject_ios_privacy


ROOT = Path(__file__).resolve().parents[4]


class PocketPrivacyTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.stage = Path(temp.name)
        self.app = self.stage / "app"
        self.runner = self.app / "ios/Runner"
        self.config = self.app / "tool/webcross/config"
        for name in (
            "ios/Runner/Info.plist",
            "ios/Runner/Runner.entitlements",
            "ios/Runner/zh-Hans.lproj/InfoPlist.strings",
            "ios/Runner/DshPlugin.swift",
            "ios/Runner/AppDelegate.swift",
            "ios/Runner/IOSPhoneActions.swift",
            "ios/Runner/IOSPhoneSelfRunner.swift",
            "lib/ui/share_code/share_out.dart",
            "lib/ui/share/share_export.dart",
            "lib/ui/share_code/share_code_host.dart",
            "lib/links/share_intake.dart",
            "ios/Runner/DiagnosticsChannel.swift",
            "ios/Runner/IOSLiveActivity.swift",
            "ios/ShareExtension/ShareInbox.swift",
            "ios/ShareExtension/ShareViewController.swift",
            "ios/Runner.xcodeproj/project.pbxproj",
            "android/app/src/main/AndroidManifest.xml",
            "ohos/entry/src/main/module.json5",
            "tool/webcross/config/ios_permissions.json",
            "tool/webcross/config/config_prod.json",
            "tool/webcross/config/PrivacyInfo.xcprivacy",
            "tool/webcross/ios/IOSSystemTools.swift",
            "tool/webcross/ios/IOSBackgroundProtection.swift",
            "tool/webcross/ios/IOSLiveActivity.swift",
            "lib/links/link_router.dart",
            "lib/forum/forum_config.dart",
            "lib/share_code/share_codec.dart",
            "lib/share_code/conversation_share.dart",
            "lib/share_code/share_net.dart",
            "lib/companion/social/social_invite_code.dart",
        ):
            (self.app / name).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / "app" / name, self.app / name)

    def test_injects_only_configured_permissions_and_runner_manifest(self):
        inject_ios_privacy(self.stage)
        info = plistlib.loads((self.runner / "Info.plist").read_bytes())
        localized = (self.runner / "zh-Hans.lproj/InfoPlist.strings").read_text()
        policy = json.loads((self.config / "ios_permissions.json").read_text())
        keys = {key for key in info if key.endswith("UsageDescription")}
        self.assertEqual(keys, set(policy["permissions"]))
        self.assertEqual(localized.count('UsageDescription"'), len(keys))
        for key, values in policy["permissions"].items():
            self.assertEqual(info[key], values["en"])
            self.assertIn(f'"{key}" = "{values["zh-Hans"]}";', localized)
        self.assertIn('"New chat"', localized)
        self.assertNotIn("UIBackgroundModes", info)
        self.assertNotIn("NSSupportsLiveActivities", info)
        self.assertNotIn("NSSupportsLiveActivitiesFrequentUpdates", info)
        self.assertNotIn("BGTaskSchedulerPermittedIdentifiers", info)
        self.assertNotIn("WebCrossCompanionAccessGroup", info)
        self.assertNotIn("DSHCompanionAccessGroup", info)
        entitlements = plistlib.loads((self.runner / "Runner.entitlements").read_bytes())
        self.assertFalse(any("companion-widget" in g for g in entitlements.get("keychain-access-groups", ())))
        live_activity = (self.runner / "IOSLiveActivity.swift").read_text()
        self.assertIn('"supported": false', live_activity)
        self.assertNotIn("ActivityKit", live_activity)
        self.assertNotIn("ActivityAuthorizationInfo", live_activity)
        self.assertEqual(info["NSBonjourServices"], ["_wc-pocket._tcp"])
        self.assertIs(info["ITSAppUsesNonExemptEncryption"], False)
        self.assertNotIn("EngineChannel.isBundled", (self.runner / "DshPlugin.swift").read_text())
        delegate = (self.runner / "AppDelegate.swift").read_text()
        self.assertNotIn("IOSBackgroundProtection.playAudioPlayer", delegate)
        self.assertNotIn("IOSBackgroundProtection.stopAudioPlayer", delegate)
        self.assertIn("UNUserNotificationCenter.current().delegate = NotifyTaps.shared", delegate)
        self.assertIn("IOSLiveActivity.shared.prepare()", delegate)
        actions = (self.runner / "IOSPhoneActions.swift").read_text()
        self.assertNotIn("requestAccess(to:", actions)
        for symbol in ("EventKit", "EKEventStore", "EKEventEditViewDelegate", "EKEventEditViewController"):
            self.assertNotIn(symbol, actions)
        share = (self.app / "ios/ShareExtension/ShareViewController.swift").read_text()
        self.assertNotIn("openURL:options:completionHandler:", share)
        self.assertNotIn("unsafeBitCast", share)
        self.assertNotIn("volumeAvailableCapacity", (self.runner / "DiagnosticsChannel.swift").read_text())
        manifest = (self.runner / "PrivacyInfo.xcprivacy").read_bytes()
        self.assertEqual(manifest, (self.config / "PrivacyInfo.xcprivacy").read_bytes())
        self.assertFalse(plistlib.loads(manifest)["NSPrivacyTracking"])
        project = (self.app / "ios/Runner.xcodeproj/project.pbxproj").read_text()
        self.assertEqual(project.count("PrivacyInfo.xcprivacy in Resources */,"), 1)

    def test_new_upstream_permissions_require_review(self):
        path = self.runner / "Info.plist"
        info = plistlib.loads(path.read_bytes())
        info["NSBluetoothAlwaysUsageDescription"] = "new"
        path.write_bytes(plistlib.dumps(info))
        with self.assertRaisesRegex(ValueError, "NSBluetoothAlwaysUsageDescription"):
            inject_ios_privacy(self.stage)

    def test_producers_and_consumers_use_matching_identifiers(self):
        shutil.copytree(ROOT / "site/share", self.stage / "site/share")
        shutil.copyfile(ROOT / "app/tool/make_replay_viewer.py", self.app / "tool/make_replay_viewer.py")
        inject_app_links(self.stage, APP_ID, IOS_ID)
        info = plistlib.loads((self.runner / "Info.plist").read_bytes())
        host = "account.webcrossai.cn"
        manifest = (self.app / "android/app/src/main/AndroidManifest.xml").read_text()
        self.assertIn('android:autoVerify="true"', manifest)
        self.assertIn(f'android:host="{host}" android:path="/pocket/pair"', manifest)
        self.assertFalse(info["FlutterDeepLinkingEnabled"])
        entitlements = plistlib.loads((self.runner / "Runner.entitlements").read_bytes())
        self.assertIn(f"applinks:{host}", entitlements["com.apple.developer.associated-domains"])
        self.assertEqual(info["CFBundleURLTypes"][0]["CFBundleURLSchemes"], ["webcross"])
        share = info["UTExportedTypeDeclarations"][0]
        self.assertEqual(share["UTTypeIdentifier"], APP_ID + ".share")
        self.assertEqual(info["CFBundleDocumentTypes"][0]["LSItemContentTypes"], [APP_ID + ".share"])
        self.assertEqual(share["UTTypeTagSpecification"]["public.filename-extension"], ["webcross"])
        self.assertIn("webcross://ios-share-inbox", (self.app / "ios/ShareExtension/ShareInbox.swift").read_text())
        self.assertIn('scheme == "webcross"', (self.runner / "IOSLiveActivity.swift").read_text())
        self.assertIn('android:scheme="webcross"', (self.app / "android/app/src/main/AndroidManifest.xml").read_text())
        self.assertIn('"scheme": "webcross"', (self.app / "ohos/entry/src/main/module.json5").read_text())
        self.assertIn("appLinkScheme = 'webcross'", (self.app / "lib/links/link_router.dart").read_text())
        codec = (self.app / "lib/share_code/share_codec.dart").read_text()
        self.assertIn("'webcross': shareFormatVersion", codec)
        self.assertIn("json['webcross'] ?? json['dshgo']", codec)
        viewer = (self.app / "lib/share_code/replay_viewer.g.dart").read_text()
        self.assertIn("typeof (json.webcross ?? json.dshgo)", viewer)
        self.assertIn("return base + '.webcross'", viewer)
        self.assertIn("application/vnd.webcross+json", viewer)
        self.assertNotIn("dshgo://", viewer)

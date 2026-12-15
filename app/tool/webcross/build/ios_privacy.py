import json
import plistlib
import re
import shutil


DISABLED = {
    "NSCalendarsUsageDescription",
    "NSContactsUsageDescription",
    "NSLocationAlwaysAndWhenInUseUsageDescription",
    "NSLocationWhenInUseUsageDescription",
    "NSRemindersFullAccessUsageDescription",
    "NSRemindersUsageDescription",
}
LOCALIZED = re.compile(r'(?m)^[ \t]*"?(NS\w+UsageDescription)"?\s*=\s*"(?:[^"\\]|\\.)*";[ \t]*\n?')


def inject_ios_privacy(stage):
    app = stage / "app"
    config = app / "tool/webcross/config"
    runner = app / "ios/Runner"
    policy = json.loads((config / "ios_permissions.json").read_text())
    _permissions(runner, policy)
    _remote_only(runner, app / "tool/webcross/ios")
    _manifest(app / "ios", config / "PrivacyInfo.xcprivacy")


def _permissions(runner, policy):
    path = runner / "Info.plist"
    info = plistlib.loads(path.read_bytes())
    permissions = policy["permissions"]
    for key, values in permissions.items():
        if not re.fullmatch(r"NS\w+UsageDescription", key) or key in DISABLED:
            raise ValueError(f"不支持的权限：{key}")
        for locale in ("en", "zh-Hans"):
            if not isinstance(values.get(locale), str) or not values[locale].strip():
                raise ValueError(f"缺少权限描述：{key} {locale}")
    localized = runner / "zh-Hans.lproj/InfoPlist.strings"
    text = localized.read_text()
    existing = {key for key in info if key.endswith("UsageDescription")}
    unknown = (existing | set(LOCALIZED.findall(text))) - permissions.keys() - DISABLED
    if unknown:
        raise ValueError(f"需要核对新增的 iOS 权限：{sorted(unknown)}")
    for key in DISABLED:
        info.pop(key, None)
    info.pop("NSSupportsLiveActivities", None)
    info.pop("NSSupportsLiveActivitiesFrequentUpdates", None)
    info.pop("WebCrossCompanionAccessGroup", None)
    info.pop("DSHCompanionAccessGroup", None)
    for field, name in (("UIBackgroundModes", "backgroundModes"), ("NSBonjourServices", "bonjourServices")):
        items = policy[name]
        if not isinstance(items, list) or not all(isinstance(item, str) and item.strip() for item in items):
            raise ValueError(f"无效的 iOS 配置：{name}")
        if items:
            info[field] = items
        else:
            info.pop(field, None)
            if field == "UIBackgroundModes":
                info.pop("BGTaskSchedulerPermittedIdentifiers", None)
    translations = LOCALIZED.sub("", text).rstrip() + "\n"
    for key, values in permissions.items():
        info[key] = values["en"]
        translations += f'"{key}" = {json.dumps(values["zh-Hans"], ensure_ascii=False)};\n'
    localized.write_text(translations)
    info["ITSAppUsesNonExemptEncryption"] = False
    path.write_bytes(plistlib.dumps(info, sort_keys=False))
    entitlements_path = runner / "Runner.entitlements"
    entitlements = plistlib.loads(entitlements_path.read_bytes())
    groups = entitlements.get("keychain-access-groups")
    if isinstance(groups, list):
        entitlements["keychain-access-groups"] = [g for g in groups if "companion-widget" not in g]
        entitlements_path.write_bytes(plistlib.dumps(entitlements, sort_keys=False))


def _replace_once(text, old, new, path):
    if text.count(old) != 1:
        raise ValueError(f"无法唯一定位 {path.name} 片段：{old!r}")
    return text.replace(old, new)


def _remote_only(runner, inputs):
    plugin = runner / "DshPlugin.swift"
    text = plugin.read_text()
    start = text.index("      EngineChannel.isBundled")
    end = text.index("SilentEvents(", start)
    plugin.write_text(text[:start] + "      " + text[end:])
    for name in ("IOSSystemTools.swift", "IOSBackgroundProtection.swift", "IOSLiveActivity.swift"):
        shutil.copyfile(inputs / name, runner / name)

    delegate = runner / "AppDelegate.swift"
    text = _replace_once(
        delegate.read_text(),
        "    IOSBackgroundProtection.playAudioPlayer = { DshAudioTryAudioPlayerPlay($0) == nil }\n"
        "    IOSBackgroundProtection.stopAudioPlayer = { _ = DshAudioTryAudioPlayerStop($0) }\n",
        "",
        delegate,
    )
    delegate.write_text(text)

    # The local developer service is not part of Pocket's LAN discovery.
    phone = runner / "IOSPhoneSelfRunner.swift"
    text = phone.read_text()
    start = text.index("  static func resolve() async -> UInt16 {")
    end = text.index("\n  }", start)
    phone.write_text(text[:start] + "  static func resolve() async -> UInt16 { 0 }" + text[end + 4:])

    actions = runner / "IOSPhoneActions.swift"
    text = actions.read_text()
    for old, new in (
        ("import EventKit\n", ""),
        ("import EventKitUI\n", ""),
        (
            "final class IOSPhoneActions: NSObject, EKEventEditViewDelegate, MFMessageComposeViewControllerDelegate {",
            "final class IOSPhoneActions: NSObject, MFMessageComposeViewControllerDelegate {",
        ),
        ("  private var calendarStore: EKEventStore?\n", ""),
        ("    calendarStore = nil\n", ""),
        ("; calendarStore = nil", ""),
        (
            "  func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {\n"
            "    guard modal === controller else { return }\n"
            '    finish(action == .saved ? .success("用户已在系统编辑器保存日程。") : .failure("用户取消了日程编辑。"))\n'
            "  }\n",
            "",
        ),
    ):
        text = _replace_once(text, old, new, actions)
    start = text.index('      case "calendar":\n        let store = EKEventStore()')
    end = text.index('      default:', start)
    actions.write_text(text[:start] + text[end:])

    # ShareExtension must use extension-safe APIs only (avoid responder-chain openURL).
    share = runner.parent / "ShareExtension/ShareViewController.swift"
    text = share.read_text()
    start = text.index("  private func finish(open: Bool) {")
    end = text.index("  private func complete() {", start)
    share.write_text(
        text[:start]
        + "  private func finish(open: Bool) {\n    DispatchQueue.main.async { [self] in\n      complete()\n    }\n  }\n\n"
        + text[end:]
    )

    # Pocket diagnostics do not need disk capacity.
    path = runner / "DiagnosticsChannel.swift"
    text = path.read_text()
    start = text.index("  private static func freeStorageMb()")
    end = text.index("\n  }", start) + len("\n  }")
    text = text[:start] + text[end:]
    text = text.replace("      let free = Self.freeStorageMb()\n", "")
    text = text.replace('        if let free { facts["freeStorageMb"] = free }\n', "")
    path.write_text(text.replace("var facts = device", "let facts = device"))


def _manifest(ios, source):
    data = plistlib.loads(source.read_bytes())
    if not data.get("NSPrivacyAccessedAPITypes"):
        raise ValueError("缺少必要理由 API 声明")
    path = ios / "Runner.xcodeproj/project.pbxproj"
    text = path.read_text()
    name = source.name
    if (ios / "Runner" / name).exists():
        raise ValueError("上游已包含主应用隐私清单，请先核对声明")
    build = "B7133AA21289CD43002CC010"
    ref = "B7133AA21289CD43002CC011"
    entries = {
        "/* Begin PBXBuildFile section */": f"\t\t{build} /* {name} in Resources */ = {{isa = PBXBuildFile; fileRef = {ref}; }};",
        "/* Begin PBXFileReference section */": f"\t\t{ref} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = text.xml; path = {name}; sourceTree = \"<group>\"; }};",
        "/* InfoPlist.strings */,": f"\t\t\t\t{ref} /* {name} */,",
        "/* InfoPlist.strings in Resources */,": f"\t\t\t\t{build} /* {name} in Resources */,",
    }
    for anchor, entry in entries.items():
        if text.count(anchor) != 1:
            raise ValueError(f"无法唯一定位主应用资源：{anchor}")
        text = text.replace(anchor, anchor + "\n" + entry)
    path.write_text(text)
    shutil.copyfile(source, ios / "Runner" / name)

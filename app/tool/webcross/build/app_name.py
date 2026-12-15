import json
import plistlib
import re
import runpy
import subprocess
import sys
from pathlib import Path


APP_DISPLAY_NAME = "WebCross"
UPSTREAM_NAME = "DSH Go"
IOS_TARGETS = ("Runner", "ShareExtension", "CompanionWidget")
LOCALIZED_DISPLAY_NAME = re.compile(
    r'(?m)^([ \t]*"?(?:CFBundleDisplayName|CFBundleName)"?[ \t]*=[ \t]*)"(?:[^"\\]|\\.)*"'
)
L10N_PRODUCT_NAME = re.compile(
    r"(?<![a-z0-9_./@-])dsh[ -]go(?![a-z0-9_/@-]|\.[a-z0-9_])",
    re.IGNORECASE,
)
L10N_SHORT_PRODUCT_NAME = re.compile(
    r"(?<![A-Za-z0-9_./@$-])DSH(?![A-Za-z0-9_/@$-]|\.[A-Za-z0-9_]|(?:\s+(?:Remote|0\.\d)))"
)
ANDROID_STRING_VALUE = re.compile(r"(<string\b[^>]*>)(.*?)(</string>)", re.DOTALL)
# 这些文案引用上游项目、协议、兼容性要求或仍使用原名的系统入口。
UPSTREAM_L10N_KEYS = {
    "botsProjectHome",
    "companionAssistantChooseHint",
    "companionMemoryUnsupportedHint",
    "engineSettingsVersionRequired",
    "hubAboutAuthor",
    "marketDisclaimerBody",
    "marketFlagNotAdapted",
    "marketFlagNotAdaptedBody",
    "marketNeedsApp",
    "marketRequiresApp",
    "marketSectionAdapted",
    "marketTierAdapted",
    "plugslotsIssueNeedsApp",
    "remotePairErrInvalidCode",
    "shellSkillInstallPrompt",
    "workshopMinApp",
}


DOWNLOAD_FOLDER_KEYS = {
    "chatDownloadsFolderHint",
    "featuresExportDownloadsHint",
    "phoneDiagnosticsSaveHint",
    "phoneSelfCheckSaved",
    "updateExportApkMessage",
}


def _replace_brand_text(value: str) -> str:
    return L10N_SHORT_PRODUCT_NAME.sub(APP_DISPLAY_NAME, L10N_PRODUCT_NAME.sub(APP_DISPLAY_NAME, value))


def _replace_literals(path: Path, replacements: dict[str, str]) -> None:
    text = path.read_text(encoding="utf-8")
    for anchor, replacement in replacements.items():
        if text.count(anchor) != 1:
            raise ValueError(f"应用名称注入无法唯一定位 {anchor!r}：{path}")
        text = text.replace(anchor, replacement)
    path.write_text(text, encoding="utf-8")


def _write_json(path: Path, data: dict) -> None:
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def _inject_ios_names(ios: Path) -> list[Path]:
    paths = []
    for target in IOS_TARGETS:
        path = ios / target / "Info.plist"
        info = plistlib.loads(path.read_bytes())
        keys = ("CFBundleDisplayName", "CFBundleName") if target == "Runner" else ("CFBundleDisplayName",)
        for key in keys:
            if key not in info:
                raise ValueError(f"应用名称注入缺少字段 {key}：{path}")
            info[key] = APP_DISPLAY_NAME
        if target == "Runner":
            for group, key in (
                ("CFBundleDocumentTypes", "CFBundleTypeName"),
                ("UTExportedTypeDeclarations", "UTTypeDescription"),
            ):
                share = [row for row in info.get(group, ()) if row.get(key) == f"{UPSTREAM_NAME} share"]
                if len(share) != 1:
                    raise ValueError(f"应用名称注入无法唯一定位 {group}.{key}：{path}")
                share[0][key] = f"{APP_DISPLAY_NAME} share"
        path.write_bytes(plistlib.dumps(info, sort_keys=False))
        paths.append(path)

        for localized in sorted(path.parent.glob("*.lproj/InfoPlist.strings")):
            text = localized.read_text(encoding="utf-8")
            updated, count = LOCALIZED_DISPLAY_NAME.subn(
                lambda match: match[1] + json.dumps(APP_DISPLAY_NAME), text
            )
            if updated != text:
                localized.write_text(updated, encoding="utf-8")
                paths.append(localized)

    native_names = {
        "Runner/ContinuedRun.swift": ('localized: "DSH Go is working"',),
        "Runner/DshPlugin.swift": ('result("DSH Go/',),
        "Runner/LaunchChannel.swift": ('"DSH Go is stuck starting.',),
        "Runner/SiriIntents.swift": ('= "Ask DSH Go"', 'Summary("Ask DSH Go '),
        "Runner/zh-Hans.lproj/Localizable.strings": (
            '"DSH Go is working" = "DSH Go 正在运行"',
            '"Ask DSH Go" = "问 DSH Go"',
            '"Ask DSH Go ${text}" = "问 DSH Go ${text}"',
        ),
        "CompanionWidget/CompanionWidget.swift": ('Text("DSH Go")',),
        "CompanionWidget/LiveActivityWidget.swift": ('state.staleLabel : "DSH Go"',),
    }
    for relative, anchors in native_names.items():
        path = ios / relative
        _replace_literals(path, {anchor: anchor.replace(UPSTREAM_NAME, APP_DISPLAY_NAME) for anchor in anchors})
        paths.append(path)
    return paths


def _inject_ohos_names(ohos: Path) -> list[Path]:
    scope = ohos / "AppScope/resources"
    entry = ohos / "entry/src/main/resources"
    resources = {scope / "base/element/string.json": "app_name"}
    for locale in ("base", "zh_CN", "en_US"):
        resources[entry / locale / "element/string.json"] = "EntryAbility_label"
    for path, key in resources.items():
        data = json.loads(path.read_text(encoding="utf-8"))
        labels = [item for item in data["string"] if item["name"] == key]
        if len(labels) != 1:
            raise ValueError(f"应用名称注入无法唯一定位资源键 {key}：{path}")
        labels[0]["value"] = APP_DISPLAY_NAME
        _write_json(path, data)
    return list(resources)


def _inject_flutter_names(app: Path) -> list[Path]:
    app_info = app / "lib/state/app_info.dart"
    _replace_literals(app_info, {
        "static const name = 'DSH Go';": f"static const name = '{APP_DISPLAY_NAME}';",
        "static const wordmark = 'DSH';": f"static const wordmark = '{APP_DISPLAY_NAME}';",
    })

    share = app / "lib/share_code/conversation_html.dart"
    _replace_literals(share, {"${_escape(title)} · DSH Go": f"${{_escape(title)}} · {APP_DISPLAY_NAME}"})
    artifacts = app / "lib/state/artifacts.dart"
    _replace_literals(artifacts, {"'Download/DSH-Go/$name'": f"'Download/{APP_DISPLAY_NAME}/$name'"})
    paths = [app_info, share, artifacts]
    parts = app / "lib/l10n/parts"
    load_arb = runpy.run_path(str(app / "tool/l10n_merge.py"))["load"]
    for locale in ("zh", "en", "ja", "ru", "es", "ko"):
        for path in sorted(parts.glob(f"*_{locale}.arb")):
            # 星标入口和发布纪念对应上游仓库。
            if path.name == f"star_{locale}.arb" or path.name.startswith("._"):
                continue
            original = load_arb(path)
            messages = original.copy()
            for key, value in original.items():
                if key.startswith(("@", "webCrossAbout")) or key in UPSTREAM_L10N_KEYS:
                    continue
                if not isinstance(value, str):
                    continue
                if key in DOWNLOAD_FOLDER_KEYS:
                    value = value.replace("/DSH-Go", f"/{APP_DISPLAY_NAME}")
                messages[key] = _replace_brand_text(value)
            if path.name == f"usage_{locale}.arb":
                pocket = load_arb(parts / f"webcross_{locale}.arb")
                for key in ("usageStatsFooter", "usageStatsAndroidFooter", "usageNoticeBody", "usageV4Welcome"):
                    messages[key] = pocket["webCrossUsageDisclosure"]
                messages["usageStatsTitle"] = pocket["webCrossUsageTitle"]
            if messages != original:
                _write_json(path, messages)
                paths.append(path)

    # Flutter 在应用构建时用合并后的文案生成 Dart 代码。
    subprocess.run(
        [sys.executable, "tool/l10n_merge.py", "--no-gen"],
        cwd=app,
        check=True,
        stdout=sys.stderr,
    )
    return paths


def _inject_android_strings(res: Path) -> list[Path]:
    if not res.is_dir():
        return []
    paths = []
    for path in sorted(res.glob("values*/*.xml")):
        text = path.read_text(encoding="utf-8")
        updated = ANDROID_STRING_VALUE.sub(
            lambda match: match[1] + _replace_brand_text(match[2]) + match[3],
            text,
        )
        if updated != text:
            path.write_text(updated, encoding="utf-8")
            paths.append(path)
    return paths


def _inject_android_downloads(app: Path) -> Path:
    plugin = app / "android/app/src/main/kotlin/io/github/ccch1mneyyy/dsh_app/files/FilesPlugin.kt"
    _replace_literals(plugin, {
        'private const val SUBDIR = "DSH-Go"': f'private const val SUBDIR = "{APP_DISPLAY_NAME}"',
        "listOf(SUBDIR, LEGACY_SUBDIR)": 'listOf(SUBDIR, "DSH-Go", LEGACY_SUBDIR)',
    })
    return plugin


def inject_app_names(stage: Path) -> list[dict]:
    app = stage / "app"
    gradle = app / "android/app/build.gradle.kts"
    _replace_literals(gradle, {
        'sideBuild -> "DSH Go 测试"': f'sideBuild -> "{APP_DISPLAY_NAME} 测试"',
        'else -> "DSH Go"': f'else -> "{APP_DISPLAY_NAME}"',
    })
    paths = [
        gradle,
        _inject_android_downloads(app),
        *_inject_android_strings(app / "android/app/src/main/res"),
        *_inject_ios_names(app / "ios"),
        *_inject_ohos_names(app / "ohos"),
        *_inject_flutter_names(app),
    ]
    return [{"category": "app_name", "path": path.relative_to(stage).as_posix()} for path in paths]

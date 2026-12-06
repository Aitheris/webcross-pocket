import json
import re
from pathlib import Path

APP_ID = "cn.webcrossai.mobile"
ANDROID_ID = "io.github.ccch1mneyyy.dsh_app"
IOS_ID = "io.github.ccch1mneyyy.dshgo"
OHOS_ID = "ccchimneyyy.dsh.go"
SOURCE_SUFFIXES = {
    ".dart", ".gradle", ".java", ".kt", ".kts", ".xml", ".json", ".json5",
    ".plist", ".entitlements", ".pbxproj", ".xcconfig", ".swift", ".ets",
    ".sh", ".py", ".js", ".mjs", ".ts", ".yaml", ".yml", ".toml", ".properties",
    ".xcscheme", ".strings", ".h", ".m", ".mm", ".c", ".cpp", ".rs",
}
LEGACY_IDS = (ANDROID_ID, IOS_ID, OHOS_ID)
LEGACY_ID_PATTERN = "|".join(map(re.escape, LEGACY_IDS))
MARKERS = tuple(value.encode("utf-8") for value in (*LEGACY_IDS, APP_ID, "dsh_app.test"))

# A qualified class, protocol name, or method channel keeps its existing identifier.
LEGACY_PACKAGE = re.compile(
    rf"(?<![\w.-])(?:{LEGACY_ID_PATTERN})"
    r"(?P<suffix>\.test)?(?![\w./-])"
)
ANDROID_DATA_PATH = re.compile(
    rf"(/data/(?:data|user(?:_de)?/\d+)/){re.escape(ANDROID_ID)}(\.test)?(?=/)"
)
APP_ID_AUTHORITY = re.compile(rf"(\b(?:file|content)://)(?:{LEGACY_ID_PATTERN})(\.test)?(?=/)")
IOS_APP_GROUP = re.compile(rf"(?<![\w.])group\.{re.escape(IOS_ID)}(?![\w-])")
IOS_WIDGET_BUNDLE = re.compile(rf"(?<![\w.-]){re.escape(IOS_ID)}\.CompanionWidget(?![\w.-])")
IOS_BUNDLE_SETTING = re.compile(
    r"(\b(?:PRODUCT_BUNDLE_IDENTIFIER|bundleIdentifier|bundleId|appBundleID|targetBundleId|controllerBundleID)"
    r'''\b["']?\s*[=:]\s*["']?'''
    rf"){re.escape(IOS_ID)}((?:\.[\w-]+)*)(?![\w./-])",
    re.IGNORECASE,
)
IOS_PLIST_BUNDLE = re.compile(
    rf"(<key>CFBundleIdentifier</key>\s*<string>){re.escape(IOS_ID)}((?:\.[\w-]+)*)(?=</string>)"
)
ANDROID_NAMESPACE = re.compile(
    r'''(?m)^[ \t]*(?:package[ \t]+|namespace(?:[ \t]*=[ \t\r\n]*|[ \t]+)["'])'''
    rf"(?P<id>{re.escape(ANDROID_ID)})"
)
KOTLIN_CONSTANT = re.compile(rf'\bval\s+(?P<name>\w+)\s*=\s*"(?P<id>{re.escape(ANDROID_ID)})"')
QUALIFIED_CLASS = re.compile(r"\$(?:\{(\w+)\}|(\w+))(?=\.(?:[a-z_]\w*\.)*[A-Z])")
ANDROID_SETTING = re.compile(
    r'''(?m)^([ \t]*)applicationId(?:[ \t]*=[ \t\r\n]*|[ \t]+)["']([^"'\r\n]+)["']'''
)
IOS_MAIN = re.compile(
    rf'''(?m)^[ \t]*PRODUCT_BUNDLE_IDENTIFIER\s*=\s*["']?{re.escape(APP_ID)}["']?(?=[ \t]*(?:;|$))'''
)
OHOS_MAIN = re.compile(rf'"bundleName"\s*:\s*"{re.escape(APP_ID)}"')

# Privileged helpers stay bound to the primary install, including in side builds.
ANDROID_PACKAGE_CONSTANTS = {
    "SafetyRules": ("OWN_PACKAGE", "APPLICATION_ID"),
    "SystemImeEvidence": ("APP_PACKAGE", "APPLICATION_ID"),
    "ProbeActivityContract": ("PACKAGE", "APPLICATION_ID"),
    "Proto": ("APP_PACKAGE", "PRIMARY_APPLICATION_ID"),
    "SelfUpdatePolicy": ("PACKAGE", "PRIMARY_APPLICATION_ID"),
}
ANDROID_OBJECT = re.compile(
    rf"(?ms)^(?P<header>(?:(?:internal|private) )?object (?P<name>{'|'.join(ANDROID_PACKAGE_CONSTANTS)})"
    r"\b[^\n{]*\{)(?P<body>.*?)^}"
)


def android_package_guards(text):
    def use_build_config(match):
        field, setting = ANDROID_PACKAGE_CONSTANTS[match["name"]]
        body, count = re.subn(
            rf'(\bconst\s+val\s+{field}[ \t]*=[ \t]*)"{re.escape(ANDROID_ID)}"',
            rf"\g<1>BuildConfig.{setting}",
            match["body"],
        )
        if count:
            # One constant can name both an installed package and a source class.
            body = QUALIFIED_CLASS.sub(
                lambda ref: ANDROID_ID if field in ref.groups() else ref[0], body
            )
        return match["header"] + body + "}"

    updated = ANDROID_OBJECT.sub(use_build_config, text)
    if updated == text or f"import {ANDROID_ID}.BuildConfig" in updated:
        return updated

    return re.sub(
        r"(?m)^(package [\w.]+)(\r?\n)(?:[ \t]*\r?\n)*",
        lambda match: match[1] + match[2] * 2 + f"import {ANDROID_ID}.BuildConfig" + match[2]
        + ("" if updated[match.end():].startswith("import ") else match[2]),
        updated,
        count=1,
    )


def android_build_config(text):
    if not re.search(r"\bbuildConfig\s*=\s*true\b", text):
        text = re.sub(
            r"(?m)^android[ \t]*\{",
            "android {\n    buildFeatures.buildConfig = true\n",
            text,
            count=1,
        )
    if '"PRIMARY_APPLICATION_ID"' not in text:
        field = r'buildConfigField("String", "PRIMARY_APPLICATION_ID", "\"$applicationId\"")'
        text = ANDROID_SETTING.sub(
            lambda match: match[0] + "\n" + match[1] + field if match[2] == APP_ID else match[0],
            text,
        )

    store_file = 'file(keyProps.getProperty("storeFile"))'
    store_assignment = 'keyProps.getProperty("storeFile")?.let { file(it) }'
    if store_file in text and store_assignment in text:
        text = re.sub(
            r"(?ms)^(val keyProps\s*=\s*Properties\(\)\.apply\s*\{.*?^})",
            r'''\1

// The isolated build links key.properties to preserve the original signing paths.
val releaseStoreFile = keyProps.getProperty("storeFile")?.let {
    val originalRoot = rootProject.file("key.properties").canonicalFile.parentFile
    originalRoot.resolve(projectDir.relativeTo(rootProject.projectDir)).resolve(it)
}''',
            text,
            count=1,
        )
        if "val releaseStoreFile =" not in text:
            raise ValueError("未找到安卓签名属性定义，需更新构建期应用标识规则")
        text = text.replace(f"{store_file}.exists()", "releaseStoreFile?.exists() == true")
        text = text.replace(store_assignment, "releaseStoreFile")

    return text


def android_namespace_positions(text, suffix):
    if suffix not in {".kt", ".kts", ".java", ".gradle"}:
        return set()

    positions = {match.start("id") for match in ANDROID_NAMESPACE.finditer(text)}
    if suffix in {".kt", ".kts"}:
        prefixes = {left or right for left, right in QUALIFIED_CLASS.findall(text)}
        prefixes.update(("ns", "namespace"))
        positions.update(
            match.start("id") for match in KOTLIN_CONSTANT.finditer(text) if match["name"] in prefixes
        )
    return positions


def replace_app_ids(text, suffix):
    if not any(value in text for value in (*LEGACY_IDS, "dsh_app.test")):
        return text

    android_project = suffix == ".kts" and any(
        match[2] == ANDROID_ID for match in ANDROID_SETTING.finditer(text)
    )
    if suffix == ".kt":
        text = android_package_guards(text)

    text = IOS_WIDGET_BUNDLE.sub(f"{APP_ID}.HomeWidget", text)
    text = IOS_BUNDLE_SETTING.sub(rf"\g<1>{APP_ID}\2", text)
    if suffix == ".plist":
        text = IOS_PLIST_BUNDLE.sub(rf"\g<1>{APP_ID}\2", text)
    text = IOS_APP_GROUP.sub(f"group.{APP_ID}", text)
    text = text.replace(f"$(AppIdentifierPrefix){IOS_ID}.", f"$(AppIdentifierPrefix){APP_ID}.")
    text = ANDROID_DATA_PATH.sub(rf"\g<1>{APP_ID}\2", text)
    text = APP_ID_AUTHORITY.sub(rf"\g<1>{APP_ID}\2", text)
    if suffix in {".sh", ".md"}:
        text = re.sub(r"(?<![\w.])(?:\.\.\.)?dsh_app\.test\b", f"{APP_ID}.test", text)

    namespaces = android_namespace_positions(text, suffix)
    result = LEGACY_PACKAGE.sub(
        lambda match: match[0] if match.start() in namespaces else APP_ID + (match["suffix"] or ""),
        text,
    )
    return android_build_config(result) if android_project else result


def apply_app_id(stage):
    changes = {}
    configured = set()
    for path in sorted(stage.rglob("*")):
        relative = path.relative_to(stage)
        if relative.parts[:3] == ("app", "tool", "webcross") or path.is_symlink() or not path.is_file():
            continue
        is_tool_doc = path.suffix == ".md" and relative.parts[0] == "tooling"
        if path.suffix not in SOURCE_SUFFIXES and not is_tool_doc:
            continue

        content = path.read_bytes()
        if not any(marker in content for marker in MARKERS):
            continue

        original = content.decode("utf-8")
        updated = replace_app_ids(original, path.suffix)
        if original != updated:
            changes[path] = updated

        if path.suffix in {".gradle", ".kts"} and any(
            match[2] == APP_ID for match in ANDROID_SETTING.finditer(updated)
        ):
            configured.add("安卓")
        if path.suffix in {".pbxproj", ".xcconfig"} and IOS_MAIN.search(updated):
            configured.add("iOS")
        if relative.parts[:3] == ("app", "ohos", "AppScope") and path.suffix == ".json5" and OHOS_MAIN.search(updated):
            configured.add("鸿蒙")

    missing = {"安卓", "iOS", "鸿蒙"} - configured
    if missing:
        raise ValueError(f"未找到目标应用标识配置：{'、'.join(sorted(missing))}")

    for path, text in changes.items():
        path.write_bytes(text.encode("utf-8"))

    report = {"appId": APP_ID, "files": [path.relative_to(stage).as_posix() for path in changes]}
    (stage / "webcross-app-id.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return len(changes)

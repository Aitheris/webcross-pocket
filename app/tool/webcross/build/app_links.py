import json
import plistlib
import subprocess
import sys
from pathlib import Path
from urllib.parse import urlsplit


def inject_pairing_links(app: Path):
    config = json.loads((app / "tool/webcross/config/config_prod.json").read_text())
    origin = urlsplit(config["WEBCROSS_ACCOUNT_URL"])
    if origin.scheme != "https" or not origin.hostname:
        raise ValueError("Pairing links require an HTTPS account origin")
    host = origin.hostname
    manifest = app / "android/app/src/main/AndroidManifest.xml"
    text = manifest.read_text()
    anchor = '                <data android:scheme="webcross" />\n            </intent-filter>'
    if text.count(anchor) != 1:
        raise ValueError("Cannot locate the Pocket link activity")
    manifest.write_text(text.replace(anchor, anchor + f"""
            <intent-filter android:autoVerify="true">
                <action android:name="android.intent.action.VIEW" />
                <category android:name="android.intent.category.DEFAULT" />
                <category android:name="android.intent.category.BROWSABLE" />
                <data android:scheme="https" android:host="{host}" android:path="/pocket/pair" />
            </intent-filter>"""))
    runner = app / "ios/Runner"
    path = runner / "Runner.entitlements"
    entitlements = plistlib.loads(path.read_bytes())
    entitlements.setdefault("com.apple.developer.associated-domains", []).append(f"applinks:{host}")
    path.write_bytes(plistlib.dumps(entitlements, sort_keys=False))
    path = runner / "Info.plist"
    info = plistlib.loads(path.read_bytes())
    info["FlutterDeepLinkingEnabled"] = False
    path.write_bytes(plistlib.dumps(info, sort_keys=False))


def inject_app_links(stage: Path, app_id: str, ios_id: str):
    app = stage / "app"
    native = [
        *app.glob("ios/*/Info.plist"),
        *app.glob("ios/Runner/*.swift"),
        *app.glob("ios/ShareExtension/*.swift"),
        *app.glob("ios/CompanionWidget/*.swift"),
        *app.glob("android/app/src/main/AndroidManifest.xml"),
        *app.glob("android/app/src/main/kotlin/**/*.kt"),
        *app.glob("ohos/entry/src/main/module.json5"),
        *app.glob("ohos/entry/src/main/ets/**/*.ets"),
    ]
    for path in native:
        source = path.read_text()
        text = source.replace(ios_id + ".", app_id + ".")
        text = text.replace("DSHCompanionAccessGroup", "WebCrossCompanionAccessGroup")
        text = text.replace("dshgo://", "webcross://")
        text = text.replace("application/vnd.dshgo+json", "application/vnd.webcross+json")
        text = text.replace("<string>dshgo</string>", "<string>webcross</string>")
        text = text.replace('"dshgo"', '"webcross"').replace("'dshgo'", "'webcross'")
        if text != source:
            path.write_text(text)

    inject_pairing_links(app)

    # The old envelope remains readable when users import files manually.
    changes = {
        "links/link_router.dart": {"appLinkScheme = 'dshgo'": "appLinkScheme = 'webcross'"},
        "forum/forum_config.dart": {"dshgo://forum/auth": "webcross://forum/auth"},
        "ui/share_code/share_out.dart": {
            "return 'dsh-go-profile-": "return 'webcross-profile-",
            "return 'dsh-go-plugin-": "return 'webcross-plugin-",
        },
        "ui/share/share_export.dart": {"return 'dsh-go-": "return 'webcross-"},
        "ui/share_code/share_code_host.dart": {
            "..add(router.registerFileHandler(shareFileExtension, _file));":
                "..add(router.registerFileHandler(shareFileExtension, _file))\n"
                "      ..add(router.registerFileHandler('dshgo', _file));",
        },
        "links/share_intake.dart": {
            "mime == shareFileMime;": "mime == shareFileMime ||\n"
                "      name.toLowerCase().endsWith('.dshgo') || mime == 'application/vnd.dshgo+json';",
        },
        "share_code/share_codec.dart": {
            "application/vnd.dshgo+json": "application/vnd.webcross+json",
            "shareFileExtension = 'dshgo'": "shareFileExtension = 'webcross'",
            "'dshgo': shareFormatVersion": "'webcross': shareFormatVersion",
            "json['dshgo'] is! int": "(json['webcross'] ?? json['dshgo']) is! int",
        },
        "share_code/conversation_share.dart": {
            "'dshgo': conversationBodyVersion": "'webcross': conversationBodyVersion",
        },
        "share_code/share_net.dart": {
            "!name.endsWith('.dshgo')": "!(name.endsWith('.webcross') || name.endsWith('.dshgo'))",
        },
        "companion/social/social_invite_code.dart": {
            "{'https', 'dshgo'}": "{'https', 'webcross'}",
        },
    }
    for relative, rules in changes.items():
        path = app / "lib" / relative
        text = path.read_text()
        for old, new in rules.items():
            if text.count(old) != 1:
                raise ValueError(f"无法唯一定位分享协议：{relative} {old}")
            text = text.replace(old, new)
        path.write_text(text)

    # The generator computes the inline script's CSP digest from the viewer source.
    viewer = stage / "site/share/viewer.js"
    text = viewer.read_text()
    if text.count("typeof json.dshgo") != 1:
        raise ValueError("无法定位对话查看器的分享文件解析入口")
    text = text.replace(
        "https://github.com/ccch1mneyyy/dsh-go/releases/latest",
        "https://github.com/Aitheris/webcross-pocket/releases/latest",
    )
    text = text.replace("dsh-go", "WebCross").replace("dshgo://", "webcross://")
    text = text.replace(".dshgo", ".webcross")
    text = text.replace("typeof json.webcross", "typeof (json.webcross ?? json.dshgo)")
    text = text.replace("input.accept = '.webcross,", "input.accept = '.dshgo,.webcross,")
    viewer.write_text(text)
    subprocess.run(
        [sys.executable, "app/tool/make_replay_viewer.py"],
        cwd=stage,
        check=True,
        stdout=sys.stderr,
    )

import shutil
import xml.etree.ElementTree as ET
from pathlib import Path


def prepare_remote_android(root):
    app = root / "app/android/app"
    main = app / "src/main"
    manifest = main / "AndroidManifest.xml"
    android = "http://schemas.android.com/apk/res/android"
    ET.register_namespace("android", android)
    ET.register_namespace("tools", "http://schemas.android.com/tools")
    name = f"{{{android}}}name"
    tree = ET.parse(manifest)
    document = tree.getroot()
    application = document.find("application")
    for component in list(application):
        identifier = component.get(name, "")
        if identifier.startswith(".phone.") or identifier in {
            ".runtime.DshService", ".speech.VoiceCallService", "rikka.shizuku.ShizukuProvider",
        }:
            application.remove(component)
    for permission in document.findall("uses-permission"):
        if permission.get(name) in {
            "android.permission.FOREGROUND_SERVICE_MEDIA_PROJECTION",
            "android.permission.FOREGROUND_SERVICE_MICROPHONE",
            "android.permission.MANAGE_EXTERNAL_STORAGE",
            "android.permission.PACKAGE_USAGE_STATS",
            "android.permission.WRITE_SECURE_SETTINGS",
            "com.android.alarm.permission.SET_ALARM",
            "moe.shizuku.manager.permission.API_V23",
        }:
            document.remove(permission)
    tree.write(manifest, encoding="utf-8")

    # Keep the shared phone channel for notification and app settings operations.
    gradle = app / "build.gradle.kts"
    lines = gradle.read_text().splitlines(keepends=True)
    dependency, = (line for line in lines if 'implementation("com.google.mlkit:text-recognition-chinese:' in line)
    # The pairing scanner still initializes ML Kit directly.
    lines[lines.index(dependency)] = '    implementation("com.google.mlkit:common:18.11.0")\n'
    gradle.write_text("".join(lines))
    phone = main / "kotlin/io/github/ccch1mneyyy/dsh_app/phone"
    control = phone / "PhoneControl.kt"
    source = control.read_text()
    # Existing installations may still have a saved local automation preference.
    preference = "context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean(K_ENABLED, false)"
    if source.count(preference) != 1:
        raise ValueError("无法定位手机操控开关")
    control.write_text(source.replace(preference, "false"))

    ocr = phone / "a11y"
    (ocr / "MlKitSession.kt").unlink()
    shutil.copyfile(Path(__file__).with_name("NoPhoneOcr.kt.in"), ocr / "MlKitLocalOcr.kt")

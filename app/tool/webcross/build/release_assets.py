import argparse
import os
import plistlib
import stat
import zipfile
from pathlib import Path


ALLOWED_SKILLS = {"dsh-go-guide"}
SKILL_ROOT = "assets/skills/"
APP_BUNDLE = "Payload/Runner.app/"
FLUTTER_ASSETS = APP_BUNDLE + "Frameworks/App.framework/flutter_assets/"
AGENT_ENTRY = "bin/dsh-go-agents.js"
AGENT_ASSETS = "packages/dsh_agent_host/"
ENGINE_FRAMEWORKS = ("NodeMobile", "DshNodeHost", "DshFlock", "DshRequireBuiltin", "DshGuest", "DshGuestBridge")


def excluded_asset(asset):
    if asset.startswith("assets/tavern/"):
        return True
    if not asset.startswith(SKILL_ROOT) or asset == SKILL_ROOT:
        return False
    name = asset[len(SKILL_ROOT):].split("/", 1)[0]
    return name not in ALLOWED_SKILLS


def prepare_common(root):
    pubspec = root / "app/pubspec.yaml"
    retained = []
    for line in pubspec.read_text().splitlines(keepends=True):
        declaration = line.strip()
        if declaration.startswith("- "):
            asset = declaration[2:].partition("#")[0].strip().strip("'\"")
            if asset == SKILL_ROOT or excluded_asset(asset):
                continue
        retained.append(line)
    pubspec.write_text("".join(retained))

    (root / "app/assets/companion/whale-girl.zip").unlink(missing_ok=True)
    speech = root / "app/android/app/src/main/assets/speech"
    for model in ("smart-turn-v3.2-cpu.onnx", "silero_vad.onnx"):
        (speech / model).unlink(missing_ok=True)


def check_apk(apk):
    libraries = {
        "libproot.so", "libproot-loader.so", "libtalloc.so", "libandroid-shmem.so", "libtawcroot.so",
        "libmlkit_google_ocr_pipeline.so",
    }
    with zipfile.ZipFile(apk) as archive:
        for path in archive.namelist():
            if (path.startswith(("assets/runtime/", "assets/speech/"))
                    or path == "assets/flutter_assets/assets/companion/whale-girl.zip"
                    or Path(path).name in libraries
                    or excluded_asset(path.removeprefix("assets/flutter_assets/"))):
                raise ValueError(f"安装包包含应排除的资源：{path}")


def prepare_release(root):
    if os.environ.get("POCKET_IOS_BUILD_NUMBER"):
        # Xcode can replace --build-number during App Store export.
        options = {"method": "app-store-connect", "manageAppVersionAndBuildNumber": False}
        (root / "app/ios/PocketExport.plist").write_bytes(plistlib.dumps(options))

    entry = root / "runtime/agent-host" / AGENT_ENTRY
    header, separator, body = entry.read_bytes().partition(b"\n")
    if not header.startswith(b"#!") or not separator or not body:
        raise ValueError("无法定位 SSH 代理入口的解释器声明")
    entry.write_bytes(separator + body)
    entry.chmod(stat.S_IMODE(entry.stat().st_mode) & ~0o111)

    project_path = root / "app/ios/Runner.xcodeproj/project.pbxproj"
    project = plistlib.loads(project_path.read_bytes())
    objects = project["objects"]
    targets = objects[project["rootObject"]]["targets"]
    runner, = (objects[target] for target in targets if objects[target]["name"] == "Runner")
    phases = runner["buildPhases"]
    engine_phase, = (
        phase for phase in phases if objects[phase].get("name") == "Embed DSH Engine"
    )
    phases.remove(engine_phase)
    del objects[engine_phase]
    project_path.write_bytes(plistlib.dumps(project, sort_keys=False))


def check_ipa(ipa, agent_entry, version):
    excluded = [APP_BUNDLE + f"Frameworks/{name}.framework/" for name in ENGINE_FRAMEWORKS]
    excluded.append(APP_BUNDLE + "dsh-runtime/")
    with zipfile.ZipFile(ipa) as archive:
        info = plistlib.loads(archive.read(APP_BUNDLE + "Info.plist"))
        build = str(info["CFBundleVersion"])
        if info["CFBundleIdentifier"] != "cn.webcrossai.mobile" or info["CFBundleShortVersionString"] != version:
            raise ValueError("IPA 的应用标识或版本号与 Pocket 构建不符")
        requested = os.environ.get("POCKET_IOS_BUILD_NUMBER")
        if requested and build != requested:
            raise ValueError(f"IPA 构建号为 {build}，与指定的 {requested} 不符")
        print(f"IPA 实际版本：{version}+{build}")
        for path in archive.namelist():
            if path.startswith(tuple(excluded)) or excluded_asset(path.removeprefix(FLUTTER_ASSETS)):
                raise ValueError(f"安装包包含应排除的资源：{path}")

        for asset in (
            "assets/skills/dsh-go-guide/manifest.json",
            "assets/webcross/guide/zh-overview.md",
            AGENT_ASSETS + "package.json",
        ):
            archive.getinfo(FLUTTER_ASSETS + asset)

        entry = archive.getinfo(FLUTTER_ASSETS + AGENT_ASSETS + AGENT_ENTRY)
        content = archive.read(entry)
        if content.startswith(b"#!") or (entry.external_attr >> 16) & 0o111:
            raise ValueError("安装包中的 SSH 代理入口仍带有解释器声明或可执行权限")
        if content != agent_entry.read_bytes():
            raise ValueError("安装包中的 SSH 代理入口与签名前的构建输入不一致")


def main():
    parser = argparse.ArgumentParser(description="准备并检查 Pocket 的 发布资源")
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("prepare-common")
    commands.add_parser("check-apk").add_argument("apk", type=Path)
    commands.add_parser("prepare")
    check = commands.add_parser("check")
    check.add_argument("ipa", type=Path)
    check.add_argument("version")
    args = parser.parse_args()
    try:
        if args.command == "prepare-common":
            prepare_common(Path.cwd())
        elif args.command == "check-apk":
            check_apk(args.apk)
        elif args.command == "prepare":
            prepare_release(Path.cwd())
        else:
            check_ipa(args.ipa, Path("runtime/agent-host") / AGENT_ENTRY, args.version)
            print("已通过 iOS 安装包资源检查。")
    except (KeyError, OSError, ValueError, zipfile.BadZipFile) as error:
        parser.exit(1, f"发布资源检查失败：{error}\n")


if __name__ == "__main__":
    main()

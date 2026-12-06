#!/usr/bin/env python3
import argparse
import fcntl
import os
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

sys.dont_write_bytecode = True
from app_id import apply_app_id
from app_name import inject_app_names
from ios_signing import apply_ios_signing, load_team_id

try:
    from brand_inject import ASSETS_REL as BRAND_ASSETS_REL
    from brand_inject import apply_brand_bundle
except ImportError:
    BRAND_ASSETS_REL = None
    apply_brand_bundle = None

ROOT = Path(__file__).resolve().parents[4]
BUILD_DIRECTORY = ".webcross-build"
DEV_CONFIG = "app/tool/webcross/config/config_dev.json"
SOURCE_IDE_CONFIGS = {
    ".run/dev.run.xml",
    ".run/prod.run.xml",
    ".run/Pocket Prepare Dev Config.run.xml",
    ".run/Pocket iOS Prepare.run.xml",
    "app/.run/Pocket iOS Debug.run.xml",
    "app/.run/Pocket iOS Prepare.run.xml",
}

COPIED_BUILD_INPUTS = (
    "app/android/local.properties",
    "app/ohos/local.properties",
    "app/ios/Engine",
    "app/ios/PhoneSelfRunnerNative",
)
REFERENCED_BUILD_INPUTS = (
    DEV_CONFIG,
    "app/android/key.properties",
    "runtime/out",
    "tooling/env.sh",
)


def copy_source(stage):
    paths = subprocess.check_output(["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"], cwd=ROOT)
    for file in dict.fromkeys(paths.split(b"\0")):
        if not file:
            continue
        path = Path(os.fsdecode(file))
        if path.parts[0] == BUILD_DIRECTORY or ".idea" in path.parts or path.as_posix() in SOURCE_IDE_CONFIGS:
            continue
        source = ROOT / path
        if not (source.is_file() or source.is_symlink()):
            continue
        target = stage / path
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, target, follow_symlinks=False)


def configure_generated_launches(stage):
    for name in ("dev", "prod"):
        path = stage / "app" / ".run" / f"{name}.run.xml"
        if not path.exists():
            continue
        root = ET.Element("component", name="ProjectRunConfigurationManager")
        configuration = ET.SubElement(
            root, "configuration", default="false", name=name, type="FlutterRunConfigurationType", factoryName="Flutter"
        )
        ET.SubElement(configuration, "option", name="filePath", value="$PROJECT_DIR$/lib/main.dart")
        ET.SubElement(
            configuration, "option", name="additionalArgs",
            value=f"--dart-define-from-file=tool/webcross/config/config_{name}.json",
        )
        method = ET.SubElement(configuration, "method", v="2")
        if name == "dev":
            ET.SubElement(
                method, "option", name="RunConfigurationTask", enabled="true",
                run_configuration_name="Pocket Prepare Dev Config",
                run_configuration_type="DartCommandLineRunConfigurationType",
            )
        ET.indent(root, space="  ")
        path.write_text(ET.tostring(root, encoding="unicode") + "\n", encoding="utf-8")


def copy_build_inputs(stage):
    for path in COPIED_BUILD_INPUTS:
        source = ROOT / path
        target = stage / path
        if source.is_dir():
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copytree(source, target, symlinks=True, dirs_exist_ok=True)
        elif source.is_file():
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, target)

    for path in REFERENCED_BUILD_INPUTS:
        source = ROOT / path
        if source.exists() or path == DEV_CONFIG:
            target = stage / path
            target.parent.mkdir(parents=True, exist_ok=True)
            target.symlink_to(source, target_is_directory=source.is_dir())


def prepare_project(directory, ios_configuration=None):
    team_id = load_team_id(ROOT) if ios_configuration is not None else None
    stage = directory / "preparing"
    project = directory / "project"
    if stage.exists():
        shutil.rmtree(stage)
    stage.mkdir()
    try:
        copy_source(stage)
        configure_generated_launches(stage)
        changed = apply_app_id(stage)
        name_records = inject_app_names(stage)
        branded = (
            apply_brand_bundle(stage, name_records)
            if apply_brand_bundle is not None and BRAND_ASSETS_REL is not None and (stage / BRAND_ASSETS_REL).is_dir()
            else len(name_records)
        )
        if team_id is not None:
            apply_ios_signing(stage, team_id, ios_configuration)
        copy_build_inputs(stage)
        if project.exists():
            shutil.rmtree(project)
        stage.rename(project)
    finally:
        if stage.exists():
            shutil.rmtree(stage)
    return project, changed, branded


def main():
    parser = argparse.ArgumentParser(description="在隔离目录准备或构建使用 Pocket 应用标识的源码。")
    signing = parser.add_mutually_exclusive_group()
    signing.add_argument(
        "--ios-debug-signing", dest="ios_configuration", action="store_const", const="Debug",
        help="从本地配置注入 iOS 调试签名。",
    )
    signing.add_argument(
        "--ios-release-signing", dest="ios_configuration", action="store_const", const="Release",
        help="从本地配置注入 iOS 发布模式签名。",
    )
    parser.add_argument("command", nargs=argparse.REMAINDER, help="用 -- 传入现有构建命令，省略时输出准备好的目录。")
    args = parser.parse_args()
    command = args.command
    if command[:1] == ["--"]:
        command = command[1:]

    directory = ROOT / BUILD_DIRECTORY
    try:
        directory.mkdir(mode=0o700, exist_ok=True)
        if directory.is_symlink():
            raise ValueError("临时工程目录不能是符号链接")
        with (directory / ".lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            return prepare_and_run(directory, command, args.ios_configuration)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"准备 Pocket 构建目录失败，{error}", file=sys.stderr)
        return 1


def prepare_and_run(directory, command, ios_configuration):
    stage, changed, branded = prepare_project(directory, ios_configuration)

    print(
        f"已处理 {changed} 个应用标识文件（webcross-app-id.json），注入 {branded} 个名称、品牌与启动资源文件（webcross-brand.json）。",
        file=sys.stderr,
    )
    if not command:
        print(stage)
        return 0

    print(f"Pocket 构建目录 {stage}", file=sys.stderr, flush=True)
    try:
        return subprocess.run(command, cwd=stage).returncode
    except OSError as error:
        print(f"启动构建命令失败，{error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())

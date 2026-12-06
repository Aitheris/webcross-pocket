import errno
import json
import os
import plistlib
import pty
import select
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path


SCRIPT = Path(__file__).resolve().parents[1] / "build/build-pocket.sh"
ANDROID_COMMAND = (
    "安卓 build apk --release --flavor arm64 --target-platform android-arm64 "
    "--build-name 1.0.0 --build-number 10 --dart-define=DSH_APP_VERSION=1.0.0+10"
)
IOS_COMMAND = "iOS build ipa --release --build-name 1.0.0 --export-method app-store"
CONFIG = "--dart-define-from-file=tool/webcross/config/config_prod_cn.json"


class BuildPocketTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name)
        self.script = root / "app/tool/webcross/build" / SCRIPT.name
        self.script.parent.mkdir(parents=True)
        shutil.copy2(SCRIPT, self.script)
        release_assets = SCRIPT.with_name("release_assets.py")
        shutil.copy2(release_assets, self.script.with_name(release_assets.name))
        self.out = root / "app/out"
        self.apk = self.out / "releases/cn/android/1.0.0/webcross-pocket-1.0.0-cn.apk"
        self.ios_dir = self.out / "releases/cn/ios/1.0.0"
        self.bundle = self.ios_dir / "WebCross Pocket.app"
        self.ipa = self.ios_dir / "WebCross Pocket.ipa"
        self.archive = self.ios_dir / "WebCross Pocket.xcarchive"
        self.project = root / ".webcross-build/release/project"
        (self.project / "app").mkdir(parents=True)
        (self.project / "tooling/ios").mkdir(parents=True)
        build_tools = self.project / "app/tool/webcross/build"
        build_tools.mkdir(parents=True)
        shutil.copy2(release_assets, build_tools)
        config = self.project / "app/tool/webcross/config"
        config.mkdir(parents=True)
        for name in ("config_prod_cn.json", "config_prod_global.json"):
            shutil.copy2(SCRIPT.parents[1] / "config" / name, config)
        self.pubspec = self.project / "app/pubspec.yaml"
        release = self.project / "app/tool/webcross/release"
        release.mkdir()
        shutil.copy2(SCRIPT.parents[1] / "release/release-manifest.mjs", release)
        sdk = self.project / "sdk/build-tools/36.0.0"
        sdk.mkdir(parents=True)
        (sdk / "aapt").write_text(
            """#!/bin/sh
echo "package: name='cn.webcrossai.mobile' versionCode='10' versionName='1.0.0'"
echo "native-code: 'arm64-v8a'"
"""
        )
        (sdk / "apksigner").write_text(
            "#!/bin/sh\necho 'Signer #1 certificate SHA-256 digest: " + "a" * 64 + "'\n"
        )
        for tool in sdk.iterdir():
            tool.chmod(0o755)
        self.pubspec.write_text("version: 1.0.0+1\nflutter:\n  assets:\n" + "".join(
            f"    - assets/skills/{name}/\n"
            for name in ("pet-theme", "dsh-go-ui", "dsh-go-plugin", "dsh-go-support", "dsh-go-visual",
                         "dsh-go-guide", "dsh-go-guide-extra")
        ))
        self.entry = self.project / "runtime/agent-host/bin/dsh-go-agents.js"
        self.entry.parent.mkdir(parents=True)
        self.entry.write_bytes(b"#!/usr/bin/env node\nconsole.log('ok');\n")
        self.entry.chmod(0o755)
        self.xcode_project = self.project / "app/ios/Runner.xcodeproj/project.pbxproj"
        self.xcode_project.parent.mkdir(parents=True)
        self.xcode_project.write_bytes(plistlib.dumps({
            "rootObject": "project",
            "objects": {
                "project": {"targets": ["runner"]},
                "runner": {"name": "Runner", "buildPhases": ["engine", "flutter"]},
                "engine": {"name": "Embed DSH Engine"},
                "flutter": {"name": "Run Script"},
            },
        }))
        self.calls = self.project / "calls"
        self.script.with_name("with-app-id.py").write_text(
            "import subprocess, sys\n"
            "from pathlib import Path\n"
            "project = Path(__file__).resolve().parents[4] / '.webcross-build/release/project'\n"
            "separator = sys.argv.index('--')\n"
            "with (project / 'calls').open('a') as log:\n"
            "    print(' '.join(['prepare', *sys.argv[1:separator]]), file=log)\n"
            "sys.exit(subprocess.call(sys.argv[separator + 1:], cwd=project))\n"
        )
        (self.project / "tooling/build_number.py").write_text("print(10)\n")
        self.jni = self.project / "tooling/check_apk_jni.py"
        self.jni.write_text("import sys, zipfile\nassert zipfile.is_zipfile(sys.argv[1])\n")
        self.android = self.project / "tooling/android.sh"
        self.android.write_text(
            'printf "安卓 %s\\n" "$*" >> calls\n'
            'mkdir -p app/build/app/outputs/flutter-apk\n'
            'python3 - <<\'PY\'\n'
            'from pathlib import Path\n'
            'from zipfile import ZipFile\n'
            'assets = Path("app/android/app/src/main/assets")\n'
            'with ZipFile("app/build/app/outputs/flutter-apk/app-arm64-release.apk", "w") as apk:\n'
            '    apk.write("app/pubspec.yaml")\n'
            '    for asset in assets.rglob("*"):\n'
            '        if asset.is_file():\n'
            '            apk.write(asset, Path("assets") / asset.relative_to(assets))\n'
            'PY\n'
        )
        flutter = self.project / "tooling/ios/flutter"
        flutter.write_text(
            '#!/bin/sh\n'
            'if [ "$2" = apk ]; then cd .. && exec bash -e tooling/android.sh "$@"; fi\n'
            'exec bash ../tooling/ios/ipa.sh "$@"\n'
        )
        flutter.chmod(0o755)
        self.ios = flutter.with_name("ipa.sh")
        self.ios.write_text(
            'printf "iOS %s\\n" "$*" >> ../calls\n'
            'mkdir -p build/ios/archive/Runner.xcarchive/Products/Applications/Runner.app build/ios/ipa\n'
            'touch build/ios/archive/Runner.xcarchive/Products/Applications/Runner.app/Runner\n'
            f'{shlex.quote(sys.executable)} - <<\'PY\'\n'
            'from zipfile import ZipFile\n'
            'import os, plistlib\n'
            'assets = "Payload/Runner.app/Frameworks/App.framework/flutter_assets/"\n'
            'with ZipFile("build/ios/ipa/Runner.ipa", "w") as archive:\n'
            '    archive.writestr("Payload/Runner.app/Info.plist", plistlib.dumps({'
            '"CFBundleIdentifier": "cn.webcrossai.mobile", "CFBundleShortVersionString": "1.0.0", '
            '"CFBundleVersion": os.environ.get("POCKET_IOS_BUILD_NUMBER", "3")}))\n'
            '    for asset in ("assets/skills/dsh-go-guide/manifest.json", '
            '"assets/webcross/guide/zh-overview.md", "packages/dsh_agent_host/package.json"):\n'
            '        archive.writestr(assets + asset, "{}")\n'
            '    archive.write("../runtime/agent-host/bin/dsh-go-agents.js", '
            'assets + "packages/dsh_agent_host/bin/dsh-go-agents.js")\n'
            'PY\n'
        )

        self.ios.chmod(0o755)

    def test_ios_accepts_an_explicit_build_number(self):
        self.assertEqual(self.run_menu(b"\x1b[B\r", ios_build_number="17"), 0)
        options = plistlib.loads((self.project / "app/ios/PocketExport.plist").read_bytes())
        self.assertFalse(options["manageAppVersionAndBuildNumber"])
        command = (
            "iOS build ipa --release --build-name 1.0.0 "
            "--export-options-plist=ios/PocketExport.plist --build-number=17"
        )
        self.assertEqual(
            self.calls.read_text().splitlines(),
            ["prepare --release --ios-release-signing", self.build_call("ios", command)],
        )

    def test_explicit_version_overrides_upstream_version_on_both_platforms(self):
        self.pubspec.write_text(self.pubspec.read_text().replace("1.0.0+1", "9.8.7+1"))
        self.assertEqual(
            self.run_menu(b"\x1b[B\x1b[B\r", args=("1.0.0", "--region", "cn")), 0
        )
        self.assertEqual(
            self.calls.read_text().splitlines(),
            [
                "prepare --release --ios-release-signing",
                self.build_call("android", ANDROID_COMMAND),
                self.build_call("ios", IOS_COMMAND),
            ],
        )
        self.assertTrue(self.apk.is_file())
        self.assertTrue(self.ipa.is_file())
        self.assertIn("version: 9.8.7+1", self.pubspec.read_text())

    def test_invalid_version_is_rejected_before_preparation(self):
        result = subprocess.run([str(self.script), "1.0.0+2"], capture_output=True, text=True)
        self.assertEqual(result.returncode, 2)
        self.assertIn("Pocket 版本号必须是三段数字", result.stderr)
        self.assertFalse(self.calls.exists())

    def test_ios_rejects_renumbered_export(self):
        self.ios.write_text(self.ios.read_text().replace('os.environ.get("POCKET_IOS_BUILD_NUMBER", "3")', '"99"'))
        self.assertEqual(self.run_menu(b"\x1b[B\r", ios_build_number="17"), 1)
        self.assertFalse(self.ipa.exists())

    def test_ios_refuses_invalid_build_number_before_preparation(self):
        self.assertEqual(self.run_menu(b"\x1b[B\r", ios_build_number="invalid"), 2)
        self.assertFalse(self.calls.exists())

    def test_ios_without_ipa_preserves_previous_products(self):
        self.bundle.mkdir(parents=True)
        self.archive.mkdir()
        self.ipa.write_text("旧 IPA")
        (self.bundle / "old").touch()
        (self.archive / "old").touch()
        self.ios.write_text('mkdir -p build/ios/archive/Runner.xcarchive/Products/Applications/Runner.app\n')

        self.assertEqual(self.run_menu(b"\x1b[B\r"), 1)
        self.assertEqual(self.ipa.read_text(), "旧 IPA")
        self.assertTrue((self.bundle / "old").is_file())
        self.assertTrue((self.archive / "old").is_file())
        pending = self.ios_dir / "WebCross Pocket-pending.xcarchive"
        self.assertTrue((pending / "Products/Applications/Runner.app").is_dir())

    def run_menu(self, keys, *, ios_build_number=None, region_keys=b"\r", args=(), path_prefix=()):
        has_region_arg = any(arg == "--region" or arg.startswith("--region=") for arg in args)
        pid, terminal = pty.fork()
        if pid == 0:
            os.environ["PATH"] = os.pathsep.join([*map(str, path_prefix), str(self.ios.parent), os.environ["PATH"]])
            os.environ["ANDROID_HOME"] = str(self.project / "sdk")
            os.environ.pop("POCKET_IOS_BUILD_NUMBER", None)
            if ios_build_number is not None:
                os.environ["POCKET_IOS_BUILD_NUMBER"] = ios_build_number
            os.execv(self.script, [str(self.script), *args])

        def read_terminal():
            self.assertTrue(select.select([terminal], [], [], 5)[0], "终端菜单响应超时")
            try:
                return os.read(terminal, 4096)
            except OSError as error:
                if error.errno != errno.EIO:
                    raise
                return b""

        try:
            prompt = b""
            while "回车确认".encode() not in prompt:
                chunk = read_terminal()
                self.assertTrue(chunk, prompt)
                prompt += chunk
            os.write(terminal, keys)
            if b"\x03" not in keys and not has_region_arg:
                region_prompt = prompt.split("请选择构建平台".encode(), 1)[-1]
                marker = "请选择发布地区".encode()
                while marker not in region_prompt:
                    chunk = read_terminal()
                    self.assertTrue(chunk, region_prompt)
                    region_prompt += chunk
                tail = region_prompt[region_prompt.find(marker):]
                while "回车确认".encode() not in tail:
                    chunk = read_terminal()
                    self.assertTrue(chunk, tail)
                    tail += chunk
                os.write(terminal, region_keys)
            while read_terminal():
                pass
        except BaseException:
            os.kill(pid, signal.SIGKILL)
            raise
        finally:
            os.close(terminal)
            _, status = os.waitpid(pid, 0)
        return os.waitstatus_to_exitcode(status)

    def build_call(self, platform, command, config=CONFIG):
        symbols_dir, = (self.out / "symbols").glob(f"{platform}.*")
        self.assertTrue(symbols_dir.is_dir())
        if platform == "ios":
            build = command.split("--build-number=")[1] if "--build-number=" in command else "1"
            command += f" --dart-define=DSH_APP_VERSION=1.0.0+{build}"
        return f"{command} {config} --obfuscate --split-debug-info={symbols_dir}"

    def test_global_ios_preserves_cn_ipa(self):
        self.ios_dir.mkdir(parents=True)
        self.ipa.write_text("国内")
        self.assertEqual(self.run_menu(b"\x1b[B\r", args=("--region", "global")), 0)
        self.assertEqual(self.ipa.read_text(), "国内")
        self.assertTrue(zipfile.is_zipfile(self.out / "releases/global/ios/1.0.0/WebCross Pocket.ipa"))
        self.assertIn("config_prod_global.json", self.calls.read_text())

    def test_dev_build_uses_local_config_and_existing_archive_paths(self):
        config = self.script.parent.parent / "config/config_dev.json"
        config.parent.mkdir()
        config.write_text("{}")
        (self.project / "app/tool/webcross/config/config_dev.json").symlink_to(config)
        self.assertEqual(self.run_menu(b"\x1b[B\x1b[B\r", args=("--dev", "--region", "cn")), 0)
        dev_config = "--dart-define-from-file=tool/webcross/config/config_dev.json"
        self.assertEqual(
            self.calls.read_text().splitlines(),
            [
                "prepare --release --ios-release-signing",
                self.build_call("android", ANDROID_COMMAND, config=dev_config),
                self.build_call("ios", IOS_COMMAND, config=dev_config),
            ],
        )
        self.assertTrue(zipfile.is_zipfile(self.apk))
        self.assertTrue(zipfile.is_zipfile(self.ipa))

    def test_dev_build_requires_local_config(self):
        result = subprocess.run([str(self.script), "--dev"], capture_output=True, text=True)
        self.assertEqual(result.returncode, 2)
        self.assertIn("缺少 config_dev.json", result.stderr)
        self.assertFalse(self.calls.exists())

    def test_regional_build_loads_matching_account_address(self):
        for region, origin in (
            ("cn", "https://account.webcrossai.cn"),
            ("global", "https://account.webcross.ai"),
        ):
            with self.subTest(region=region):
                self.calls.unlink(missing_ok=True)
                self.assertEqual(self.run_menu(b"\r", args=("--region", region)), 0)
                config_path = self.calls.read_text().split("--dart-define-from-file=")[1].split()[0]
                config = json.loads((self.project / "app" / config_path).read_text())
                self.assertEqual(config["WEBCROSS_DISTRIBUTION"], region)
                self.assertEqual(config["WEBCROSS_ACCOUNT_URL"], origin)

    def test_interactive_global_region_selects_global_config(self):
        self.assertEqual(self.run_menu(b"\r", region_keys=b"\x1b[B\r"), 0)
        self.assertEqual(
            self.calls.read_text().splitlines(),
            [
                "prepare --release",
                self.build_call(
                    "android",
                    ANDROID_COMMAND,
                    config="--dart-define-from-file=tool/webcross/config/config_prod_global.json",
                ),
            ],
        )

    def test_region_cli_flags_skip_region_prompt(self):
        for args in (("--region", "global"), ("--region=global",)):
            self.calls.unlink(missing_ok=True)
            shutil.rmtree(self.out / "symbols", ignore_errors=True)
            self.assertEqual(self.run_menu(b"\r", args=args), 0)
            self.assertEqual(
                self.calls.read_text().splitlines(),
                [
                    "prepare --release",
                    self.build_call(
                        "android",
                        ANDROID_COMMAND,
                        config="--dart-define-from-file=tool/webcross/config/config_prod_global.json",
                    ),
                ],
            )
        self.calls.unlink(missing_ok=True)
        shutil.rmtree(self.out / "symbols", ignore_errors=True)
        self.assertEqual(self.run_menu(b"\r", args=("--region", "cn")), 0)
        self.assertEqual(
            self.calls.read_text().splitlines(),
            ["prepare --release", self.build_call("android", ANDROID_COMMAND)],
        )

    def test_invalid_region_or_unknown_flag_fails_before_menus(self):
        for args in (("--region", "eu"), ("--region=",), ("--region",), ("--unknown",)):
            result = subprocess.run([str(self.script), *args], capture_output=True, text=True)
            self.assertEqual(result.returncode, 2)
            self.assertFalse(self.calls.exists())

    def test_control_c_cancels_during_region_prompt(self):
        self.assertEqual(self.run_menu(b"\r", region_keys=b"\x03"), -signal.SIGINT)
        self.assertFalse(self.calls.exists())

    def test_enter_builds_android_by_default(self):
        self.assertEqual(self.run_menu(b"\r"), 0)
        self.assertEqual(self.calls.read_text().splitlines(), ["prepare --release", self.build_call("android", ANDROID_COMMAND)])
        self.assertTrue(zipfile.is_zipfile(self.apk))
        self.assertFalse(self.bundle.exists())

    def test_android_rejects_wrong_build_number_before_export(self):
        (self.project / "tooling/build_number.py").write_text("print(11)\n")
        self.assertNotEqual(self.run_menu(b"\r"), 0)
        self.assertFalse(self.apk.exists())

    def test_android_excludes_speech_models_and_licenses(self):
        assets = self.project / "app/android/app/src/main/assets"
        speech = assets / "speech"
        speech.mkdir(parents=True)
        for name in (
            "silero_vad.onnx", "silero-LICENSE.txt",
            "smart-turn-v3.2-cpu.onnx", "smart-turn-LICENSE.txt",
        ):
            (speech / name).touch()
        (assets / "retained.txt").touch()

        self.assertEqual(self.run_menu(b"\r"), 0)
        with zipfile.ZipFile(self.apk) as archive:
            self.assertIn("assets/retained.txt", archive.namelist())
            self.assertFalse(any(path.startswith("assets/speech/") for path in archive.namelist()))

    def test_android_jni_failure_stops_export(self):
        self.jni.write_text("raise SystemExit(7)\n")
        self.assertEqual(self.run_menu(b"\r"), 7)
        self.assertFalse(self.apk.exists())

    def test_android_rejects_local_runtime(self):
        with self.android.open("a") as script:
            script.write("""python3 - <<'PYTHON'
import zipfile
with zipfile.ZipFile("app/build/app/outputs/flutter-apk/app-arm64-release.apk", "a") as apk:
    apk.writestr("assets/runtime/rootfs-arm64-v8a.tar.xz", b"runtime")
PYTHON
""")
        self.assertNotEqual(self.run_menu(b"\r"), 0)
        self.assertFalse(self.apk.exists())

    def test_android_uses_a_working_python_when_the_first_cannot_load_ssl(self):
        broken = self.project / "broken-python"
        broken.mkdir()
        shim = broken / "python3"
        shim.write_text("#!/bin/sh\nexit 1\n")
        shim.chmod(0o755)
        working = self.project / "working-python"
        working.mkdir()
        fallback = working / "python3"
        fallback.write_text(
            "#!/bin/sh\n"
            'if [ "$1" = "-I" ]; then exit 0; fi\n'
            f'exec {shlex.quote(sys.executable)} "$@"\n'
        )
        fallback.chmod(0o755)
        with self.android.open("a") as script:
            script.write('command -v python3 >> calls\n')

        self.assertEqual(self.run_menu(b"\r", path_prefix=(broken, working)), 0)
        self.assertEqual(self.calls.read_text().splitlines()[-1], str(working / "python3"))
        self.assertTrue(zipfile.is_zipfile(self.apk))

    def test_down_builds_ios(self):
        self.assertEqual(self.run_menu(b"\x1b[B\r"), 0)
        self.assertEqual(
            self.calls.read_text().splitlines(),
            ["prepare --release --ios-release-signing", self.build_call("ios", IOS_COMMAND)],
        )
        self.assertTrue((self.bundle / "Runner").is_file())
        self.assertTrue(zipfile.is_zipfile(self.ipa))
        self.assertTrue((self.archive / "Products/Applications/Runner.app/Runner").is_file())
        self.assertFalse(self.apk.exists())
        self.assertEqual(self.pubspec.read_text().splitlines()[3:], ["    - assets/skills/dsh-go-guide/"])
        self.assertEqual(self.entry.read_bytes(), b"\nconsole.log('ok');\n")
        self.assertFalse(self.entry.stat().st_mode & 0o111)
        project = plistlib.loads(self.xcode_project.read_bytes())
        self.assertEqual(project["objects"]["runner"]["buildPhases"], ["flutter"])

    def test_ios_refuses_excluded_assets_before_replacing_previous_ipa(self):
        self.assert_rejected_asset("Payload/Runner.app/dsh-runtime/runtime.zip")

    def test_ios_rejects_new_skill_in_ipa(self):
        self.assert_rejected_asset(
            "Payload/Runner.app/Frameworks/App.framework/flutter_assets/assets/skills/dsh-go-guide-extra/SKILL.md"
        )

    def assert_rejected_asset(self, asset):
        self.ios_dir.mkdir(parents=True)
        self.ipa.write_text("旧 IPA")
        with self.ios.open("a") as script:
            script.write(
                f'{shlex.quote(sys.executable)} - <<\'PY\'\n'
                'from zipfile import ZipFile\n'
                'with ZipFile("build/ios/ipa/Runner.ipa", "a") as archive:\n'
                f'    archive.writestr({asset!r}, "unexpected")\n'
                'PY\n'
            )
        self.assertEqual(self.run_menu(b"\x1b[B\r"), 1)
        self.assertEqual(self.ipa.read_text(), "旧 IPA")

    def test_other_keys_do_not_change_the_selection(self):
        self.assertEqual(self.run_menu(b"q\x1b[C\r"), 0)
        self.assertEqual(self.calls.read_text().splitlines(), ["prepare --release", self.build_call("android", ANDROID_COMMAND)])

    def test_up_builds_both_in_one_project(self):
        self.bundle.mkdir(parents=True)
        (self.bundle / "old").touch()
        self.archive.mkdir()
        (self.archive / "old").touch()
        self.ipa.write_text("旧 IPA")
        self.apk.parent.mkdir(parents=True)
        self.apk.write_text("旧产物")
        with self.android.open("a") as script:
            script.write(
                '! grep -q "assets/skills/pet-theme/" app/pubspec.yaml && '
                'test -x runtime/agent-host/bin/dsh-go-agents.js\n'
            )
        self.assertEqual(self.run_menu(b"\x1b[A\r"), 0)
        self.assertEqual(
            self.calls.read_text().splitlines(),
            [
                "prepare --release --ios-release-signing",
                self.build_call("android", ANDROID_COMMAND),
                self.build_call("ios", IOS_COMMAND),
            ],
        )
        self.assertTrue(zipfile.is_zipfile(self.apk))
        self.assertTrue((self.bundle / "Runner").is_file())
        self.assertFalse((self.bundle / "old").exists())
        self.assertTrue(zipfile.is_zipfile(self.ipa))
        self.assertTrue(self.archive.is_dir())
        self.assertFalse((self.archive / "old").exists())
        self.assertFalse((self.project / "app/build/app/outputs/flutter-apk/app-arm64-release.apk").exists())

    def test_ios_failure_preserves_previous_export_and_new_apk(self):
        self.bundle.mkdir(parents=True)
        (self.bundle / "old").touch()
        self.ios.write_text("exit 8\n")
        self.assertEqual(self.run_menu(b"\x1b[A\r"), 8)
        self.assertTrue(zipfile.is_zipfile(self.apk))
        self.assertTrue((self.bundle / "old").is_file())

    def test_rebuild_preserves_previous_symbols(self):
        self.assertEqual(self.run_menu(b"\r"), 0)
        previous, = (self.out / "symbols").glob("android.*")
        symbols = previous / "app.android-arm64.symbols"
        symbols.write_text("旧符号")

        self.assertEqual(self.run_menu(b"\r"), 0)
        self.assertEqual(len(list((self.out / "symbols").glob("android.*"))), 2)
        self.assertEqual(symbols.read_text(), "旧符号")

    def test_failure_stops_before_ios(self):
        self.android.write_text("exit 7\n")
        self.assertEqual(self.run_menu(b"\x1b[B\x1b[B\r"), 7)
        self.assertEqual(self.calls.read_text().splitlines(), ["prepare --release --ios-release-signing"])

    def test_control_c_cancels_before_preparation(self):
        self.assertEqual(self.run_menu(b"\x03"), -signal.SIGINT)
        self.assertFalse(self.calls.exists())

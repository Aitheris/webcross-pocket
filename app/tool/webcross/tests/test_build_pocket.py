import errno
import os
import pty
import select
import shutil
import signal
import tempfile
import unittest
from pathlib import Path


SCRIPT = Path(__file__).resolve().parents[1] / "build/build-pocket.sh"
CONFIG = "--dart-define-from-file=tool/webcross/config/config_prod.json"


class BuildPocketTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name)
        self.script = root / "app/tool/webcross/build" / SCRIPT.name
        self.script.parent.mkdir(parents=True)
        shutil.copy2(SCRIPT, self.script)
        self.out = root / "app/out"
        self.apk = self.out / "WebCross Pocket.apk"
        self.bundle = self.out / "WebCross Pocket.app"
        self.project = root / ".webcross-build/project"
        (self.project / "app").mkdir(parents=True)
        (self.project / "tooling/ios").mkdir(parents=True)
        self.calls = self.project / "calls"
        self.script.with_name("with-app-id.py").write_text(
            "import subprocess, sys\n"
            "from pathlib import Path\n"
            "project = Path(__file__).resolve().parents[4] / '.webcross-build/project'\n"
            "separator = sys.argv.index('--')\n"
            "with (project / 'calls').open('a') as log:\n"
            "    print(' '.join(['prepare', *sys.argv[1:separator]]), file=log)\n"
            "sys.exit(subprocess.call(sys.argv[separator + 1:], cwd=project))\n"
        )
        self.android = self.project / "tooling/build-apk.sh"
        self.android.write_text(
            'printf "安卓 %s\\n" "$*" >> calls\n'
            'mkdir -p app/build/app/outputs/flutter-apk\n'
            'printf "APK" > app/build/app/outputs/flutter-apk/app-arm64-release.apk\n'
        )
        self.ios = self.project / "tooling/ios/build.sh"
        self.ios.write_text(
            'printf "iOS %s\\n" "$*" >> ../calls\n'
            'mkdir -p build/ios/iphoneos/Runner.app\n'
            'touch build/ios/iphoneos/Runner.app/Runner\n'
        )

    def run_menu(self, keys):
        pid, terminal = pty.fork()
        if pid == 0:
            os.execv(self.script, [str(self.script)])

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
            while read_terminal():
                pass
        except BaseException:
            os.kill(pid, signal.SIGKILL)
            raise
        finally:
            os.close(terminal)
            _, status = os.waitpid(pid, 0)
        return os.waitstatus_to_exitcode(status)

    def build_call(self, platform, command):
        symbols_dir, = (self.out / "symbols").glob(f"{platform}.*")
        self.assertTrue(symbols_dir.is_dir())
        return f"{command} {CONFIG} --obfuscate --split-debug-info={symbols_dir}"

    def test_enter_builds_android_by_default(self):
        self.assertEqual(self.run_menu(b"\r"), 0)
        self.assertEqual(self.calls.read_text().splitlines(), ["prepare", self.build_call("android", "安卓 --no-companion --no-star --")])
        self.assertEqual(self.apk.read_text(), "APK")
        self.assertFalse(self.bundle.exists())

    def test_down_builds_ios(self):
        self.assertEqual(self.run_menu(b"\x1b[B\r"), 0)
        self.assertEqual(
            self.calls.read_text().splitlines(),
            ["prepare --ios-release-signing", self.build_call("ios", "iOS --release")],
        )
        self.assertTrue((self.bundle / "Runner").is_file())
        self.assertFalse(self.apk.exists())

    def test_other_keys_do_not_change_the_selection(self):
        self.assertEqual(self.run_menu(b"q\x1b[C\r"), 0)
        self.assertEqual(self.calls.read_text().splitlines(), ["prepare", self.build_call("android", "安卓 --no-companion --no-star --")])

    def test_up_builds_both_in_one_project(self):
        self.bundle.mkdir(parents=True)
        (self.bundle / "old").touch()
        self.apk.write_text("旧产物")
        self.assertEqual(self.run_menu(b"\x1b[A\r"), 0)
        self.assertEqual(
            self.calls.read_text().splitlines(),
            [
                "prepare --ios-release-signing",
                self.build_call("android", "安卓 --no-companion --no-star --"),
                self.build_call("ios", "iOS --release"),
            ],
        )
        self.assertEqual(self.apk.read_text(), "APK")
        self.assertTrue((self.bundle / "Runner").is_file())
        self.assertFalse((self.bundle / "old").exists())
        self.assertFalse((self.project / "app/build/ios/iphoneos/Runner.app").exists())
        self.assertFalse((self.project / "app/build/app/outputs/flutter-apk/app-arm64-release.apk").exists())

    def test_ios_failure_preserves_previous_export_and_new_apk(self):
        self.bundle.mkdir(parents=True)
        (self.bundle / "old").touch()
        self.ios.write_text("exit 8\n")
        self.assertEqual(self.run_menu(b"\x1b[A\r"), 8)
        self.assertEqual(self.apk.read_text(), "APK")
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
        self.assertEqual(self.calls.read_text().splitlines(), ["prepare --ios-release-signing"])

    def test_control_c_cancels_before_preparation(self):
        self.assertEqual(self.run_menu(b"\x03"), -signal.SIGINT)
        self.assertFalse(self.calls.exists())

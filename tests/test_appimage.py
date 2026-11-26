"""AppImage packaging must stage a valid AppDir from the standalone build."""

import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from shutil import copy2


class AppImageTests(unittest.TestCase):
    def make_checkout(self, root):
        project = Path(__file__).resolve().parent.parent
        checkout = root / "source tree"
        (checkout / "tools").mkdir(parents=True)
        (checkout / "assets").mkdir()
        copy2(project / "assets/faint.svg", checkout / "assets/faint.svg")
        copy2(project / "assets/faint-mime.xml", checkout / "assets/faint-mime.xml")
        copy2(project / "tools/make_appimage.sh", checkout / "tools/make_appimage.sh")
        (checkout / "pyproject.toml").write_text(
            '[project]\nname = "faint-paint"\nversion = "9.9.9"\n', encoding="utf-8"
        )
        stub_dist = checkout / "dist/run_faint.dist"
        stub_dist.mkdir(parents=True)
        binary = stub_dist / "faint"
        binary.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        binary.chmod(0o755)
        return checkout

    def stub_tool(self, root):
        commands = root / "commands"
        commands.mkdir()
        stub = commands / "appimagetool"
        stub.write_text(
            '#!/bin/sh\nprintf "%s\\n" "$@" > "$STUB_LOG"\n: > "$3"\nexit 0\n', encoding="utf-8"
        )
        stub.chmod(0o755)
        return stub

    def environment(self, root, stub):
        return {
            **os.environ,
            "APPIMAGETOOL": str(stub),
            "STUB_LOG": str(root / "stub.log"),
        }

    def test_appdir_layout_and_tool_invocation(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            checkout = self.make_checkout(root)
            stub = self.stub_tool(root)
            subprocess.run(
                ["bash", str(checkout / "tools/make_appimage.sh")],
                env=self.environment(root, stub),
                check=True,
                capture_output=True,
            )
            appdir = checkout / "dist/faint.AppDir"
            self.assertTrue((appdir / "usr/lib/faint/faint").is_file())
            self.assertTrue(os.access(appdir / "AppRun", os.X_OK))
            self.assertIn(
                "usr/lib/faint/faint", (appdir / "AppRun").read_text(encoding="utf-8")
            )
            # appimagetool only finds *.desktop at the AppDir root, so the
            # usr/share/applications entry is a symlink for desktop integration.
            desktop = (appdir / "io.github.faint.desktop").read_text(encoding="utf-8")
            self.assertIn("Exec=AppRun %F", desktop)
            self.assertIn("Icon=io.github.faint", desktop)
            self.assertIn("X-AppImage-Version=9.9.9", desktop)
            self.assertIn("application/x-faint", desktop)
            self.assertEqual(
                os.readlink(
                    appdir / "usr/share/applications/io.github.faint.desktop"
                ),
                "../../../io.github.faint.desktop",
            )
            icon = appdir / "usr/share/icons/hicolor/scalable/apps/io.github.faint.svg"
            self.assertEqual(
                icon.read_bytes(), (checkout / "assets/faint.svg").read_bytes()
            )
            self.assertTrue((appdir / ".DirIcon").is_symlink())
            self.assertIn(
                os.readlink(appdir / ".DirIcon"),
                {"io.github.faint.png", "io.github.faint.svg"},
            )
            self.assertTrue(
                (appdir / "usr/share/mime/packages/io.github.faint.xml").is_file()
            )
            expected_output = f"Faint-9.9.9-{os.uname().machine}.AppImage"
            self.assertTrue((checkout / "dist" / expected_output).is_file())
            args = (root / "stub.log").read_text(encoding="utf-8").splitlines()
            self.assertEqual(args[0], "--no-appstream")
            self.assertEqual(Path(args[1]).name, "faint.AppDir")
            self.assertEqual(Path(args[2]).name, expected_output)

    def test_rerun_replaces_previous_appdir(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            checkout = self.make_checkout(root)
            stub = self.stub_tool(root)
            stale = checkout / "dist/faint.AppDir/usr/lib"
            stale.mkdir(parents=True)
            (stale / "stale").write_text("stale", encoding="utf-8")
            subprocess.run(
                ["bash", str(checkout / "tools/make_appimage.sh")],
                env=self.environment(root, stub),
                check=True,
                capture_output=True,
            )
            self.assertFalse((stale / "stale").exists())
            self.assertTrue((stale / "faint" / "faint").is_file())

    def test_missing_build_fails_with_hint(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            checkout = self.make_checkout(root)
            (checkout / "dist/run_faint.dist/faint").unlink()
            stub = self.stub_tool(root)
            result = subprocess.run(
                ["bash", str(checkout / "tools/make_appimage.sh")],
                env=self.environment(root, stub),
                capture_output=True,
                text=True,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("./build.sh standalone", result.stderr)


if __name__ == "__main__":
    unittest.main()

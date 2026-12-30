"""Tests the installer on a fake game folder; the real game is never touched."""
import io
import tempfile
import unittest
import zipfile
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

import pad

CERTIFICATE = pad.certificate.create()  # slow, so shared by all tests


def snapshot(folder):
    return {p.relative_to(folder).as_posix(): p.read_bytes() for p in folder.rglob("*") if p.is_file()}


class InstallerTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        base = Path(tmp.name)
        self.game, self.config = base / "game", base / "config"
        self.bin = self.game / "Tiger" / "Binaries" / "Win64"
        self.bin.mkdir(parents=True)
        (self.bin / pad.EXE).write_bytes(b"exe")
        (self.bin / "cacert.pem").write_bytes(b"original list\n")
        (base / "data").mkdir()
        for name, text in zip(("local_cert.pem", "local_key.pem"), CERTIFICATE):
            (base / "data" / name).write_text(text)
        fake = base / "ue4ss.zip"
        with zipfile.ZipFile(fake, "w") as z:
            z.writestr("dwmapi.dll", b"dll")
            z.writestr("ue4ss/UE4SS.dll", b"dll")
            z.writestr("ue4ss/Mods/mods.txt", "Keybinds : 1\n")
        for name, value in (("BACKUP", base / "backup"), ("DATA", base / "data"), ("ue4ss_zip", lambda: fake),
                            ("game_running", lambda: False)):
            patch = mock.patch.object(pad, name, value)
            patch.start()
            self.addCleanup(patch.stop)

    def run_quiet(self, command, *args):
        with redirect_stdout(io.StringIO()):
            command(*args)

    def test_install_and_undo_from_scratch(self):
        before = snapshot(self.game)
        self.run_quiet(pad.install, self.game, self.config)
        self.assertEqual((self.bin / "ue4ss/Mods/mods.txt").read_text(), pad.MODS_TXT)
        self.assertTrue((self.bin / "ue4ss/Mods/PragueAfterDark/Scripts/main.lua").exists())
        self.assertIn('BaseUrlLive="http://127.0.0.1:8080"', (self.config / "Online.ini").read_text())
        trusted = (self.bin / "cacert.pem").read_text()
        self.assertTrue(trusted.startswith("original list"))
        self.assertIn((pad.DATA / "local_cert.pem").read_text(), trusted)
        self.assertNotIn("PRIVATE KEY", trusted)
        script = self.bin / "ue4ss/Mods/PragueAfterDark/Scripts/main.lua"
        script.write_text("old")
        pad.update_mod(self.bin)
        self.assertNotEqual(script.read_text(encoding="utf-8"), "old")
        (self.bin / "ue4ss/UE4SS.log").write_text("log")
        self.run_quiet(pad.uninstall)
        self.assertEqual(snapshot(self.game), before)
        self.assertEqual(snapshot(self.config), {})
        self.assertFalse(pad.BACKUP.exists())

    def test_existing_files_and_settings_come_back(self):
        (self.bin / "steam_appid.txt").write_bytes(b"1")
        self.config.mkdir()
        engine = ("[Core.System]\r\nPaths=../Content\r\n\r\n[OnlineSubsystemSharkmob.OnlineIdentity]\r\n"
                  "INTLProductionUrl=\"https://old\"\r\nLogEnabled=true\r\n")
        (self.config / "Engine.ini").write_bytes(engine.encode("utf-16"))
        before = snapshot(self.game), snapshot(self.config)
        self.run_quiet(pad.install, self.game, self.config)
        text = (self.config / "Engine.ini").read_bytes().decode("utf-16")
        self.assertNotIn("https://old", text)
        self.assertIn("LogEnabled=true", text)
        self.run_quiet(pad.uninstall)
        self.assertEqual(snapshot(self.game), before[0])
        self.assertEqual((self.config / "Engine.ini").read_bytes().decode("utf-16").split(), engine.split())

    def test_changes_made_by_the_game_survive_undo(self):
        self.run_quiet(pad.install, self.game, self.config)
        path = self.config / "Engine.ini"
        path.write_bytes(path.read_bytes() + b"\r\n[Core.System]\r\nPaths=x\r\n")
        self.run_quiet(pad.uninstall)
        self.assertEqual(path.read_text().split(), ["[Core.System]", "Paths=x"])

    def test_failed_install_is_undone(self):
        before = snapshot(self.game)
        with mock.patch.object(pad, "write_ini", side_effect=PermissionError("denied")):
            with self.assertRaises(pad.Problem):
                self.run_quiet(pad.install, self.game, self.config)
        self.assertEqual(snapshot(self.game), before)
        self.assertIsNone(pad.load_state())

    def test_refusals(self):
        with self.assertRaises(pad.Problem):
            pad.uninstall()
        with mock.patch.object(pad, "game_running", lambda: True), self.assertRaises(pad.Problem):
            pad.install(self.game, self.config)
        (self.bin / "dwmapi.dll").write_bytes(b"other")
        with self.assertRaises(pad.Problem):
            pad.install(self.game, self.config)
        self.assertEqual((self.bin / "dwmapi.dll").read_bytes(), b"other")


if __name__ == "__main__":
    unittest.main()

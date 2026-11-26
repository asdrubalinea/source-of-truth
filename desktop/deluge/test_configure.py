import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from configure import update


def read(path):
    text = path.read_text()
    header, end = json.JSONDecoder().raw_decode(text)
    return header, json.loads(text[end:])


class ConfigureTest(unittest.TestCase):
    def test_thin_client_preserves_existing_downloads_and_settings(self):
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            core = {"download_location": "/data/downloads", "enabled_plugins": ["Label"]}
            remote = ["remote", "seedbox.example", 58846, "user", "password"]
            update(directory / "core.conf", lambda settings: settings.update(core))
            update(directory / "hostlist.conf", lambda settings: settings.update(hosts=[remote]), 3)
            update(directory / "gtk3ui.conf", lambda settings: settings.update(standalone=True, window_width=900))
            state = directory / "state"
            state.mkdir()
            (state / "torrents.fastresume").write_bytes(b"existing resume data")
            before = (directory / "core.conf").read_bytes()
            command = [sys.executable, str(Path(__file__).with_name("configure.py")), temporary]

            subprocess.run(command + ["--thin-client"], check=True)
            self.assertEqual(read(directory / "core.conf")[1]["download_location"], core["download_location"])
            self.assertEqual(read(directory / "core.conf")[1]["enabled_plugins"], ["Label", "DefaultTrackers"])
            header, hosts = read(directory / "hostlist.conf")
            self.assertEqual(header["file"], 3)
            self.assertEqual(hosts["hosts"], [remote, ["local-deluged", "127.0.0.1", 58846, "", ""]])
            gui = read(directory / "gtk3ui.conf")[1]
            self.assertFalse(gui["standalone"])
            self.assertTrue(gui["autoconnect"])
            self.assertEqual(gui["autoconnect_host_id"], "local-deluged")
            self.assertEqual(gui["window_width"], 900)
            self.assertEqual((state / "torrents.fastresume").read_bytes(), b"existing resume data")
            self.assertEqual((directory / "core.conf.before-default-trackers").read_bytes(), before)
            self.assertEqual((directory / "hostlist.conf").stat().st_mode & 0o777, 0o600)
            configured = {p.name: p.read_bytes() for p in directory.iterdir() if p.is_file()}
            subprocess.run(command + ["--thin-client"], check=True)
            self.assertEqual(configured, {p.name: p.read_bytes() for p in directory.iterdir() if p.is_file()})

    def test_default_mode_does_not_change_gui(self):
        with tempfile.TemporaryDirectory() as temporary:
            subprocess.run([sys.executable, str(Path(__file__).with_name("configure.py")), temporary], check=True)
            self.assertFalse((Path(temporary) / "gtk3ui.conf").exists())
            self.assertFalse((Path(temporary) / "hostlist.conf").exists())


if __name__ == "__main__":
    unittest.main()

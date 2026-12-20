"""Check the disk summary without reading host disks or user settings."""

import contextlib
import io
import json
import os
import runpy
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
TOOL = runpy.run_path(str(ROOT / "shell/diskler.py"))
GIB = 1024**3


def disk(name, model, size, children, **fields):
    return dict(name=name, type="disk", model=model, size=size, children=children, **fields)


DATA = [
    disk("nvme1n1", "Demo NVMe", 2000 * GIB, [
        {"name": "nvme1n1p1", "fstype": "vfat", "mountpoints": ["/boot/efi"]},
        {"name": "nvme1n1p2", "fstype": "ext4", "mountpoints": ["/"], "fsavail": 1200 * GIB, "fsuse%": "33%"},
    ]),
    disk("nvme0n1", "Demo NTFS SSD", 475 * GIB, [
        {"name": "nvme0n1p1", "fstype": "vfat", "parttype": "c12a7328-f81f-11d2-ba4b-00a0c93ec93b", "label": "EFI-test"},
        {"name": "nvme0n1p2", "fstype": "ntfs", "parttype": "de94bba4-06d1-4d40-a16a-bfd50179d6ac", "label": "Recovery"},
        {"name": "nvme0n1p3", "fstype": "ntfs", "label": "Windows", "mountpoints": [None]},
    ]),
    disk("sda", "Demo USB", 32 * GIB, [
        {"name": "sda1", "fstype": "exfat", "label": "USB\nEtiket", "mountpoints": ["/media/demo"],
         "fsavail": 2 * GIB, "fsuse%": 94},
    ], tran="usb"),
    disk("sdb", "Empty disk", 24 * GIB, []),
    disk("zram0", "Not a disk", 1 * GIB, []),
]


class DiskSummaryTest(unittest.TestCase):
    def render(self, data, *args, fail=False):
        out, err = io.StringIO(), io.StringIO()
        value = subprocess.CompletedProcess([], 0, json.dumps({"blockdevices": data}), "")
        with (
            patch.object(sys, "argv", ["diskler", *args]),
            patch("subprocess.run", return_value=value,
                  side_effect=subprocess.TimeoutExpired("lsblk", 10) if fail else None) as run,
            contextlib.redirect_stdout(out),
            contextlib.redirect_stderr(err),
        ):
            code = TOOL["main"]()
        self.assertEqual(run.call_args.args[0][0], "/usr/bin/lsblk")
        self.assertTrue(run.call_args.kwargs["check"])
        return out.getvalue(), err.getvalue(), code

    def test_filters_labels_and_unknown(self):
        out, err, code = self.render(DATA)
        self.assertEqual((err, code), ("", 0))
        self.assertIn("Kubuntu (/)  ·  1,2 TiB boş", out)
        self.assertIn("Windows  ·  Bağlı değil, boş alan bilinmiyor", out)
        self.assertIn("Demo USB [USB]  32,0 GiB", out)
        self.assertIn("USB Etiket  ·  2,0 GiB boş", out)
        self.assertIn("Tanınan kullanıcı bölümü yok", out)
        for hidden in ("nvme1n1p1", "EFI-test", "Recovery", "Not a disk", "\x1b"):
            self.assertNotIn(hidden, out)

    def test_bar_and_colors(self):
        out, _, _ = self.render(DATA, "--color=always")
        self.assertIn("\x1b[1;38;2;183;243;255mDemo NVMe\x1b[0m", out)
        self.assertIn("\x1b[92m" + "█" * 7, out)
        self.assertIn("\x1b[91m" + "█" * 19, out)
        self.assertNotIn("\x1b", self.render(DATA, "--color=never")[0])
        self.assertEqual(TOOL["usage"]("100%", False).count("█"), 20)
        self.assertEqual(TOOL["usage"]("0%", False).count("░"), 20)
        self.assertIn("bilinmiyor", TOOL["usage"](None, False))
        self.assertEqual(TOOL["amount"](0), "0 B")

    def test_command_failure(self):
        out, err, code = self.render([], fail=True)
        self.assertEqual((out, code), ("", 1))
        self.assertIn("lsblk üzerinden okunamadı", err)

    def test_installed_alias(self):
        env = {**os.environ, "HOME": str(self.home), "PATH": "/usr/bin:/bin"}
        subprocess.run(["/bin/bash", "scripts/setup-shell.sh"], cwd=ROOT, env=env, check=True)
        subprocess.run(["/bin/bash", "scripts/setup-shell.sh"], cwd=ROOT, env=env, check=True)
        self.assertEqual((self.home / ".bashrc").read_text().count("source"), 1)
        result = subprocess.run(
            ["/bin/bash", "--noprofile", "--rcfile", str(self.home / ".bashrc"), "-ic", "diskler --help"],
            cwd=self.home, env=env, capture_output=True, text=True, check=True,
        )
        self.assertIn("--color", result.stdout)

    def setUp(self):
        self.home = Path(self.enterContext(tempfile.TemporaryDirectory()))


if __name__ == "__main__":
    unittest.main()

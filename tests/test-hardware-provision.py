import importlib.util
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location("hardware", ROOT / "scripts/hardware-provision.py")
HW = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(HW)


class HardwareTests(unittest.TestCase):
    def test_plan_entrypoint_reaches_dpkg_preflight(self):
        # Exercise main, not just isolated parsers. Mock OS data rather than
        # inspecting the CI runner or touching its APT database.
        with patch.object(sys, "argv", ["hardware-provision.py", "--plan"]), \
                patch.object(HW.os, "geteuid", return_value=1000), \
                patch.object(HW.platform, "freedesktop_os_release",
                             return_value={"ID": "ubuntu", "VERSION_CODENAME": "fixture"}), \
                patch.object(HW, "read", return_value="synthetic-boot"), \
                patch.object(HW, "checked", return_value="incomplete package") as checked:
            with self.assertRaisesRegex(RuntimeError, "Incomplete dpkg transaction"):
                HW.main()
            checked.assert_called_once_with(["/usr/bin/dpkg", "--audit"])

    def test_plan_rejects_unsupported_os(self):
        with patch.object(sys, "argv", ["hardware-provision.py", "--plan"]), \
                patch.object(HW.os, "geteuid", return_value=1000), \
                patch.object(HW.platform, "freedesktop_os_release",
                             return_value={"ID": "fixture"}), \
                patch.object(HW, "checked") as checked:
            with self.assertRaisesRegex(RuntimeError, "Ubuntu-based Kubuntu required"):
                HW.main()
            checked.assert_not_called()

    def test_recommendation_not_highest(self):
        data = """== /sys/devices/example ==
driver : nvidia-driver-999 - distro non-free
driver : nvidia-driver-555-open - distro non-free recommended
driver : xserver-xorg-video-nouveau - distro free builtin
"""
        self.assertEqual(HW.recommendations(data), {"nvidia-driver-555-open"})

    def test_ambiguous_recommendation(self):
        with self.assertRaises(RuntimeError):
            HW.recommendations("driver : a - recommended\ndriver : b - recommended\n")

    def test_simulation(self):
        self.assertEqual(HW.simulation_changes("Inst libfoo:i386 [1] (2 Ubuntu [i386])\n"), {"libfoo:i386": "2"})
        for line in ("Remv unrelated [1]", "Purg unrelated [1]", "Inst -bad (2)", "Inst foo nonsense"):
            with self.subTest(line=line), self.assertRaises(RuntimeError):
                HW.simulation_changes(line)

    def test_origin(self):
        def origin(name, archive, trusted=True):
            return SimpleNamespace(origin=name, archive=archive, trusted=trusted, site="archive.ubuntu.com")

        for origins, expected in (
            ([origin("Ubuntu", "example-security")], True),
            ([origin("Ubuntu", "example-proposed")], False),
            ([origin("Ubuntu", "example", False)], False),
            ([origin("PPA", "example")], False),
            ([origin("Ubuntu", "example"), origin("PPA", "example")], False),
            ([], False),
        ):
            self.assertEqual(HW.official(SimpleNamespace(origins=origins), "example"), expected)

    def test_archive_sites(self):
        self.assertTrue(HW.official_site("tr.archive.ubuntu.com"))
        self.assertFalse(HW.official_site("archive.ubuntu.com.example.org"))
        self.assertFalse(HW.official_site("example.org"))

    def test_secure_boot_module(self):
        driver = {"nvidia-driver-555-open"}
        name = "linux-modules-nvidia-555-open-fixture"
        cache = {name: SimpleNamespace(candidate=object())}
        self.assertEqual(HW.signed_module_targets(cache, driver, "enabled", "fixture"), [name])
        self.assertEqual(HW.signed_module_targets({}, driver, "disabled", "fixture"), [])
        with self.assertRaises(RuntimeError):
            HW.signed_module_targets({}, driver, "unknown", "fixture")

    def test_keep_verified_existing_nvidia_family(self):
        old = "nvidia-driver-555-open"
        current = "nvidia-driver-777-open"
        class Cache(dict):
            def __iter__(self):
                return iter(self.values())

        cache = Cache({current: SimpleNamespace(name=current, installed=object())})
        graphics = [("0x10de", "0x1234", "nvidia")]
        with patch.object(HW, "get_candidate") as candidate, \
                patch.object(HW, "verify_graphics", return_value=[]):
            selected, reviews = HW.select_nvidia(cache, graphics, {old}, "fixture", None)
        self.assertEqual(selected, {current})
        self.assertTrue(reviews)
        candidate.assert_called_once_with(cache, current, "fixture", None)
        with patch.object(HW, "get_candidate"), \
                patch.object(HW, "verify_graphics", return_value=["bad runtime"]):
            with self.assertRaisesRegex(RuntimeError, "runtime not verified"):
                HW.select_nvidia(cache, graphics, {old}, "fixture", None)
        with self.assertRaisesRegex(RuntimeError, "does not bind"):
            HW.select_nvidia(cache, [("0x10de", "0x1234", "nouveau")],
                             {old}, "fixture", None)

    def test_fresh_nvidia_recommendation(self):
        requested = {"nvidia-driver-555-open"}
        selected, reviews = HW.select_nvidia([], [("0x10de", "0x1234", "nouveau")],
                                             requested, "fixture", None)
        self.assertEqual(selected, requested)
        self.assertEqual(reviews, [])
        with self.assertRaisesRegex(RuntimeError, "without packaged driver"):
            HW.select_nvidia([], [("0x10de", "0x1234", "nvidia")],
                             requested, "fixture", None)

    def test_multi_gpu_inventory(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for idx, vendor, driver in (("a", "0x8086", "i915"), ("b", "0x10de", "nouveau")):
                dev = root / "bus/pci/devices" / idx
                dev.mkdir(parents=True)
                for name, val in (("vendor", vendor), ("device", "0x1234"), ("class", "0x030000"), ("modalias", "pci:fixture")):
                    (dev / name).write_text(val)
                (dev / "driver").symlink_to(root / driver)
            graphics, review = HW.inventory(root)
            self.assertEqual(graphics, [("0x8086", "0x1234", "i915"), ("0x10de", "0x1234", "nouveau")])
            self.assertEqual(review, [])

    def test_unbound_device(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            dev = root / "bus/usb/devices/fixture"
            dev.mkdir(parents=True)
            (dev / "modalias").write_text("usb:fixture")
            graphics, review = HW.inventory(root, resolve=lambda alias: alias == "usb:fixture")
            self.assertFalse(graphics)
            self.assertTrue(any("unbound devices" in line for line in review))

    def test_bootstrap_priority(self):
        source = (ROOT / "bootstrap.sh").read_text()
        self.assertLess(source.index("hardware-provision.py"), source.index("install-brave.sh"))
        self.assertNotIn("hardware-provision.py", (ROOT / "scripts/sysup").read_text())


if __name__ == "__main__":
    unittest.main()

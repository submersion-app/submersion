#!/usr/bin/env python3
"""Tests for check_dex_jni_members.

Run from the repo root: python3 scripts/checks/check_dex_jni_members_test.py
"""

import base64
import contextlib
import io
import os
import struct
import sys
import tempfile
import unittest
import zipfile
import zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_dex_jni_members as guard  # noqa: E402

# A classes.dex that D8 36.1.0 wrote for a class shaped like the Kotlin object
# NativeTrace: a public static final INSTANCE and an instance method
# writeLibdc(String, String).
DEX = zlib.decompress(base64.b64decode("""
    eNpllM1P1EAUwN/MlLIiSEE5oBw2TfRg9hOKLCzRgHowadAEsokmmky7s1Dodpu2u+AXIcSD
    B/4AT3ryxtV/wBA9+CfowYSziSZevBjf7HRh1e7++qbvzfuY6bzWxc5QaWYOnrx7c3//03t6
    dTl3qfTw4oMfW/bb40fH2880gBAAdmrWOKTXFwYwAUo/iBwhA8hXhCJTBCCDMocS/+Dj7Tsa
    DlBOobyCFJAKUkVuIE3kBfIKOUQ+Ip+Rb1T5/kR+IQRz68goMolcZiq3ntYi855BhpBhhKXI
    S0sZpsqmp/qRdCz159LxBapstLs2AsbJk5IkjXge5BoZjHW1Sq+dSAKjac7e5o31RTmbyg9p
    gSTld7p/ptxjQ2o8kJWR7g/9qYoZGlpXP4D5ZUydqvfi4CyTaGiXlQdZHcrd+xIExiBqhlmQ
    ZVBCT4ZoMgJV8dVe0a5kkFl0fS/wkuugLyqZubOyura0cvM2EBuobUPOdlvNYtx2miKKvVZQ
    9D2n7nUEasN2IqLiCk/wcS3irqjChL3JO7zotYr3Ii9IVpNI8GYVxpXa58F68a6zKdzkbx3O
    84L1Kkz+p1tue35dRP9MfxwnAsMafbkL0gykBrRmA6th5ToPQxHUgbXaCQyGsh4/gEzSUpFh
    aDvyEmHjclx4TXZ3b1Wemg53t9DHXDDrYsfMmXKVno9ZWkG+2aoLNETCFzwWaNzgcd7dEO5W
    3G7G5kKD+7HImU0vyPPQMxemrZwZb/B8GZ3mZkt8uuxYDWu6UnbKDWt2xrlmzYuSU7EaZYfP
    uyW0NVyM2lH7jE7zhVJhJl8XHfM5vjlKYBJe7mkHjOzvaYeMjh2xETg9Vz3Z61va17usr3+1
    vh4egNM+1uG0l0lW+ch+ZulYnlliKF/ZRzSrcsl+h6zy7Z5zQ43lN+QPZ9e5hg==
"""))


def _apk(dexes):
    """An APK holding ``dexes`` (name -> bytes), as bytes."""
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as zf:
        for name, data in dexes.items():
            zf.writestr(name, data)
    return buf.getvalue()


def _swap(old, new):
    """DEX with one same-length string replaced, so every offset holds."""
    assert len(old) == len(new) and DEX.count(old) >= 1
    return DEX.replace(old, new)


class GuardTests(unittest.TestCase):
    def _file(self, data):
        with tempfile.NamedTemporaryFile(suffix=".apk", delete=False) as fh:
            fh.write(data)
        self.addCleanup(os.unlink, fh.name)
        return fh.name

    def _main(self, *args):
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            code = guard.main(["check_dex_jni_members.py", *args])
        return code, buf.getvalue()

    def _check(self, dexes):
        return self._main(self._file(_apk(dexes)))

    def test_kept_members_pass(self):
        code, out = self._check({"classes.dex": DEX})
        self.assertEqual(code, 0, out)
        self.assertIn("PASS", out)

    def test_a_later_dex_and_the_bundle_layout_are_read(self):
        other = _swap(b"NativeTrace;", b"NativeOther;")
        for name in ("classes2.dex", "base/dex/classes2.dex"):
            first = name.replace("2", "")
            code, out = self._check({first: other, name: DEX})
            self.assertEqual(code, 0, out)

    def test_missing_instance_field_fails(self):
        # What the mapping cannot show: R8 dropped or renamed the field.
        code, out = self._check({"classes.dex": _swap(b"INSTANCE", b"INSTANCF")})
        self.assertEqual(code, 1)
        self.assertIn("lacks static field INSTANCE", out)
        self.assertIn("has method writeLibdc", out)

    def test_missing_method_fails(self):
        code, out = self._check(
            {"classes.dex": _swap(b"writeLibdc", b"writeLibdd")})
        self.assertEqual(code, 1)
        self.assertIn("lacks method writeLibdc", out)
        self.assertIn("has static field INSTANCE", out)

    def test_changed_method_descriptor_fails(self):
        # GetMethodID asks for the exact descriptor, not only the name.
        code, out = self._check(
            {"classes.dex": _swap(b"Ljava/lang/String;", b"Ljava/lang/Strinh;")})
        self.assertEqual(code, 1)
        self.assertIn("lacks method writeLibdc", out)

    def test_missing_class_fails(self):
        code, out = self._check(
            {"classes.dex": _swap(b"NativeTrace;", b"NativeOther;")})
        self.assertEqual(code, 1)
        self.assertIn("no class Lcom/submersion/libdivecomputer/NativeTrace;",
                      out)

    def test_class_stripped_of_every_member_fails(self):
        # R8 kept the class but nothing in it, so its class_data_off is 0.
        count, classes = struct.unpack_from("<2I", DEX, 0x60)
        self.assertEqual(count, 1)
        data = bytearray(DEX)
        struct.pack_into("<I", data, classes + 24, 0)
        code, out = self._check({"classes.dex": bytes(data)})
        self.assertEqual(code, 1)
        self.assertIn("lacks static field INSTANCE", out)
        self.assertIn("lacks method writeLibdc", out)

    def test_archive_without_dex_fails(self):
        code, out = self._check({"lib/arm64-v8a/liba.so": b""})
        self.assertEqual(code, 1)
        self.assertIn("no classes.dex", out)

    def test_unreadable_input_is_an_error(self):
        for data in (b"not a zip", _apk({"classes.dex": b"nope"}),
                     _apk({"classes.dex": DEX[:200]}),
                     # A v41 file can hold several DEX files in one.
                     _apk({"classes.dex": b"dex\n041\0" + DEX[8:]})):
            code, out = self._main(self._file(data))
            self.assertEqual(code, 1)
            self.assertIn("ERROR reading", out)

    def test_missing_file_is_an_error(self):
        code, out = self._main("/no/such/app.apk")
        self.assertEqual(code, 1)
        self.assertIn("ERROR reading", out)

    def test_no_args_prints_usage(self):
        code, out = self._main()
        self.assertEqual(code, 2)
        self.assertIn("Usage:", out)


if __name__ == "__main__":
    unittest.main()

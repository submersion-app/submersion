#!/usr/bin/env python3
"""Verify an Android APK/AAB still defines what JNI looks up by name.

``libdc_jni.cpp`` finds ``NativeTrace`` with ``FindClass``, then asks for its
static field ``INSTANCE`` and its method ``writeLibdc`` by exact name and type
descriptor. Nothing in Kotlin calls them, so R8 is free to drop them without a
keep rule. The JNI code clears a failed lookup on purpose, since logging must
never break a download, so nothing crashes: libdivecomputer's lines are just
missing from the log a diver exports (issue #5294).

``check_proguard_serial_keep.py`` reads R8's ``mapping.txt``, which names a
field only when R8 renamed it. A field that was removed leaves the same empty
space as one that was kept, so the mapping cannot prove ``INSTANCE`` exists.
This check reads the class definitions in the packaged ``classes*.dex``
instead, and fails (exit code 1) when a member is missing or its descriptor
changed. It is dependency-free (pure stdlib).

Usage:
    check_dex_jni_members.py <app.apk|app.aab> [more.apk ...]
"""

import re
import struct
import sys
import zipfile

TRACE = "Lcom/submersion/libdivecomputer/NativeTrace;"

# Class descriptor -> the (kind, name, descriptor) of each member looked up in
# libdc_jni.cpp. Keep in step with its GetStaticFieldID and GetMethodID calls.
REQUIRED = {
    TRACE: (
        ("static field", "INSTANCE", TRACE),
        ("method", "writeLibdc", "(Ljava/lang/String;Ljava/lang/String;)V"),
    ),
}

# APK layout (classes2.dex) and AAB layout (base/dex/classes2.dex).
_DEX_NAME = re.compile(r"^(?:[^/]+/dex/)?classes\d*\.dex$")

# From version 41 one file can hold several DEX files. Only a build for
# Android 16 and later gets it, so it is refused rather than half read.
_MAX_VERSION = 40

_ACC_STATIC = 0x8


class DexError(ValueError):
    """The data is not a DEX file this check can read."""


class _Dex:
    """The few tables of a DEX file that name a class's own members."""

    def __init__(self, data):
        if data[:4] != b"dex\n" or not data[4:7].isdigit():
            raise DexError("not a DEX file")
        if int(data[4:7]) > _MAX_VERSION:
            raise DexError(f"DEX version {data[4:7].decode()} is not supported")
        self._data = data
        (self._strings, _, self._types, _, self._protos, _, self._fields, _,
         self._methods, self._class_count, self._classes) = struct.unpack_from(
             "<11I", data, 0x3C)

    def _uleb(self, pos):
        value = shift = 0
        while True:
            byte = self._data[pos]
            pos += 1
            value |= (byte & 0x7F) << shift
            if byte < 0x80:
                return value, pos
            shift += 7

    def _u32(self, pos):
        return struct.unpack_from("<I", self._data, pos)[0]

    def _string(self, index):
        _, start = self._uleb(self._u32(self._strings + 4 * index))
        end = self._data.index(b"\0", start)
        return self._data[start:end].decode("utf-8", "replace")

    def _type(self, index):
        return self._string(self._u32(self._types + 4 * index))

    def _field(self, index):
        _, type_idx, name = struct.unpack_from(
            "<HHI", self._data, self._fields + 8 * index)
        return self._string(name), self._type(type_idx)

    def _method(self, index):
        _, proto, name = struct.unpack_from(
            "<HHI", self._data, self._methods + 8 * index)
        _, returns, params = struct.unpack_from(
            "<3I", self._data, self._protos + 12 * proto)
        args = ()
        if params:
            args = struct.unpack_from(
                f"<{self._u32(params)}H", self._data, params + 4)
        descriptor = "".join(self._type(a) for a in args)
        return self._string(name), f"({descriptor}){self._type(returns)}"

    def members(self, wanted):
        """Map each class of ``wanted`` defined here to its own members."""
        found = {}
        for i in range(self._class_count):
            entry = self._classes + 32 * i
            name = self._type(self._u32(entry))
            if name in wanted:
                found[name] = self._class_members(self._u32(entry + 24))
        return found

    def _class_members(self, pos):
        if pos == 0:  # a class with no members has no data
            return set()
        counts = []
        for _ in range(4):
            count, pos = self._uleb(pos)
            counts.append(count)
        members = set()
        # Static fields, instance fields, direct methods, virtual methods. Each
        # list restarts its index, which is stored as a difference.
        for group, count in enumerate(counts):
            index = 0
            for _ in range(count):
                diff, pos = self._uleb(pos)
                flags, pos = self._uleb(pos)
                index += diff
                if group < 2:
                    kind = "static field" if group == 0 else "field"
                    members.add((kind, *self._field(index)))
                    continue
                _, pos = self._uleb(pos)  # the code offset
                kind = "static method" if flags & _ACC_STATIC else "method"
                members.add((kind, *self._method(index)))
        return members


def check_archive(path):
    """Check one APK/AAB. Return ``(ok, lines)`` where ``lines`` is the report."""
    found = {}
    with zipfile.ZipFile(path) as zf:
        names = [n for n in zf.namelist() if _DEX_NAME.match(n)]
        if not names:
            return False, ["  FAIL  no classes.dex found"]
        for name in names:
            try:
                found.update(_Dex(zf.read(name)).members(REQUIRED))
            except (struct.error, IndexError, ValueError) as exc:
                raise DexError(f"{name}: {exc}") from exc

    ok = True
    lines = []
    for cls, members in REQUIRED.items():
        if cls not in found:
            ok = False
            lines.append(f"  FAIL  no class {cls}")
            continue
        for member in members:
            present = member in found[cls]
            ok = ok and present
            lines.append(f"  {'ok  ' if present else 'FAIL'}  {cls} "
                         f"{'has' if present else 'lacks'} {' '.join(member)}")
    return ok, lines


def main(argv):
    paths = argv[1:]
    if not paths:
        print(__doc__)
        return 2

    all_ok = True
    for path in paths:
        print(f"Checking members looked up from JNI: {path}")
        try:
            ok, lines = check_archive(path)
        except (OSError, zipfile.BadZipFile, DexError) as exc:
            print(f"  ERROR reading {path}: {exc}")
            all_ok = False
            continue
        for line in lines:
            print(line)
        if ok:
            print("  -> PASS: libdc_jni.cpp will find every member it asks for")
        else:
            print("  -> FAIL: libdivecomputer's lines will be missing from the "
                  "exported log (see issue #5294)")
        all_ok = all_ok and ok

    return 0 if all_ok else 1


if __name__ == "__main__":  # pragma: no cover
    sys.exit(main(sys.argv))

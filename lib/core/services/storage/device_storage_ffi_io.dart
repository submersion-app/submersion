import 'dart:ffi';

import 'package:ffi/ffi.dart';

import 'package:submersion/core/platform/host_platform.dart';

/// Free and total bytes of the volume holding [path], or null when this
/// platform has no FFI reader or the call fails.
///
/// Linux reads `statvfs` and Windows `GetDiskFreeSpaceExW`. Apple and Android
/// answer through the `app.submersion/device_storage` channel instead, since
/// iOS reports space "for important usage", which counts purgeable storage
/// a plain `statvfs` would miss.
({int free, int total})? readFfiSpace(String path) {
  try {
    if (HostPlatform.isLinux) return _linux(path);
    if (HostPlatform.isWindows) return _windows(path);
  } on Object {
    return null;
  }
  return null;
}

typedef _StatvfsC = Int32 Function(Pointer<Utf8> path, Pointer<Uint8> buf);
typedef _StatvfsDart = int Function(Pointer<Utf8> path, Pointer<Uint8> buf);

/// glibc's `struct statvfs` on 64-bit targets: eleven 8-byte fields, then
/// six ints of padding. `f_frsize` is the second field, `f_blocks` the third
/// and `f_bavail` the fifth.
const _statvfsSize = 128;
const _frsizeOffset = 8;
const _blocksOffset = 16;
const _bavailOffset = 32;

({int free, int total})? _linux(String path) {
  if (sizeOf<IntPtr>() != 8) return null;
  final statvfs = DynamicLibrary.process()
      .lookupFunction<_StatvfsC, _StatvfsDart>('statvfs');
  final nativePath = path.toNativeUtf8();
  final buf = calloc<Uint8>(_statvfsSize);
  try {
    if (statvfs(nativePath, buf) != 0) return null;
    final data = buf.cast<Uint64>();
    final frsize = data[_frsizeOffset ~/ 8];
    return (
      free: data[_bavailOffset ~/ 8] * frsize,
      total: data[_blocksOffset ~/ 8] * frsize,
    );
  } finally {
    calloc.free(nativePath);
    calloc.free(buf);
  }
}

typedef _GetDiskFreeSpaceExC =
    Int32 Function(
      Pointer<Utf16> directory,
      Pointer<Uint64> freeToCaller,
      Pointer<Uint64> total,
      Pointer<Uint64> totalFree,
    );
typedef _GetDiskFreeSpaceExDart =
    int Function(
      Pointer<Utf16> directory,
      Pointer<Uint64> freeToCaller,
      Pointer<Uint64> total,
      Pointer<Uint64> totalFree,
    );

({int free, int total})? _windows(String path) {
  final getDiskFreeSpaceEx = DynamicLibrary.open('kernel32.dll')
      .lookupFunction<_GetDiskFreeSpaceExC, _GetDiskFreeSpaceExDart>(
        'GetDiskFreeSpaceExW',
      );
  final nativePath = path.toNativeUtf16();
  final values = calloc<Uint64>(3);
  try {
    final ok = getDiskFreeSpaceEx(nativePath, values, values + 1, values + 2);
    if (ok == 0) return null;
    return (free: values[0], total: values[1]);
  } finally {
    calloc.free(nativePath);
    calloc.free(values);
  }
}

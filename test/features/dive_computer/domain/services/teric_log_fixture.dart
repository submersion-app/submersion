import 'dart:typed_data';

/// One 32-byte Petrel Native Format record of [type], with [bytes] written
/// at their offsets.
List<int> _record(int type, Map<int, int> bytes) {
  final r = List<int>.filled(32, 0)..[0] = type;
  bytes.forEach((offset, value) => r[offset] = value);
  return r;
}

/// A minimal Teric-shaped Petrel Native Format log (issue #5782): opening
/// record 4 with [logVersion], opening record 5 with two BCD serials, a
/// sample, and the final record naming [model]. The default serials are the
/// transmitters labelled 180777 and 220183.
Uint8List tericTestLog({
  required int logVersion,
  int model = 8,
  List<int> serial0 = const [0x18, 0x07, 0x77],
  List<int> serial1 = const [0x22, 0x01, 0x83],
  List<int>? opening6Serial,
  List<int>? opening7Serial,
}) => Uint8List.fromList([
  ..._record(0x10, {}),
  ..._record(0x14, {16: logVersion}),
  ..._record(0x15, {
    1: serial0[0],
    2: serial0[1],
    3: serial0[2],
    10: serial1[0],
    11: serial1[1],
    12: serial1[2],
  }),
  if (opening6Serial != null)
    ..._record(0x16, {
      25: opening6Serial[0],
      26: opening6Serial[1],
      27: opening6Serial[2],
    }),
  if (opening7Serial != null)
    ..._record(0x17, {
      4: opening7Serial[0],
      5: opening7Serial[1],
      6: opening7Serial[2],
    }),
  ..._record(0x01, {1: 0x10}),
  ..._record(0xFF, {1: 0xFD, 13: model}),
]);

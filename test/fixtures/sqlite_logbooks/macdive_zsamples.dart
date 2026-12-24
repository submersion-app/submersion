import 'dart:typed_data';

import 'package:submersion/features/universal_import/data/services/macdive_samples_decoder.dart';

/// Encodes a `ZSAMPLES` blob the way MacDive does for a Shearwater Teric:
/// version 4, options 0x9D (pressure, NDT, ppO2, temperature, TTS), records
/// packed little-endian, padded to a TEA block, a trailing block carrying
/// the byte length, and the whole body TEA-ECB encrypted under the app key.
/// Each record is (time s, depth m, pressure, ndt min, ppO2, temp C, tts min).
Uint8List encodeZSamples(
  List<(double, double, double, int, double, double, int)> records,
) {
  const options =
      MacDiveSamplesDecoder.optionPressure |
      MacDiveSamplesDecoder.optionNdt |
      MacDiveSamplesDecoder.optionPpO2 |
      MacDiveSamplesDecoder.optionTemperature |
      MacDiveSamplesDecoder.optionTts;
  const stride = 28;
  final packed = Uint8List(records.length * stride);
  final data = ByteData.sublistView(packed);
  for (var i = 0; i < records.length; i++) {
    final (time, depth, pressure, ndt, ppO2, temp, tts) = records[i];
    data
      ..setFloat32(i * stride, time, Endian.little)
      ..setFloat32(i * stride + 4, depth, Endian.little)
      ..setFloat32(i * stride + 8, pressure, Endian.little)
      ..setInt32(i * stride + 12, ndt, Endian.little)
      ..setFloat32(i * stride + 16, ppO2, Endian.little)
      ..setFloat32(i * stride + 20, temp, Endian.little)
      ..setInt32(i * stride + 24, tts, Endian.little);
  }
  final blocks = (packed.length + 7) ~/ 8 + 1;
  final plain = Uint8List(blocks * 8)..setRange(0, packed.length, packed);
  ByteData.sublistView(
    plain,
  ).setUint32(plain.length - 4, packed.length, Endian.little);

  const cipher = MacDiveSamplesDecoder.cipher;
  final blob = Uint8List(8 + plain.length);
  ByteData.sublistView(blob)
    ..setUint32(0, 4, Endian.little)
    ..setUint32(4, options, Endian.little);
  blob.setRange(8, blob.length, cipher.encrypt(plain));
  return blob;
}

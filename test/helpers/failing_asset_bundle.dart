import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// An asset bundle whose every load fails, for exercising the fallback a
/// widget or renderer takes when a bundled asset cannot be read.
class FailingAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) =>
      Future<ByteData>.error(FlutterError('Unable to load asset: $key'));
}

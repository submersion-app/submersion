import 'package:submersion/core/utils/bearing_degrees.dart';
import 'package:submersion/features/agent_access/data/writes/field_codec.dart';

/// A compass bearing held from 0 up to 360, as the site forms keep one: 370
/// is 10 and -90 is 270.
class BearingCodec extends FieldCodec {
  const BearingCodec() : super(nullable: true);

  @override
  String get describe => 'a bearing in degrees, kept from 0 up to 360';

  @override
  Object parseValue(Object raw) {
    if (raw is! num || !raw.isFinite) {
      throw const FieldRefusal('This field takes a number.');
    }
    return normalizeBearingDegrees(raw.toDouble());
  }

  @override
  Object? canonical(Object? documentValue) =>
      documentValue is num ? documentValue.toDouble() : documentValue;
}

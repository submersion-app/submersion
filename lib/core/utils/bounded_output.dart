import 'package:archive/archive.dart';

/// A [BoundedOutput] was asked to grow past its limit.
///
/// A [FormatException], so a caller that treats any malformed archive alike
/// needs no case of its own; one that reports an oversized archive apart can
/// catch this type.
class OutputLimitExceeded extends FormatException {
  const OutputLimitExceeded(super.message);
}

/// An in-memory sink that refuses to grow past [limit] bytes, so an archive
/// member is inflated only as far as its reader allows, whatever size the
/// archive declares for it.
///
/// Throws [OutputLimitExceeded] carrying [message] at the first write that
/// would pass [limit], before that write lands.
class BoundedOutput extends OutputMemoryStream {
  BoundedOutput(this.limit, {this.message = 'Output expands past its limit'});

  final int limit;
  final String message;

  void _room(int bytes) {
    if (length + bytes > limit) throw OutputLimitExceeded(message);
  }

  @override
  void writeByte(int value) {
    _room(1);
    super.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    _room(length ?? bytes.length);
    super.writeBytes(bytes, length: length);
  }

  @override
  void writeStream(InputStream stream) {
    _room(stream.length);
    super.writeStream(stream);
  }
}

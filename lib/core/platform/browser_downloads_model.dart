import 'dart:typed_data';

/// Why a browser could not download something.
enum BrowserDownloadProblem {
  /// The browser refuses its private storage, as a private window may.
  noStorage,

  /// The private storage has too little room left for the file.
  noRoom,

  /// The store did not answer the link, or answered with an error.
  linkRefused,
}

class BrowserDownloadException implements Exception {
  const BrowserDownloadException(this.problem, [this.cause]);

  final BrowserDownloadProblem problem;
  final Object? cause;

  @override
  String toString() =>
      'BrowserDownloadException(${problem.name})'
      '${cause == null ? '' : ': $cause'}';
}

/// A file being put together on the browser's disk, a piece at a time, so a
/// long video is never held in memory.
abstract interface class StagedDownload {
  /// Adds [bytes] at the end. Throws [BrowserDownloadProblem.noRoom] when the
  /// disk fills up.
  Future<void> add(Uint8List bytes);

  /// Finishes the file and hands it to the user as [fileName].
  Future<void> save({required String fileName, required String mimeType});

  /// Drops the file. Harmless once saved or dropped already.
  Future<void> discard();
}

abstract interface class BrowserDownloads {
  /// Saves [bytes] held in memory: a photo or a document.
  Future<void> saveBytes(
    Uint8List bytes, {
    required String fileName,
    required String mimeType,
  });

  /// Lets the browser download [url], which must answer as an attachment.
  /// Throws [BrowserDownloadProblem.linkRefused] when it answers an error.
  Future<void> followLink(Uri url);

  /// Starts a file of [sizeBytes]. Throws [BrowserDownloadProblem.noStorage]
  /// or [BrowserDownloadProblem.noRoom] when it cannot be kept.
  Future<StagedDownload> stage({required int sizeBytes});

  /// Removes staged files an earlier visit left behind. Never throws.
  Future<void> sweep();
}

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/cylinder_passports/presentation/services/passport_link_dispatcher.dart';
import 'package:submersion/shared/services/incoming_file_handler.dart';

final _log = LoggerService.forClass(PlanDocumentDispatcher);

/// Dispatches native planner documents delivered as iOS file URLs.
///
/// File URLs arrive through the same app-link source as the app's other
/// incoming links, but are a distinct document event: the URL is materialized
/// here and then enters the shared incoming-file gate used by share sheets.
class PlanDocumentDispatcher {
  PlanDocumentDispatcher({
    required IncomingLinkSource source,
    required Future<void> Function(Uint8List bytes, String fileName) open,
    void Function(Object error)? onError,
  }) : _source = source,
       _open = open,
       _onError = onError;

  final IncomingLinkSource _source;
  final Future<void> Function(Uint8List bytes, String fileName) _open;
  final void Function(Object error)? _onError;
  StreamSubscription<String>? _subscription;
  final _opening = <String>{};

  void start() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;
    _subscription ??= _source.links.listen(
      _onLink,
      onError: (Object error, StackTrace stackTrace) {
        _log.warning(
          'An incoming planner document link could not be read',
          error: error,
          stackTrace: stackTrace,
        );
        _onError?.call(error);
      },
    );
  }

  void _onLink(String link) {
    final uri = Uri.tryParse(link);
    if (uri == null ||
        !uri.isScheme('file') ||
        uri.host.isNotEmpty ||
        !uri.hasAbsolutePath ||
        uri.hasQuery ||
        uri.hasFragment ||
        !isSubplanFileName(uri.path) ||
        !_opening.add(uri.path)) {
      return;
    }
    unawaited(_openFile(uri));
  }

  Future<void> _openFile(Uri uri) async {
    try {
      await _open(await File.fromUri(uri).readAsBytes(), uri.pathSegments.last);
    } catch (error, stackTrace) {
      _log.warning(
        'An incoming planner document could not be opened',
        error: error,
        stackTrace: stackTrace,
      );
      _onError?.call(error);
    } finally {
      _opening.remove(uri.path);
    }
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
  }
}

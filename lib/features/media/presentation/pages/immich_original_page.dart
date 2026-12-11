import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// An Immich photo's original file, loaded from the server when the page
/// opens and kept in memory only while it shows. The viewer itself shows
/// the Immich preview; this is its "View original" action.
class ImmichOriginalPage extends StatefulWidget {
  const ImmichOriginalPage({super.key, required this.load, this.title});

  /// Loads the original; null when the account has no key here. Failures
  /// throw and show as "could not load".
  final Future<Uint8List?> Function() load;

  /// The file name, when the row has one.
  final String? title;

  @override
  State<ImmichOriginalPage> createState() => _ImmichOriginalPageState();
}

class _ImmichOriginalPageState extends State<ImmichOriginalPage> {
  late final Future<Uint8List?> _bytes = widget.load();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final failed = Center(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s24),
        child: Text(
          context.l10n.media_immich_originalFailed,
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title ?? context.l10n.media_immich_viewOriginal),
      ),
      body: FutureBuilder<Uint8List?>(
        future: _bytes,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final bytes = snapshot.data;
          if (bytes == null) return failed;
          return InteractiveViewer(
            maxScale: 8,
            child: Center(
              // A format the engine cannot decode (RAW) says so too.
              child: Image.memory(
                bytes,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => failed,
              ),
            ),
          );
        },
      ),
    );
  }
}

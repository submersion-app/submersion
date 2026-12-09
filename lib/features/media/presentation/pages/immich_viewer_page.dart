import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:submersion/features/media/data/immich/immich_api.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Full-screen, swipeable preview of Immich photos. Videos show their poster
/// frame; "Open in Immich" plays them in the server's web app.
class ImmichViewerPage extends StatefulWidget {
  const ImmichViewerPage({
    super.key,
    required this.api,
    required this.assets,
    required this.initialIndex,
  });

  final ImmichApi api;
  final List<ImmichAsset> assets;
  final int initialIndex;

  @override
  State<ImmichViewerPage> createState() => _ImmichViewerPageState();
}

class _ImmichViewerPageState extends State<ImmichViewerPage> {
  late final _controller = PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final asset = widget.assets[_index];
    return Scaffold(
      appBar: AppBar(
        title: Text('${_index + 1} / ${widget.assets.length}'),
        actions: [
          IconButton(
            tooltip: context.l10n.media_immich_openInImmich,
            icon: const Icon(Icons.open_in_new),
            onPressed: () => launchUrl(
              Uri.parse('${widget.api.settings.serverUrl}/photos/${asset.id}'),
              mode: LaunchMode.externalApplication,
            ),
          ),
        ],
      ),
      body: PageView.builder(
        controller: _controller,
        itemCount: widget.assets.length,
        onPageChanged: (i) => setState(() => _index = i),
        itemBuilder: (context, i) => InteractiveViewer(
          child: Center(
            child: CachedNetworkImage(
              imageUrl: widget.api.thumbnailUrl(
                widget.assets[i].id,
                preview: true,
              ),
              httpHeaders: widget.api.headers,
              fit: BoxFit.contain,
              placeholder: (_, _) => const CircularProgressIndicator(),
              errorWidget: (_, _, _) => const Icon(Icons.broken_image_outlined),
            ),
          ),
        ),
      ),
    );
  }
}

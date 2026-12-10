import 'package:flutter/material.dart';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/media/data/immich/immich_api.dart';
import 'package:submersion/features/media/data/immich/immich_settings.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/network_video_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';
import 'package:submersion/features/media/presentation/widgets/immich_load_state.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// The longest reach before or after a dive, in minutes.
const _maxMinutes = 720;

/// [text] as a whole number of minutes from 0 to [_maxMinutes], else null.
int? _minutes(String text) =>
    switch (readNumber(text, integer: true, allowNegative: false)) {
      NumberValue(:final value) when value <= _maxMinutes => value.round(),
      _ => null,
    };

/// Sets up the Immich server whose photos show on dive pages.
class ImmichSettingsPage extends ConsumerStatefulWidget {
  const ImmichSettingsPage({super.key});

  @override
  ConsumerState<ImmichSettingsPage> createState() => _ImmichSettingsPageState();
}

class _ImmichSettingsPageState extends ConsumerState<ImmichSettingsPage> {
  final _url = TextEditingController();
  final _key = TextEditingController();
  final _before = TextEditingController(text: '30');
  final _after = TextEditingController(text: '60');
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    ref.read(immichSettingsProvider.future).then((s) {
      if (s == null || !mounted) return;
      setState(() {
        _url.text = s.serverUrl;
        _key.text = s.apiKey;
        _before.text = '${s.minutesBefore}';
        _after.text = '${s.minutesAfter}';
      });
    });
  }

  @override
  void dispose() {
    for (final c in [_url, _key, _before, _after]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save(int minutesBefore, int minutesAfter) async {
    final settings = ImmichSettings(
      serverUrl: ImmichSettings.normalizeUrl(_url.text),
      apiKey: _key.text.trim(),
      minutesBefore: minutesBefore,
      minutesAfter: minutesAfter,
    );
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final name = await ImmichApi(
        client: ref.read(httpClientProvider),
        settings: settings,
      ).userName();
      await ref.read(immichSettingsProvider.notifier).save(settings);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.media_immich_connectedAs(name))),
      );
    } on Object catch (e) {
      // Also an address Uri.parse refuses, which never reaches the server.
      if (mounted) setState(() => _error = immichErrorText(context.l10n, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Forgets the server, and the photos and videos cached from it. The
  /// caches are not kept per source, so other sources' files go too and
  /// download again when shown.
  Future<void> _disconnect() async {
    await ref.read(immichSettingsProvider.notifier).clear();
    _key.clear();
    await DefaultCacheManager().emptyCache();
    await ref.read(networkVideoCacheProvider).clear();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final connected = ref.watch(immichSettingsProvider).value != null;
    final before = _minutes(_before.text);
    final after = _minutes(_after.text);
    final plainHttp = ImmichSettings.normalizeUrl(
      _url.text,
    ).startsWith('http://');
    return Scaffold(
      appBar: AppBar(title: Text(l10n.media_immich_title)),
      body: ListView(
        padding: const EdgeInsets.all(Spacing.s16),
        children: [
          Text(l10n.media_immich_description),
          const SizedBox(height: Spacing.s16),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            autocorrect: false,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: l10n.media_immich_serverUrl,
              hintText: 'https://photos.example.com',
              helperText: plainHttp ? l10n.media_immich_httpWarning : null,
            ),
          ),
          const SizedBox(height: Spacing.s12),
          TextField(
            controller: _key,
            obscureText: true,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: l10n.media_immich_apiKey,
              helperText: l10n.media_immich_apiKeyHelp,
              helperMaxLines: 3,
            ),
          ),
          const SizedBox(height: Spacing.s12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _before,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: l10n.media_immich_minutesBefore,
                    errorText: before == null
                        ? l10n.media_immich_minutesInvalid
                        : null,
                  ),
                ),
              ),
              const SizedBox(width: Spacing.s12),
              Expanded(
                child: TextField(
                  controller: _after,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: l10n.media_immich_minutesAfter,
                    errorText: after == null
                        ? l10n.media_immich_minutesInvalid
                        : null,
                  ),
                ),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: Spacing.s12),
            Row(
              children: [
                Icon(
                  Icons.error_outline,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: Spacing.s8),
                Expanded(child: Text(_error!)),
              ],
            ),
          ],
          const SizedBox(height: Spacing.s16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (connected)
                TextButton(
                  onPressed: _busy ? null : _disconnect,
                  child: Text(l10n.media_immich_disconnect),
                ),
              const SizedBox(width: Spacing.s8),
              FilledButton(
                onPressed: _busy || before == null || after == null
                    ? null
                    : () => _save(before, after),
                child: Text(l10n.media_immich_save),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

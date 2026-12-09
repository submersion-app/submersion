import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/media/data/immich/immich_api.dart';
import 'package:submersion/features/media/data/immich/immich_settings.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Sets up the Immich server whose photos show on dive and trip pages.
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
      _url.text = s.serverUrl;
      _key.text = s.apiKey;
      _before.text = '${s.minutesBefore}';
      _after.text = '${s.minutesAfter}';
    });
  }

  @override
  void dispose() {
    for (final c in [_url, _key, _before, _after]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final settings = ImmichSettings(
      serverUrl: ImmichSettings.normalizeUrl(_url.text),
      apiKey: _key.text.trim(),
      minutesBefore: int.tryParse(_before.text) ?? 30,
      minutesAfter: int.tryParse(_after.text) ?? 60,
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
    } on ImmichException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disconnect() async {
    await ref.read(immichSettingsProvider.notifier).clear();
    _key.clear();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final connected = ref.watch(immichSettingsProvider).value != null;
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
            decoration: InputDecoration(
              labelText: l10n.media_immich_serverUrl,
              hintText: 'https://photos.example.com',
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
                  decoration: InputDecoration(
                    labelText: l10n.media_immich_minutesBefore,
                  ),
                ),
              ),
              const SizedBox(width: Spacing.s12),
              Expanded(
                child: TextField(
                  controller: _after,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: l10n.media_immich_minutesAfter,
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
                onPressed: _busy ? null : _save,
                child: Text(l10n.media_immich_save),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

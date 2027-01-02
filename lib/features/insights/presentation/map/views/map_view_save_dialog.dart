import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/insights/domain/map/map_view.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_view_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

const _log = LoggerService('MapViewDialogs');

/// What is wrong with a view's name, in words; null for nothing.
String? mapViewNameError(AppLocalizations l10n, MapViewNameProblem? problem) =>
    switch (problem) {
      null => null,
      MapViewNameProblem.needed => l10n.insights_map_view_nameNeeded,
      MapViewNameProblem.tooLong => l10n.insights_map_view_nameTooLong(
        kMapViewNameMax,
      ),
      MapViewNameProblem.inUse => l10n.insights_map_view_nameInUse,
    };

/// Saves the map as it is set up now as a view of the diver's.
Future<void> showMapViewSaveDialog(
  BuildContext context,
  MapViewCamera Function() readCamera,
) => showDialog<void>(
  context: context,
  builder: (_) => _SaveDialog(readCamera: readCamera),
);

class _SaveDialog extends ConsumerStatefulWidget {
  const _SaveDialog({required this.readCamera});

  final MapViewCamera Function() readCamera;

  @override
  ConsumerState<_SaveDialog> createState() => _SaveDialogState();
}

class _SaveDialogState extends ConsumerState<_SaveDialog> {
  final _name = TextEditingController();
  bool _place = true;
  bool _saving = false;
  String? _nameError;
  bool _failed = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final l10n = context.l10n;
    final views = ref.read(insightsMapViewsProvider);
    final problem = mapViewNameProblem(_name.text, [
      for (final v in views) v.name,
    ]);
    InsightsMapView? replaced;
    if (problem == MapViewNameProblem.inUse) {
      final taken = sameMapViewName(_name.text, [
        for (final v in views) v.name,
      ]);
      replaced = views.firstWhere((v) => v.name == taken);
      if (!await _confirmReplace(replaced.name)) return;
      if (!mounted) return;
    } else if (problem != null) {
      setState(() => _nameError = mapViewNameError(l10n, problem));
      return;
    }
    final diverId = ref.read(mapViewDiverProvider);
    if (diverId == null) {
      setState(() => _failed = true);
      return;
    }
    setState(() {
      _saving = true;
      _failed = false;
    });
    final repository = ref.read(insightsMapViewRepositoryProvider);
    final last = ref.read(lastMapViewIdProvider.notifier);
    final config = encodeMapViewConfig(
      ref.read(currentMapViewSetupProvider),
      _place ? widget.readCamera() : null,
    );
    try {
      // A view another device deleted while the question was up cannot be
      // replaced: the setup is saved as a new one of that name.
      final kept =
          replaced != null &&
          await repository.replaceConfig(replaced.id, config);
      final id = kept
          ? replaced.id
          : await repository.create(
              diverId: diverId,
              name: _name.text.trim(),
              config: config,
            );
      last.state = id;
      if (mounted) Navigator.of(context).pop();
    } catch (e, stackTrace) {
      _log.error('Failed to save a map view', error: e, stackTrace: stackTrace);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _failed = true;
      });
    }
  }

  Future<bool> _confirmReplace(String name) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) {
          final l10n = context.l10n;
          return AlertDialog(
            title: Text(l10n.insights_map_view_replaceTitle),
            content: Text(l10n.insights_map_view_replaceBody(name)),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(l10n.common_action_cancel),
              ),
              FilledButton(
                key: const ValueKey('insights_map_view_replaceButton'),
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(l10n.insights_map_view_replace),
              ),
            ],
          );
        },
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(l10n.insights_map_view_saveTitle),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const ValueKey('insights_map_view_saveName'),
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: l10n.connections_savedMap_nameLabel,
              errorText: _nameError,
            ),
            onChanged: (_) {
              if (_nameError != null) setState(() => _nameError = null);
            },
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: Spacing.s8),
          SwitchListTile(
            key: const ValueKey('insights_map_view_rememberPlace'),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.insights_map_view_rememberPlace),
            value: _place,
            onChanged: (v) => setState(() => _place = v),
          ),
          Text(
            l10n.insights_map_view_keeps,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (_failed) MapViewFailure(l10n.insights_map_view_saveFailed),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.common_action_cancel),
        ),
        FilledButton(
          key: const ValueKey('insights_map_view_saveButton'),
          onPressed: _saving ? null : _save,
          child: Text(l10n.common_action_save),
        ),
      ],
    );
  }
}

/// A write that failed, said where the diver is looking.
class MapViewFailure extends StatelessWidget {
  const MapViewFailure(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.s8),
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 18, color: theme.colorScheme.error),
          const SizedBox(width: Spacing.s8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

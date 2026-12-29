import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/marine_life/domain/entities/species_cover.dart';
import 'package:submersion/features/marine_life/domain/species_cover_folder_plan.dart';
import 'package:submersion/features/marine_life/presentation/helpers/species_cover_folder_picker.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_cover_folder_providers.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_cover_folder_row.dart';
import 'package:submersion/features/media/data/services/media_file_types.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/middle_ellipsis_text.dart';

/// Sets many species covers from a folder of pictures named after species
/// (issue #5694): lists what each file matches, and sets the ticked ones once
/// the diver confirms.
class SpeciesCoverFolderPage extends ConsumerStatefulWidget {
  const SpeciesCoverFolderPage({super.key, this.folder});

  /// The folder to read, or null to ask for one here.
  final String? folder;

  @override
  ConsumerState<SpeciesCoverFolderPage> createState() =>
      _SpeciesCoverFolderPageState();
}

class _SpeciesCoverFolderPageState
    extends ConsumerState<SpeciesCoverFolderPage> {
  /// From this width the file name stands beside the species.
  static const _wideFrom = 700.0;

  late String? _folder = widget.folder;
  bool _showsUnmatched = false;

  Future<void> _chooseFolder() async {
    final folder = await pickSpeciesCoverFolder(context, ref);
    if (folder == null || !mounted) return;
    // The same folder again is read again: its files may have changed.
    if (folder == _folder) ref.invalidate(speciesCoverFolderProvider(folder));
    setState(() {
      _folder = folder;
      _showsUnmatched = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final folder = _folder;
    final state = folder == null
        ? null
        : ref.watch(speciesCoverFolderProvider(folder));
    final review = switch (state?.value) {
      FolderCoverReview(:final plan) when plan.rows.isNotEmpty => plan,
      _ => null,
    };
    return Scaffold(
      appBar: AppBar(title: Text(l10n.marineLife_coverFolder_title)),
      body: state == null
          ? _message(
              l10n.marineLife_coverFolder_rule,
              button: l10n.marineLife_coverFolder_choose,
            )
          : state.when(
              // A folder read again shows the spinner, not the old result.
              skipLoadingOnRefresh: false,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) => _message(l10n.common_error_tryAgain),
              data: _body,
            ),
      bottomNavigationBar: review == null ? null : _setButton(review),
    );
  }

  Widget _body(FolderCoverState state) {
    final l10n = context.l10n;
    return switch (state) {
      FolderCoverUnreadable() => _message(
        l10n.marineLife_coverFolder_unreadable,
      ),
      FolderCoverReview(:final plan, :final partial)
          when plan.photoCount == 0 =>
        _message(
          l10n.marineLife_coverFolder_noPhotos,
          detail: partial ? _partialNote : null,
        ),
      FolderCoverReview() => _review(state),
      FolderCoverSetting(:final done, :final total) => _progress(done, total),
      FolderCoverDone() => _result(state),
    };
  }

  String get _partialNote =>
      context.l10n.marineLife_coverFolder_partial(maxScannedMediaFiles);

  SpeciesCoverFolderNotifier get _notifier =>
      ref.read(speciesCoverFolderProvider(_folder!).notifier);

  /// One thing to say, over the button that chooses a folder.
  Widget _message(String text, {String? detail, String? button}) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(Spacing.s24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: _messageLines(text, detail: detail, button: button),
      ),
    ),
  );

  List<Widget> _messageLines(String text, {String? detail, String? button}) => [
    Text(
      text,
      style: Theme.of(context).textTheme.titleMedium,
      textAlign: TextAlign.center,
    ),
    if (detail != null) ...[
      const SizedBox(height: Spacing.s8),
      Text(detail, textAlign: TextAlign.center),
    ],
    const SizedBox(height: Spacing.s16),
    OutlinedButton.icon(
      onPressed: _chooseFolder,
      icon: const Icon(Icons.folder_open),
      label: Text(button ?? context.l10n.marineLife_coverFolder_another),
    ),
  ];

  Widget _review(FolderCoverReview review) {
    final l10n = context.l10n;
    final FolderCoverReview(:plan, :scan, :partial) = review;
    final nothingMatched = plan.rows.isEmpty;
    final showsUnmatched = _showsUnmatched || nothingMatched;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= _wideFrom;
        return CustomScrollView(
          slivers: [
            if (partial)
              SliverToBoxAdapter(
                child: ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: Text(_partialNote),
                ),
              ),
            if (nothingMatched)
              SliverPadding(
                padding: const EdgeInsets.all(Spacing.s24),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    children: _messageLines(
                      l10n.marineLife_coverFolder_noMatch,
                      detail: l10n.marineLife_coverFolder_rule,
                    ),
                  ),
                ),
              ),
            ..._section(
              l10n.marineLife_coverFolder_ready(plan.ready.length),
              plan.ready,
              scan: scan,
              covered: false,
              wide: wide,
            ),
            ..._section(
              l10n.marineLife_coverFolder_covered(plan.covered.length),
              plan.covered,
              scan: scan,
              covered: true,
              wide: wide,
            ),
            if (plan.unmatched.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: Semantics(
                  expanded: showsUnmatched,
                  child: ListTile(
                    title: Text(
                      l10n.marineLife_coverFolder_unmatched(
                        plan.unmatched.length,
                      ),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    trailing: nothingMatched
                        ? null
                        : Icon(
                            showsUnmatched
                                ? Icons.expand_less
                                : Icons.expand_more,
                          ),
                    onTap: nothingMatched
                        ? null
                        : () => setState(
                            () => _showsUnmatched = !_showsUnmatched,
                          ),
                  ),
                ),
              ),
              // A sliver of its own, since a folder may hold thousands.
              if (showsUnmatched)
                SliverList.builder(
                  itemCount: plan.unmatched.length,
                  itemBuilder: (context, index) => Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Spacing.s16,
                      vertical: Spacing.s4,
                    ),
                    child: MiddleEllipsisText(
                      p.basename(plan.unmatched[index]),
                    ),
                  ),
                ),
            ],
          ],
        );
      },
    );
  }

  List<Widget> _section(
    String title,
    List<FolderCoverRow> rows, {
    required Object scan,
    required bool covered,
    required bool wide,
  }) {
    if (rows.isEmpty) return const [];
    final ticked = rows.where((row) => row.ticked).length;
    final all = ticked == rows.length;
    return [
      SliverToBoxAdapter(
        child: CheckboxListTile(
          key: ValueKey('cover_section_${covered ? 'covered' : 'ready'}'),
          tristate: true,
          value: all ? true : (ticked == 0 ? false : null),
          onChanged: (_) =>
              _notifier.toggleSection(covered: covered, ticked: !all),
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(title, style: Theme.of(context).textTheme.titleSmall),
        ),
      ),
      SliverList.builder(
        itemCount: rows.length,
        itemBuilder: (context, index) {
          final row = rows[index];
          return SpeciesCoverFolderRow(
            key: ValueKey('cover_row_${row.species.id}'),
            row: row,
            scan: scan,
            wide: wide,
            onToggle: () => _notifier.toggle(row.species.id),
            onChoose: (path) => _notifier.choose(row.species.id, path),
          );
        },
      ),
      const SliverToBoxAdapter(child: Divider()),
    ];
  }

  Widget _setButton(FolderCoverPlan plan) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(Spacing.s16),
      child: FilledButton(
        key: const ValueKey('cover_folder_set'),
        onPressed: plan.tickedCount == 0 ? null : () => _notifier.apply(),
        child: Text(context.l10n.marineLife_coverFolder_set(plan.tickedCount)),
      ),
    ),
  );

  Widget _progress(int done, int total) => Center(
    child: Padding(
      padding: const EdgeInsets.all(Spacing.s24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LinearProgressIndicator(value: done / total),
          const SizedBox(height: Spacing.s16),
          Text(context.l10n.marineLife_coverFolder_setting(done, total)),
        ],
      ),
    ),
  );

  Widget _result(FolderCoverDone result) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final failures = result.failures.entries.toList();
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(Spacing.s24),
          sliver: SliverToBoxAdapter(
            child: Semantics(
              liveRegion: true,
              child: Column(
                children: _messageLines(
                  l10n.marineLife_coverFolder_done(result.count),
                ),
              ),
            ),
          ),
        ),
        if (failures.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: ListTile(
              leading: Icon(
                Icons.error_outline,
                color: theme.colorScheme.error,
              ),
              title: Text(
                l10n.marineLife_coverFolder_failed(failures.length),
                style: theme.textTheme.titleSmall,
              ),
            ),
          ),
          SliverList.builder(
            itemCount: failures.length,
            itemBuilder: (context, index) => ListTile(
              title: MiddleEllipsisText(p.basename(failures[index].key)),
              subtitle: Text(switch (failures[index].value) {
                FileSystemException() => l10n.marineLife_coverFolder_missing,
                SpeciesCoverChangedException() =>
                  l10n.marineLife_coverFolder_changed,
                _ => l10n.marineLife_coverFolder_refused,
              }),
            ),
          ),
        ],
      ],
    );
  }
}

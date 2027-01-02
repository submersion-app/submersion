import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The debug log exactly as it is sent, for the diver to read first.
class ReportLogPage extends ConsumerStatefulWidget {
  const ReportLogPage({super.key});

  @override
  ConsumerState<ReportLogPage> createState() => _ReportLogPageState();
}

class _ReportLogPageState extends ConsumerState<ReportLogPage> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final log = ref.watch(debugLogSnapshotProvider);
    final snapshot = log.current;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.problemReport_logTitle)),
      body: SafeArea(
        child: switch (snapshot) {
          _ when log.isLoading => const Center(
            child: CircularProgressIndicator(),
          ),
          null => _Message(text: l10n.problemReport_logFailed),
          _ when snapshot.isEmpty => _Message(
            text: l10n.problemReport_logEmpty,
          ),
          _ => Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(Spacing.s16),
                child: TextField(
                  controller: _search,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    hintText: l10n.problemReport_logSearch,
                    prefixIcon: const Icon(Icons.search),
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              Expanded(
                child: _Lines(
                  // The lines are split once, so another log starts anew.
                  key: ObjectKey(snapshot),
                  text: snapshot.text,
                  search: _search,
                ),
              ),
            ],
          ),
        },
      ),
    );
  }
}

/// The lines that contain what [search] holds, regardless of case.
class _Lines extends StatefulWidget {
  const _Lines({super.key, required this.text, required this.search});

  final String text;
  final TextEditingController search;

  @override
  State<_Lines> createState() => _LinesState();
}

class _LinesState extends State<_Lines> {
  late final _all = widget.text.split('\n');
  late final _folded = [for (final line in _all) line.toLowerCase()];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.search,
    builder: (context, _) {
      final wanted = widget.search.text.trim().toLowerCase();
      final lines = wanted.isEmpty
          ? _all
          : [
              for (final (index, line) in _folded.indexed)
                if (line.contains(wanted)) _all[index],
            ];
      if (lines.isEmpty) {
        return _Message(text: context.l10n.problemReport_logNoMatch);
      }
      final style = Theme.of(
        context,
      ).textTheme.bodySmall?.copyWith(fontFamily: 'monospace');
      return Scrollbar(
        child: SelectionArea(
          child: ListView.builder(
            primary: true,
            padding: const EdgeInsets.fromLTRB(
              Spacing.s16,
              0,
              Spacing.s16,
              Spacing.s16,
            ),
            itemCount: lines.length,
            itemBuilder: (_, index) => Padding(
              padding: const EdgeInsets.only(bottom: Spacing.s4),
              // The log is English in every language.
              child: Text(
                lines[index],
                style: style,
                textDirection: TextDirection.ltr,
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _Message extends StatelessWidget {
  const _Message({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(Spacing.s24),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );
}

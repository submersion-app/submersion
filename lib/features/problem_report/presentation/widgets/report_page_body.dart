import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// Widest a report page's content gets: longer lines are hard to read.
const _maxContentWidth = 640.0;

/// The scrolling, width-limited column the report pages share.
class ReportPageBody extends StatelessWidget {
  const ReportPageBody({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(Spacing.s16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _maxContentWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    ),
  );
}

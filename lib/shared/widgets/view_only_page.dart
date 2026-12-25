import 'package:flutter/material.dart';

import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/explained_page.dart';

/// Shown in place of a screen that changes the logbook, in a browser that
/// was connected to view it only (issue #4165).
class ViewOnlyPage extends StatelessWidget {
  const ViewOnlyPage({super.key});

  @override
  Widget build(BuildContext context) => ExplainedPage(
    icon: Icons.visibility_outlined,
    title: context.l10n.viewOnly_title,
    body: context.l10n.viewOnly_page_body,
  );
}

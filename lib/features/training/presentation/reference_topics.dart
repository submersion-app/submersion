import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/router/training_locations.dart';
import 'package:submersion/features/training/presentation/pages/flags_page.dart';
import 'package:submersion/features/training/presentation/pages/hand_signals_page.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The topics Training's Reference tab lists (#5864), in their on-screen
/// order. A new topic adds an entry here, its words and its page below.
enum ReferenceTopic {
  handSignals('hand-signals', Icons.front_hand),
  flags('flags-and-shapes', Icons.flag_outlined);

  const ReferenceTopic(this.id, this.icon);

  /// The topic's part of its address, and its selection in the desktop split.
  final String id;

  /// The icon its row in the list leads with.
  final IconData icon;

  /// The topic's own page, under the Reference tab's address.
  String get path => '${TrainingTab.reference.path}/$id';

  /// The topic [id] names, or null for one that does not exist.
  static ReferenceTopic? byId(String id) {
    for (final topic in values) {
      if (topic.id == id) return topic;
    }
    return null;
  }
}

/// [topic]'s name in the list and on its page.
String referenceTopicTitle(AppLocalizations l10n, ReferenceTopic topic) =>
    switch (topic) {
      ReferenceTopic.handSignals => l10n.training_reference_handSignals_title,
      ReferenceTopic.flags => l10n.training_reference_flags_title,
    };

/// The line under [topic]'s name in the list: what it covers.
String referenceTopicSubtitle(AppLocalizations l10n, ReferenceTopic topic) =>
    switch (topic) {
      ReferenceTopic.handSignals =>
        l10n.training_reference_handSignals_subtitle,
      ReferenceTopic.flags => l10n.training_reference_flags_subtitle,
    };

/// [topic]'s page: [embedded] in the desktop detail pane, or on its own.
Widget referenceTopicPage(ReferenceTopic topic, {bool embedded = false}) =>
    switch (topic) {
      ReferenceTopic.handSignals => HandSignalsPage(embedded: embedded),
      ReferenceTopic.flags => FlagsPage(embedded: embedded),
    };

/// The route under the Reference tab's that opens one topic as a page of its
/// own, as a phone does. An address naming no topic returns to the list.
GoRoute referenceTopicRoute() => GoRoute(
  path: ':topicId',
  name: 'referenceTopic',
  redirect: (_, state) =>
      ReferenceTopic.byId(state.pathParameters['topicId']!) == null
      ? TrainingTab.reference.path
      : null,
  builder: (_, state) => referenceTopicPage(
    ReferenceTopic.byId(state.pathParameters['topicId']!)!,
  ),
);

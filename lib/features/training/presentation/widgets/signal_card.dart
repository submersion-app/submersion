import 'package:flutter/material.dart';

import 'package:submersion/features/training/domain/signal_catalogue.dart';
import 'package:submersion/features/training/presentation/reference_picture.dart';
import 'package:submersion/features/training/presentation/signal_strings.dart';
import 'package:submersion/features/training/presentation/widgets/reference_card.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// One signal of the hand signals reference (#5864): its square
/// illustration, then its name, how to make it and what it means.
class SignalCard extends StatelessWidget {
  const SignalCard({super.key, required this.entry});

  final SignalEntry entry;

  @override
  Widget build(BuildContext context) {
    final text = signalText(context.l10n, entry);
    return ReferenceCard(
      picture: AssetPicture(entry.assetPath, fit: BoxFit.cover),
      frameAspectRatio: 1,
      title: text.name,
      lines: [text.how, text.means],
    );
  }
}

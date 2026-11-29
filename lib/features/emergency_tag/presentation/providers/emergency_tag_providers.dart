import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/emergency_tag/domain/entities/emergency_tag_choices.dart';

/// What the current diver puts on their emergency tag, from their diver row.
final myEmergencyTagChoicesProvider = FutureProvider<EmergencyTagChoices>((
  ref,
) async {
  final diver = await ref.watch(currentDiverProvider.future);
  return EmergencyTagChoices.fromJson(diver?.emergencyTagShare);
});

/// [diver] with [choices] stored as its emergency tag choices.
Diver withEmergencyTagChoices(Diver diver, EmergencyTagChoices choices) =>
    diver.copyWith(emergencyTagShare: choices.toJson());

/// Saves [choices] on the row of the diver with [diverId], where they sync
/// with it.
///
/// It takes the [container] rather than a widget's ref so that a save the
/// page started still completes after the diver leaves the page, and the
/// diver's id rather than the current diver so that a save still waiting
/// when the active profile changes lands on the diver it was made for. The
/// row is read when the save runs, so it carries any change made since.
Future<void> saveMyEmergencyTagChoices(
  ProviderContainer container,
  String diverId,
  EmergencyTagChoices choices,
) async {
  final diver = await container.read(diverByIdProvider(diverId).future);
  if (diver == null) return;
  await container
      .read(diverListNotifierProvider.notifier)
      .updateDiver(withEmergencyTagChoices(diver, choices));
}

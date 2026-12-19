/// The groups of the hand signals reference (#5864), in the order a
/// course teaches them and the screen shows them.
enum SignalGroup { basics, air, buddy, problems, surface, light }

/// One entry of the hand signals reference: a hand, surface or light
/// signal. Its words live in the app's translations and its illustration in
/// [assetPath]; the entry itself holds only what ties them together.
class SignalEntry {
  const SignalEntry(this.id, this.group);

  /// Names the entry's illustration and, in camel case, its translation keys.
  final String id;

  final SignalGroup group;

  /// The entry's illustration. Credits for each one are in
  /// `assets/licenses/signal_illustrations.txt`.
  String get assetPath => 'assets/signals/$id.png';
}

/// Every entry, grouped, in on-screen order. Where agencies teach more than
/// one form of a signal, the illustration shows the RSTC common form; the
/// screen tells divers to agree on signals at the briefing.
const List<SignalEntry> kSignalCatalogue = [
  SignalEntry('ok', SignalGroup.basics),
  SignalEntry('problem', SignalGroup.basics),
  SignalEntry('up', SignalGroup.basics),
  SignalEntry('down', SignalGroup.basics),
  SignalEntry('stop', SignalGroup.basics),
  SignalEntry('slow_down', SignalGroup.basics),
  SignalEntry('level_off', SignalGroup.basics),
  SignalEntry('low_on_air', SignalGroup.air),
  SignalEntry('out_of_air', SignalGroup.air),
  SignalEntry('share_air', SignalGroup.air),
  SignalEntry('check_gas', SignalGroup.air),
  SignalEntry('stay_together', SignalGroup.buddy),
  SignalEntry('follow_me', SignalGroup.buddy),
  SignalEntry('look', SignalGroup.buddy),
  SignalEntry('turn_around', SignalGroup.buddy),
  SignalEntry('ear_problem', SignalGroup.problems),
  SignalEntry('cramp', SignalGroup.problems),
  SignalEntry('cold', SignalGroup.problems),
  SignalEntry('dizzy', SignalGroup.problems),
  SignalEntry('surface_ok_head', SignalGroup.surface),
  SignalEntry('surface_ok_arms', SignalGroup.surface),
  SignalEntry('surface_distress', SignalGroup.surface),
  SignalEntry('light_ok', SignalGroup.light),
  SignalEntry('light_attention', SignalGroup.light),
  SignalEntry('light_emergency', SignalGroup.light),
];

/// [group]'s entries, in on-screen order.
List<SignalEntry> signalsIn(SignalGroup group) =>
    kSignalCatalogue.where((e) => e.group == group).toList();

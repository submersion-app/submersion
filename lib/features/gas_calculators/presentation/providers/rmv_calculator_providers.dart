import 'package:equatable/equatable.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/gas_calculators/domain/rmv_calculation.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

// ═══════════════════════════════════════════════════════════════════════════
// RMV Calculator State (issue #6160)
// ═══════════════════════════════════════════════════════════════════════════

/// What the RMV calculator holds.
class RmvCalculatorState extends Equatable {
  final RmvInputs inputs;

  /// The chosen dive's name for the diver; null while they enter values
  /// themselves.
  final String? diveLabel;

  /// Counts the times the figures were replaced from outside the fields (a
  /// dive, a cylinder chip, a reset), so the fields start over with them.
  final int revision;

  /// Counts the times an edited cylinder changed the time and depth of the
  /// chosen dive, so those two fields start over with the new figures.
  final int timeRevision;

  const RmvCalculatorState({
    required this.inputs,
    this.diveLabel,
    this.revision = 0,
    this.timeRevision = 0,
  });

  @override
  List<Object?> get props => [inputs, diveLabel, revision, timeRevision];
}

class RmvCalculatorNotifier extends StateNotifier<RmvCalculatorState> {
  RmvCalculatorNotifier() : super(RmvCalculatorState(inputs: RmvInputs()));

  void _replace(RmvInputs inputs, {String? diveLabel}) =>
      state = RmvCalculatorState(
        inputs: inputs,
        diveLabel: diveLabel,
        revision: state.revision + 1,
        timeRevision: state.timeRevision,
      );

  void _edit(RmvInputs inputs, {bool newTime = false}) =>
      state = RmvCalculatorState(
        inputs: inputs,
        diveLabel: state.diveLabel,
        revision: state.revision,
        timeRevision: state.timeRevision + (newTime ? 1 : 0),
      );

  /// Counts what decides the dive: a choice or a reset. A dive still loading
  /// for an older one comes too late.
  int _choice = 0;

  /// Fills in the figures of [dive], shown to the diver as [label].
  void useDive(Dive dive, {required String label}) {
    final inputs = RmvInputs.fromDive(dive);
    _choice++;
    _replace(inputs, diveLabel: label);
  }

  /// [useDive] for a dive that [read] still has to load. It fills in nothing
  /// once another dive was chosen, the fields were reset, or another diver
  /// became active, which disposes this notifier. [onFailed] says that the
  /// dive could not be loaded, unless it came too late for that as well.
  Future<void> loadDive(
    Future<Dive?> Function() read, {
    required String label,
    required void Function() onFailed,
  }) async {
    final choice = ++_choice;
    bool tooLate() => !mounted || choice != _choice;
    try {
      final dive = await read();
      if (tooLate()) return;
      if (dive == null) return onFailed();
      useDive(dive, label: label);
    } catch (_) {
      if (!tooLate()) onFailed();
      rethrow;
    }
  }

  /// Back to empty fields.
  void reset() {
    _choice++;
    _replace(RmvInputs());
  }

  void setMinutes(double? value) => _edit(state.inputs.withMinutes(value));

  void setAvgDepth(double? meters) => _edit(state.inputs.withAvgDepth(meters));

  void setStart(int cylinder, double? bar) => _editCylinder(
    cylinder,
    (c) => c.withPressures(start: bar, end: c.endBar),
  );

  void setEnd(int cylinder, double? bar) => _editCylinder(
    cylinder,
    (c) => c.withPressures(start: c.startBar, end: bar),
  );

  void setSize(
    int cylinder, {
    double? volumeLiters,
    double? workingBar,
    double? ratedCuft,
  }) => _editCylinder(
    cylinder,
    (c) => c.withSize(
      volumeLiters: volumeLiters,
      workingPressureBar: workingBar,
      ratedCuft: ratedCuft,
    ),
  );

  /// A cylinder picked from the list rather than typed.
  void pickSize(
    int cylinder, {
    required double volumeLiters,
    required double workingBar,
    double? ratedCuft,
  }) => _replace(
    state.inputs.withCylinder(
      cylinder,
      state.inputs.cylinders[cylinder].withSize(
        volumeLiters: volumeLiters,
        workingPressureBar: workingBar,
        ratedCuft: ratedCuft,
      ),
    ),
    diveLabel: state.diveLabel,
  );

  void _editCylinder(int index, RmvCylinder Function(RmvCylinder) change) {
    final before = state.inputs;
    final after = before.withCylinder(index, change(before.cylinders[index]));
    _edit(after, newTime: after.minutes != before.minutes);
  }
}

/// Kept while the app is open, like the other calculators' inputs, but
/// started over for another diver: a dive is one diver's.
final rmvCalculatorProvider =
    StateNotifierProvider<RmvCalculatorNotifier, RmvCalculatorState>((ref) {
      ref.watch(currentDiverIdProvider);
      return RmvCalculatorNotifier();
    });

final rmvOutcomeProvider = Provider<RmvOutcome>(
  (ref) => computeRmv(
    ref.watch(rmvCalculatorProvider.select((s) => s.inputs)),
    ref.watch(gasModelProvider),
  ),
);

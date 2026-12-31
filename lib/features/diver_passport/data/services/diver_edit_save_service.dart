import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/change_log/record_sitting_writer.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';

/// Writes the diver passport's editing sitting: its changed values, in one
/// transaction and one History entry labelled with the cards it changed.
class DiverEditSaveService {
  DiverEditSaveService(this._divers);

  final DiverRepository _divers;

  /// Saves [apply] onto diver [diverId] as stored now, so a value changed
  /// underneath (a sync, another profile page) is kept. Returns the diver
  /// before and after, or null when nothing changed. Throws [StateError]
  /// when the diver no longer exists.
  Future<({Diver before, Diver after})?> save({
    required String diverId,
    required Diver Function(Diver stored) apply,
    required Iterable<String> changedCardIds,
  }) => writeRecordSitting<Diver>(
    table: 'divers',
    recordId: diverId,
    changedCardIds: changedCardIds,
    read: () => _divers.getDiverById(diverId),
    apply: apply,
    write: (_, merged) => _divers.updateDiver(merged),
  );
}

final diverEditSaveServiceProvider = Provider<DiverEditSaveService>(
  (ref) => DiverEditSaveService(ref.watch(diverRepositoryProvider)),
);

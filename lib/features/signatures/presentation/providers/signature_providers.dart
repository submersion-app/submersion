import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/providers/ref_invalidate_on_change.dart';
import 'package:submersion/features/signatures/data/services/signature_storage_service.dart';
import 'package:submersion/features/signatures/domain/entities/signature.dart';

/// Provider for the signature storage service
final signatureStorageServiceProvider = Provider<SignatureStorageService>(
  (ref) => SignatureStorageService(),
);

/// Provider to get signature for a specific dive
final signatureForDiveProvider = FutureProvider.family<Signature?, String>((
  ref,
  diveId,
) async {
  final service = ref.watch(signatureStorageServiceProvider);
  ref.invalidateSelfWhen(service.watchSignatureChanges());
  return service.getSignatureForDive(diveId);
});

/// Provider to get all buddy signatures for a dive
final buddySignaturesForDiveProvider =
    FutureProvider.family<List<Signature>, String>((ref, diveId) async {
      final service = ref.watch(signatureStorageServiceProvider);
      ref.invalidateSelfWhen(service.watchSignatureChanges());
      return service.getBuddySignaturesForDive(diveId);
    });

/// The diver's own signatures on a dive (issue #6303), newest first.
final selfSignaturesForDiveProvider =
    FutureProvider.family<List<Signature>, String>((ref, diveId) async {
      final service = ref.watch(signatureStorageServiceProvider);
      ref.invalidateSelfWhen(service.watchSignatureChanges());
      return service.getSelfSignaturesForDive(diveId);
    });

import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';

/// Something tried to change the diver's store from a view-only browser.
class StoreIsReadOnly extends CloudStorageException {
  const StoreIsReadOnly()
    : super('This browser is view only and cannot change the store');
}

/// Throws [StoreIsReadOnly] in a view-only browser (issue #4165). Every
/// method of a store that uploads, deletes or makes a folder calls it first,
/// so code that builds a store itself, past
/// `ReadOnlyCloudStorageProvider`, is refused too.
void ensureStoreWritable() {
  if (ViewOnlyMode.instance.isActive) throw const StoreIsReadOnly();
}

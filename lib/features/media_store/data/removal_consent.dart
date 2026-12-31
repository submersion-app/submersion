import 'package:shared_preferences/shared_preferences.dart';

/// When the user last agreed, on this device, to remove the full copies in
/// a store (issue #5815).
///
/// The storage check may queue a removal nobody asked for by hand, to finish
/// one that stopped halfway. It may do so only for a copy that was there when
/// the user agreed: with the switch turned on and "Keep them" chosen, or for a
/// copy sent since, there was never a yes.
///
/// Device-local, like the attachment it belongs to: the yes was given for
/// what this device can find in its own photo library.
class RemovalConsent {
  RemovalConsent({SharedPreferences? prefs}) : _prefs = prefs;

  final SharedPreferences? _prefs;

  static const String storeIdKey = 'media_full_copy_removal_store_id';
  static const String grantedAtKey = 'media_full_copy_removal_granted_at';

  Future<SharedPreferences> get _resolved async =>
      _prefs ?? await SharedPreferences.getInstance();

  Future<void> grant(String storeId, DateTime at) async {
    final prefs = await _resolved;
    // The store last: until it is written, an old yes names another store or
    // none, and never pairs this time with the wrong one.
    await prefs.remove(storeIdKey);
    await prefs.setInt(grantedAtKey, at.millisecondsSinceEpoch);
    await prefs.setString(storeIdKey, storeId);
  }

  Future<void> revoke() async {
    final prefs = await _resolved;
    await prefs.remove(storeIdKey);
    await prefs.remove(grantedAtKey);
  }

  /// When the user agreed for store [storeId], or null when they did not.
  Future<DateTime?> grantedAt(String storeId) async {
    final prefs = await _resolved;
    final at = prefs.getInt(grantedAtKey);
    if (at == null || prefs.getString(storeIdKey) != storeId) return null;
    return DateTime.fromMillisecondsSinceEpoch(at);
  }
}

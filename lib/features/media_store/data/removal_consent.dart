import 'package:shared_preferences/shared_preferences.dart';

/// When the user last agreed, on this device, to remove the full copies in
/// a store (issue #5815).
///
/// Every removal asks for it before it deletes, and it ends with any later
/// change of the switch, here or on another device: one that turned the
/// switch off and on again and chose "Keep them" took the yes back, though
/// this device may only ever see the switch as on.
///
/// The storage check may also queue a removal nobody asked for by hand, to
/// finish one that stopped halfway. It may do so only for a copy that was
/// there when the user agreed: for one sent since, there was never a yes.
///
/// Device-local, like the attachment it belongs to: the yes was given for
/// what this device can find in its own photo library.
class RemovalConsent {
  RemovalConsent({SharedPreferences? prefs}) : _prefs = prefs;

  final SharedPreferences? _prefs;

  static const String storeIdKey = 'media_full_copy_removal_store_id';
  static const String grantedAtKey = 'media_full_copy_removal_granted_at';
  static const String switchedAtKey = 'media_full_copy_removal_switched_at';

  Future<SharedPreferences> get _resolved async =>
      _prefs ?? await SharedPreferences.getInstance();

  /// Records the user's yes for [storeId], given while the switch stood as
  /// it was set at [switchedAt].
  Future<void> grant(
    String storeId,
    DateTime at, {
    required DateTime switchedAt,
  }) async {
    final prefs = await _resolved;
    // The store last: until it is written, an old yes names another store or
    // none, and never pairs this time with the wrong one.
    await prefs.remove(storeIdKey);
    await prefs.setInt(grantedAtKey, at.millisecondsSinceEpoch);
    await prefs.setInt(switchedAtKey, switchedAt.millisecondsSinceEpoch);
    await prefs.setString(storeIdKey, storeId);
  }

  Future<void> revoke() async {
    final prefs = await _resolved;
    await prefs.remove(storeIdKey);
    await prefs.remove(grantedAtKey);
    await prefs.remove(switchedAtKey);
  }

  /// When the user agreed for store [storeId], or null when they did not, or
  /// not since the switch was last set, at [switchedAt].
  ///
  /// The same change of the switch, not an earlier one: the device that made
  /// the last one may have a slow clock.
  Future<DateTime?> grantedAt(
    String storeId, {
    required DateTime? switchedAt,
  }) async {
    final prefs = await _resolved;
    final at = prefs.getInt(grantedAtKey);
    if (at == null ||
        switchedAt == null ||
        prefs.getString(storeIdKey) != storeId ||
        prefs.getInt(switchedAtKey) != switchedAt.millisecondsSinceEpoch) {
      return null;
    }
    return DateTime.fromMillisecondsSinceEpoch(at);
  }
}

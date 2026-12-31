import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

/// The release app's preferences as they are now, with the `flutter.` prefix.
///
/// Read from [file] where the platform keeps them in one (Windows and Linux):
/// its [store] reads that file once and answers from memory from then on,
/// while the release app goes on changing it. Throws when the file cannot be
/// read, as in the middle of a change; one that is not there holds nothing.
Future<Map<String, Object>> readReleasePreferences({
  required SharedPreferencesStorePlatform store,
  required String? file,
}) async {
  if (file == null) {
    return store.getAllWithParameters(
      GetAllParameters(filter: PreferencesFilter(prefix: 'flutter.')),
    );
  }
  final String text;
  try {
    text = await File(file).readAsString();
  } on PathNotFoundException {
    return const {};
  }
  if (text.isEmpty) return const {};
  return (jsonDecode(text) as Map<String, dynamic>).cast<String, Object>();
}

/// A trailing bracketed hint in a buddy's name, such as the "Egypt" in
/// `Test Buddy (Egypt)`, split off so the editor can offer to move it into
/// the name suffix (issue #5795). Null when the name ends in no bracketed
/// part, the brackets nest or are empty, or nothing would be left of the
/// name.
({String name, String suffix})? splitTrailingSuffix(String name) {
  final match = _trailingBrackets.firstMatch(name.trim());
  if (match == null) return null;
  final rest = match.group(1)!.trim();
  final suffix = match.group(2)!.trim();
  if (rest.isEmpty || suffix.isEmpty) return null;
  return (name: rest, suffix: suffix);
}

final _trailingBrackets = RegExp(r'^(.*\S)\s*\(([^()]+)\)\s*$');

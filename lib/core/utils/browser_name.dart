/// The browsers a user agent can name, most specific first: Edge and Opera
/// also claim to be Chrome, and every one of them claims to be Safari.
final _browsers = [
  ('Edge', RegExp(r'\bEdg(?:e|A|iOS)?/(\d+)')),
  ('Opera', RegExp(r'\bOPR/(\d+)')),
  ('Firefox', RegExp(r'\b(?:Firefox|FxiOS)/(\d+)')),
  ('Chrome', RegExp(r'\b(?:Chrome|CriOS)/(\d+)')),
  ('Safari', RegExp(r'\bVersion/(\d+)[\d.]* (?:Mobile/\S+ )?Safari/')),
];

/// The browser and its major version, such as `Firefox 146`.
///
/// For places where the full user agent says more about a person's device
/// than the reader needs.
String browserNameAndVersion(String userAgent) {
  for (final (name, pattern) in _browsers) {
    final version = pattern.firstMatch(userAgent)?.group(1);
    if (version != null) return '$name $version';
  }
  return 'Unknown browser';
}

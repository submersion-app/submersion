double? asDoubleOrNull(Object? value) {
  if (value is num) return value.toDouble();
  return null;
}

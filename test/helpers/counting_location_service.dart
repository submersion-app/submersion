import 'package:submersion/core/services/location_service.dart';

/// Device GPS that counts how often it is asked and never has a fix: a test
/// that the device's location was never needed checks [asked] is 0.
class CountingLocationService implements LocationService {
  int asked = 0;

  @override
  Future<LocationResult?> getCurrentLocation({
    bool includeGeocoding = true,
    Duration timeout = const Duration(seconds: 15),
    String languageCode = LocationService.defaultLanguageCode,
  }) async {
    asked++;
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

import 'package:flutter/services.dart';

import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/features/dive_import/domain/entities/workout_payload.dart';
import 'package:submersion/features/dive_import/domain/services/health_export_service.dart';

/// [HealthExportService] for Apple Health, through the app's own
/// `app.submersion/health_export` channel (`HealthExportHandler.swift`).
///
/// The `health` plugin reads; it cannot write this. Its workout writer saves
/// no metadata, so no sync identifier, and its samples are not associated
/// with the workout, so Fitness would show a dive with no depth.
class HealthKitExportService implements HealthExportService {
  HealthKitExportService({MethodChannel? channel, bool? isPlatformSupported})
    : _channel = channel ?? const MethodChannel(channelName),
      _isPlatformSupported = isPlatformSupported ?? HostPlatform.isIOS;

  static const String channelName = 'app.submersion/health_export';

  final MethodChannel _channel;
  final bool _isPlatformSupported;

  @override
  Future<bool> isAvailable() => _ask('isAvailable');

  @override
  Future<bool> requestAuthorization() => _ask('requestAuthorization');

  @override
  Future<bool> canSave() => _ask('canSave');

  @override
  Future<bool> canSaveEnergy() => _ask('canSaveEnergy');

  @override
  Future<SavedWorkout> saveWorkout(WorkoutPayload payload) async {
    final saved = await _call<Map<Object?, Object?>>(
      'saveDive',
      payload.toChannelArguments(),
    );
    final uuid = saved?['uuid'];
    if (saved == null || uuid is! String) {
      throw const HealthExportException('saveFailed', 'No workout returned');
    }
    return SavedWorkout(
      uuid,
      holdsEnergy: saved['holdsEnergy'] == true,
      activeKilocalories: (saved['activeKilocalories'] as num?)?.toDouble(),
    );
  }

  @override
  Future<bool> deleteWorkout(
    String diveId, {
    bool mayHoldEnergy = true,
  }) async =>
      await _call<bool>('deleteDive', {
        'diveId': diveId,
        'mayHoldEnergy': mayHoldEnergy,
      }) ??
      false;

  /// A yes-or-no question. No answer from the channel is a no.
  Future<bool> _ask(String method) async {
    if (!_isPlatformSupported) return false;
    try {
      return await _channel.invokeMethod<bool>(method) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<T?> _call<T>(String method, Map<String, Object> arguments) async {
    if (!_isPlatformSupported) {
      throw const HealthExportException('unavailable');
    }
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException catch (e) {
      final held = e.details;
      throw HealthExportException(e.code, e.message, held is int ? held : null);
    } on MissingPluginException catch (e) {
      throw HealthExportException('unavailable', e.message);
    }
  }
}

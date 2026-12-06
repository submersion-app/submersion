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
  Future<bool> isAvailable() async {
    if (!_isPlatformSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('isAvailable') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> requestAuthorization() async {
    if (!_isPlatformSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('requestAuthorization') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> canSave() async {
    if (!_isPlatformSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('canSave') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<String> saveWorkout(WorkoutPayload payload) async {
    final uuid = await _call<String>('saveDive', payload.toChannelArguments());
    if (uuid == null) {
      throw const HealthExportException('saveFailed', 'No workout returned');
    }
    return uuid;
  }

  @override
  Future<bool> deleteWorkout(String diveId) async =>
      await _call<bool>('deleteDive', {'diveId': diveId}) ?? false;

  Future<T?> _call<T>(String method, Map<String, Object> arguments) async {
    if (!_isPlatformSupported) {
      throw const HealthExportException('unavailable');
    }
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException catch (e) {
      throw HealthExportException(e.code, e.message);
    } on MissingPluginException catch (e) {
      throw HealthExportException('unavailable', e.message);
    }
  }
}

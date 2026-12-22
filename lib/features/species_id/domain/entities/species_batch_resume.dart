import 'dart:convert';

import 'package:equatable/equatable.dart';

import 'package:submersion/features/media/domain/entities/media_item.dart';

import 'package:submersion/features/species_id/domain/entities/species_batch.dart';

/// What a run over many dives keeps so it can carry on after the app was
/// closed or stopped (issue #5127): the dives it had not finished, the
/// choices it was started with, and the logbook they belong to.
class SpeciesBatchResume extends Equatable {
  const SpeciesBatchResume({
    required this.dives,
    required this.onDeviceOnly,
    required this.fresh,
    this.discardDownloads = false,
    required this.database,
    this.diverId,
  });

  static const _version = 1;

  /// The dives not finished yet, the one in progress first.
  final List<PlannedDive> dives;

  /// Media whose original is not on this device were left out.
  final bool onDeviceOnly;

  /// Every photo and video is looked at again from the start.
  final bool fresh;

  /// What was downloaded only to look is deleted again.
  final bool discardDownloads;

  /// The path of the logbook the dives belong to. Another one open at the
  /// next start means nothing is resumed.
  final String database;

  /// The diver who started it; another one active at the next start keeps
  /// it for when they are back. Null when unknown.
  final String? diverId;

  /// The plan the run carries on with.
  SpeciesBatchPlan get plan => SpeciesBatchPlan(dives: dives);

  String encode() => jsonEncode({
    'v': _version,
    'database': database,
    'diverId': ?diverId,
    'onDeviceOnly': onDeviceOnly,
    'fresh': fresh,
    'discardDownloads': discardDownloads,
    'dives': [
      for (final d in dives)
        {
          'id': d.diveId,
          'items': d.items,
          'toLookAt': d.toLookAt,
          if (d.videos > 0) 'videos': d.videos,
          'only': ?d.only?.name,
        },
    ],
  });

  /// The resume [raw] holds, or null for anything else: nothing stored,
  /// a format this build does not know, or no dives left.
  static SpeciesBatchResume? tryParse(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, Object?>) return null;
    if (decoded['v'] != _version) return null;
    final database = decoded['database'];
    final list = decoded['dives'];
    if (database is! String || database.isEmpty || list is! List) return null;
    final dives = <PlannedDive>[];
    for (final entry in list) {
      if (entry is! Map<String, Object?>) return null;
      final id = entry['id'];
      final items = entry['items'];
      final toLookAt = entry['toLookAt'];
      if (id is! String || items is! int || toLookAt is! int) return null;
      // Missing in a batch kept before the passes (issue #5406): it runs
      // both kinds per dive, as it did.
      final videos = entry['videos'];
      final kind = entry['only'];
      final MediaType? only;
      if (kind == null) {
        only = null;
      } else if (kind == MediaType.photo.name) {
        only = MediaType.photo;
      } else if (kind == MediaType.video.name) {
        only = MediaType.video;
      } else {
        return null;
      }
      dives.add(
        PlannedDive(
          diveId: id,
          items: items,
          toLookAt: toLookAt,
          videos: videos is int && videos > 0 ? videos : 0,
          only: only,
        ),
      );
    }
    if (dives.isEmpty) return null;
    return SpeciesBatchResume(
      dives: dives,
      onDeviceOnly: decoded['onDeviceOnly'] == true,
      fresh: decoded['fresh'] == true,
      discardDownloads: decoded['discardDownloads'] == true,
      database: database,
      diverId: switch (decoded['diverId']) {
        final String id when id.isNotEmpty => id,
        _ => null,
      },
    );
  }

  @override
  List<Object?> get props => [
    dives,
    onDeviceOnly,
    fresh,
    discardDownloads,
    database,
    diverId,
  ];
}

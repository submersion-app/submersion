import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
// ignore: implementation_imports
import 'package:riverpod/src/framework.dart' as riverpod show Override;
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_export_service.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/certifications/data/repositories/certification_repository.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/providers/certification_providers.dart';
import 'package:submersion/features/courses/data/repositories/course_repository.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/presentation/providers/course_providers.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_repository.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/dive_import/data/repositories/imported_file_repository.dart';
import 'package:submersion/features/dive_import/data/services/uddf_entity_importer.dart';
import 'package:submersion/features/dive_import/domain/services/dive_matcher.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/dive_consolidation_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_merge_snapshot.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_repository.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_source_export.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_roles/data/repositories/dive_role_repository.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/dive_types/data/repositories/dive_type_repository.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/dive_types/presentation/providers/dive_type_providers.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';
import 'package:submersion/features/import_wizard/domain/models/import_file_outcome.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_set_repository_impl.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_set_providers.dart';
import 'package:submersion/features/import_wizard/data/adapters/universal_adapter.dart';
import 'package:submersion/features/import_wizard/domain/models/duplicate_action.dart';
import 'package:submersion/features/import_wizard/domain/models/entity_match_result.dart';
import 'package:submersion/features/import_wizard/domain/models/import_bundle.dart';
import 'package:submersion/features/import_wizard/domain/models/import_bundle.dart'
    as wizard
    show ImportEntityType;
import 'package:submersion/features/import_wizard/domain/models/import_notice.dart';
import 'package:submersion/features/import_wizard/domain/models/unified_import_result.dart';
import 'package:submersion/features/import_wizard/domain/models/import_cancellation_token.dart';
import 'package:submersion/features/media/data/services/local_file_link_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/universal_import/data/services/imported_diver_profile_writer.dart';
import 'package:submersion/features/universal_import/domain/services/diver_profile_fill.dart';
import 'package:submersion/features/universal_import/domain/services/import_media_resolver.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tags/data/repositories/tag_repository.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/tags/presentation/providers/tag_providers.dart';
import 'package:submersion/features/tank_presets/data/repositories/tank_preset_repository.dart';
import 'package:submersion/features/tank_presets/presentation/providers/tank_preset_providers.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/features/universal_import/data/csv/presets/csv_preset.dart';
import 'package:submersion/features/universal_import/data/models/detection_result.dart';
import 'package:submersion/features/universal_import/data/models/field_mapping.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart'
    as ui;
import 'package:submersion/features/universal_import/data/models/import_options.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';
import 'package:submersion/features/universal_import/data/models/picked_import_file.dart';
import 'package:submersion/features/universal_import/data/parsers/subsurface_xml_parser.dart';
import 'package:submersion/features/universal_import/data/parsers/uddf_import_parser.dart';
import 'package:submersion/features/universal_import/presentation/providers/universal_import_providers.dart';

@GenerateNiceMocks([
  MockSpec<DiveRepository>(),
  MockSpec<SiteRepository>(),
  MockSpec<TripRepository>(),
  MockSpec<EquipmentRepository>(),
  MockSpec<EquipmentSetRepository>(),
  MockSpec<BuddyRepository>(),
  MockSpec<DiveCenterRepository>(),
  MockSpec<CertificationRepository>(),
  MockSpec<TagRepository>(),
  MockSpec<DiveTypeRepository>(),
  MockSpec<TankPressureRepository>(),
  MockSpec<CourseRepository>(),
  MockSpec<TankPresetRepository>(),
  MockSpec<UddfEntityImporter>(),
  MockSpec<DiveConsolidationService>(),
])
import '../../../../helpers/dive_match_records.dart';
import '../../../../helpers/test_database.dart';
import 'universal_adapter_test.mocks.dart';
import '../../../../helpers/fake_hosts.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';

typedef Override = riverpod.Override;

// ---------------------------------------------------------------------------
// Test helpers
// ---------------------------------------------------------------------------

final _now = DateTime.now();

/// Minimal snapshot for a stubbed [DiveConsolidationService.apply]. The fold
/// is exercised for real by dive_consolidation_service_test and the download
/// adapter's consolidate integration test; here we only assert the adapter's
/// wiring (that it delegates to apply and adjusts its counts).
const _emptySnapshot = DiveMergeSnapshot(
  mergedDiveId: 'target-dive',
  diveRows: [],
  tankRows: [],
  weightRows: [],
  customFieldRows: [],
  equipmentRows: [],
  diveTypeRows: [],
  tagRows: [],
  buddyRows: [],
  sightingRows: [],
  eventRows: [],
  gasSwitchRows: [],
  dataSourceRows: [],
  tideRows: [],
  mediaDiveIds: {},
);

Diver _testDiver() =>
    Diver(id: 'diver-1', name: 'Test Diver', createdAt: _now, updatedAt: _now);

/// Simple settings notifier for tests. Uses the same pattern as other adapter
/// tests: extends `StateNotifier<AppSettings>` and implements SettingsNotifier.
class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier([super.state = const AppSettings()]);

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Fake `path_provider` platform, so the batch test's picked files can live
/// in a temp directory. Windows' `path_provider_windows` resolves the
/// documents path via a native win32 call rather than a `MethodChannel`, so
/// mocking the channel does not intercept it; overriding
/// [PathProviderPlatform.instance] directly (this codebase's existing idiom
/// -- see media_cache_root_test.dart) does.
class _FakePathProviderPlatform extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProviderPlatform(this.documentsPath);

  final String documentsPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;
}

/// A testable version of the notifier that allows setting state directly.
class _TestableImportNotifier extends UniversalImportNotifier {
  _TestableImportNotifier(super.ref);

  void setPayload(ImportPayload? payload) {
    state = state.copyWith(payload: payload);
  }

  void setOptions(ImportOptions options) {
    state = state.copyWith(options: options);
  }

  void setFileName(String name) {
    setFiles([name]);
  }

  void setFiles(List<String> names) {
    state = state.copyWith(
      files: [
        for (final name in names)
          PickedImportFile(
            name: name,
            bytes: Uint8List(0),
            detection: const DetectionResult(
              format: ui.ImportFormat.unknown,
              confidence: 0,
            ),
            status: ImportFileStatus.pending,
          ),
      ],
    );
  }

  /// Batch files as the wizard really holds them: path-backed, each with its
  /// own detected format and no bytes in memory.
  void setPickedFiles(List<PickedImportFile> files) {
    state = state.copyWith(files: files);
  }

  void setDetectedCsvPreset(CsvPreset? preset) {
    state = state.copyWith(detectedCsvPreset: preset);
  }

  void setFieldMapping(FieldMapping? mapping) {
    state = state.copyWith(fieldMapping: mapping);
  }

  void setDetectionResult(DetectionResult? result) {
    state = state.copyWith(detectionResult: result);
  }

  void setCurrentStep(ImportWizardStep step) {
    state = state.copyWith(currentStep: step);
  }

  void setPhotoResolution(ImportMediaResolution resolution) {
    state = state.copyWith(photoResolution: resolution);
  }
}

/// Records each profile fill instead of writing it (#5944).
class _RecordingProfileWriter extends Fake
    implements ImportedDiverProfileWriter {
  final fills = <(String, DiverProfileValues)>[];

  @override
  Future<int> fillEmptyFields(String diverId, DiverProfileValues values) async {
    fills.add((diverId, values));
    return 1;
  }
}

/// Cancels [token] while linking the first photo, as a user pressing
/// Cancel during the Photos phase does.
class _CancellingLinkService extends Fake implements LocalFileLinkService {
  _CancellingLinkService(this.token);

  final ImportCancellationToken token;

  @override
  Future<Set<String>> linkedPathsForDive(String diveId) async => {};

  @override
  Future<MediaItem?> linkFileForDive({
    required String path,
    required String diveId,
    required Set<String> linkedPaths,
    DateTime? takenAt,
    DateTime? fallbackTakenAt,
    double? latitude,
    double? longitude,
    String? caption,
  }) async {
    token.cancel();
    return MediaItem(
      id: 'm1',
      mediaType: MediaType.photo,
      takenAt: _now,
      createdAt: _now,
      updatedAt: _now,
    );
  }
}

/// Helper to run adapter operations inside a widget tree that provides a
/// [WidgetRef] via [Consumer]. The [callback] receives the adapter, which is
/// created with the ref obtained from the Consumer widget.
///
/// Provider overrides are passed into the [ProviderScope].
Future<void> _runWithAdapter(
  WidgetTester tester, {
  required List<Override> overrides,
  required Future<void> Function(UniversalAdapter adapter) callback,
  String displayName = 'File Import',
}) async {
  late UniversalAdapter adapter;

  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        home: Consumer(
          builder: (context, ref, _) {
            adapter = UniversalAdapter(ref: ref, displayName: displayName);
            return const SizedBox.shrink();
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await callback(adapter);
}

/// Create a provider scope with a payload-bearing import state.
///
/// Returns the list of provider overrides needed for buildBundle tests.
List<Override> _buildBundleOverrides({
  ImportPayload? payload,
  ImportOptions? options,
}) {
  return [
    // Override the notifier with a state containing the payload.
    universalImportNotifierProvider.overrideWith((ref) {
      final notifier = _TestableImportNotifier(ref);
      notifier.setPayload(payload);
      if (options != null) notifier.setOptions(options);
      return notifier;
    }),
    // Override settings with a simple notifier to avoid database access.
    settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
  ];
}

/// Creates overrides for all providers needed by performImport and
/// checkDuplicates. Includes mock repositories and fake data providers.
List<Override> _fullOverrides({
  required ImportPayload payload,
  ImportOptions? options,
  Diver? diver,
  List<String> fileNames = const [],
  List<PickedImportFile> pickedFiles = const [],
  DetectionResult? detectionResult,
  List<Dive> existingDives = const [],
  List<DiveSite> existingSites = const [],
  List<Trip> existingTrips = const [],
  List<EquipmentItem> existingEquipment = const [],
  List<Buddy> existingBuddies = const [],
  List<DiveCenter> existingDiveCenters = const [],
  List<Certification> existingCertifications = const [],
  List<Tag> existingTags = const [],
  List<DiveTypeEntity> existingDiveTypes = const [],
  MockDiveRepository? mockDiveRepo,
  MockSiteRepository? mockSiteRepo,
  MockTripRepository? mockTripRepo,
  MockEquipmentRepository? mockEquipmentRepo,
  MockEquipmentSetRepository? mockEquipmentSetRepo,
  MockBuddyRepository? mockBuddyRepo,
  MockDiveCenterRepository? mockDiveCenterRepo,
  MockCertificationRepository? mockCertificationRepo,
  MockTagRepository? mockTagRepo,
  MockDiveTypeRepository? mockDiveTypeRepo,
  MockTankPressureRepository? mockTankPressureRepo,
  MockCourseRepository? mockCourseRepo,
  MockTankPresetRepository? mockTankPresetRepo,
  AppSettings settings = const AppSettings(),
  ImportMediaResolution? photoResolution,
}) {
  final diveRepo = mockDiveRepo ?? MockDiveRepository();
  final siteRepo = mockSiteRepo ?? MockSiteRepository();
  if (mockSiteRepo == null) {
    // The importer reads a created site's id (#3513), so the default mock
    // hands back the site it was given rather than an unstubbed fake.
    when(siteRepo.createSite(any)).thenAnswer(
      (invocation) async => invocation.positionalArguments[0] as DiveSite,
    );
  }
  final tripRepo = mockTripRepo ?? MockTripRepository();
  final equipmentRepo = mockEquipmentRepo ?? MockEquipmentRepository();
  final equipmentSetRepo = mockEquipmentSetRepo ?? MockEquipmentSetRepository();
  final buddyRepo = mockBuddyRepo ?? MockBuddyRepository();
  final diveCenterRepo = mockDiveCenterRepo ?? MockDiveCenterRepository();
  final certificationRepo =
      mockCertificationRepo ?? MockCertificationRepository();
  final tagRepo = mockTagRepo ?? MockTagRepository();
  final diveTypeRepo = mockDiveTypeRepo ?? MockDiveTypeRepository();
  final tankPressureRepo = mockTankPressureRepo ?? MockTankPressureRepository();
  final courseRepo = mockCourseRepo ?? MockCourseRepository();
  final tankPresetRepo = mockTankPresetRepo ?? MockTankPresetRepository();

  // Set up default mock return values for getDiveMatchRecords. Production
  // code calls it with a diverId filter, so stub both variants.
  final matchRecords = existingDives.map(diveMatchRecordOf).toList();
  when(diveRepo.getDiveMatchRecords()).thenAnswer((_) async => matchRecords);
  when(
    diveRepo.getDiveMatchRecords(diverId: anyNamed('diverId')),
  ).thenAnswer((_) async => matchRecords);

  return [
    universalImportNotifierProvider.overrideWith((ref) {
      final notifier = _TestableImportNotifier(ref);
      notifier.setPayload(payload);
      if (options != null) notifier.setOptions(options);
      if (fileNames.isNotEmpty) notifier.setFiles(fileNames);
      if (pickedFiles.isNotEmpty) notifier.setPickedFiles(pickedFiles);
      if (detectionResult != null) notifier.setDetectionResult(detectionResult);
      if (photoResolution != null) notifier.setPhotoResolution(photoResolution);
      return notifier;
    }),
    settingsProvider.overrideWith((ref) => _TestSettingsNotifier(settings)),
    currentDiverProvider.overrideWith((ref) async => diver),
    diveRepositoryProvider.overrideWithValue(diveRepo),
    siteRepositoryProvider.overrideWithValue(siteRepo),
    tripRepositoryProvider.overrideWithValue(tripRepo),
    equipmentRepositoryProvider.overrideWithValue(equipmentRepo),
    equipmentSetRepositoryProvider.overrideWithValue(equipmentSetRepo),
    buddyRepositoryProvider.overrideWithValue(buddyRepo),
    diveCenterRepositoryProvider.overrideWithValue(diveCenterRepo),
    certificationRepositoryProvider.overrideWithValue(certificationRepo),
    tagRepositoryProvider.overrideWithValue(tagRepo),
    diveTypeRepositoryProvider.overrideWithValue(diveTypeRepo),
    tankPressureRepositoryProvider.overrideWithValue(tankPressureRepo),
    courseRepositoryProvider.overrideWithValue(courseRepo),
    tankPresetRepositoryProvider.overrideWithValue(tankPresetRepo),
    // Override the async list providers used by checkDuplicates.
    allTripsProvider.overrideWith((ref) async => existingTrips),
    // Custom certification agencies the duplicate check names (#690).
    allCustomCertificationsCatalogProvider.overrideWith(
      (ref) async => CertificationCatalog.builtInOnly,
    ),
    sitesProvider.overrideWith((ref) async => existingSites),
    allEquipmentProvider.overrideWith((ref) async => existingEquipment),
    allBuddiesProvider.overrideWith((ref) async => existingBuddies),
    allDiveCentersProvider.overrideWith((ref) async => existingDiveCenters),
    certificationMetadataProvider.overrideWith(
      (ref) async => existingCertifications,
    ),
    tagsProvider.overrideWith((ref) async => existingTags),
    diveTypesProvider.overrideWith((ref) async => existingDiveTypes),
  ];
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  // The code under test calls Open-Meteo; it answers as offline, as it
  // would on a device without a network.
  setUp(() {
    serveFakeHost('api.open-meteo.com');
  });

  // -------------------------------------------------------------------------
  // Adapter metadata
  // -------------------------------------------------------------------------

  group('adapter metadata', () {
    testWidgets('sourceType is universal', (tester) async {
      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(),
        callback: (adapter) async {
          expect(adapter.sourceType, equals(ImportSourceType.universal));
        },
      );
    });

    testWidgets('displayName defaults to File Import', (tester) async {
      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(),
        callback: (adapter) async {
          expect(adapter.displayName, equals('File Import'));
        },
      );
    });

    testWidgets('custom displayName is used when provided', (tester) async {
      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(),
        displayName: 'Subsurface XML',
        callback: (adapter) async {
          expect(adapter.displayName, equals('Subsurface XML'));
        },
      );
    });

    testWidgets('supportedDuplicateActions includes skip, importAsNew, and '
        'consolidate', (tester) async {
      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(),
        callback: (adapter) async {
          expect(
            adapter.supportedDuplicateActions,
            containsAll([
              DuplicateAction.skip,
              DuplicateAction.importAsNew,
              DuplicateAction.consolidate,
            ]),
          );
        },
      );
    });

    testWidgets('duplicateActionsFor offers replaceSource on sites only', (
      tester,
    ) async {
      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(),
        callback: (adapter) async {
          // Overwrite-in-place is implemented for sites (via siteOverrides).
          expect(
            adapter.duplicateActionsFor(wizard.ImportEntityType.sites),
            contains(DuplicateAction.replaceSource),
          );

          // Every other tab must NOT offer it: the importer has no override
          // channel for those types, so a "decided" row would be dropped.
          for (final type in wizard.ImportEntityType.values) {
            if (type == wizard.ImportEntityType.sites) continue;
            expect(
              adapter.duplicateActionsFor(type),
              isNot(contains(DuplicateAction.replaceSource)),
              reason: '$type must not offer replaceSource',
            );
          }
        },
      );
    });

    testWidgets('duplicateActionsFor keeps the shared actions on every type', (
      tester,
    ) async {
      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(),
        callback: (adapter) async {
          for (final type in wizard.ImportEntityType.values) {
            // Fills offer skip alone; see the next test.
            if (type == wizard.ImportEntityType.fills) continue;
            expect(
              adapter.duplicateActionsFor(type),
              containsAll([
                DuplicateAction.skip,
                DuplicateAction.importAsNew,
                DuplicateAction.consolidate,
              ]),
              reason: '$type lost a base action',
            );
          }
        },
      );
    });

    testWidgets('a fill already here can only be skipped (cylinder passports '
        'phase 5)', (tester) async {
      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(),
        callback: (adapter) async {
          // The fill id is the identity and the importer never stores a fill
          // twice, so import-as-new or consolidate would be dropped silently.
          expect(adapter.duplicateActionsFor(wizard.ImportEntityType.fills), {
            DuplicateAction.skip,
          });
        },
      );
    });

    testWidgets('acquisitionSteps has five steps', (tester) async {
      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(),
        callback: (adapter) async {
          // Select File, Confirm Source, Map Fields, Divers, Photos. Divers
          // auto-advances away for a logbook with one diver, Photos when the
          // payload references no photos.
          expect(adapter.acquisitionSteps, hasLength(5));
          expect(adapter.acquisitionSteps.last.label, 'Photos');
        },
      );
    });

    testWidgets('first step is Select File with autoAdvance true', (
      tester,
    ) async {
      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(),
        callback: (adapter) async {
          final step = adapter.acquisitionSteps[0];
          expect(step.label, equals('Select File'));
          expect(step.autoAdvance, isTrue);
        },
      );
    });

    testWidgets('second step is Confirm Source', (tester) async {
      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(),
        callback: (adapter) async {
          final step = adapter.acquisitionSteps[1];
          expect(step.label, equals('Confirm Source'));
          expect(step.autoAdvance, isFalse);
        },
      );
    });

    testWidgets('third step is Map Fields with autoAdvance true', (
      tester,
    ) async {
      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(),
        callback: (adapter) async {
          final step = adapter.acquisitionSteps[2];
          expect(step.label, equals('Map Fields'));
          expect(step.autoAdvance, isTrue);
        },
      );
    });

    testWidgets('defaultTagName uses displayName when no fileName set', (
      tester,
    ) async {
      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(),
        callback: (adapter) async {
          expect(
            adapter.defaultTagName,
            matches(RegExp(r'^File Import \d{4}-\d{2}-\d{2}$')),
          );
        },
      );
    });

    testWidgets('defaultTagName uses fileName when set', (tester) async {
      late _TestableImportNotifier testNotifier;
      await _runWithAdapter(
        tester,
        overrides: [
          universalImportNotifierProvider.overrideWith((ref) {
            testNotifier = _TestableImportNotifier(ref);
            testNotifier.setFileName('dive_log.csv');
            return testNotifier;
          }),
          settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
        ],
        callback: (adapter) async {
          expect(
            adapter.defaultTagName,
            matches(RegExp(r'^dive_log\.csv Import \d{4}-\d{2}-\d{2}$')),
          );
        },
      );
    });
  });

  // -------------------------------------------------------------------------
  // performImport -- consolidate
  // -------------------------------------------------------------------------

  group('performImport() - consolidate', () {
    testWidgets('folds a consolidate-flagged dive into its matched dive and '
        'reports it as consolidated, not imported', (tester) async {
      final mockConsolidation = MockDiveConsolidationService();
      when(
        mockConsolidation.apply(
          targetDiveId: anyNamed('targetDiveId'),
          secondaryDiveIds: anyNamed('secondaryDiveIds'),
        ),
      ).thenAnswer(
        (invocation) async => DiveConsolidationOutcome(
          targetDiveId: invocation.namedArguments[#targetDiveId] as String,
          snapshot: _emptySnapshot,
        ),
      );

      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {
              'dateTime': DateTime(2026, 7, 1, 9, 0),
              'maxDepth': 24.5,
              'runtime': const Duration(minutes: 40),
            },
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: [
          ..._fullOverrides(payload: payload, diver: _testDiver()),
          diveConsolidationServiceProvider.overrideWithValue(mockConsolidation),
        ],
        callback: (adapter) async {
          final base = await adapter.buildBundle();
          // Flag the single incoming dive as a duplicate of an existing dive
          // and mark it for consolidation, mirroring what the review step
          // hands to performImport.
          final bundle = ImportBundle(
            source: base.source,
            groups: {
              wizard.ImportEntityType.dives: EntityGroup(
                items: base.groups[wizard.ImportEntityType.dives]!.items,
                duplicateIndices: const {0},
                matchResults: const {
                  0: DiveMatchResult(
                    diveId: 'target-dive',
                    score: 0.9,
                    timeDifferenceMs: 0,
                  ),
                },
              ),
            },
          );

          final result = await adapter.performImport(
            bundle,
            {
              wizard.ImportEntityType.dives: {0},
            },
            {
              wizard.ImportEntityType.dives: {0: DuplicateAction.consolidate},
            },
          );

          expect(result.consolidatedCount, equals(1));
          expect(result.mergedOrReplacedDiveIds, ['target-dive']);
          // The folded dive was imported as a standalone then tombstoned by the
          // fold, so it must NOT also be counted as a new imported dive.
          expect(
            result.importedCounts[wizard.ImportEntityType.dives] ?? 0,
            equals(0),
          );
          verify(
            mockConsolidation.apply(
              targetDiveId: 'target-dive',
              secondaryDiveIds: anyNamed('secondaryDiveIds'),
            ),
          ).called(1);
        },
      );
    });

    testWidgets('reports a stranded dive as imported when both the fold and '
        'its cleanup fail (does not hide it)', (tester) async {
      final mockConsolidation = MockDiveConsolidationService();
      when(
        mockConsolidation.apply(
          targetDiveId: anyNamed('targetDiveId'),
          secondaryDiveIds: anyNamed('secondaryDiveIds'),
        ),
      ).thenThrow(ArgumentError('fold failed'));

      // The compensating delete also fails, so the standalone dive cannot be
      // removed and is left stranded in the DB.
      final mockDiveRepo = MockDiveRepository();
      when(mockDiveRepo.bulkDeleteDives(any)).thenThrow(Exception('delete'));

      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {
              'dateTime': DateTime(2026, 7, 1, 9, 0),
              'maxDepth': 24.5,
              'runtime': const Duration(minutes: 40),
            },
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: [
          ..._fullOverrides(
            payload: payload,
            diver: _testDiver(),
            mockDiveRepo: mockDiveRepo,
          ),
          diveConsolidationServiceProvider.overrideWithValue(mockConsolidation),
        ],
        callback: (adapter) async {
          final base = await adapter.buildBundle();
          final bundle = ImportBundle(
            source: base.source,
            groups: {
              wizard.ImportEntityType.dives: EntityGroup(
                items: base.groups[wizard.ImportEntityType.dives]!.items,
                duplicateIndices: const {0},
                matchResults: const {
                  0: DiveMatchResult(
                    diveId: 'target-dive',
                    score: 0.9,
                    timeDifferenceMs: 0,
                  ),
                },
              ),
            },
          );

          final result = await adapter.performImport(
            bundle,
            {
              wizard.ImportEntityType.dives: {0},
            },
            {
              wizard.ImportEntityType.dives: {0: DuplicateAction.consolidate},
            },
          );

          // The fold failed AND the standalone could not be deleted, so the
          // dive is still present -- it must be reported as imported, not
          // silently hidden.
          expect(result.consolidatedCount, equals(0));
          expect(
            result.importedCounts[wizard.ImportEntityType.dives] ?? 0,
            equals(1),
          );
        },
      );
    });
  });

  // -------------------------------------------------------------------------
  // performImport -- per-file outcomes (bulk import)
  // -------------------------------------------------------------------------

  group('performImport() - per-file outcomes', () {
    testWidgets('attributes imported dives to files by _sourceFileId', (
      tester,
    ) async {
      // Two files, one dive each, attributed by the collision-free id.
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {
              'dateTime': DateTime(2026, 5, 1, 9, 0),
              'maxDepth': 20.0,
              'runtime': const Duration(minutes: 30),
              '_sourceFile': 'jan.fit',
              '_sourceFileId': 'f0',
            },
            {
              'dateTime': DateTime(2026, 6, 1, 9, 0),
              'maxDepth': 18.0,
              'runtime': const Duration(minutes: 35),
              '_sourceFile': 'feb.uddf',
              '_sourceFileId': 'f1',
            },
          ],
        },
        metadata: const {'batchFileCount': 2},
      );

      await _runWithAdapter(
        tester,
        overrides: _fullOverrides(
          payload: payload,
          diver: _testDiver(),
          fileNames: ['jan.fit', 'feb.uddf'],
        ),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final result = await adapter.performImport(bundle, {
            wizard.ImportEntityType.dives: {0, 1},
          }, const {});

          expect(result.fileOutcomes, hasLength(2));
          final byName = {for (final o in result.fileOutcomes) o.fileName: o};
          expect(byName['jan.fit']!.status, ImportFileOutcomeStatus.imported);
          expect(byName['jan.fit']!.importedDives, 1);
          expect(byName['feb.uddf']!.importedDives, 1);
        },
      );
    });

    testWidgets('single-file import produces no per-file outcomes', (
      tester,
    ) async {
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {
              'dateTime': DateTime(2026, 5, 1, 9, 0),
              'maxDepth': 20.0,
              'runtime': const Duration(minutes: 30),
            },
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _fullOverrides(
          payload: payload,
          diver: _testDiver(),
          fileNames: ['solo.uddf'],
        ),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final result = await adapter.performImport(bundle, {
            wizard.ImportEntityType.dives: {0},
          }, const {});

          expect(result.fileOutcomes, isEmpty);
        },
      );
    });
  });

  // -------------------------------------------------------------------------
  // buildBundle -- null payload
  // -------------------------------------------------------------------------

  group('buildBundle() with null payload', () {
    testWidgets('returns empty bundle when payload is null', (tester) async {
      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: null),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();

          expect(bundle.groups, isEmpty);
          expect(bundle.source.type, equals(ImportSourceType.universal));
          expect(bundle.source.displayName, equals('File Import'));
        },
      );
    });
  });

  // -------------------------------------------------------------------------
  // buildBundle -- dive entity items
  // -------------------------------------------------------------------------

  group('buildBundle() - dive entity items', () {
    testWidgets('converts dive with dateTime, depth, and duration', (
      tester,
    ) async {
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {
              'dateTime': DateTime(2026, 3, 15, 10, 32),
              'maxDepth': 30.5,
              'runtime': const Duration(minutes: 47),
              'siteName': 'Blue Hole',
            },
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();

          expect(bundle.hasType(ImportEntityType.dives), isTrue);
          final item = bundle.groups[ImportEntityType.dives]!.items.first;

          // Title contains formatted date and time.
          expect(item.title, contains('Mar 15, 2026'));
          expect(item.title, contains('\u2014')); // em dash
          expect(item.title, contains('10:32'));

          // Subtitle contains site name, depth, duration.
          expect(item.subtitle, contains('Blue Hole'));
          expect(item.subtitle, contains('30.5'));
          expect(item.subtitle, contains('47 min'));
        },
      );
    });

    testWidgets('dive with null dateTime shows "Unknown date"', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {'maxDepth': 20.0},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.dives]!.items.first;

          expect(item.title, equals('Unknown date'));
        },
      );
    });

    testWidgets('dive uses site name from nested site map', (tester) async {
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {
              'dateTime': DateTime(2026, 3, 15, 10, 0),
              'site': {'name': 'Nested Site'},
            },
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.dives]!.items.first;

          expect(item.subtitle, contains('Nested Site'));
        },
      );
    });

    testWidgets('dive uses duration when runtime is null', (tester) async {
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {
              'dateTime': DateTime(2026, 3, 15, 10, 0),
              'duration': const Duration(minutes: 35),
            },
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.dives]!.items.first;

          expect(item.subtitle, contains('35 min'));
        },
      );
    });

    testWidgets('dive subtitle includes source file for batch imports', (
      tester,
    ) async {
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {
              'dateTime': DateTime(2026, 3, 15, 10, 0),
              'maxDepth': 20.0,
              '_sourceFile': 'january.fit',
            },
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.dives]!.items.first;
          expect(item.subtitle, contains('january.fit'));
        },
      );
    });

    testWidgets('dive subtitle is empty when no optional fields are set', (
      tester,
    ) async {
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {'dateTime': DateTime(2026, 3, 15, 10, 0)},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.dives]!.items.first;

          expect(item.subtitle, isEmpty);
        },
      );
    });

    testWidgets('dive item populates diveData via fromImportMap', (
      tester,
    ) async {
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {
              'dateTime': DateTime(2026, 3, 15, 10, 32),
              'maxDepth': 30.5,
              'avgDepth': 18.0,
              'runtime': const Duration(minutes: 47),
              'waterTemp': 22.0,
            },
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.dives]!.items.first;

          expect(item.diveData, isNotNull);
          expect(item.diveData!.maxDepth, equals(30.5));
          expect(item.diveData!.avgDepth, equals(18.0));
          expect(item.diveData!.durationSeconds, equals(47 * 60));
          expect(item.diveData!.waterTemp, equals(22.0));
        },
      );
    });
  });

  // -------------------------------------------------------------------------
  // buildBundle -- site entity items
  // -------------------------------------------------------------------------

  group('buildBundle() - site entity items', () {
    testWidgets('converts site with name and coordinates', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.sites: [
            {'name': 'Blue Hole', 'latitude': 17.3155, 'longitude': -87.5347},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();

          expect(bundle.hasType(ImportEntityType.sites), isTrue);
          final item = bundle.groups[ImportEntityType.sites]!.items.first;

          expect(item.title, equals('Blue Hole'));
          // Rendered in the diver's coordinate notation: hemisphere letters
          // rather than a leading minus, at a fixed six decimal places.
          expect(item.subtitle, contains('17.315500° N'));
          expect(item.subtitle, contains('87.534700° W'));
        },
      );
    });

    testWidgets('site with location string uses location as subtitle', (
      tester,
    ) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.sites: [
            {'name': 'Reef Site', 'location': 'Cozumel, Mexico'},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.sites]!.items.first;

          expect(item.title, equals('Reef Site'));
          expect(item.subtitle, equals('Cozumel, Mexico'));
        },
      );
    });

    testWidgets('same-name sites read apart by their place (#4015)', (
      tester,
    ) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.sites: [
            {
              'name': 'Blue Hole',
              'city': 'Dahab',
              'region': 'South Sinai',
              'country': 'Egypt',
            },
            {'name': 'Blue Hole', 'country': 'Belize'},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final items = bundle.groups[ImportEntityType.sites]!.items;

          expect(items.map((item) => item.subtitle), [
            'Dahab · South Sinai, Egypt',
            'Belize',
          ]);
        },
      );
    });

    testWidgets('site with no location info has empty subtitle', (
      tester,
    ) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.sites: [
            {'name': 'Mystery Site'},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.sites]!.items.first;

          expect(item.subtitle, isEmpty);
        },
      );
    });

    testWidgets('site with null name shows Unnamed', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.sites: [
            {'latitude': 17.0, 'longitude': -87.0},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.sites]!.items.first;

          expect(item.title, equals('Unnamed'));
        },
      );
    });
  });

  // -------------------------------------------------------------------------
  // buildBundle -- buddy entity items
  // -------------------------------------------------------------------------

  group('buildBundle() - buddy entity items', () {
    testWidgets('converts buddy with firstName and lastName', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.buddies: [
            {'firstName': 'Jane', 'lastName': 'Doe'},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.buddies]!.items.first;

          expect(item.title, equals('Jane Doe'));
        },
      );
    });

    testWidgets('buddy with only firstName shows firstName', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.buddies: [
            {'firstName': 'Jane'},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.buddies]!.items.first;

          expect(item.title, equals('Jane'));
        },
      );
    });

    testWidgets('buddy with only name uses name field', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.buddies: [
            {'name': 'Captain Jack'},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.buddies]!.items.first;

          expect(item.title, equals('Captain Jack'));
        },
      );
    });

    testWidgets('buddy with no name shows Unnamed', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.buddies: [<String, dynamic>{}],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.buddies]!.items.first;

          expect(item.title, equals('Unnamed'));
        },
      );
    });
  });

  // -------------------------------------------------------------------------
  // buildBundle -- equipment entity items
  // -------------------------------------------------------------------------

  group('buildBundle() - equipment entity items', () {
    testWidgets('converts equipment with EquipmentType enum', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.equipment: [
            {'name': 'Aqualung Regulator', 'type': EquipmentType.regulator},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.equipment]!.items.first;

          expect(item.title, equals('Aqualung Regulator'));
          expect(item.subtitle, equals('Regulator'));
        },
      );
    });

    testWidgets('converts equipment with String type', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.equipment: [
            {'name': 'Custom Gear', 'type': 'Special Equipment'},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.equipment]!.items.first;

          expect(item.title, equals('Custom Gear'));
          expect(item.subtitle, equals('Special Equipment'));
        },
      );
    });

    testWidgets('equipment with no type has empty subtitle', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.equipment: [
            {'name': 'Mystery Gear'},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.equipment]!.items.first;

          expect(item.subtitle, isEmpty);
        },
      );
    });

    testWidgets('equipment with null name shows Unnamed', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.equipment: [<String, dynamic>{}],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.equipment]!.items.first;

          expect(item.title, equals('Unnamed'));
        },
      );
    });
  });

  // -------------------------------------------------------------------------
  // buildBundle -- trip entity items
  // -------------------------------------------------------------------------

  group('buildBundle() - trip entity items', () {
    testWidgets('converts trip with name and date range', (tester) async {
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.trips: [
            {
              'name': 'Belize Dive Trip',
              'startDate': DateTime(2026, 3, 1),
              'endDate': DateTime(2026, 3, 7),
            },
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.trips]!.items.first;

          expect(item.title, equals('Belize Dive Trip'));
          expect(item.subtitle, contains('Mar 1, 2026'));
          expect(item.subtitle, contains('Mar 7, 2026'));
          expect(item.subtitle, contains(' - '));
        },
      );
    });

    testWidgets('trip with only startDate shows single date', (tester) async {
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.trips: [
            {'name': 'Day Trip', 'startDate': DateTime(2026, 3, 1)},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.trips]!.items.first;

          expect(item.subtitle, equals('Mar 1, 2026'));
        },
      );
    });

    testWidgets('trip with no dates has empty subtitle', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.trips: [
            {'name': 'Undated Trip'},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.trips]!.items.first;

          expect(item.subtitle, isEmpty);
        },
      );
    });
  });

  // -------------------------------------------------------------------------
  // buildBundle -- certification entity items
  // -------------------------------------------------------------------------

  group('buildBundle() - certification entity items', () {
    testWidgets(
      'converts certification with level and CertificationAgency enum',
      (tester) async {
        const payload = ImportPayload(
          entities: {
            ui.ImportEntityType.certifications: [
              {'level': 'Open Water', 'agency': CertificationAgency.padi},
            ],
          },
        );

        await _runWithAdapter(
          tester,
          overrides: _buildBundleOverrides(payload: payload),
          callback: (adapter) async {
            final bundle = await adapter.buildBundle();
            final item =
                bundle.groups[ImportEntityType.certifications]!.items.first;

            expect(item.title, equals('Open Water'));
            expect(item.subtitle, equals('PADI'));
          },
        );
      },
    );

    testWidgets('certification with String agency', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.certifications: [
            {'name': 'Advanced OW', 'agency': 'SSI'},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item =
              bundle.groups[ImportEntityType.certifications]!.items.first;

          expect(item.title, equals('Advanced OW'));
          expect(item.subtitle, equals('SSI'));
        },
      );
    });

    testWidgets('certification with no agency has empty subtitle', (
      tester,
    ) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.certifications: [
            {'level': 'Rescue Diver'},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item =
              bundle.groups[ImportEntityType.certifications]!.items.first;

          expect(item.title, equals('Rescue Diver'));
          expect(item.subtitle, isEmpty);
        },
      );
    });

    testWidgets('certification uses name when level is null', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.certifications: [
            {'name': 'Divemaster'},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item =
              bundle.groups[ImportEntityType.certifications]!.items.first;

          expect(item.title, equals('Divemaster'));
        },
      );
    });
  });

  // -------------------------------------------------------------------------
  // buildBundle -- dive center entity items
  // -------------------------------------------------------------------------

  group('buildBundle() - dive center entity items', () {
    testWidgets('converts dive center with name and location', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.diveCenters: [
            {'name': 'Reef Divers', 'location': 'Grand Cayman'},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.diveCenters]!.items.first;

          expect(item.title, equals('Reef Divers'));
          expect(item.subtitle, equals('Grand Cayman'));
        },
      );
    });

    testWidgets('dive center with country and city', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.diveCenters: [
            {'name': 'Island Divers', 'country': 'Mexico', 'city': 'Cozumel'},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.diveCenters]!.items.first;

          expect(item.subtitle, equals('Cozumel, Mexico'));
        },
      );
    });

    testWidgets('dive center with only country', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.diveCenters: [
            {'name': 'Dive Shop', 'country': 'Thailand'},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.diveCenters]!.items.first;

          expect(item.subtitle, equals('Thailand'));
        },
      );
    });

    testWidgets('dive center with only city', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.diveCenters: [
            {'name': 'Local Dive', 'city': 'Honolulu'},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.diveCenters]!.items.first;

          expect(item.subtitle, equals('Honolulu'));
        },
      );
    });

    testWidgets('dive center with no location info has empty subtitle', (
      tester,
    ) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.diveCenters: [
            {'name': 'Unknown Center'},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.diveCenters]!.items.first;

          expect(item.subtitle, isEmpty);
        },
      );
    });
  });

  // -------------------------------------------------------------------------
  // buildBundle -- simple entity items (tags, dive types, equipment sets,
  // courses)
  // -------------------------------------------------------------------------

  group('buildBundle() - simple entity items', () {
    testWidgets('converts tag with name', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.tags: [
            {'name': 'Night Dive'},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.tags]!.items.first;

          expect(item.title, equals('Night Dive'));
          expect(item.subtitle, isEmpty);
        },
      );
    });

    testWidgets('tag with null name shows Unnamed', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.tags: [<String, dynamic>{}],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.tags]!.items.first;

          expect(item.title, equals('Unnamed'));
        },
      );
    });

    testWidgets('converts dive type with name', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.diveTypes: [
            {'name': 'Deep Dive'},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.diveTypes]!.items.first;

          expect(item.title, equals('Deep Dive'));
          expect(item.subtitle, isEmpty);
        },
      );
    });

    testWidgets('converts equipment set with name', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.equipmentSets: [
            {'name': 'Tropical Setup'},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item =
              bundle.groups[ImportEntityType.equipmentSets]!.items.first;

          expect(item.title, equals('Tropical Setup'));
          expect(item.subtitle, isEmpty);
        },
      );
    });

    testWidgets('converts course with name and agency', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.courses: [
            {'name': 'Nitrox Course', 'agency': 'PADI'},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.courses]!.items.first;

          expect(item.title, equals('Nitrox Course'));
          expect(item.subtitle, equals('PADI'));
        },
      );
    });

    testWidgets('course with no agency has empty subtitle', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.courses: [
            {'name': 'Solo Course'},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.courses]!.items.first;

          expect(item.subtitle, isEmpty);
        },
      );
    });
  });

  // -------------------------------------------------------------------------
  // buildBundle -- empty groups are excluded
  // -------------------------------------------------------------------------

  group('buildBundle() - empty group exclusion', () {
    testWidgets('empty entity lists are not added to groups', (tester) async {
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {'dateTime': DateTime(2026, 3, 15, 10, 0)},
          ],
          ui.ImportEntityType.sites: const [],
          ui.ImportEntityType.buddies: const [],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();

          expect(bundle.hasType(ImportEntityType.dives), isTrue);
          expect(bundle.hasType(ImportEntityType.sites), isFalse);
          expect(bundle.hasType(ImportEntityType.buddies), isFalse);
        },
      );
    });

    testWidgets('all entity types appear when populated', (tester) async {
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {'dateTime': DateTime(2026, 1, 1)},
          ],
          ui.ImportEntityType.sites: [
            {'name': 'S1'},
          ],
          ui.ImportEntityType.buddies: [
            {'name': 'B1'},
          ],
          ui.ImportEntityType.equipment: [
            {'name': 'E1'},
          ],
          ui.ImportEntityType.trips: [
            {'name': 'T1'},
          ],
          ui.ImportEntityType.certifications: [
            {'name': 'C1'},
          ],
          ui.ImportEntityType.diveCenters: [
            {'name': 'DC1'},
          ],
          ui.ImportEntityType.tags: [
            {'name': 'Tag1'},
          ],
          ui.ImportEntityType.diveTypes: [
            {'name': 'DT1'},
          ],
          ui.ImportEntityType.equipmentSets: [
            {'name': 'ES1'},
          ],
          ui.ImportEntityType.courses: [
            {'name': 'CO1'},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();

          expect(bundle.groups.length, equals(11));
          expect(bundle.hasType(ImportEntityType.dives), isTrue);
          expect(bundle.hasType(ImportEntityType.sites), isTrue);
          expect(bundle.hasType(ImportEntityType.buddies), isTrue);
          expect(bundle.hasType(ImportEntityType.equipment), isTrue);
          expect(bundle.hasType(ImportEntityType.trips), isTrue);
          expect(bundle.hasType(ImportEntityType.certifications), isTrue);
          expect(bundle.hasType(ImportEntityType.diveCenters), isTrue);
          expect(bundle.hasType(ImportEntityType.tags), isTrue);
          expect(bundle.hasType(ImportEntityType.diveTypes), isTrue);
          expect(bundle.hasType(ImportEntityType.equipmentSets), isTrue);
          expect(bundle.hasType(ImportEntityType.courses), isTrue);
        },
      );
    });
  });

  // -------------------------------------------------------------------------
  // buildBundle -- source info
  // -------------------------------------------------------------------------

  group('buildBundle() - source info', () {
    testWidgets('bundle source info reflects adapter config', (tester) async {
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {'dateTime': DateTime(2026, 1, 1)},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        displayName: 'my_dives.xml',
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();

          expect(bundle.source.type, equals(ImportSourceType.universal));
          expect(bundle.source.displayName, equals('my_dives.xml'));
        },
      );
    });
  });

  // -------------------------------------------------------------------------
  // checkDuplicates
  // -------------------------------------------------------------------------

  group('checkDuplicates()', () {
    testWidgets('marks duplicate sites in duplicateIndices', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.sites: [
            {'name': 'Blue Hole'},
          ],
        },
      );

      const existingSite = DiveSite(id: 'site-1', name: 'Blue Hole');

      await _runWithAdapter(
        tester,
        overrides: _fullOverrides(
          payload: payload,
          diver: _testDiver(),
          existingSites: [existingSite],
        ),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final result = await adapter.checkDuplicates(bundle);

          final siteGroup = result.groups[ImportEntityType.sites];
          expect(siteGroup, isNotNull);
          expect(siteGroup!.duplicateIndices, contains(0));
        },
      );
    });

    testWidgets('a file of sites reads no dives or source keys', (
      tester,
    ) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.sites: [
            {'name': 'Blue Hole'},
          ],
        },
      );

      final diveRepo = MockDiveRepository();

      await _runWithAdapter(
        tester,
        overrides: _fullOverrides(
          payload: payload,
          diver: _testDiver(),
          mockDiveRepo: diveRepo,
        ),
        callback: (adapter) async {
          await adapter.checkDuplicates(await adapter.buildBundle());

          verifyNever(
            diveRepo.getDiveMatchRecords(diverId: anyNamed('diverId')),
          );
          verifyNever(
            diveRepo.getSourceUuidByDiveId(diverId: anyNamed('diverId')),
          );
        },
      );
    });

    testWidgets('marks duplicate tags in duplicateIndices', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.tags: [
            {'name': 'Night Dive'},
            {'name': 'Unique Tag'},
          ],
        },
      );

      final existingTag = Tag(
        id: 'tag-1',
        name: 'Night Dive',
        createdAt: _now,
        updatedAt: _now,
      );

      await _runWithAdapter(
        tester,
        overrides: _fullOverrides(
          payload: payload,
          diver: _testDiver(),
          existingTags: [existingTag],
        ),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final result = await adapter.checkDuplicates(bundle);

          final tagGroup = result.groups[ImportEntityType.tags];
          expect(tagGroup, isNotNull);
          expect(tagGroup!.duplicateIndices, contains(0));
          expect(tagGroup.duplicateIndices, isNot(contains(1)));
        },
      );
    });

    testWidgets('marks duplicate dive via DiveMatcher scoring', (tester) async {
      final diveDate = DateTime(2026, 3, 15, 10, 32);
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {
              'dateTime': diveDate,
              'maxDepth': 30.0,
              'runtime': const Duration(minutes: 45),
            },
          ],
        },
      );

      final existingDive = Dive(
        id: 'dive-existing-1',
        diverId: 'diver-1',
        dateTime: diveDate,
        entryTime: diveDate,
        exitTime: diveDate.add(const Duration(minutes: 45)),
        maxDepth: 30.0,
        runtime: const Duration(minutes: 45),
        notes: '',
        diveTypeIds: [''],
        tanks: const [],
        profile: const [],
        gear: looseGear(const []),
        photoIds: const [],
        sightings: const [],
      );

      await _runWithAdapter(
        tester,
        overrides: _fullOverrides(
          payload: payload,
          diver: _testDiver(),
          existingDives: [existingDive],
        ),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final result = await adapter.checkDuplicates(bundle);

          final diveGroup = result.groups[ImportEntityType.dives];
          expect(diveGroup, isNotNull);
          // Identical dive data should match as duplicate.
          expect(diveGroup!.duplicateIndices, contains(0));
          expect(diveGroup.matchResults, isNotNull);
          expect(diveGroup.matchResults!.containsKey(0), isTrue);
        },
      );
    });

    testWidgets('non-duplicate entities are not marked', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.sites: [
            {'name': 'Unique Site'},
          ],
        },
      );

      const existingSite = DiveSite(id: 'site-1', name: 'Different Site');

      await _runWithAdapter(
        tester,
        overrides: _fullOverrides(
          payload: payload,
          diver: _testDiver(),
          existingSites: [existingSite],
        ),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final result = await adapter.checkDuplicates(bundle);

          final siteGroup = result.groups[ImportEntityType.sites];
          expect(siteGroup, isNotNull);
          expect(siteGroup!.duplicateIndices, isEmpty);
        },
      );
    });

    testWidgets('returns unchanged bundle when payload is null', (
      tester,
    ) async {
      const bundle = ImportBundle(
        source: ImportSourceInfo(
          type: ImportSourceType.universal,
          displayName: 'Test',
        ),
        groups: {},
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: null),
        callback: (adapter) async {
          final result = await adapter.checkDuplicates(bundle);
          expect(result.groups, isEmpty);
        },
      );
    });
  });

  // -------------------------------------------------------------------------
  // performImport -- error cases
  // -------------------------------------------------------------------------

  group('performImport() - error cases', () {
    testWidgets('returns error when payload is null', (tester) async {
      const bundle = ImportBundle(
        source: ImportSourceInfo(
          type: ImportSourceType.universal,
          displayName: 'Test',
        ),
        groups: {},
      );

      // Use buildBundleOverrides which sets null payload.
      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: null),
        callback: (adapter) async {
          final result = await adapter.performImport(bundle, {}, {});

          expect(result.errorMessage, isNotNull);
          expect(result.errorMessage, contains('No parsed data'));
          expect(result.importedCounts, isEmpty);
        },
      );
    });

    testWidgets('returns error when diver is null', (tester) async {
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {'dateTime': DateTime(2026, 1, 1)},
          ],
        },
      );

      const bundle = ImportBundle(
        source: ImportSourceInfo(
          type: ImportSourceType.universal,
          displayName: 'Test',
        ),
        groups: {},
      );

      await _runWithAdapter(
        tester,
        overrides: _fullOverrides(payload: payload, diver: null),
        callback: (adapter) async {
          final result = await adapter.performImport(bundle, {}, {});

          expect(result.errorMessage, isNotNull);
          expect(result.errorMessage, contains('diver profile'));
        },
      );
    });
  });

  // -------------------------------------------------------------------------
  // performImport -- _resolveSelections logic
  // -------------------------------------------------------------------------

  group('performImport() - resolve selections', () {
    testWidgets('skip action removes item from base selection', (tester) async {
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {
              'dateTime': DateTime(2026, 3, 15, 10, 0),
              'maxDepth': 20.0,
              'runtime': const Duration(minutes: 30),
            },
          ],
        },
      );

      final mockDiveRepo = MockDiveRepository();

      final mockTankPresetRepo = MockTankPresetRepository();
      when(mockTankPresetRepo.getPresetById(any)).thenAnswer((_) async => null);

      await _runWithAdapter(
        tester,
        overrides: _fullOverrides(
          payload: payload,
          diver: _testDiver(),
          mockDiveRepo: mockDiveRepo,
          mockTankPresetRepo: mockTankPresetRepo,
        ),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final result = await adapter.performImport(
            bundle,
            {
              wizard.ImportEntityType.dives: {0},
            },
            {
              wizard.ImportEntityType.dives: {0: DuplicateAction.skip},
            },
          );

          // Item 0 was in selections but marked skip -- should be removed.
          expect(result.skippedCount, equals(1));
        },
      );
    });

    testWidgets('resolves the default tank preset among the active diver\'s '
        'own presets (#3343)', (tester) async {
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {
              'dateTime': DateTime(2026, 3, 15, 10, 0),
              'maxDepth': 20.0,
              'runtime': const Duration(minutes: 30),
            },
          ],
        },
      );

      final mockTankPresetRepo = MockTankPresetRepository();
      when(
        mockTankPresetRepo.getPresetByName(any, diverId: anyNamed('diverId')),
      ).thenAnswer((_) async => null);

      await _runWithAdapter(
        tester,
        overrides: _fullOverrides(
          payload: payload,
          diver: _testDiver(),
          mockTankPresetRepo: mockTankPresetRepo,
          settings: const AppSettings(defaultTankPreset: 'dubbel_7'),
        ),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          await adapter.performImport(
            bundle,
            {
              wizard.ImportEntityType.dives: {0},
            },
            {
              wizard.ImportEntityType.dives: {0: DuplicateAction.skip},
            },
          );

          verify(
            mockTankPresetRepo.getPresetByName('dubbel_7', diverId: 'diver-1'),
          ).called(1);
        },
      );
    });

    testWidgets('importAsNew action adds item even if not in base selection', (
      tester,
    ) async {
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {
              'dateTime': DateTime(2026, 3, 15, 10, 0),
              'maxDepth': 20.0,
              'runtime': const Duration(minutes: 30),
            },
          ],
        },
      );

      final mockDiveRepo = MockDiveRepository();

      final mockTankPresetRepo = MockTankPresetRepository();
      when(mockTankPresetRepo.getPresetById(any)).thenAnswer((_) async => null);

      await _runWithAdapter(
        tester,
        overrides: _fullOverrides(
          payload: payload,
          diver: _testDiver(),
          mockDiveRepo: mockDiveRepo,
          mockTankPresetRepo: mockTankPresetRepo,
        ),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final result = await adapter.performImport(
            bundle,
            // Empty base selection (item 0 is NOT selected).
            {wizard.ImportEntityType.dives: <int>{}},
            {
              wizard.ImportEntityType.dives: {0: DuplicateAction.importAsNew},
            },
          );

          // Item was added via importAsNew action.
          expect(result.skippedCount, equals(0));
        },
      );
    });

    testWidgets(
      'replaceSource on a site overwrites the match without also creating a '
      'twin',
      (tester) async {
        // ImportWizardNotifier.setDuplicateAction adds every non-skip index
        // to the base selection set, so a replaceSource site arrives here in
        // BOTH the selections and the duplicate-actions map. It must resolve
        // to an overwrite only -- never an overwrite plus a fresh row.
        const existingSite = DiveSite(
          id: 'existing-site-1',
          name: 'Blue Hole',
          diverId: 'test-diver',
        );

        final mockSiteRepo = MockSiteRepository();
        when(
          mockSiteRepo.getAllSites(diverId: anyNamed('diverId')),
        ).thenAnswer((_) async => [existingSite]);
        when(
          mockSiteRepo.updateSiteWithImportedMetadata(any, any),
        ).thenAnswer((_) async {});
        when(mockSiteRepo.createSite(any)).thenAnswer(
          (invocation) async => invocation.positionalArguments[0] as DiveSite,
        );

        const payload = ImportPayload(
          entities: {
            ui.ImportEntityType.sites: [
              {'name': 'Blue Hole', 'uddfId': 'site-1'},
            ],
          },
        );

        await _runWithAdapter(
          tester,
          overrides: _fullOverrides(
            payload: payload,
            diver: _testDiver(),
            mockSiteRepo: mockSiteRepo,
          ),
          callback: (adapter) async {
            final base = await adapter.buildBundle();
            final bundle = ImportBundle(
              source: base.source,
              groups: {
                wizard.ImportEntityType.sites: EntityGroup(
                  items: base.groups[wizard.ImportEntityType.sites]!.items,
                  duplicateIndices: const {0},
                  entityMatches: const {
                    0: EntityMatchResult(
                      existingId: 'existing-site-1',
                      existingName: 'Blue Hole',
                      existingFields: {'Name': 'Blue Hole'},
                      incomingFields: {'Name': 'Blue Hole'},
                    ),
                  },
                ),
              },
            );

            await adapter.performImport(
              bundle,
              {
                wizard.ImportEntityType.sites: {0},
              },
              {
                wizard.ImportEntityType.sites: {
                  0: DuplicateAction.replaceSource,
                },
              },
            );

            verify(
              mockSiteRepo.updateSiteWithImportedMetadata(any, any),
            ).called(1);
            verifyNever(mockSiteRepo.createSite(any));
          },
        );
      },
    );
  });

  // -------------------------------------------------------------------------
  // performImport -- _countSkipped logic
  // -------------------------------------------------------------------------

  group('performImport() - _countSkipped', () {
    testWidgets('counts only dive skip actions', (tester) async {
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {
              'dateTime': DateTime(2026, 3, 15, 10, 0),
              'maxDepth': 20.0,
              'runtime': const Duration(minutes: 30),
            },
            {
              'dateTime': DateTime(2026, 3, 16, 10, 0),
              'maxDepth': 15.0,
              'runtime': const Duration(minutes: 25),
            },
            {
              'dateTime': DateTime(2026, 3, 17, 10, 0),
              'maxDepth': 18.0,
              'runtime': const Duration(minutes: 40),
            },
          ],
          ui.ImportEntityType.sites: [
            {'name': 'Site 1'},
          ],
        },
      );

      final mockDiveRepo = MockDiveRepository();

      final mockTankPresetRepo = MockTankPresetRepository();
      when(mockTankPresetRepo.getPresetById(any)).thenAnswer((_) async => null);

      await _runWithAdapter(
        tester,
        overrides: _fullOverrides(
          payload: payload,
          diver: _testDiver(),
          mockDiveRepo: mockDiveRepo,
          mockTankPresetRepo: mockTankPresetRepo,
        ),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final result = await adapter.performImport(
            bundle,
            {
              wizard.ImportEntityType.dives: {0, 1, 2},
              wizard.ImportEntityType.sites: {0},
            },
            {
              wizard.ImportEntityType.dives: {
                0: DuplicateAction.skip,
                1: DuplicateAction.skip,
                2: DuplicateAction.importAsNew,
              },
              // Site skips should NOT be counted.
              wizard.ImportEntityType.sites: {0: DuplicateAction.skip},
            },
          );

          // Only dive skips are counted.
          expect(result.skippedCount, equals(2));
        },
      );
    });
  });

  // -------------------------------------------------------------------------
  // performImport -- _convertImportCounts (tested through result)
  // -------------------------------------------------------------------------

  group('performImport() - import counts', () {
    testWidgets('zero-count entity types are excluded from importedCounts', (
      tester,
    ) async {
      // An empty payload with diver present should produce zero counts.
      const payload = ImportPayload(entities: {});

      final mockDiveRepo = MockDiveRepository();

      final mockTankPresetRepo = MockTankPresetRepository();
      when(mockTankPresetRepo.getPresetById(any)).thenAnswer((_) async => null);

      await _runWithAdapter(
        tester,
        overrides: _fullOverrides(
          payload: payload,
          diver: _testDiver(),
          mockDiveRepo: mockDiveRepo,
          mockTankPresetRepo: mockTankPresetRepo,
        ),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final result = await adapter.performImport(bundle, {}, {});

          // No data to import, so counts should be empty.
          expect(result.importedCounts, isEmpty);
          expect(result.consolidatedCount, equals(0));
        },
      );
    });
  });

  group('performImport() - diver profile fill (#5944)', () {
    ImportPayload payloadWithProfile() => ImportPayload(
      entities: {
        ui.ImportEntityType.dives: [
          {
            'dateTime': DateTime(2026, 3, 15, 10, 0),
            'maxDepth': 20.0,
            'runtime': const Duration(minutes: 30),
          },
        ],
        ui.ImportEntityType.media: [
          {'filename': '/storage/DiveMate/Media/reef.jpg', '_diveIndex': 0},
        ],
      },
      metadata: const {
        ImportPayload.diverProfileKey: {'email': 'alex@example.test'},
      },
    );

    MockDiveRepository diveRepo() {
      final repo = MockDiveRepository();
      when(repo.createDive(any)).thenAnswer(
        (invocation) async => invocation.positionalArguments[0] as Dive,
      );
      return repo;
    }

    MockTankPresetRepository presetRepo() {
      final repo = MockTankPresetRepository();
      when(repo.getPresetById(any)).thenAnswer((_) async => null);
      return repo;
    }

    const resolution = ImportMediaResolution(
      resolvedPathByIndex: {0: '/photos/reef.jpg'},
      reRootedCount: 1,
      filenameOnlyCount: 0,
      notFoundCount: 0,
    );

    testWidgets('fills the active profile once the import is done', (
      tester,
    ) async {
      final writer = _RecordingProfileWriter();
      await _runWithAdapter(
        tester,
        overrides: [
          ..._fullOverrides(
            payload: payloadWithProfile(),
            diver: _testDiver(),
            mockDiveRepo: diveRepo(),
            mockTankPresetRepo: presetRepo(),
          ),
          importedDiverProfileWriterProvider.overrideWithValue(writer),
        ],
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          await adapter.performImport(bundle, {
            wizard.ImportEntityType.dives: {0},
          }, {});

          expect(writer.fills, hasLength(1));
          expect(writer.fills.single.$1, _testDiver().id);
          expect(writer.fills.single.$2.email, 'alex@example.test');
        },
      );
    });

    testWidgets('leaves the profile alone when the user cancels during the '
        'Photos phase', (tester) async {
      // The dives are in by then; only a run that completes may fill the
      // profile, so a cancel at any point leaves it as it was.
      final writer = _RecordingProfileWriter();
      final token = ImportCancellationToken();
      await _runWithAdapter(
        tester,
        overrides: [
          ..._fullOverrides(
            payload: payloadWithProfile(),
            diver: _testDiver(),
            mockDiveRepo: diveRepo(),
            mockTankPresetRepo: presetRepo(),
            photoResolution: resolution,
          ),
          importedDiverProfileWriterProvider.overrideWithValue(writer),
          localFileLinkServiceProvider.overrideWithValue(
            _CancellingLinkService(token),
          ),
        ],
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final result = await adapter.performImport(
            bundle,
            {
              wizard.ImportEntityType.dives: {0},
              wizard.ImportEntityType.media: {0},
            },
            {},
            cancelToken: token,
          );

          expect(token.isCancelled, isTrue);
          expect(result.importedCounts[wizard.ImportEntityType.dives], 1);
          expect(writer.fills, isEmpty);
        },
      );
    });
  });

  group('performImport() - retained dive number clashes (issue #1832)', () {
    const payload = ImportPayload(
      entities: {
        ui.ImportEntityType.dives: [
          {'diveNumber': 7, 'maxDepth': 20.0},
        ],
      },
    );

    Future<void> runImport(
      WidgetTester tester, {
      required bool retain,
      required MockDiveRepository diveRepo,
      required void Function(UnifiedImportResult result) check,
    }) async {
      final mockTankPresetRepo = MockTankPresetRepository();
      when(mockTankPresetRepo.getPresetById(any)).thenAnswer((_) async => null);

      await _runWithAdapter(
        tester,
        overrides: _fullOverrides(
          payload: payload,
          diver: _testDiver(),
          mockDiveRepo: diveRepo,
          mockTankPresetRepo: mockTankPresetRepo,
        ),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final result = await adapter.performImport(
            bundle,
            {
              wizard.ImportEntityType.dives: {0},
            },
            {},
            retainSourceDiveNumbers: retain,
          );
          check(result);
        },
      );
    }

    testWidgets('reports a retained number another dive already uses', (
      tester,
    ) async {
      final diveRepo = MockDiveRepository();
      when(
        diveRepo.countDivesSharingDiveNumber(any),
      ).thenAnswer((_) async => 1);

      await runImport(
        tester,
        retain: true,
        diveRepo: diveRepo,
        check: (result) {
          final notice = result.notices.singleWhere(
            (n) => n.kind == ImportNoticeKind.diveNumberConflict,
          );
          expect(notice.count, 1);
        },
      );
    });

    testWidgets('does not look for clashes when auto-numbering', (
      tester,
    ) async {
      final diveRepo = MockDiveRepository();

      await runImport(
        tester,
        retain: false,
        diveRepo: diveRepo,
        check: (result) {
          expect(
            result.notices.where(
              (n) => n.kind == ImportNoticeKind.diveNumberConflict,
            ),
            isEmpty,
          );
        },
      );
      verifyNever(diveRepo.countDivesSharingDiveNumber(any));
    });

    testWidgets('the review item carries the number the file recorded', (
      tester,
    ) async {
      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item =
              bundle.groups[wizard.ImportEntityType.dives]!.items.single;
          expect(item.diveData?.diveNumber, 7);
        },
      );
    });
  });

  // -------------------------------------------------------------------------
  // _payloadToUddfResult -- verified through performImport
  // -------------------------------------------------------------------------

  group('_payloadToUddfResult (via performImport)', () {
    testWidgets('all entity types are passed to UDDF result', (tester) async {
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {
              'dateTime': DateTime(2026, 3, 15, 10, 0),
              'maxDepth': 20.0,
              'runtime': const Duration(minutes: 30),
            },
          ],
          ui.ImportEntityType.sites: [
            {'name': 'Test Site'},
          ],
        },
      );

      final mockDiveRepo = MockDiveRepository();

      final mockTankPresetRepo = MockTankPresetRepository();
      when(mockTankPresetRepo.getPresetById(any)).thenAnswer((_) async => null);

      await _runWithAdapter(
        tester,
        overrides: _fullOverrides(
          payload: payload,
          diver: _testDiver(),
          mockDiveRepo: mockDiveRepo,
          mockTankPresetRepo: mockTankPresetRepo,
        ),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final result = await adapter.performImport(bundle, {
            wizard.ImportEntityType.dives: {0},
            wizard.ImportEntityType.sites: {0},
          }, {});

          // If payload-to-UDDF mapping worked, the import should succeed.
          expect(result.errorMessage, isNull);
        },
      );
    });

    testWidgets('custom dive roles in the metadata are restored', (
      tester,
    ) async {
      // Issue #1737: a restored dive links people by custom role id, so
      // the role definitions the file carried have to land as well.
      await setUpTestDatabase();
      addTearDown(tearDownTestDatabase);
      await tester.runAsync(() => DiverRepository().createDiver(_testDiver()));

      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {
              'dateTime': DateTime(2026, 3, 15, 10, 0),
              'maxDepth': 20.0,
              'runtime': const Duration(minutes: 30),
            },
          ],
        },
        metadata: {
          ImportPayload.customDiveRolesKey: [
            {
              'id': 'custom-uuid',
              'name': 'Photographer',
              'sortOrder': 10,
              'isBuiltIn': false,
            },
          ],
        },
      );

      final mockTankPresetRepo = MockTankPresetRepository();
      when(mockTankPresetRepo.getPresetById(any)).thenAnswer((_) async => null);

      await _runWithAdapter(
        tester,
        overrides: _fullOverrides(
          payload: payload,
          diver: _testDiver(),
          mockTankPresetRepo: mockTankPresetRepo,
        ),
        callback: (adapter) async {
          await tester.runAsync(() async {
            final bundle = await adapter.buildBundle();
            final result = await adapter.performImport(bundle, {
              wizard.ImportEntityType.dives: {0},
            }, {});
            expect(result.errorMessage, isNull);
          });
        },
      );

      final role = await tester.runAsync(
        () => DiveRoleRepository().getDiveRoleById('custom-uuid'),
      );
      expect(role?.name, 'Photographer');
    });

    testWidgets(
      'real SSRF-shaped payload imports without int-to-double cast failures',
      (tester) async {
        final parser = SubsurfaceXmlParser();
        final payload = await parser.parse(
          Uint8List.fromList(
            utf8.encode('''
<divelog program='subsurface' version='3'>
<dives>
<dive number='8164' otu='64' cns='24%' date='2023-01-04' time='10:10:39' duration='53:10 min'>
  <cylinder size='11.094 l' workpressure='206.843 bar' description='AL80' o2='50.0%' end='154.58 bar' depth='21.856 m' />
  <cylinder size='11.094 l' workpressure='206.843 bar' description='AL80' o2='16.0%' he='48.0%' end='183.952 bar' depth='89.814 m' />
  <cylinder size='11.094 l' workpressure='206.843 bar' description='AL80' o2='16.0%' he='48.0%' use='diluent' depth='89.814 m' />
  <divecomputer model='Shearwater Nerd 2' deviceid='64257c95' diveid='832b8abe' dctype='CCR' no_o2sensors='3'>
  <depth max='40.8 m' mean='16.244 m' />
  <temperature water='12.0 C' />
  <surface pressure='0.996 bar' />
  <extradata key='Deco model' value='GF 50/70' />
  <event time='0:10 min' type='25' flags='3' name='gaschange' cylinder='2' o2='16.0%' he='48.0%' />
  <sample time='0:10 min' depth='0.0 m' temp='20.0 C' pressure0='193.329 bar' pressure1='201.327 bar' sensor1='0.641 bar' sensor2='0.659 bar' sensor3='0.664 bar' po2='0.7 bar' />
  <sample time='0:20 min' depth='2.6 m' pressure1='201.189 bar' ndl='99:00 min' sensor1='0.664 bar' sensor2='0.682 bar' sensor3='0.686 bar' />
  <sample time='3:30 min' depth='9.7 m' cns='1%' sensor2='0.706 bar' sensor3='0.708 bar' />
  <sample time='14:00 min' depth='40.4 m' pressure1='186.71 bar' ndl='0:00 min' cns='5%' sensor1='1.261 bar' sensor2='1.294 bar' sensor3='1.283 bar' />
  <sample time='15:10 min' depth='40.8 m' pressure1='186.71 bar' in_deco='1' stoptime='1:00 min' stopdepth='3.0 m' />
  </divecomputer>
</dive>
</dives>
</divelog>
'''),
          ),
        );

        final mockDiveRepo = MockDiveRepository();

        final mockTankPresetRepo = MockTankPresetRepository();
        when(
          mockTankPresetRepo.getPresetById(any),
        ).thenAnswer((_) async => null);

        await _runWithAdapter(
          tester,
          overrides: _fullOverrides(
            payload: payload,
            diver: _testDiver(),
            mockDiveRepo: mockDiveRepo,
            mockTankPresetRepo: mockTankPresetRepo,
          ),
          callback: (adapter) async {
            final bundle = await adapter.buildBundle();
            final result = await adapter.performImport(bundle, {
              wizard.ImportEntityType.dives: {0},
            }, {});

            expect(result.errorMessage, isNull);
            expect(result.importedCounts[ImportEntityType.dives], 1);
          },
        );
      },
    );

    testWidgets(
      'a backup whose GPS lives on its <source> records restores it (#1735)',
      (tester) async {
        // The wizard rebuilds UddfImportResult from entity lists, so the
        // per-dive source entries have to survive on the dive maps. Every
        // backup written before #1735 kept GPS only on those entries.
        await setUpTestDatabase();
        addTearDown(tearDownTestDatabase);

        final payload = (await tester.runAsync(() async {
          final stamp = DateTime(2025, 10, 13, 18);
          final xml = await UddfFullExportService().generateAllDataXmlForTest(
            dives: [
              Dive(
                id: 'dive-gps',
                diveNumber: 1,
                dateTime: DateTime(2025, 10, 13, 11, 24),
                bottomTime: const Duration(minutes: 45),
                maxDepth: 24.0,
              ),
            ],
            dataSources: [
              DiveSourceExport(
                id: 'src-primary',
                diveId: 'dive-gps',
                ordinal: 0,
                isPrimary: true,
                importedAt: stamp,
                createdAt: stamp,
                entryLatitude: 29.5,
                entryLongitude: 34.9,
              ),
              DiveSourceExport(
                id: 'src-secondary',
                diveId: 'dive-gps',
                ordinal: 1,
                isPrimary: false,
                importedAt: stamp,
                createdAt: stamp,
              ),
            ],
          );
          return UddfImportParser().parse(Uint8List.fromList(utf8.encode(xml)));
        }))!;

        final mockDiveRepo = MockDiveRepository();
        when(
          mockDiveRepo.createDive(any),
        ).thenAnswer((inv) async => inv.positionalArguments[0] as Dive);
        final mockTankPresetRepo = MockTankPresetRepository();
        when(
          mockTankPresetRepo.getPresetById(any),
        ).thenAnswer((_) async => null);

        await _runWithAdapter(
          tester,
          overrides: _fullOverrides(
            payload: payload,
            diver: _testDiver(),
            mockDiveRepo: mockDiveRepo,
            mockTankPresetRepo: mockTankPresetRepo,
          ),
          callback: (adapter) async {
            await tester.runAsync(() async {
              final bundle = await adapter.buildBundle();
              final result = await adapter.performImport(bundle, {
                wizard.ImportEntityType.dives: {0},
              }, {});
              expect(result.errorMessage, isNull);
            });
          },
        );

        final dive =
            verify(mockDiveRepo.createDive(captureAny)).captured.single as Dive;
        expect(dive.entryLocation, const GeoPoint(29.5, 34.9));
        // Both exported sources are restored rather than one synthesised
        // row, which is the same entries reaching the importer.
        final readings =
            verify(
                  mockDiveRepo.saveComputerReadings(captureAny),
                ).captured.single
                as List;
        expect(readings, hasLength(2));
        verifyNever(mockDiveRepo.saveComputerReading(any));
      },
    );
  });

  // -------------------------------------------------------------------------
  // performImport -- wires the source file through to DiveDataSources
  // (issue #478 -- see task-3-report.md for the bug this regression-tests)
  // -------------------------------------------------------------------------

  group('performImport() - stores the source file (issue #478)', () {
    testWidgets(
      'a single-file resyncable import threads fileName/fileBytes/format '
      'from notifierState through to the persisted DiveDataSource',
      (tester) async {
        // UddfEntityImporter's default ImportedFileRepository writes to the
        // database, so the group needs one; the dive repository itself is
        // still a mock, which is what the captured companion comes from.
        final db = await setUpTestDatabase();
        addTearDown(tearDownTestDatabase);

        final payload = ImportPayload(
          entities: {
            ui.ImportEntityType.dives: [
              {
                'dateTime': DateTime(2026, 3, 15, 10, 0),
                'maxDepth': 20.0,
                'runtime': const Duration(minutes: 30),
              },
            ],
          },
        );

        final mockDiveRepo = MockDiveRepository();
        final mockTankPresetRepo = MockTankPresetRepository();
        when(
          mockTankPresetRepo.getPresetById(any),
        ).thenAnswer((_) async => null);

        await _runWithAdapter(
          tester,
          overrides: _fullOverrides(
            payload: payload,
            diver: _testDiver(),
            mockDiveRepo: mockDiveRepo,
            mockTankPresetRepo: mockTankPresetRepo,
            fileNames: const ['dive.uddf'],
            detectionResult: const DetectionResult(
              format: ui.ImportFormat.uddf,
              confidence: 1.0,
            ),
          ),
          callback: (adapter) async {
            await tester.runAsync(() async {
              final bundle = await adapter.buildBundle();
              final result = await adapter.performImport(bundle, {
                wizard.ImportEntityType.dives: {0},
              }, {});

              expect(result.errorMessage, isNull);
            });
          },
        );

        // This is the regression this test exists for: before the fix,
        // performImport() never passed sourceFileName to the importer (the
        // plan's brief wrongly assumed it already flowed through), so the
        // store() guard (sourceFileBytes/sourceFileName/sourceFormat all
        // non-null) was always false in production and no file was ever
        // stored, even for a qualifying single-file UDDF import.
        final capturedReadings = verify(
          mockDiveRepo.saveComputerReading(captureAny),
        ).captured;
        final reading = capturedReadings.single;
        expect(reading.sourceFileName.value, 'dive.uddf');
        expect(reading.sourceFileFormat.value, 'uddf');
        final storedId = reading.importedFileId.value as String?;
        expect(storedId, isNotNull);
        // The picked file the test notifier holds carries no bytes, so this
        // asserts the row landed; the batch test below is where byte fidelity
        // is pinned.
        expect(
          await ImportedFileRepository(database: () => db).exists(storedId!),
          isTrue,
        );
      },
    );

    testWidgets(
      'the diver format override, not the auto-detection, is what gets '
      'persisted and stored',
      (tester) async {
        // Source Confirmation lets the diver correct a wrong auto-detection,
        // and the parse already runs on the override. Persisting the detected
        // format instead would hand resync the wrong parser later.
        await setUpTestDatabase();
        addTearDown(tearDownTestDatabase);

        final payload = ImportPayload(
          entities: {
            ui.ImportEntityType.dives: [
              {
                'dateTime': DateTime(2026, 3, 15, 10, 0),
                'maxDepth': 20.0,
                'runtime': const Duration(minutes: 30),
              },
            ],
          },
        );

        final mockDiveRepo = MockDiveRepository();
        final mockTankPresetRepo = MockTankPresetRepository();
        when(
          mockTankPresetRepo.getPresetById(any),
        ).thenAnswer((_) async => null);

        await _runWithAdapter(
          tester,
          overrides: _fullOverrides(
            payload: payload,
            diver: _testDiver(),
            mockDiveRepo: mockDiveRepo,
            mockTankPresetRepo: mockTankPresetRepo,
            fileNames: const ['logbook.xml'],
            detectionResult: const DetectionResult(
              format: ui.ImportFormat.macdiveXml,
              confidence: 0.5,
            ),
            options: const ImportOptions(
              sourceApp: ui.SourceApp.subsurface,
              format: ui.ImportFormat.subsurfaceXml,
              fileName: 'logbook.xml',
            ),
          ),
          callback: (adapter) async {
            await tester.runAsync(() async {
              final bundle = await adapter.buildBundle();
              final result = await adapter.performImport(bundle, {
                wizard.ImportEntityType.dives: {0},
              }, {});

              expect(result.errorMessage, isNull);
            });
          },
        );

        final capturedReadings = verify(
          mockDiveRepo.saveComputerReading(captureAny),
        ).captured;
        final reading = capturedReadings.single;
        expect(reading.sourceFileFormat.value, 'subsurfaceXml');
      },
    );

    testWidgets(
      'a batch import stores one copy per file and points each dive at the '
      'copy of the file it came from',
      (tester) async {
        // The bug this regression-tests: notifierState.fileBytes/fileName are
        // the SINGLE selected file, so a multi-file pick stored nothing at all
        // and no dive ever got a resync path.
        final db = await setUpTestDatabase();
        addTearDown(tearDownTestDatabase);
        final previousPathProvider = PathProviderPlatform.instance;
        final tempDir = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('universal_adapter_batch_'),
        ))!;
        PathProviderPlatform.instance = _FakePathProviderPlatform(tempDir.path);
        addTearDown(() async {
          PathProviderPlatform.instance = previousPathProvider;
          await tester.runAsync(() async {
            if (await tempDir.exists()) await tempDir.delete(recursive: true);
          });
        });

        // Genuinely different content, so a mixed-up attribution cannot pass.
        final januaryBytes = utf8.encode('<uddf>january</uddf>');
        final februaryBytes = utf8.encode('<divelog>february</divelog>');
        final januaryFile = File(p.join(tempDir.path, 'january.uddf'));
        final februaryFile = File(p.join(tempDir.path, 'february.ssrf'));
        await tester.runAsync(() async {
          await januaryFile.writeAsBytes(januaryBytes);
          await februaryFile.writeAsBytes(februaryBytes);
        });

        final payload = ImportPayload(
          entities: {
            ui.ImportEntityType.dives: [
              {
                'dateTime': DateTime(2026, 1, 15, 10, 0),
                'maxDepth': 20.0,
                'runtime': const Duration(minutes: 30),
                '_sourceFile': 'january.uddf',
                '_sourceFileId': 'f0',
              },
              {
                'dateTime': DateTime(2026, 2, 15, 10, 0),
                'maxDepth': 18.0,
                'runtime': const Duration(minutes: 35),
                '_sourceFile': 'february.ssrf',
                '_sourceFileId': 'f1',
              },
            ],
          },
          metadata: const {'batchFileCount': 2},
        );

        final mockDiveRepo = MockDiveRepository();
        final mockTankPresetRepo = MockTankPresetRepository();
        when(
          mockTankPresetRepo.getPresetById(any),
        ).thenAnswer((_) async => null);

        await _runWithAdapter(
          tester,
          overrides: _fullOverrides(
            payload: payload,
            diver: _testDiver(),
            mockDiveRepo: mockDiveRepo,
            mockTankPresetRepo: mockTankPresetRepo,
            pickedFiles: [
              PickedImportFile(
                name: 'january.uddf',
                path: januaryFile.path,
                detection: const DetectionResult(
                  format: ui.ImportFormat.uddf,
                  confidence: 1.0,
                ),
                status: ImportFileStatus.parsed,
              ),
              PickedImportFile(
                name: 'february.ssrf',
                path: februaryFile.path,
                detection: const DetectionResult(
                  format: ui.ImportFormat.subsurfaceXml,
                  confidence: 1.0,
                ),
                status: ImportFileStatus.parsed,
              ),
            ],
            detectionResult: const DetectionResult(
              format: ui.ImportFormat.uddf,
              confidence: 1.0,
            ),
          ),
          callback: (adapter) async {
            await tester.runAsync(() async {
              final bundle = await adapter.buildBundle();
              final result = await adapter.performImport(bundle, {
                wizard.ImportEntityType.dives: {0, 1},
              }, {});

              expect(result.errorMessage, isNull);
            });
          },
        );

        final capturedReadings = verify(
          mockDiveRepo.saveComputerReading(captureAny),
        ).captured;
        expect(capturedReadings, hasLength(2));
        final byName = {
          for (final reading in capturedReadings)
            reading.sourceFileName.value as String?: reading,
        };

        final january = byName['january.uddf'];
        final february = byName['february.ssrf'];
        expect(january, isNotNull);
        expect(february, isNotNull);
        expect(january!.sourceFileFormat.value, 'uddf');
        expect(february!.sourceFileFormat.value, 'subsurfaceXml');

        final januaryId = january.importedFileId.value as String?;
        final februaryId = february.importedFileId.value as String?;
        expect(januaryId, isNotNull);
        expect(februaryId, isNotNull);
        expect(januaryId, isNot(februaryId));

        // Each stored row holds the bytes of the file its dive came from.
        final importedFiles = ImportedFileRepository(database: () => db);
        expect(await importedFiles.read(januaryId!), januaryBytes);
        expect(await importedFiles.read(februaryId!), februaryBytes);
      },
    );
  });

  // -------------------------------------------------------------------------
  // resetState
  // -------------------------------------------------------------------------

  group('resetState()', () {
    testWidgets('resets the universal import notifier state', (tester) async {
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {'dateTime': DateTime(2026, 1, 1)},
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          // buildBundle should find dives before reset.
          final bundleBefore = await adapter.buildBundle();
          expect(bundleBefore.hasType(ImportEntityType.dives), isTrue);

          // After reset, the notifier state is cleared. Since we cannot
          // rebuild the bundle after reset (the notifier has new state), just
          // verify the call does not throw.
          adapter.resetState();
        },
      );
    });
  });

  group('hasPreloadedState / consumePreloadedState', () {
    testWidgets('returns false when no file was loaded externally', (
      tester,
    ) async {
      // Use default overrides (notifier starts with clean state).
      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(),
        callback: (adapter) async {
          expect(adapter.hasPreloadedState, isFalse);
        },
      );
    });

    testWidgets('returns true after loadFileFromBytes', (tester) async {
      // Override with a plain notifier (no pre-set payload) so
      // loadFileFromBytes can run its own detection.
      await _runWithAdapter(
        tester,
        overrides: [
          universalImportNotifierProvider.overrideWith((ref) {
            return UniversalImportNotifier(ref);
          }),
        ],
        callback: (adapter) async {
          final container = ProviderScope.containerOf(
            tester.element(find.byType(SizedBox)),
          );
          final notifier = container.read(
            universalImportNotifierProvider.notifier,
          );
          final uddfBytes = Uint8List.fromList(
            '<?xml version="1.0"?><uddf version="3.2.0"></uddf>'.codeUnits,
          );
          await notifier.loadFileFromBytes(uddfBytes, 'dive.uddf');

          expect(adapter.hasPreloadedState, isTrue);
        },
      );
    });

    testWidgets('consumePreloadedState clears the flag', (tester) async {
      await _runWithAdapter(
        tester,
        overrides: [
          universalImportNotifierProvider.overrideWith((ref) {
            return UniversalImportNotifier(ref);
          }),
        ],
        callback: (adapter) async {
          final container = ProviderScope.containerOf(
            tester.element(find.byType(SizedBox)),
          );
          final notifier = container.read(
            universalImportNotifierProvider.notifier,
          );
          final uddfBytes = Uint8List.fromList(
            '<?xml version="1.0"?><uddf version="3.2.0"></uddf>'.codeUnits,
          );
          await notifier.loadFileFromBytes(uddfBytes, 'dive.uddf');
          expect(adapter.hasPreloadedState, isTrue);

          adapter.consumePreloadedState();

          expect(adapter.hasPreloadedState, isFalse);
        },
      );
    });
  });

  // -------------------------------------------------------------------------
  // checkDuplicates -- additional entity types
  // -------------------------------------------------------------------------

  group('checkDuplicates() - additional entity types', () {
    testWidgets('marks duplicate equipment in duplicateIndices', (
      tester,
    ) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.equipment: [
            {'name': 'Aqualung Regulator', 'type': EquipmentType.regulator},
            {'name': 'Unique BCD', 'type': EquipmentType.bcd},
          ],
        },
      );

      const existingEquipment = EquipmentItem(
        id: 'equip-1',
        name: 'Aqualung Regulator',
        type: EquipmentType.regulator,
      );

      await _runWithAdapter(
        tester,
        overrides: _fullOverrides(
          payload: payload,
          diver: _testDiver(),
          existingEquipment: [existingEquipment],
        ),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final result = await adapter.checkDuplicates(bundle);

          final equipGroup = result.groups[ImportEntityType.equipment];
          expect(equipGroup, isNotNull);
          expect(equipGroup!.duplicateIndices, contains(0));
          expect(equipGroup.duplicateIndices, isNot(contains(1)));
        },
      );
    });

    testWidgets('marks duplicate buddies in duplicateIndices', (tester) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.buddies: [
            {'name': 'Jane Doe'},
            {'name': 'Unique Buddy'},
          ],
        },
      );

      final existingBuddy = Buddy(
        id: 'buddy-1',
        name: 'Jane Doe',
        createdAt: _now,
        updatedAt: _now,
      );

      await _runWithAdapter(
        tester,
        overrides: _fullOverrides(
          payload: payload,
          diver: _testDiver(),
          existingBuddies: [existingBuddy],
        ),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final result = await adapter.checkDuplicates(bundle);

          final buddyGroup = result.groups[ImportEntityType.buddies];
          expect(buddyGroup, isNotNull);
          expect(buddyGroup!.duplicateIndices, contains(0));
          expect(buddyGroup.duplicateIndices, isNot(contains(1)));
        },
      );
    });

    testWidgets('marks duplicate dive centers in duplicateIndices', (
      tester,
    ) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.diveCenters: [
            {'name': 'Reef Divers'},
          ],
        },
      );

      final existingCenter = DiveCenter(
        id: 'dc-1',
        name: 'Reef Divers',
        createdAt: _now,
        updatedAt: _now,
      );

      await _runWithAdapter(
        tester,
        overrides: _fullOverrides(
          payload: payload,
          diver: _testDiver(),
          existingDiveCenters: [existingCenter],
        ),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final result = await adapter.checkDuplicates(bundle);

          final dcGroup = result.groups[ImportEntityType.diveCenters];
          expect(dcGroup, isNotNull);
          expect(dcGroup!.duplicateIndices, contains(0));
        },
      );
    });

    testWidgets('marks duplicate certifications in duplicateIndices', (
      tester,
    ) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.certifications: [
            {'name': 'Open Water', 'agency': CertificationAgency.padi},
          ],
        },
      );

      final existingCert = Certification(
        id: 'cert-1',
        name: 'Open Water',
        agency: CertificationAgency.padi.name,
        createdAt: _now,
        updatedAt: _now,
      );

      await _runWithAdapter(
        tester,
        overrides: _fullOverrides(
          payload: payload,
          diver: _testDiver(),
          existingCertifications: [existingCert],
        ),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final result = await adapter.checkDuplicates(bundle);

          final certGroup = result.groups[ImportEntityType.certifications];
          expect(certGroup, isNotNull);
          expect(certGroup!.duplicateIndices, contains(0));
        },
      );
    });

    testWidgets('marks duplicate dive types in duplicateIndices', (
      tester,
    ) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.diveTypes: [
            {'name': 'Night Dive'},
            {'name': 'Unique Type'},
          ],
        },
      );

      final existingDiveType = DiveTypeEntity(
        id: 'dt-1',
        name: 'Night Dive',
        createdAt: _now,
        updatedAt: _now,
      );

      await _runWithAdapter(
        tester,
        overrides: _fullOverrides(
          payload: payload,
          diver: _testDiver(),
          existingDiveTypes: [existingDiveType],
        ),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final result = await adapter.checkDuplicates(bundle);

          final dtGroup = result.groups[ImportEntityType.diveTypes];
          expect(dtGroup, isNotNull);
          expect(dtGroup!.duplicateIndices, contains(0));
          expect(dtGroup.duplicateIndices, isNot(contains(1)));
        },
      );
    });

    testWidgets('marks duplicate trips in duplicateIndices', (tester) async {
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.trips: [
            {
              'name': 'Belize Trip',
              'startDate': DateTime(2026, 3, 1),
              'endDate': DateTime(2026, 3, 7),
            },
          ],
        },
      );

      final existingTrip = Trip(
        id: 'trip-1',
        name: 'Belize Trip',
        startDate: DateTime(2026, 3, 1),
        endDate: DateTime(2026, 3, 7),
        createdAt: _now,
        updatedAt: _now,
      );

      await _runWithAdapter(
        tester,
        overrides: _fullOverrides(
          payload: payload,
          diver: _testDiver(),
          existingTrips: [existingTrip],
        ),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final result = await adapter.checkDuplicates(bundle);

          final tripGroup = result.groups[ImportEntityType.trips];
          expect(tripGroup, isNotNull);
          expect(tripGroup!.duplicateIndices, contains(0));
        },
      );
    });
  });

  // -------------------------------------------------------------------------
  // Provider tests — universalAdapterFileSelectedProvider
  // -------------------------------------------------------------------------

  group('universalAdapterFileSelectedProvider', () {
    testWidgets('returns false when detectionResult is null', (tester) async {
      await _runWithAdapter(
        tester,
        overrides: [
          universalImportNotifierProvider.overrideWith((ref) {
            return _TestableImportNotifier(ref);
          }),
          settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
        ],
        callback: (adapter) async {
          final step = adapter.acquisitionSteps[0];
          expect(step.label, equals('Select File'));
        },
      );
    });
  });

  // -------------------------------------------------------------------------
  // Provider tests — universalAdapterMappingReadyProvider
  // -------------------------------------------------------------------------

  group('universalAdapterMappingReadyProvider', () {
    testWidgets('returns true when payload is non-null', (tester) async {
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {'dateTime': DateTime(2026, 1, 1)},
          ],
        },
      );

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            universalImportNotifierProvider.overrideWith((ref) {
              final notifier = _TestableImportNotifier(ref);
              notifier.setPayload(payload);
              return notifier;
            }),
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final result = container.read(universalAdapterMappingReadyProvider);
      expect(result, isTrue);
    });

    testWidgets('returns true when fieldMapping has columns', (tester) async {
      const mapping = FieldMapping(
        name: 'Test Mapping',
        columns: [ColumnMapping(sourceColumn: 'date', targetField: 'dateTime')],
      );

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            universalImportNotifierProvider.overrideWith((ref) {
              final notifier = _TestableImportNotifier(ref);
              notifier.setFieldMapping(mapping);
              return notifier;
            }),
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final result = container.read(universalAdapterMappingReadyProvider);
      expect(result, isTrue);
    });

    testWidgets('returns false when no payload and no fieldMapping', (
      tester,
    ) async {
      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            universalImportNotifierProvider.overrideWith((ref) {
              return _TestableImportNotifier(ref);
            }),
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final result = container.read(universalAdapterMappingReadyProvider);
      expect(result, isFalse);
    });

    testWidgets('returns false when fieldMapping has empty columns', (
      tester,
    ) async {
      const mapping = FieldMapping(name: 'Empty Mapping', columns: []);

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            universalImportNotifierProvider.overrideWith((ref) {
              final notifier = _TestableImportNotifier(ref);
              notifier.setFieldMapping(mapping);
              return notifier;
            }),
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final result = container.read(universalAdapterMappingReadyProvider);
      expect(result, isFalse);
    });
  });

  // -------------------------------------------------------------------------
  // Provider tests — canAutoAdvance (mapping auto-advance)
  // -------------------------------------------------------------------------

  group('mapping auto-advance provider (via acquisitionSteps[2])', () {
    testWidgets('auto-advance is true when payload is non-null', (
      tester,
    ) async {
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {'dateTime': DateTime(2026, 1, 1)},
          ],
        },
      );

      late ProviderContainer container;
      late UniversalAdapter adapter;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            universalImportNotifierProvider.overrideWith((ref) {
              final notifier = _TestableImportNotifier(ref);
              notifier.setPayload(payload);
              return notifier;
            }),
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context);
                adapter = UniversalAdapter(ref: ref);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final autoAdvanceProvider = adapter.acquisitionSteps[2].canAutoAdvance!;
      final result = container.read(autoAdvanceProvider);
      expect(result, isTrue);
    });

    testWidgets(
      'auto-advance is true when detectedCsvPreset is set and mapping has columns',
      (tester) async {
        const preset = CsvPreset(
          id: 'test-preset',
          name: 'Test Preset',
          signatureHeaders: ['date', 'depth'],
          mappings: {},
        );
        const mapping = FieldMapping(
          name: 'Test Mapping',
          columns: [
            ColumnMapping(sourceColumn: 'date', targetField: 'dateTime'),
          ],
        );

        late ProviderContainer container;
        late UniversalAdapter adapter;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              universalImportNotifierProvider.overrideWith((ref) {
                final notifier = _TestableImportNotifier(ref);
                notifier.setDetectedCsvPreset(preset);
                notifier.setFieldMapping(mapping);
                return notifier;
              }),
              settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
            ],
            child: MaterialApp(
              home: Consumer(
                builder: (context, ref, _) {
                  container = ProviderScope.containerOf(context);
                  adapter = UniversalAdapter(ref: ref);
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final autoAdvanceProvider = adapter.acquisitionSteps[2].canAutoAdvance!;
        final result = container.read(autoAdvanceProvider);
        expect(result, isTrue);
      },
    );

    testWidgets(
      'auto-advance is false when no preset and no payload (manual CSV)',
      (tester) async {
        const mapping = FieldMapping(
          name: 'Manual Mapping',
          columns: [
            ColumnMapping(sourceColumn: 'date', targetField: 'dateTime'),
          ],
        );

        late ProviderContainer container;
        late UniversalAdapter adapter;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              universalImportNotifierProvider.overrideWith((ref) {
                final notifier = _TestableImportNotifier(ref);
                // No payload, no detectedCsvPreset, but has manual mapping.
                notifier.setFieldMapping(mapping);
                return notifier;
              }),
              settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
            ],
            child: MaterialApp(
              home: Consumer(
                builder: (context, ref, _) {
                  container = ProviderScope.containerOf(context);
                  adapter = UniversalAdapter(ref: ref);
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final autoAdvanceProvider = adapter.acquisitionSteps[2].canAutoAdvance!;
        final result = container.read(autoAdvanceProvider);
        expect(result, isFalse);
      },
    );

    testWidgets(
      'auto-advance is false when detectedCsvPreset is set but mapping is null',
      (tester) async {
        const preset = CsvPreset(
          id: 'test-preset',
          name: 'Test Preset',
          signatureHeaders: ['date', 'depth'],
          mappings: {},
        );

        late ProviderContainer container;
        late UniversalAdapter adapter;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              universalImportNotifierProvider.overrideWith((ref) {
                final notifier = _TestableImportNotifier(ref);
                notifier.setDetectedCsvPreset(preset);
                // No field mapping yet.
                return notifier;
              }),
              settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
            ],
            child: MaterialApp(
              home: Consumer(
                builder: (context, ref, _) {
                  container = ProviderScope.containerOf(context);
                  adapter = UniversalAdapter(ref: ref);
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final autoAdvanceProvider = adapter.acquisitionSteps[2].canAutoAdvance!;
        final result = container.read(autoAdvanceProvider);
        expect(result, isFalse);
      },
    );

    testWidgets(
      'auto-advance is false when no payload, no preset, and no mapping',
      (tester) async {
        late ProviderContainer container;
        late UniversalAdapter adapter;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              universalImportNotifierProvider.overrideWith((ref) {
                return _TestableImportNotifier(ref);
              }),
              settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
            ],
            child: MaterialApp(
              home: Consumer(
                builder: (context, ref, _) {
                  container = ProviderScope.containerOf(context);
                  adapter = UniversalAdapter(ref: ref);
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final autoAdvanceProvider = adapter.acquisitionSteps[2].canAutoAdvance!;
        final result = container.read(autoAdvanceProvider);
        expect(result, isFalse);
      },
    );
  });

  // -------------------------------------------------------------------------
  // Provider tests — universalAdapterSourceReadyProvider
  // -------------------------------------------------------------------------

  group('universalAdapterSourceReadyProvider', () {
    testWidgets('returns true when detection result has supported format', (
      tester,
    ) async {
      const detection = DetectionResult(
        format: ui.ImportFormat.csv,
        confidence: 0.9,
      );

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            universalImportNotifierProvider.overrideWith((ref) {
              final notifier = _TestableImportNotifier(ref);
              notifier.setDetectionResult(detection);
              return notifier;
            }),
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final result = container.read(universalAdapterSourceReadyProvider);
      expect(result, isTrue);
    });

    testWidgets('returns false when detection result has unsupported format', (
      tester,
    ) async {
      const detection = DetectionResult(
        format: ui.ImportFormat.unknown,
        confidence: 0.5,
      );

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            universalImportNotifierProvider.overrideWith((ref) {
              final notifier = _TestableImportNotifier(ref);
              notifier.setDetectionResult(detection);
              return notifier;
            }),
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final result = container.read(universalAdapterSourceReadyProvider);
      expect(result, isFalse);
    });

    testWidgets('returns false when detection result is null', (tester) async {
      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            universalImportNotifierProvider.overrideWith((ref) {
              return _TestableImportNotifier(ref);
            }),
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final result = container.read(universalAdapterSourceReadyProvider);
      expect(result, isFalse);
    });
  });

  // -------------------------------------------------------------------------
  // Provider tests — universalAdapterFileSelectedProvider
  // -------------------------------------------------------------------------

  group('universalAdapterFileSelectedProvider', () {
    testWidgets(
      'returns true when detection is done and step is past fileSelection',
      (tester) async {
        const detection = DetectionResult(
          format: ui.ImportFormat.csv,
          confidence: 0.9,
        );

        late ProviderContainer container;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              universalImportNotifierProvider.overrideWith((ref) {
                final notifier = _TestableImportNotifier(ref);
                notifier.setDetectionResult(detection);
                notifier.setCurrentStep(ImportWizardStep.sourceConfirmation);
                return notifier;
              }),
              settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
            ],
            child: MaterialApp(
              home: Consumer(
                builder: (context, ref, _) {
                  container = ProviderScope.containerOf(context);
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final result = container.read(universalAdapterFileSelectedProvider);
        expect(result, isTrue);
      },
    );

    testWidgets('returns false when still on fileSelection step', (
      tester,
    ) async {
      const detection = DetectionResult(
        format: ui.ImportFormat.csv,
        confidence: 0.9,
      );

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            universalImportNotifierProvider.overrideWith((ref) {
              final notifier = _TestableImportNotifier(ref);
              notifier.setDetectionResult(detection);
              // Still on fileSelection step.
              return notifier;
            }),
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final result = container.read(universalAdapterFileSelectedProvider);
      expect(result, isFalse);
    });

    testWidgets('returns false when detection result is null', (tester) async {
      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            universalImportNotifierProvider.overrideWith((ref) {
              return _TestableImportNotifier(ref);
            }),
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final result = container.read(universalAdapterFileSelectedProvider);
      expect(result, isFalse);
    });
  });

  // -------------------------------------------------------------------------
  // buildBundle edge cases — _diveToEntityItem
  // -------------------------------------------------------------------------

  group('buildBundle() - _diveToEntityItem edge cases', () {
    testWidgets('dive with empty siteName is not included in subtitle', (
      tester,
    ) async {
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {
              'dateTime': DateTime(2026, 3, 15, 10, 0),
              'siteName': '',
              'maxDepth': 25.0,
            },
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.dives]!.items.first;

          // Empty siteName should not appear as a subtitle part.
          expect(item.subtitle, isNot(contains('\u00b7 \u00b7')));
          expect(item.subtitle, contains('25.0'));
        },
      );
    });

    testWidgets('dive with runtime prefers runtime over duration', (
      tester,
    ) async {
      final payload = ImportPayload(
        entities: {
          ui.ImportEntityType.dives: [
            {
              'dateTime': DateTime(2026, 3, 15, 10, 0),
              'runtime': const Duration(minutes: 47),
              'duration': const Duration(minutes: 35),
            },
          ],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item = bundle.groups[ImportEntityType.dives]!.items.first;

          expect(item.subtitle, contains('47 min'));
          expect(item.subtitle, isNot(contains('35 min')));
        },
      );
    });
  });

  // -------------------------------------------------------------------------
  // buildBundle edge cases — _certificationToEntityItem
  // -------------------------------------------------------------------------

  group('buildBundle() - certification edge cases', () {
    testWidgets('certification with no level or name shows Unnamed', (
      tester,
    ) async {
      const payload = ImportPayload(
        entities: {
          ui.ImportEntityType.certifications: [<String, dynamic>{}],
        },
      );

      await _runWithAdapter(
        tester,
        overrides: _buildBundleOverrides(payload: payload),
        callback: (adapter) async {
          final bundle = await adapter.buildBundle();
          final item =
              bundle.groups[ImportEntityType.certifications]!.items.first;

          expect(item.title, equals('Unnamed'));
        },
      );
    });
  });

  // -------------------------------------------------------------------------
  // _resolveSelections -- consolidate action edge case
  // -------------------------------------------------------------------------

  group('performImport() - _resolveSelections edge cases', () {
    testWidgets(
      'consolidate on a base-selected buddy links instead of importing a twin '
      '(#756)',
      (tester) async {
        final payload = ImportPayload(
          entities: {
            ui.ImportEntityType.buddies: [
              {'name': 'Jane Doe', 'uddfId': 'Jane Doe'},
            ],
            ui.ImportEntityType.dives: [
              {
                'dateTime': DateTime(2026, 3, 15, 10, 0),
                'maxDepth': 20.0,
                'runtime': const Duration(minutes: 30),
                'buddyRefs': ['Jane Doe'],
              },
            ],
          },
        );

        final existingBuddy = Buddy(
          id: 'buddy-1',
          name: 'Jane Doe',
          createdAt: _now,
          updatedAt: _now,
        );

        final mockDiveRepo = MockDiveRepository();
        when(mockDiveRepo.createDive(any)).thenAnswer(
          (invocation) async => invocation.positionalArguments[0] as Dive,
        );

        final mockBuddyRepo = MockBuddyRepository();
        when(
          mockBuddyRepo.addBuddyToDiveWithRoles(any, any, any),
        ).thenAnswer((_) async {});

        final mockTankPresetRepo = MockTankPresetRepository();
        when(
          mockTankPresetRepo.getPresetById(any),
        ).thenAnswer((_) async => null);

        await _runWithAdapter(
          tester,
          overrides: _fullOverrides(
            payload: payload,
            diver: _testDiver(),
            existingBuddies: [existingBuddy],
            mockDiveRepo: mockDiveRepo,
            mockBuddyRepo: mockBuddyRepo,
            mockTankPresetRepo: mockTankPresetRepo,
          ),
          callback: (adapter) async {
            final bundle = await adapter.buildBundle();
            // performImport needs the duplicate-checked bundle: that is what
            // carries entityMatches (and what the wizard passes in).
            final checked = await adapter.checkDuplicates(bundle);
            await adapter.performImport(
              checked,
              {
                // The duplicate index is ALSO in the base selection set --
                // the shape that used to leak past the consolidate action.
                wizard.ImportEntityType.buddies: {0},
                wizard.ImportEntityType.dives: {0},
              },
              {
                wizard.ImportEntityType.buddies: {
                  0: DuplicateAction.consolidate,
                },
              },
            );

            verifyNever(mockBuddyRepo.createBuddy(any));
            verify(
              mockBuddyRepo.addBuddyToDiveWithRoles(any, 'buddy-1', any),
            ).called(1);
          },
        );
      },
    );

    testWidgets(
      'a skipped duplicate gear item links the dive to the existing item '
      '(#756)',
      (tester) async {
        final payload = ImportPayload(
          entities: {
            ui.ImportEntityType.equipment: [
              {'name': 'Hog Wing', 'type': 'bcd', 'uddfId': '|Hog Wing|'},
            ],
            ui.ImportEntityType.dives: [
              {
                'dateTime': DateTime(2026, 3, 15, 10, 0),
                'maxDepth': 20.0,
                'runtime': const Duration(minutes: 30),
                'equipmentRefs': ['|Hog Wing|'],
              },
            ],
          },
        );

        const existingItem = EquipmentItem(
          id: 'eq-1',
          name: 'Hog Wing',
          type: EquipmentType.bcd,
        );

        final mockDiveRepo = MockDiveRepository();
        when(mockDiveRepo.createDive(any)).thenAnswer(
          (invocation) async => invocation.positionalArguments[0] as Dive,
        );

        final mockEquipmentRepo = MockEquipmentRepository();
        when(
          mockEquipmentRepo.getEquipmentById('eq-1'),
        ).thenAnswer((_) async => existingItem);

        final mockTankPresetRepo = MockTankPresetRepository();
        when(
          mockTankPresetRepo.getPresetById(any),
        ).thenAnswer((_) async => null);

        await _runWithAdapter(
          tester,
          overrides: _fullOverrides(
            payload: payload,
            diver: _testDiver(),
            existingEquipment: [existingItem],
            mockDiveRepo: mockDiveRepo,
            mockEquipmentRepo: mockEquipmentRepo,
            mockTankPresetRepo: mockTankPresetRepo,
          ),
          callback: (adapter) async {
            final bundle = await adapter.buildBundle();
            final checked = await adapter.checkDuplicates(bundle);
            expect(
              checked.groups[wizard.ImportEntityType.equipment]!.entityMatches,
              contains(0),
              reason: 'the gear must be flagged for the link to apply',
            );
            await adapter.performImport(
              checked,
              {
                wizard.ImportEntityType.dives: {0},
              },
              {
                wizard.ImportEntityType.equipment: {0: DuplicateAction.skip},
              },
            );

            verifyNever(mockEquipmentRepo.createEquipment(any));
            final dive =
                verify(mockDiveRepo.createDive(captureAny)).captured.single
                    as Dive;
            expect(dive.gear.map((g) => g.item.id), ['eq-1']);
          },
        );
      },
    );

    testWidgets(
      'a skipped dive type matched by name links the dive to the existing '
      'type (#1834)',
      (tester) async {
        // The incoming slug differs from the existing type's id, which
        // carries a collision suffix, so only the name matches.
        final payload = ImportPayload(
          entities: {
            ui.ImportEntityType.diveTypes: [
              {
                'id': 'search_recovery',
                'uddfId': 'search_recovery',
                'name': 'Search & Recovery',
              },
            ],
            ui.ImportEntityType.dives: [
              {
                'dateTime': DateTime(2026, 3, 15, 10, 0),
                'maxDepth': 20.0,
                'runtime': const Duration(minutes: 30),
                'diveTypeIds': ['search_recovery'],
              },
            ],
          },
        );

        final existingType = DiveTypeEntity(
          id: 'search_recovery_1a2b3c4d',
          diverId: 'diver-1',
          name: 'Search & Recovery',
          createdAt: _now,
          updatedAt: _now,
        );

        final mockDiveRepo = MockDiveRepository();
        when(mockDiveRepo.createDive(any)).thenAnswer(
          (invocation) async => invocation.positionalArguments[0] as Dive,
        );

        final mockDiveTypeRepo = MockDiveTypeRepository();
        when(
          mockDiveTypeRepo.getDiveTypeById(any),
        ).thenAnswer((_) async => null);

        final mockTankPresetRepo = MockTankPresetRepository();
        when(
          mockTankPresetRepo.getPresetById(any),
        ).thenAnswer((_) async => null);

        await _runWithAdapter(
          tester,
          overrides: _fullOverrides(
            payload: payload,
            diver: _testDiver(),
            existingDiveTypes: [existingType],
            mockDiveRepo: mockDiveRepo,
            mockDiveTypeRepo: mockDiveTypeRepo,
            mockTankPresetRepo: mockTankPresetRepo,
          ),
          callback: (adapter) async {
            final checked = await adapter.checkDuplicates(
              await adapter.buildBundle(),
            );
            await adapter.performImport(
              checked,
              {
                wizard.ImportEntityType.diveTypes: {0},
                wizard.ImportEntityType.dives: {0},
              },
              {
                wizard.ImportEntityType.diveTypes: {0: DuplicateAction.skip},
              },
            );

            verifyNever(mockDiveTypeRepo.createDiveType(any));
            final dive =
                verify(mockDiveRepo.createDive(captureAny)).captured.single
                    as Dive;
            expect(dive.diveTypeIds, ['search_recovery_1a2b3c4d']);
          },
        );
      },
    );

    for (final action in [DuplicateAction.consolidate, DuplicateAction.skip]) {
      testWidgets(
        '${action.name} on a duplicate dive center links the dive to the '
        'existing center (#3852)',
        (tester) async {
          // The shape UddfOperatorCenters.harvest leaves for a dive that only
          // names an operator: a generated uddfId, not the center's own name.
          final payload = ImportPayload(
            entities: {
              ui.ImportEntityType.diveCenters: [
                {'name': 'Reef Divers', 'uddfId': 'diveoperator:reef divers'},
              ],
              ui.ImportEntityType.dives: [
                {
                  'dateTime': DateTime(2026, 3, 15, 10, 0),
                  'maxDepth': 20.0,
                  'runtime': const Duration(minutes: 30),
                  'diveOperator': 'Reef Divers',
                  'diveCenterRef': 'diveoperator:reef divers',
                },
              ],
            },
          );

          final existingCenter = DiveCenter(
            id: 'dc-1',
            name: 'Reef Divers',
            createdAt: _now,
            updatedAt: _now,
          );

          final mockDiveRepo = MockDiveRepository();
          when(mockDiveRepo.createDive(any)).thenAnswer(
            (invocation) async => invocation.positionalArguments[0] as Dive,
          );

          final mockDiveCenterRepo = MockDiveCenterRepository();
          when(
            mockDiveCenterRepo.getDiveCenterById('dc-1'),
          ).thenAnswer((_) async => existingCenter);

          final mockTankPresetRepo = MockTankPresetRepository();
          when(
            mockTankPresetRepo.getPresetById(any),
          ).thenAnswer((_) async => null);

          await _runWithAdapter(
            tester,
            overrides: _fullOverrides(
              payload: payload,
              diver: _testDiver(),
              existingDiveCenters: [existingCenter],
              mockDiveRepo: mockDiveRepo,
              mockDiveCenterRepo: mockDiveCenterRepo,
              mockTankPresetRepo: mockTankPresetRepo,
            ),
            callback: (adapter) async {
              final checked = await adapter.checkDuplicates(
                await adapter.buildBundle(),
              );
              await adapter.performImport(
                checked,
                {
                  wizard.ImportEntityType.diveCenters: {0},
                  wizard.ImportEntityType.dives: {0},
                },
                {
                  wizard.ImportEntityType.diveCenters: {0: action},
                },
              );

              verifyNever(mockDiveCenterRepo.createDiveCenter(any));
              final dive =
                  verify(mockDiveRepo.createDive(captureAny)).captured.single
                      as Dive;
              expect(dive.diveCenter?.id, 'dc-1');
            },
          );
        },
      );

      // The dive falls outside the existing trip's dates, so only an explicit
      // link can put it there; a skipped trip of that name may be another
      // year's (#2618).
      final linksTrip = action == DuplicateAction.consolidate;
      testWidgets('${action.name} on a duplicate trip at other dates '
          '${linksTrip ? 'links the dive to it' : 'leaves the dive out'} '
          '(#3852)', (tester) async {
        final payload = ImportPayload(
          entities: {
            ui.ImportEntityType.trips: [
              {'name': 'Belize Trip', 'uddfId': 'trip-1'},
            ],
            ui.ImportEntityType.dives: [
              {
                'dateTime': DateTime(2026, 3, 15, 10, 0),
                'maxDepth': 20.0,
                'runtime': const Duration(minutes: 30),
                'tripRef': 'trip-1',
              },
            ],
          },
        );

        final existingTrip = Trip(
          id: 'existing-trip',
          name: 'Belize Trip',
          startDate: DateTime(2026, 3, 1),
          endDate: DateTime(2026, 3, 7),
          createdAt: _now,
          updatedAt: _now,
        );

        final mockDiveRepo = MockDiveRepository();
        when(mockDiveRepo.createDive(any)).thenAnswer(
          (invocation) async => invocation.positionalArguments[0] as Dive,
        );

        final mockTripRepo = MockTripRepository();

        final mockTankPresetRepo = MockTankPresetRepository();
        when(
          mockTankPresetRepo.getPresetById(any),
        ).thenAnswer((_) async => null);

        await _runWithAdapter(
          tester,
          overrides: _fullOverrides(
            payload: payload,
            diver: _testDiver(),
            existingTrips: [existingTrip],
            mockDiveRepo: mockDiveRepo,
            mockTripRepo: mockTripRepo,
            mockTankPresetRepo: mockTankPresetRepo,
          ),
          callback: (adapter) async {
            final checked = await adapter.checkDuplicates(
              await adapter.buildBundle(),
            );
            await adapter.performImport(
              checked,
              {
                wizard.ImportEntityType.trips: {0},
                wizard.ImportEntityType.dives: {0},
              },
              {
                wizard.ImportEntityType.trips: {0: action},
              },
            );

            verifyNever(mockTripRepo.createTrip(any));
            final dive =
                verify(mockDiveRepo.createDive(captureAny)).captured.single
                    as Dive;
            expect(dive.tripId, linksTrip ? 'existing-trip' : isNull);
          },
        );
      });

      testWidgets(
        '${action.name} on a duplicate certification links the course to the '
        'existing certification (#3852)',
        (tester) async {
          const payload = ImportPayload(
            entities: {
              ui.ImportEntityType.certifications: [
                {
                  'name': 'Open Water',
                  'agency': CertificationAgency.padi,
                  'uddfId': 'cert-1',
                },
              ],
              ui.ImportEntityType.courses: [
                {
                  'name': 'Open Water Course',
                  'uddfId': 'course-1',
                  'certificationRefs': ['cert-1'],
                },
              ],
            },
          );

          final existingCert = Certification(
            id: 'existing-cert',
            name: 'Open Water',
            agency: CertificationAgency.padi.name,
            createdAt: _now,
            updatedAt: _now,
          );

          final mockCertificationRepo = MockCertificationRepository();
          when(
            mockCertificationRepo.getCertificationById('existing-cert'),
          ).thenAnswer((_) async => existingCert);

          final mockCourseRepo = MockCourseRepository();
          when(mockCourseRepo.createCourse(any)).thenAnswer(
            (invocation) async => invocation.positionalArguments[0] as Course,
          );
          when(
            mockCourseRepo.setCourseCertifications(any, any),
          ).thenAnswer((_) async {});

          await _runWithAdapter(
            tester,
            overrides: _fullOverrides(
              payload: payload,
              diver: _testDiver(),
              existingCertifications: [existingCert],
              mockCertificationRepo: mockCertificationRepo,
              mockCourseRepo: mockCourseRepo,
            ),
            callback: (adapter) async {
              final checked = await adapter.checkDuplicates(
                await adapter.buildBundle(),
              );
              await adapter.performImport(
                checked,
                {
                  wizard.ImportEntityType.certifications: {0},
                  wizard.ImportEntityType.courses: {0},
                },
                {
                  wizard.ImportEntityType.certifications: {0: action},
                },
              );

              verifyNever(mockCertificationRepo.createCertification(any));
              verify(
                mockCourseRepo.setCourseCertifications(any, ['existing-cert']),
              ).called(1);
            },
          );
        },
      );
    }

    testWidgets(
      'import as new on a duplicate dive center links the dive to the new '
      'center, not the matched one (#3852)',
      (tester) async {
        final payload = ImportPayload(
          entities: {
            ui.ImportEntityType.diveCenters: [
              {'name': 'Reef Divers', 'uddfId': 'dc-file-1'},
            ],
            ui.ImportEntityType.dives: [
              {
                'dateTime': DateTime(2026, 3, 15, 10, 0),
                'maxDepth': 20.0,
                'runtime': const Duration(minutes: 30),
                'diveCenterRef': 'dc-file-1',
              },
            ],
          },
        );

        final existingCenter = DiveCenter(
          id: 'dc-1',
          name: 'Reef Divers',
          createdAt: _now,
          updatedAt: _now,
        );

        final mockDiveRepo = MockDiveRepository();
        when(mockDiveRepo.createDive(any)).thenAnswer(
          (invocation) async => invocation.positionalArguments[0] as Dive,
        );

        final created = <String, DiveCenter>{};
        final mockDiveCenterRepo = MockDiveCenterRepository();
        when(mockDiveCenterRepo.createDiveCenter(any)).thenAnswer((invocation) {
          final center = invocation.positionalArguments[0] as DiveCenter;
          created[center.id] = center;
          return Future.value(center);
        });
        when(mockDiveCenterRepo.getDiveCenterById(any)).thenAnswer(
          (invocation) async => created[invocation.positionalArguments[0]],
        );

        final mockTankPresetRepo = MockTankPresetRepository();
        when(
          mockTankPresetRepo.getPresetById(any),
        ).thenAnswer((_) async => null);

        await _runWithAdapter(
          tester,
          overrides: _fullOverrides(
            payload: payload,
            diver: _testDiver(),
            existingDiveCenters: [existingCenter],
            mockDiveRepo: mockDiveRepo,
            mockDiveCenterRepo: mockDiveCenterRepo,
            mockTankPresetRepo: mockTankPresetRepo,
          ),
          callback: (adapter) async {
            final checked = await adapter.checkDuplicates(
              await adapter.buildBundle(),
            );
            await adapter.performImport(
              checked,
              {
                wizard.ImportEntityType.diveCenters: {0},
                wizard.ImportEntityType.dives: {0},
              },
              {
                wizard.ImportEntityType.diveCenters: {
                  0: DuplicateAction.importAsNew,
                },
              },
            );

            final dive =
                verify(mockDiveRepo.createDive(captureAny)).captured.single
                    as Dive;
            expect(dive.diveCenter?.id, created.keys.single);
            expect(dive.diveCenter?.id, isNot('dc-1'));
          },
        );
      },
    );

    testWidgets(
      'items with no duplicate action are included from base selection',
      (tester) async {
        final payload = ImportPayload(
          entities: {
            ui.ImportEntityType.dives: [
              {
                'dateTime': DateTime(2026, 3, 15, 10, 0),
                'maxDepth': 20.0,
                'runtime': const Duration(minutes: 30),
              },
              {
                'dateTime': DateTime(2026, 3, 16, 10, 0),
                'maxDepth': 15.0,
                'runtime': const Duration(minutes: 25),
              },
            ],
          },
        );

        final mockDiveRepo = MockDiveRepository();

        final mockTankPresetRepo = MockTankPresetRepository();
        when(
          mockTankPresetRepo.getPresetById(any),
        ).thenAnswer((_) async => null);

        await _runWithAdapter(
          tester,
          overrides: _fullOverrides(
            payload: payload,
            diver: _testDiver(),
            mockDiveRepo: mockDiveRepo,
            mockTankPresetRepo: mockTankPresetRepo,
          ),
          callback: (adapter) async {
            final bundle = await adapter.buildBundle();
            final result = await adapter.performImport(bundle, {
              // Both dives selected, no duplicate actions.
              wizard.ImportEntityType.dives: {0, 1},
            }, {});

            // Both should be imported, zero skipped.
            expect(result.skippedCount, equals(0));
            expect(result.errorMessage, isNull);
          },
        );
      },
    );
  });
}

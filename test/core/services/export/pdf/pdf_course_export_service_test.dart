import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/pdf_templates/pdf_localization.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/export/pdf/pdf_course_export_service.dart';
import 'package:submersion/core/services/pdf_templates/pdf_date_formatter.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/domain/entities/course_instructor.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/signatures/data/services/signature_storage_service.dart';

import '../../../../helpers/mock_channels.dart';
import '../../../../helpers/pdf_text.dart';
import '../../../../helpers/test_database.dart';
import '../../../../helpers/fake_hosts.dart';

/// The course training log must report total *runtime*, not bottom time (#644).
/// The historical ISO rendering these tests were written against; the diver's
/// own date and time preferences are covered in pdf_date_preference_test.dart.
final isoDates = PdfDateFormatter(
  dateFormat: DateFormatPreference.yyyymmdd,
  timeFormat: TimeFormat.twentyFourHour,
);

const metric = UnitFormatter(AppSettings());
const imperial = UnitFormatter(
  AppSettings(
    depthUnit: DepthUnit.feet,
    temperatureUnit: TemperatureUnit.fahrenheit,
  ),
);

void main() {
  // PdfFonts downloads Roboto on first use. The font host answers as
  // offline, so the PDF falls back to Helvetica, as it would on a device
  // without a network, and its text stays readable for the assertions.
  setUp(() {
    serveFakeHost('fonts.gstatic.com');
  });

  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory shareDir;
  late PdfCourseExportService service;

  setUpAll(() async {
    shareDir = await Directory.systemTemp.createTemp('course_pdf_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => call.method == 'getApplicationDocumentsDirectory'
              ? shareDir.path
              : null,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/share'),
          (call) async => null,
        );
  });
  tearDownAll(clearPathAndShareChannelMocks);

  tearDownAll(() async {
    if (await shareDir.exists()) await shareDir.delete(recursive: true);
  });

  setUp(() async {
    await setUpTestDatabase();
    service = PdfCourseExportService();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  final course = Course(
    id: 'course-1',
    diverId: 'diver-1',
    name: 'Advanced Open Water',
    agency: CertificationAgency.padi.name,
    startDate: DateTime(2026, 5, 27),
    completionDate: DateTime(2026, 5, 29),
    instructorName: 'Jane Instructor',
    // As a repository read carries it (issue #5728).
    instructors: [
      CourseInstructor(
        id: 'jane',
        courseId: 'course-1',
        name: 'Jane Instructor',
        createdAt: DateTime(2026, 5, 27),
        updatedAt: DateTime(2026, 5, 27),
      ),
    ],
    createdAt: DateTime(2026, 5, 27),
    updatedAt: DateTime(2026, 5, 29),
  );

  Dive trainingDive({
    required String id,
    required int number,
    Duration? runtime,
    Duration? bottomTime,
    double? maxDepth,
    double? waterTemp,
  }) => Dive(
    id: id,
    diveNumber: number,
    dateTime: DateTime(2026, 5, 27 + number, 9),
    runtime: runtime,
    bottomTime: bottomTime,
    maxDepth: maxDepth,
    waterTemp: waterTemp,
  );

  /// Runs the export and returns the visible text of the generated PDF.
  Future<String> exportText(
    List<Dive> dives, {
    UnitFormatter units = metric,
    PdfLocalization? localization,
    Course? of,
  }) async {
    final path = await service.exportCourseTrainingLogToPdf(
      of ?? course,
      dives,
      dates: isoDates,
      units: units,
      localization: localization,
    );
    final bytes = await File(path).readAsBytes();
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    return pdfVisibleText(bytes);
  }

  // A diver's own signature verifies nothing (issue #6303).
  group('the signatures of a dive', () {
    Future<void> store({required bool self}) async {
      await DatabaseService.instance.database.customStatement(
        'INSERT INTO dives (id, dive_date_time, created_at, updated_at) '
        "VALUES ('d1', 0, 0, 0)",
      );
      final signatures = SignatureStorageService();
      final png = Uint8List.fromList(const [0]);
      await signatures.saveSignature(
        diveId: 'd1',
        imageBytes: png,
        signerName: 'Ines',
      );
      if (self) {
        await signatures.saveSelfSignature(
          diveId: 'd1',
          imageBytes: png,
          signerName: 'Marco',
        );
      }
    }

    test('are headed Verified by without the diver\'s own', () async {
      await store(self: false);
      final text = await exportText([trainingDive(id: 'd1', number: 1)]);
      expect(text, contains('Verified by:'));
      expect(text, isNot(contains('Signatures:')));
    });

    test('hold only the newest of the diver\'s own', () async {
      await store(self: true);
      await SignatureStorageService().saveSelfSignature(
        diveId: 'd1',
        imageBytes: Uint8List.fromList(const [0]),
        signerName: 'Older',
        signedAt: DateTime(2020),
      );
      final text = await exportText([trainingDive(id: 'd1', number: 1)]);
      expect(text, contains('Marco Diver'));
      expect(text, isNot(contains('Older')));
    });

    test('are headed Signatures with it', () async {
      await store(self: true);
      final text = await exportText([trainingDive(id: 'd1', number: 1)]);
      expect(text, contains('Signatures:'));
      expect(text, contains('Marco Diver'));
      expect(text, isNot(contains('Verified by:')));
    });
  });

  // Several people taught a course (issue #5728): one row each, labelled
  // with their role.
  test('every instructor prints, labelled with their role', () async {
    CourseInstructor e(
      String id,
      String name,
      CourseInstructorRole role, [
      String? number,
    ]) => CourseInstructor(
      id: id,
      courseId: course.id,
      name: name,
      number: number,
      role: role,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    final text = await exportText(
      [],
      of: course.copyWith(
        instructors: [
          e('a', 'Anna Lee', CourseInstructorRole.instructor, '123456'),
          e('s', 'Sam Okafor', CourseInstructorRole.assistantInstructor),
        ],
      ),
    );
    expect(text, contains('Anna Lee'));
    expect(text, contains('123456'));
    expect(text, contains('Sam Okafor'));
    expect(text, contains('Assistant instructor'));
    expect(text, isNot(contains('Jane Instructor')));
    expect(text, isNot(contains('Unknown Instructor')));
  });

  test(
    'a buddy linked with no name written prints Unknown Instructor',
    () async {
      final text = await exportText(
        [],
        of: course.copyWith(
          instructors: [
            CourseInstructor(
              id: 'b',
              courseId: course.id,
              buddyId: 'buddy-1',
              number: '42',
              createdAt: DateTime(2026),
              updatedAt: DateTime(2026),
            ),
          ],
        ),
      );
      expect(text, contains('Unknown Instructor'));
      expect(text, contains('42'));
    },
  );

  test('a course with no instructors prints Unknown Instructor', () async {
    final text = await exportText(
      [],
      of: course.copyWith(instructors: const []),
    );
    expect(text, contains('Unknown Instructor'));
  });

  test('the status of a course still to come is Upcoming (#5281)', () async {
    final open = course.clearCompletionDate();
    final before = await withClock(
      Clock.fixed(DateTime(2026, 5, 24, 20)),
      () => exportText([], of: open),
    );
    expect(before, contains('Upcoming'));
    expect(before, isNot(contains('In Progress')));

    final onTheDay = await withClock(
      Clock.fixed(DateTime(2026, 5, 27, 8)),
      () => exportText([], of: open),
    );
    expect(onTheDay, contains('In Progress'));
  });

  test(
    'the status of a course with no dates is Not Dated Yet (#5677)',
    () async {
      final text = await exportText(
        [],
        of: course.clearCompletionDate().copyWith(startDate: null),
      );
      expect(text, contains('Not Dated Yet'));
      expect(text, isNot(contains('In Progress')));
    },
  );

  test('a completed course with no start prints Not set beside Start Date '
      '(#5677)', () async {
    final text = await exportText([], of: course.copyWith(startDate: null));
    expect(text, contains('Not set'));
    expect(text, isNot(contains('Dates not set')));
  });

  test('Total Minutes sums runtime, not bottom time', () async {
    final text = await exportText([
      trainingDive(
        id: 'd1',
        number: 1,
        runtime: const Duration(minutes: 62),
        bottomTime: const Duration(minutes: 50),
        maxDepth: 25.0,
      ),
      trainingDive(
        id: 'd2',
        number: 2,
        bottomTime: const Duration(minutes: 40),
        maxDepth: 18.0,
      ),
    ]);

    expect(
      text,
      contains('62 Total Minutes'),
      reason:
          'the runtime 62 with no bottom time counted as one; bottom time '
          'alone would understate the training log at 90 (#644, #3304)',
    );
    expect(text, contains('2 Training Dives'));
    expect(text, contains('25.0m Max Depth'));
  });

  test('per-dive Duration chip prints runtime, not bottom time', () async {
    final text = await exportText([
      trainingDive(
        id: 'd1',
        number: 1,
        runtime: const Duration(minutes: 62),
        bottomTime: const Duration(minutes: 50),
        maxDepth: 25.0,
      ),
    ]);

    expect(text, contains('Duration 62 min'));
    expect(text, isNot(contains('50 min')));
  });

  test('a runtime-only dive still gets a Duration chip', () async {
    // Before #644 the chip was gated on bottomTime, so a dive logged with only
    // a runtime rendered no duration at all.
    final text = await exportText([
      trainingDive(id: 'd1', number: 1, runtime: const Duration(minutes: 47)),
    ]);

    expect(text, contains('Duration 47 min'));
    expect(text, contains('47 Total Minutes'));
  });

  test('course dates follow the diver\'s preferences (#964)', () async {
    final path = await service.exportCourseTrainingLogToPdf(
      course,
      [
        Dive(
          id: 'd1',
          diveNumber: 1,
          dateTime: DateTime(2026, 5, 28, 14, 30),
          runtime: const Duration(minutes: 47),
        ),
      ],
      dates: PdfDateFormatter(
        dateFormat: DateFormatPreference.ddmmyyyy,
        timeFormat: TimeFormat.twelveHour,
      ),
      units: metric,
    );

    final text = pdfVisibleText(await File(path).readAsBytes());
    // Course start date on the cover, dive date and time on the entry.
    expect(text, contains('27/05/2026'));
    expect(text, contains('28/05/2026'));
    expect(text, contains('2:30'));
    expect(text, contains('PM'));
    expect(text, isNot(contains('2026-05-27')));
    expect(text, isNot(contains('14:30')));

    expect(
      path,
      contains(DateFormat('yyyy-MM-dd').format(DateTime.now())),
      reason: 'the file name stays ISO so training logs sort by date (#964)',
    );
  });

  test('a dive with only a bottom time renders no Duration chip', () async {
    final text = await exportText([
      trainingDive(
        id: 'd1',
        number: 1,
        bottomTime: const Duration(minutes: 40),
        maxDepth: 12.0,
      ),
    ]);

    expect(text, isNot(contains('Duration')));
    expect(text, contains('0 Total Minutes'));
  });

  test('a dive with no duration at all renders no Duration chip', () async {
    final text = await exportText([
      trainingDive(id: 'd1', number: 1, maxDepth: 12.0),
    ]);

    expect(text, isNot(contains('Duration')));
    expect(text, contains('0 Total Minutes'));
  });

  // The Course Notes page used to be a fixed pw.Page, which never paginates:
  // notes taller than the sheet were dropped from the export.
  test('course notes longer than a page continue onto another sheet', () async {
    final longNotes = List.generate(
      400,
      (i) => 'Sentence $i of a very long course debrief.',
    ).join(' ');
    final path = await service.exportCourseTrainingLogToPdf(
      course.copyWith(notes: longNotes),
      [trainingDive(id: 'd1', number: 1, maxDepth: 12.0)],
      dates: isoDates,
      units: metric,
    );
    final bytes = await File(path).readAsBytes();

    final text = pdfVisibleText(bytes);
    expect(text, contains('Course Notes'));
    expect(text, contains('Sentence 0 of'));
    expect(
      text,
      contains('Sentence 399 of'),
      reason: 'the tail of the course notes must not be dropped',
    );
    expect(
      pdfPageCount(bytes),
      greaterThan(3),
      reason: 'cover, one dive page, and notes that need more than one sheet',
    );
  });

  group('dive depth and temperature follow the diver\'s units', () {
    List<Dive> dives() => [
      trainingDive(
        id: 'd1',
        number: 1,
        runtime: const Duration(minutes: 47),
        maxDepth: 30.0,
        waterTemp: 20.0,
      ),
    ];

    test('renders feet and fahrenheit for an imperial diver', () async {
      final text = await exportText(dives(), units: imperial);

      expect(
        text,
        contains('98.4ft Max Depth'),
        reason: 'cover stat box: 30 m is 98.4 ft',
      );
      expect(text, contains('Max Depth 98.4ft'), reason: 'per-dive chip');
      expect(text, contains('Water Temp 68°F'), reason: '20 C is 68 F');
      expect(text, isNot(contains('30.0m')));
      expect(text, isNot(contains('°C')));
    });

    test('renders meters and celsius for a metric diver', () async {
      final text = await exportText(dives());

      expect(text, contains('30.0m Max Depth'));
      expect(text, contains('Max Depth 30.0m'));
      expect(text, contains('Water Temp 20°C'));
      expect(text, isNot(contains('ft')));
      expect(text, isNot(contains('°F')));
    });
  });

  test('prints in the app language (#2252)', () async {
    final fr = PdfLocalization.forLanguageCode('fr');

    final text = await exportText([
      trainingDive(id: 'fr1', number: 1, runtime: const Duration(minutes: 40)),
    ], localization: fr);

    expect(text, contains(fr.l10n.pdf_trainingLog));
    expect(text, isNot(contains('Training Log')));
    expect(text, contains(fr.l10n.pdf_trainingDives));
  });

  test('instructor number and location print in French (#2252)', () async {
    final fr = PdfLocalization.forLanguageCode('fr');
    final path = await service.exportCourseTrainingLogToPdf(
      course.copyWith(
        instructorNumber: 'PADI-123',
        instructors: [course.instructors.single.copyWith(number: 'PADI-123')],
        location: 'Marseille',
      ),
      [
        trainingDive(
          id: 'fr2',
          number: 1,
          runtime: const Duration(minutes: 40),
        ),
      ],
      dates: isoDates,
      units: metric,
      localization: fr,
    );
    final text = pdfVisibleText(await File(path).readAsBytes());

    expect(text, contains(fr.l10n.pdf_instructorNumber));
    expect(text, contains('PADI-123'));
    expect(text, contains(fr.l10n.pdf_location));
    expect(text, contains(fr.l10n.pdf_completionDate));
    expect(text, contains(fr.l10n.pdf_statusCompleted));
  });

  test('the training log is named after the course in any script', () {
    final day = DateTime(2026, 5, 28);
    expect(
      trainingLogFileName('Advanced Open Water', day),
      'training_log_Advanced_Open_Water_2026-05-28.pdf',
    );
    expect(
      trainingLogFileName('Plongée Épave', day),
      'training_log_Plongée_Épave_2026-05-28.pdf',
    );
    expect(trainingLogFileName('', day), 'training_log_2026-05-28.pdf');
  });
}

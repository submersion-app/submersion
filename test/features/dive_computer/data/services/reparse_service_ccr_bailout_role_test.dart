import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_service.dart';

/// Issue #5801: on a CCR dive with a known diluent every open-circuit gas is
/// a bailout, but an older import ranked them (leanest Bailout, 41% O2 or
/// more Deco, the rest Stage; before #5413 the untagged diluent too), and
/// before #2319 gave each the open-circuit guess for its O2. A re-parse gives a stored role that is only one of
/// those guesses the bailout role; a role the diver chose that neither
/// importer would have given stays.
void main() {
  late AppDatabase db;
  final nowMs = DateTime.utc(2026, 12, 16, 9).millisecondsSinceEpoch;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('dive-1'),
            diveDateTime: Value(nowMs),
            diveMode: const Value('ccr'),
            notes: const Value(''),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion(
            id: const Value('comp-1'),
            name: const Value('Perdix'),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
    final now = DateTime.fromMillisecondsSinceEpoch(nowMs);
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion(
            id: const Value('src-1'),
            diveId: const Value('dive-1'),
            computerId: const Value('comp-1'),
            isPrimary: const Value(true),
            sourceFormat: const Value('dive_computer'),
            rawData: Value(Uint8List.fromList(List.filled(64, 0xAB))),
            importedAt: Value(now),
            createdAt: Value(now),
          ),
        );
  });

  tearDown(() => db.close());

  /// 60 minutes on the loop with a tagged Tx 17/48 diluent and three
  /// open-circuit gases, none on a transmitter.
  pigeon.ParsedDive parse({bool untaggedDiluent = false}) => pigeon.ParsedDive(
    fingerprint: 'fp',
    dateTimeYear: 2026,
    dateTimeMonth: 12,
    dateTimeDay: 16,
    dateTimeHour: 9,
    dateTimeMinute: 0,
    dateTimeSecond: 0,
    maxDepthMeters: 60.0,
    avgDepthMeters: 35.0,
    durationSeconds: 3600,
    diveMode: 'ccr',
    samples: [
      for (var m = 0; m < 60; m++)
        pigeon.ProfileSample(
          timeSeconds: m * 60,
          depthMeters: m < 40 ? 60.0 : 6.0,
          gasMixIndex: 0,
        ),
    ],
    tanks: const [],
    gasMixes: [
      pigeon.GasMix(
        index: 0,
        o2Percent: 17.0,
        hePercent: 48.0,
        usage: untaggedDiluent ? null : 2,
      ),
      pigeon.GasMix(index: 1, o2Percent: 18.0, hePercent: 48.0),
      pigeon.GasMix(index: 2, o2Percent: 32.0, hePercent: 0.0),
      pigeon.GasMix(index: 3, o2Percent: 50.0, hePercent: 0.0),
    ],
    events: const [],
  );

  /// The rows an older import wrote, one per gas at the gas's index, with
  /// the ranking's roles unless an argument says otherwise.
  Future<void> storeOldImport({
    String bottomRole = 'bailout',
    String ean32Role = 'stage',
    String ean50Role = 'deco',
    String? ean50Marks,
  }) async {
    Future<void> store(
      int index,
      double o2,
      double he,
      String role, {
      String? marks,
    }) => db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion(
            id: Value('tank-$index'),
            diveId: const Value('dive-1'),
            computerId: const Value('comp-1'),
            o2Percent: Value(o2),
            hePercent: Value(he),
            tankOrder: Value(index),
            sourceTankIndex: Value(index),
            tankRole: Value(role),
            handSetFields: Value(marks),
          ),
        );
    await store(0, 17.0, 48.0, 'diluent');
    await store(1, 18.0, 48.0, bottomRole);
    await store(2, 32.0, 0.0, ean32Role);
    await store(3, 50.0, 0.0, ean50Role, marks: ean50Marks);
  }

  Future<void> reparse({bool untaggedDiluent = false}) =>
      ReparseService(db: db).applyParsedUpdate(
        diveId: 'dive-1',
        sourceRowId: 'src-1',
        parsed: parse(untaggedDiluent: untaggedDiluent),
        descriptorVendor: 'Shearwater',
        descriptorProduct: 'Perdix',
        descriptorModel: 0,
        libdivecomputerVersion: null,
      );

  Future<String> roleOf(String id) async => (await (db.select(
    db.diveTanks,
  )..where((t) => t.id.equals(id))).getSingle()).tankRole;

  test('a re-parse makes the old ranking\'s Deco and Stage bailouts', () async {
    await storeOldImport();

    await reparse();

    expect(await roleOf('tank-0'), 'diluent');
    expect(await roleOf('tank-1'), 'bailout');
    expect(await roleOf('tank-2'), 'bailout');
    expect(await roleOf('tank-3'), 'bailout');
  });

  test('a re-parse makes the Back Gas and Deco an import before #2319 gave '
      'bailouts', () async {
    // That importer gave every pressureless gas the open-circuit guess for
    // its O2: Back Gas below 41%, Deco from there.
    await storeOldImport(bottomRole: 'backGas', ean32Role: 'backGas');

    await reparse();

    expect(await roleOf('tank-1'), 'bailout');
    expect(await roleOf('tank-2'), 'bailout');
    expect(await roleOf('tank-3'), 'bailout');
  });

  test('on a computer that tags no diluent, the Stage the ranking before '
      '#5413 gave the bottom bailout becomes a bailout', () async {
    // Before #5413 the untagged 17/48 diluent was ranked with the rest: it
    // took Bailout, so 18/48 came in as Stage. Its Bailout stays (#5413).
    await storeOldImport(bottomRole: 'stage');

    await reparse(untaggedDiluent: true);

    expect(await roleOf('tank-1'), 'bailout');
    expect(await roleOf('tank-2'), 'bailout');
    expect(await roleOf('tank-3'), 'bailout');
  });

  test('a role the diver set by hand stays, even one an older importer '
      'would have guessed', () async {
    // Set on the dive page after #5801 (planned open-circuit deco on a
    // hybrid dive): the Save marks the role.
    await storeOldImport(ean50Marks: '["role"]');

    await reparse();

    expect(await roleOf('tank-3'), 'deco');
    expect(await roleOf('tank-2'), 'bailout');
  });

  test('a role the old ranking would not have given stays', () async {
    // Neither older importer gave EAN50 Stage, EAN32 Deco or the 18/48
    // Stage, so each of these is the diver's.
    await storeOldImport(
      bottomRole: 'stage',
      ean32Role: 'deco',
      ean50Role: 'stage',
    );

    await reparse();

    expect(await roleOf('tank-1'), 'stage');
    expect(await roleOf('tank-2'), 'deco');
    expect(await roleOf('tank-3'), 'stage');
  });
}

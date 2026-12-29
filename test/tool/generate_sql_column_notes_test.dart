import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../tool/generate_sql_column_notes.dart';

void main() {
  late Directory tables;

  setUp(() {
    tables = Directory.systemTemp.createTempSync('sql_column_notes_');
  });
  tearDown(() => tables.deleteSync(recursive: true));

  void write(String name, String source) =>
      File(p.join(tables.path, name)).writeAsStringSync(source);

  test('a column declared in a mixin is noted under the table using it', () {
    // A table library near the 800-line guard moves columns into a mixin in
    // its own file (issue #6133); their comments must still reach the notes.
    write('widget_columns.dart', '''
mixin WidgetLeadingColumns on Table {
  /// The widget's colour name.
  TextColumn get colour => text()();
}
''');
    write('widget_tables.dart', '''
class Widgets extends Table with WidgetLeadingColumns {
  /// How many the diver owns.
  IntColumn get count => integer()();
}
''');

    expect(readSqlColumnNotes(tables), {
      'widgets': {
        'colour': "The widget's colour name",
        'count': 'How many the diver owns',
      },
    });
  });

  test('a mixin follows the table name override of the table using it', () {
    write('a_columns.dart', '''
mixin LegacyColumns on Table {
  // Kept for old peers.
  TextColumn get legacy => text()();
}
''');
    write('b_tables.dart', '''
class Renamed extends Table with LegacyColumns {
  @override
  String get tableName => 'old_name';
}
''');

    expect(readSqlColumnNotes(tables), {
      'old_name': {'legacy': 'Kept for old peers'},
    });
  });

  test('mixins on a wrapped with clause are found', () {
    // dart format moves the clause to its own line past 80 columns.
    write('columns.dart', '''
mixin FirstColumns on Table {
  /// The first one.
  TextColumn get first => text()();
}

mixin SecondColumns on Table {
  /// The second one.
  TextColumn get second => text()();
}
''');
    write('tables.dart', '''
class Widgets extends Table
    with FirstColumns, SecondColumns {
  /// The third one.
  TextColumn get third => text()();
}
''');

    expect(readSqlColumnNotes(tables), {
      'widgets': {
        'first': 'The first one',
        'second': 'The second one',
        'third': 'The third one',
      },
    });
  });

  test('a mixin two tables share is noted under both', () {
    write('columns.dart', '''
mixin SharedColumns on Table {
  /// When it was made.
  IntColumn get madeAt => integer()();
}
''');
    write('tables.dart', '''
class Gadgets extends Table with SharedColumns {}

class Widgets extends Table with SharedColumns {
  @override
  String get tableName => 'old_widgets';
}
''');

    expect(readSqlColumnNotes(tables), {
      'gadgets': {'made_at': 'When it was made'},
      'old_widgets': {'made_at': 'When it was made'},
    });
  });

  test('a mixin no table uses adds no notes', () {
    write('orphan_columns.dart', '''
mixin OrphanColumns on Table {
  /// Nobody reads this.
  TextColumn get lonely => text()();
}
''');

    expect(readSqlColumnNotes(tables), isEmpty);
  });
}

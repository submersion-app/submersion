/// Opens the bytes of another app's SQLite database for reading.
///
/// Natively they are copied to a private temporary file; in a browser they
/// stay in the page's memory, on the copy of sqlite3.wasm the backup checks
/// use (issue #4165). Neither changes the bytes it is given.
library;

export 'package:submersion/features/universal_import/data/services/sqlite_temp_copy_io.dart'
    if (dart.library.js_interop) 'package:submersion/features/universal_import/data/services/sqlite_temp_copy_web.dart';

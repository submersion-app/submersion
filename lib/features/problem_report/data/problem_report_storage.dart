/// Where the problem report text is kept: a file on native builds, browser
/// storage on the web.
library;

export 'package:submersion/features/problem_report/data/problem_report_storage_io.dart'
    if (dart.library.js_interop) 'package:submersion/features/problem_report/data/problem_report_storage_web.dart';

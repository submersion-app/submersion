/// Routes of the problem report pages.
abstract final class ProblemReportPaths {
  static const form = '/report-problem';
  static const previewSegment = 'preview';
  static const preview = '$form/$previewSegment';
  static const logSegment = 'log';
  static const log = '$preview/$logSegment';
  static const myReports = '/my-reports';
}

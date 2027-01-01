/// Where the issue behind a report stands.
enum SentReportState { open, closed }

/// A report the relay has published, as "My reports" lists it.
class SentReport {
  const SentReport({
    required this.reportId,
    required this.token,
    required this.title,
    required this.issueNumber,
    required this.issueUrl,
    required this.sentAt,
    this.state = SentReportState.open,
    this.isComment = false,
  });

  factory SentReport.fromJson(Map<String, dynamic> json) => SentReport(
    reportId: json['reportId'] as String,
    token: json['token'] as String,
    title: json['title'] as String,
    issueNumber: json['issueNumber'] as int,
    issueUrl: Uri.parse(json['issueUrl'] as String),
    sentAt: DateTime.parse(json['sentAt'] as String).toUtc(),
    state: SentReportState.values.byName(json['state'] as String),
    isComment: json['isComment'] as bool,
  );

  final String reportId;

  /// Proves to the relay that this device sent the report.
  final String token;
  final String title;
  final int issueNumber;

  /// The issue, or the comment when [isComment].
  final Uri issueUrl;

  /// In UTC.
  final DateTime sentAt;

  /// As of the last time the relay was asked.
  final SentReportState state;

  /// Whether the report was added to an issue someone else had opened.
  final bool isComment;

  SentReport copyWith({SentReportState? state}) => SentReport(
    reportId: reportId,
    token: token,
    title: title,
    issueNumber: issueNumber,
    issueUrl: issueUrl,
    sentAt: sentAt,
    state: state ?? this.state,
    isComment: isComment,
  );

  Map<String, dynamic> toJson() => {
    'reportId': reportId,
    'token': token,
    'title': title,
    'issueNumber': issueNumber,
    'issueUrl': issueUrl.toString(),
    'sentAt': sentAt.toUtc().toIso8601String(),
    'state': state.name,
    'isComment': isComment,
  };
}

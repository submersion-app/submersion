/// Text that the operating system or somebody else's server put into the log,
/// and the errors of the app's own clients for them. Such text can name the
/// diver in ways no other rule recognises, so these go by the words around it.
library;

import 'dart:math';

// ---- Devices ----

/// A mouse or keyboard, often named after its owner, that was looked at while
/// searching for a dive computer on USB. One that matched is not masked.
final strangersUsbDevice = RegExp(
  r"(?<=\bHID 0x[0-9A-Fa-f]{1,8}:0x[0-9A-Fa-f]{1,8} ')[^\n]{1,256}?"
  "(?=' is not this dive computer)",
);

/// Each watch in a list, which has the name the diver gave it.
final garminWatch = RegExp(
  r'(?<=device\(s\) found: |\(serial [^\s()]{1,64}\), )[^\n]{1,200}?'
  r'(?= \(serial )',
);

// ---- What a server answers ----

/// The end of a `GitException`, up to the end of the line: the answer can have
/// brackets of its own, and its other lines are left out.
final gitAnswer = RegExp(
  r'(?<=\bGitException\([^()\n]{1,40}\): [^\[\n]{1,600} \[)[^\n]+',
);

/// What tells why a push failed without telling whose it was, see
/// `classifyPushRefusal`.
const _gitReasons = [
  'fetch first',
  'non-fast-forward',
  'stale info',
  'failed to lock',
  'cannot lock',
  'failed to update ref',
  'already exists',
  'incorrect old value',
  'pre-receive hook declined',
  'protected branch',
  'protected ref',
  'force push',
  'GH001',
  'large files detected',
  'too large',
  'larger than',
  'size limit',
  'rate limit',
  'bad credentials',
  'not found',
  'denied',
];

/// Keeps an answer that is nothing but a usual reason, and of any other only
/// the reasons in it.
String maskGitAnswer(Match match) {
  final answer = match[0]!;
  final closing = _closingBrackets(answer);
  final words = answer
      .substring(0, answer.length - closing.length)
      .toLowerCase();
  final reasons = [
    for (final reason in _gitReasons)
      if (words.contains(reason.toLowerCase())) reason,
  ];
  if (reasons.length == 1 && words == reasons.single.toLowerCase()) {
    return answer;
  }
  final kept = reasons.isEmpty ? '' : ': ${reasons.join(', ')}';
  return 'answer$kept$closing';
}

/// What a WebDAV server said, after the request it refused.
final webDavAnswer = RegExp(
  r'(?<=\bHTTP \d{3} [A-Z]{3,9} /\S{0,2000}: )[^\n]+',
);

String maskWebDavAnswer(Match match) =>
    '[answer]${_closingBrackets(match[0]!)}';

/// The path of a request to a WebDAV server. It can be a single folder, which
/// anywhere else would rather be something like "/dev" or a unit.
final webDavPath = RegExp(
  r'(?<=\bHTTP \d{3} [A-Z]{3,9} |\b(?:PROPFIND|MKCOL) |redirected to )'
  r'/[^\s/]\S*?(?=[.:)]{0,9}(?:\s|$))',
);

/// A resource name of AWS, which has the account's number, the user or the
/// bucket in it. In quotes it may hold spaces. The app cuts a long answer off,
/// and the closing quote with it.
final awsResource = RegExp(
  '(?<=")arn:[^"\\n]+'
  r'''|(?<![\w:])arn:[^\s"'<>),]+''',
);

// ---- Where the diver keeps things ----

/// The folder and file on an S3 server, which start with what the diver chose.
final s3Key = RegExp(
  r'(?<=\bS3 [\w -]{1,40} failed for ")[^\n]{1,1024}?(?=" \(HTTP )'
  r'|(?<=\bS3 returned no UploadId for "'
  r'|\bS3 returned no ETag for part \d{1,6} of "'
  r'|\bS3 rejected the upload completion for ")[^\n]{1,1024}?(?="(?!\w))'
  r'|(?<=File not found in S3: )[^\n]{1,1024}?'
  r'(?=\){0,9}(?:$| \(| \| |, ))',
);

/// The folder of a shared site library. The app logs the library's ID, but it
/// used to log the folder, and some errors still name it.
final libraryFolder = RegExp(
  r'(?<=^Could not write member card at )[^\n]+?(?=: |$)'
  r'|(?<=The roles of the library at )[^\n]{1,400}?'
  r'(?= are not signed by an owner)'
  r'|(?<=(?:No library|A library already exists) at '
  r'|or a library subfolder name first\): )[^\n]+',
);

String maskLibraryFolder(Match match) =>
    '[folder]${_closingBrackets(match[0]!)}';

/// A picked file that came without content, before its name was in quotes too.
final unreadablePick = RegExp(
  r'(?<=No bytes or path for (?!"))[^\n]+'
  r'|(?<=No bytes or path for ")[^\n]+(?=")',
);

/// The brackets at the end of [text] that close what came before it.
String _closingBrackets(String text) {
  var end = text.length;
  while (end > 0 && ')]'.contains(text[end - 1])) {
    end--;
  }
  final words = text.substring(0, end);
  final ownOpen =
      _opening.allMatches(words).length - _closing.allMatches(words).length;
  return text.substring(min(end + max(0, ownOpen), text.length));
}

final _opening = RegExp(r'[(\[]');
final _closing = RegExp(r'[)\]]');

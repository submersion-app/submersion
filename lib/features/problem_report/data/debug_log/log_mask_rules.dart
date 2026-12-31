import 'package:submersion/core/services/cloud_storage/git/git_config.dart';
import 'package:submersion/features/problem_report/data/debug_log/masked_text.dart';
import 'package:submersion/features/problem_report/data/debug_log/old_log_wordings.dart';
import 'package:submersion/features/problem_report/data/debug_log/service_error_wordings.dart';

/// Masks what can be told by its form: addresses, places, files and encoded
/// data. Names need the logbook, see `NameMatcher`.
///
/// Every pattern has to run in time proportional to the text. One that can
/// start anywhere in a run of characters therefore begins with a lookbehind
/// that lets it start only once per run, or has a limited length.
void applyFormRules(MaskedText text) {
  for (final (hints, pattern, replace) in _rules) {
    text.replaceAll(pattern, replace, hints: hints);
  }
}

/// The rules in order. Looking for the hints first, one of which every match
/// holds, saves most of the time: few entries have anything to mask.
final List<(List<String>, RegExp, String? Function(Match match))> _rules = [
  // First, because the words may hold anything the other rules look for.
  (['Unmatched '], _strangersDevice, (_) => '[name]'),
  (['HID 0x'], strangersUsbDevice, (_) => '[name]'),
  (['Garmin MTP: '], garminWatch, (_) => '[name]'),
  (['GitException('], gitAnswer, maskGitAnswer),
  (['HTTP '], webDavAnswer, maskWebDavAnswer),
  (['arn:'], awsResource, (_) => 'arn:[name]'),
  ([''], oldNameWording, (match) => '${match[1]}[name]'),
  ([''], oldPlaceWording, (match) => '${match[1]}[place]'),
  for (final wording in oldFileWordings) ([''], wording, _maskOldFile),
  ([''], oldHostWording, _maskOldHost),
  (['bucket '], oldBucketWording, (match) => '${match[1]}[name]'),
  (['Video link'], oldVideoLinkWording, (match) => '${match[1]}[host]/[path]'),
  ([' at '], oldDepthWording, (match) => '${match[1]}[position]'),
  ([''], oldDepthKeyWording, (match) => '${match[1]}[position]'),
  (['E['], oldTileRange, (_) => '[position]'),
  (_idHints, _idMadeFromName, (match) => '${match[1]}[name]'),
  // Whole, before a rule can take a part of the name.
  (['S3'], s3Key, (match) => _maskChosen(match[0]!)),
  ([' at ', ' first): '], libraryFolder, maskLibraryFolder),
  (['No bytes or path '], unreadablePick, (match) => _maskChosen(match[0]!)),
  (
    ['\u201C', '\u201D', '\u201E', '\xAB', '\u2018', '\u300C'],
    _typographicQuotes,
    _maskTitle,
  ),
  // Before the rules that would cut an address in pieces.
  ([':/'], _url, _maskUrl),
  (['@'], _email, (_) => '[email]'),
  (
    ['lat', 'Lat', 'lon', 'Lon', 'lng', 'Lng'],
    _namedCoordinate,
    (match) => '${match[1]}[position]',
  ),
  (['.'], _coordinatePair, (_) => '[position]'),
  (['\xB0'], _coordinateDegrees, (_) => '[position]'),
  ([':', '-'], _hardwareAddress, (_) => '[address]'),
  (['[REDACTED]'], _redacted, _keep),
  // First, because it can end in an IPv4 address.
  ([':'], _ipv6, (_) => '[address]'),
  (['.'], _ipv4, (_) => '[address]'),
  (_hostHints, _namedHost, (match) => _maskHost(match[0]!)),
  (['Bucket "'], _namedBucket, (_) => '[name]'),
  (['branch ', 'file index on ', 'refs/heads/'], _namedBranch, _maskBranch),
  ([' on the WebDAV server'], _webDavFolder, (_) => '[folder]'),
  (
    ['HTTP ', 'PROPFIND ', 'MKCOL ', 'redirected to '],
    webDavPath,
    (match) => _maskPath(match[0]!),
  ),
  (['.local'], _localHost, (_) => '[host]'),
  ([': open failed: '], _unopenedPath, (match) => _maskPath(match[0]!)),
  for (final path in _paths)
    (['/', r'\'], path, (match) => _maskPath(match[0]!)),
  (['"'], _doubleQuotedFile, (match) => _maskQuotedFile(match[0]!)),
  (["'"], _singleQuotedFile, (match) => _maskQuotedFile(match[0]!)),
  (['.'], _file, (match) => _maskFile(match[0]!)),
  // Record IDs are random and connect one line to another.
  (['-'], _recordId, _keep),
  ([''], _hexData, (_) => '[data]'),
  ([''], _encodedData, _maskEncoded),
];

String? _keep(Match match) => match[0];

final _redacted = RegExp(r'\[REDACTED\]');

final _email = RegExp(
  r'''(?<![^\s@"'<>(),;:=\[\]])[^\s@"'<>(),;:=\[\]]+'''
  r'''@(?:[\w-]|[^\x00-\x7F])+(?:\.(?:[\w-]|[^\x00-\x7F])+)+''',
);

/// Any Bluetooth device near the diver, which may be somebody else's. Its name
/// can have brackets of its own.
final _strangersDevice = RegExp(
  r'(?<=^Unmatched (?:peripheral|device) \S{1,60} \()(?:.*(?=\))|.+)',
);

// ---- Positions ----

final _namedCoordinate = RegExp(
  r'''((?:(?<![A-Za-z])(?:lat|lon|lng|latitude|longitude)'''
  r'''|Latitude|Longitude|Lat|Lon|Lng)["']?[ \t]*[:=]?[ \t]*)'''
  r'''-?\d{1,3}(?:\.\d+)?(?!\w|\.\d)''',
);
final _coordinatePair = RegExp(
  r'(?<![\w.-])-?\d{1,3}\.\d{4,}[ \t]*[,;/ ][ \t]*-?\d{1,3}\.\d{4,}(?!\w)',
);
final _coordinateDegrees = RegExp(
  r'''(?<![\w.])\d{1,3}(?:\.\d+)?\xB0[ \d.'"]{0,20}[NSEW](?!\w)''',
);

// ---- Network ----

final _hardwareAddress = RegExp(
  r'(?<![\w:-])(?:[0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}(?!\w)',
);

/// Four numbers that are neither a version nor part of a longer run.
final _ipv4 = RegExp(
  r'(?<![\w.]|[A-Za-z]/|Submersion |ersion |ersion: |irmware |irmware: )'
  r'(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)'
  r'(?!\w|\.\d)',
);

/// Whole, with zeros left out anywhere and an IPv4 address at the end. A colon
/// may follow, as in "address: message".
final _ipv6 = RegExp(
  r'(?<![\w:.])(?:(?:[0-9A-Fa-f]{1,4}:){7}[0-9A-Fa-f]{1,4}'
  r'|(?:[0-9A-Fa-f]{1,4}:){1,6}(?::[0-9A-Fa-f]{1,4}){1,6}'
  r'|::[0-9A-Fa-f]{1,4}(?::[0-9A-Fa-f]{1,4}){0,6}'
  r'|(?:[0-9A-Fa-f]{1,4}:){1,7}:)'
  r'(?:(?<=:[0-9]{1,3})(?:\.\d{1,3}){3})?'
  r'(?:%\w{1,16})?(?!\w|:\w|::)',
);

final _url = RegExp(
  r'''(?<![A-Za-z0-9+.-])([A-Za-z][A-Za-z0-9+.-]{0,30}):(//|/(?=\w))'''
  r'''((?:[^\s"'<>]|'(?=\w))+)''',
);
final _trailingPunctuation = RegExp(r'[.,;:!?)\]}]+$');

/// Where a host is named outside of a web address, mostly by the app's own
/// connection errors.
final _namedHost = RegExp(
  r"(?<=Failed host lookup: ')[^'\s]+|(?<=\baddress = )[^\s,\[\]]+"
  r'|(?<=Could not reach )[^\s()]+(?=\.(?:\s|$))'
  r'|(?<=Could not reach S3 endpoint )[^\s()]+'
  r'|(?<=SOCKS5 proxy )[^\s()]+(?=: | did not answer)'
  r'|(?<=Proxy(?:Fixed)?\((?:http|socks5) )[^\s,()]+'
  r'|(?<=certificate (?:for|of) )[^\s()]+(?= (?:is not trusted|changed since))'
  r'|(?<=connection to )[^\s()]+(?= dropped)'
  r'|(?<=is public, and )[^\s()]+(?= would show your)',
);
const _hostHints = [
  'Failed host',
  'address = ',
  'Could not reach ',
  'certificate ',
  'connection to ',
  'is public, and ',
  'SOCKS5 proxy ',
  'Proxy(',
  'ProxyFixed(',
];
final _namedBucket = RegExp(r'(?<=Bucket ")[^"\n]+(?=" not found)');

/// Where the diver's sync goes, in the app's own messages and in what a Git
/// host answers. The branch the app proposes says nothing about them.
final _namedBranch = RegExp(
  r'(?<=^Git branch )\S+(?= opened)'
  r'|(?<=damaged file index on )\S+(?= from its tree)'
  r'|(?<=[Tt]he branch )\S+'
  r'(?= (?:already holds |holds a commit |is from a newer ))'
  r'''|(?<=refs/heads/)[^\s'"\]),:;]+''',
);
final _webDavFolder = RegExp(
  r'(?<=Could not create the folder ")[^\n]{1,400}?(?=" on the WebDAV server)',
);

final _localHost = RegExp(r'(?<![\w.-])[\w-]+(?:\.[\w-]+)*\.local(?![\w-])');

/// The services the app itself uses. Their subdomains count too, so a domain
/// that hands out subdomains to its customers must not be here.
const _serviceDomains = [
  'adobe.com',
  'adobe.io',
  'adobelogin.com',
  'arcgis.com',
  'arcgisonline.com',
  'divelogs.de',
  'dropbox.com',
  'dropboxapi.com',
  'dropboxusercontent.com',
  'emodnet.eu',
  'garmin.com',
  'gbif.org',
  'geo.admin.ch',
  'github.com',
  'githubusercontent.com',
  'gmrt.org',
  'google.com',
  'googleapis.com',
  'icloud.com',
  'noaa.gov',
  'open-meteo.com',
  'openseamap.org',
  'openstreetmap.org',
  'opentopomap.org',
  'submersion.app',
  'suunto.com',
];

bool _isService(String host) {
  final name = host.toLowerCase();
  return _serviceDomains.any((d) => name == d || name.endsWith('.$d'));
}

final _numericHost = RegExp(r'^[\d.]+(?::\d+)?$|:.*:');

/// Null leaves an address in numbers to its own rule.
String? _maskHost(String host) {
  if (_numericHost.hasMatch(host)) return null;
  return _isService(host) ? host : '[host]';
}

String _maskBranch(Match match) =>
    match[0] == kDefaultGitBranch ? kDefaultGitBranch : '[name]';

String? _maskOldHost(Match match) {
  final host = _maskHost(match[2]!);
  return host == null ? null : '${match[1]}$host';
}

String _maskOldFile(Match match) =>
    '${match[1]}${match[2]}${_maskChosen(match[3]!)}';

String? _maskUrl(Match match) {
  final scheme = match[1]!;
  final hasAuthority = match[2] == '//';
  final trailing = _trailingPunctuation.stringMatch(match[3]!) ?? '';
  final rest = match[3]!.substring(0, match[3]!.length - trailing.length);
  if (rest.isEmpty) return null;
  switch (scheme.toLowerCase()) {
    case 'file' || 'content':
      return '$scheme:${_maskPath('/$rest')}$trailing';
    case 'http' || 'https' || 'ws' || 'wss' when hasAuthority:
      final end = rest.indexOf(RegExp(r'[/?#]'));
      final authority = end < 0 ? rest : rest.substring(0, end);
      final host = authority
          .substring(authority.lastIndexOf('@') + 1)
          .replaceFirst(RegExp(r':\d+$'), '');
      final path = end < 0 || end == rest.length - 1 ? '' : '/[path]';
      return '$scheme://${_isService(host) ? host : '[host]'}$path$trailing';
    default:
      return hasAuthority ? '$scheme://[path]$trailing' : null;
  }
}

// ---- Folders and files ----

/// Endings that make a word a file name even without quotes.
const _endings =
    '(?:3gp|aac|arw|asd|avi|bak|bin|bmp|cr2|cr3|csv|db|divelog|dlf|dm5|dng'
    '|docx?|enc|fit|gif|glb|gpkg|gpx|gz|heic|heif|html?|ics|insp|insv|jpe?g'
    '|jsonl?|kml|kmz|log|lrf|m4a|m4v|mbtiles|mdb|mkv|mov|mp3|mp4|mts|nef'
    '|numbers|obj|orf|part|pdf|plist|png|raf|raw|rtf|rw2|sbe|sde|sdb|sml|sqlite3?'
    '|srt|ssrf|ssv1|stl|sub|tar|tcx|temp|tiff?|tmp|txt|udcf|uddf|usdz|vcf|wav'
    '|webm|webp|xlsx?|xml|xmp|zip|zxl|zxu)';

/// The rest of a path after its last folder: up to a known ending if there is
/// one near, because names may have spaces, else one word.
const _tail =
    r'''(?:[^\n"'|<>:*?/\\;]{0,120}?\.'''
    '$_endings'
    r'''(?!\w)|[^\s"'|<>:*?/\\;,)\]}]*)''';

/// How an absolute path starts.
const _root = r'''(?:~?/|[A-Za-z]:[\\/]|\\\\)(?=[^\s"'])''';

/// The most specific form first. A name may have an apostrophe, so one before
/// a letter does not end what is in single quotes.
final _paths = [
  RegExp('(?<=")$_root[^"\\n]+(?=")'),
  RegExp("(?<=')$_root[^\\n]{1,400}?(?='(?!\\w))"),
  RegExp(
    r'''(?<![\w.\])/~-])~?/[^\s/"'|<>:*?;]+/(?:[^/\n"'|<>:*?;]+/)*'''
    '$_tail',
  ),
  RegExp(
    r'''(?<![A-Za-z])(?:[A-Za-z]:[\\/]+|\\\\)(?=[^\s\\/"'])'''
    r'''(?:[^\\/\n"'|<>:*?;]+[\\/]+)*'''
    '$_tail',
  ),
  RegExp(
    '(?<=")(?!package:)[^"\\n/\\\\]+[/\\\\][^"\\n]*\\.$_endings(?=")',
    caseSensitive: false,
  ),
  RegExp(
    "(?<=')(?!package:)[^'\\n/\\\\]{1,200}[/\\\\][^\\n]{0,400}?"
    "\\.$_endings(?=')",
    caseSensitive: false,
  ),
  RegExp(
    r'''(?<![^\s"'(=:\[,])(?:[^\s/\\"'(=:\[,]+[/\\])+[^\s/\\"'(=:\[,]*\.'''
    '$_endings'
    r'(?!\w)',
    caseSensitive: false,
  ),
];

/// Android names a file it cannot open without quotes.
final _unopenedPath = RegExp(
  r'''(?<![\w.])~?/(?=[^\s"'])[^\n"]{1,400}?(?=: open failed: )''',
);

/// What Apple's messages quote, in the quotes of each language: a file, a
/// folder or a disk. An apostrophe does not end what is in single ones.
final _typographicQuotes = RegExp(
  '\u201C[^\u201C\u201D\\n]{1,400}\u201D'
  '|\u201E[^\u201C\u201D\u201E\\n]{1,400}[\u201C\u201D]'
  '|\u201D[^\u201C\u201D\u201E\\n]{1,400}\u201D'
  '|\xAB[^\xAB\xBB\\n]{1,400}\xBB'
  '|\u300C[^\u300C\u300D\\n]{1,400}\u300D'
  '|\u2018[^\u2018\\n]{1,400}?\u2019(?!\\w)',
);

/// Any ending, because the quotes already set the name apart.
final _doubleQuotedFile = RegExp(
  r'(?<=")[^"\n/\\]{1,255}\.[A-Za-z][A-Za-z0-9]{0,9}(?=")',
);
final _singleQuotedFile = RegExp(
  r"(?<=')[^\n/\\]{1,255}?\.[A-Za-z][A-Za-z0-9]{0,9}(?='(?!\w))",
);
final _file = RegExp(
  r'''(?<![^\s"'(=:\[,;<>|/\\])[^\s"'(=:\[,;<>|/\\]+\.'''
  '$_endings'
  r'(?!\w)',
  caseSensitive: false,
);
final _knownEnding = RegExp('\\.$_endings\$', caseSensitive: false);
final _identifier = RegExp(r'^[\w.]+$');

/// Files the app names itself, including those named by a record ID alone.
final _ownFile = RegExp(
  r'^(?:submersion(?:_local|_demo)?\.db|submersion\.log'
  r'|submersion_backup_\d{4}-\d\d-\d\d_\d{6}\.\w+'
  r'|submersion[_-](?:enc|keyslots|library_epoch|library_moved'
  r'|shared-library)\.json|(?:manifest|shared_preferences)\.json'
  r'|[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\.\w+)$',
);

String _maskPath(String path) {
  final name = path.substring(path.lastIndexOf(RegExp(r'[/\\]')) + 1);
  return _knownEnding.hasMatch(name)
      ? '[folder]/${_maskFile(name)}'
      : '[folder]';
}

String _maskFile(String name) => _ownFile.hasMatch(name)
    ? name
    : '[file]${name.substring(name.lastIndexOf('.'))}';

/// A path or a name the diver chose, which may hold anything.
String _maskChosen(String path) => path.contains(RegExp(r'[/\\]'))
    ? _maskPath(path)
    : _knownEnding.hasMatch(path)
    ? _maskFile(path)
    : '[file]';

/// Null leaves a web address to its own rule.
String? _maskTitle(Match match) {
  final quoted = match[0]!;
  final title = quoted.substring(1, quoted.length - 1).trim();
  if (title.contains('://')) return null;
  final isFile =
      title.contains(RegExp(r'[/\\]')) || _knownEnding.hasMatch(title);
  final masked = isFile ? _maskChosen(title) : '[name]';
  return '${quoted[0]}$masked${quoted[quoted.length - 1]}';
}

/// Null for what is rather a name in the code, such as 'library.module'.
String? _maskQuotedFile(String name) =>
    _identifier.hasMatch(name) && !_knownEnding.hasMatch(name)
    ? null
    : _maskFile(name);

// ---- IDs and data ----

/// The ID of a dive type, a site type or a tank preset is made from its name.
/// The logbook knows the name only until the record is deleted.
final _idMadeFromName = RegExp(
  r'((?:\b(?:diveTypes|siteTypes|tankPresets)(?:/| record )(?!\())'
  r'|^Failed to parse conflict data for (?![0-9a-f]{8}-))\S+',
);
const _idHints = ['Types', 'tankPresets', 'conflict data'];

final _recordId = RegExp(
  r'(?<![0-9A-Za-z])[0-9A-Fa-f]{8}-(?:[0-9A-Fa-f]{4}-){3}[0-9A-Fa-f]{12}'
  r'(?![0-9A-Za-z])',
);
final _hexData = RegExp(r'(?<![0-9A-Za-z])[0-9A-Fa-f]{32,}(?![0-9A-Za-z])');
final _encodedData = RegExp(r'(?<![A-Za-z0-9+/_=-])[A-Za-z0-9+/_-]{40,}={0,2}');
final _upperCase = RegExp('[A-Z]');
final _lowerCase = RegExp('[a-z]');
final _digit = RegExp(r'\d');
final _joint = RegExp('[_/-]');

/// Leaves long names in code or a database, which are words joined together.
String? _maskEncoded(Match match) {
  final text = match[0]!;
  final isMixed = text.contains(_upperCase) && text.contains(_lowerCase);
  return text.contains(_digit) && (isMixed || !text.contains(_joint))
      ? '[data]'
      : null;
}

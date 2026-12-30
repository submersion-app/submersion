/// How the app used to log what a diver had typed or a place it had looked up.
/// It stopped with issue #6239, but a log goes back months, and the logbook
/// cannot tell a name that is no longer in it.
const _record =
    '(?:new )?(?:buddy|certification|course|dive center|dive computer|site'
    '|diver|equipment|dive type|tank preset|trip|tag)';

const _id = r'[\w-]+';

/// What came before the words. Each is the whole start of a message.
const _before = [
  'Creating $_record(?: from import)?: ',
  'Found existing buddy: ',
  'Failed to (?:create|find or create|get or create) $_record: ',
  'Failed to create buddy group ',
  'Failed to get (?:tag|dive type|tank preset) by name: ',
  'Failed to search (?:sites|equipment|tags|dive summaries): ',
  'Created requirement $_id \\(',
  '(?:Created|Imported) dive role $_id \\(',
  'Renamed dive role $_id to ',
  'Merged custom agency $_id into ',
  'Failed to merge agency $_id into ',
  'Applied template "(?=.*" \\()',
  'Tag "(?=.*" (?:already exists|was created) )',
  'Renaming $_id onto "',
  'Saving CSV preset: ',
  'Set "(?=.*": included sets)',
  'Could not export "',
  'Import stopped before profile ',
  r'Scheduled (?:trip service )?notification \d+ for ',
  'Adopting base seq \\d+ from peer $_id \\(',
  'Failed to read peer $_id \\(',
];

/// What came after them, if not the end of the line.
const _after = [
  r' \| error: ',
  ' for diver: ',
  r'\) for (?:course|diver): ',
  r'" \(\d+ requirements',
  '" (?:already exists|was created) as ',
  '" merges into ',
  '": included sets',
  r'"(?= \|)',
  r' \([\w-]+\)$',
  r' at \d{4}-\d\d-\d\d ',
  r'\): \d+ parts',
  r'\); cursor kept',
];

final oldNameWording = RegExp(
  '^(${_before.join('|')})(.+?)(?=${_after.join('|')}|\$)',
);

/// Places and positions, in wordings of their own.
final oldPlaceWording = RegExp(
  '^((?:Native geocoded|Web geocoded|Forward geocoding address'
  '|Forward geocoded|Using last known position|Got position'
  r'|Reverse geocoding): )(.+?)(?= \(accuracy: | \([\w-]+\)$| \| error: |$)',
);

/// Files and folders the diver chose, before they were put in quotes. The name
/// may have spaces, so only the words around it tell where it ends.
final oldFileWording = RegExp(
  '^(Could not store the imported file |Could not attach remote photo '
  '|Failed to attach bundled photo |Could not read (?=.+ as a Suunto export)'
  r'|Could not read (?=[^:]+\.[Ff][Ii][Tt]: )'
  '|Restore from (?:file|database copy) completed: '
  '|Starting restore from (?:file|database copy): |Exporting backup to: '
  '|Keyed open of |Adopted (?=.+ without a security-scoped)'
  '|Could not bookmark |Could not check the backup file at '
  r'|Could not (?:move|delete) (?=/|[A-Z]:\\)|Photo resolution failed under '
  r'|Bundled photo folder is not writable: |Failed sweeping \.tmp files in '
  '|Volume probe failed for )(?!")(.+?)'
  r'(?=; the import continues|; assuming online| as a Suunto export'
  r'| without a security-scoped| \(mode: | failed(?: \||$)| \| error: '
  r'|: |$)',
);

/// The diver's own servers, before they were written as web addresses.
final oldHostWording = RegExp(
  '^((?:WebDAV probe succeeded|Header lookup failed|Motion photo probe failed'
  '|(?:Motion photo|Video) download (?:failed|refused)'
  '|No Synology share session) for |Photo from |Downloading video from '
  '|No motion video in the photo from |Video download from '
  r'|Scan failed for media [\w-]+ \()(?!https?:)([^\s:()]+)',
);
final oldBucketWording = RegExp(r'^(S3 probe succeeded for bucket )(\S+)');
final oldVideoLinkWording = RegExp(
  r'^(Video link for )(?!https?:)(\S+)(?= signed for )',
);

/// Where the depth data was looked up, which is a dive site.
final oldDepthWording = RegExp(
  r'((?:rejected|no data|failed|unexpectedly) at )-?\d[\d.e-]*,-?\d[\d.e-]*',
);

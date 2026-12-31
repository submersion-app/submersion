/// How the app used to log what a diver had typed or a place it had looked up.
/// It stopped with issue #6239, but a log goes back months, and the logbook
/// cannot tell a name that is no longer in it.
const _record =
    '(?:new )?(?:buddy|certification|course|dive center|dive computer|site'
    '|diver|equipment|dive type|tank preset|trip|tag)';

const _id = r'[\w-]+';

/// Records whose ID the app makes from the name.
const _namedById = '(?:dive type|tank preset)';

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
  'Created $_namedById with id: ',
  '(?:Updat|Delet)(?:ing|ed) $_namedById: ',
  'Failed to (?:update|delete) $_namedById: ',
  'Failed to get $_namedById by id: ',
  '(?:Setting|Set|Failed to set) dive type visibility: ',
  'Failed to check if dive type is in use: ',
  'Failed to set the dive types of site type ',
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
  '|Reverse geocoding|Sea area table|Natural layer): '
  '|warmKnownSites: (?:warming|cancelled before) lake '
  r'|\d+ lake tiles of )(?!no water feature$)(.+?)'
  r'(?= \(accuracy: | \([\w-]+\)$| \(\d+ tile| do not decode| \| error: |$)',
);

/// Files and folders the diver chose, in quotes or, as older versions wrote
/// them, without. The name may hold spaces, colons and quotes, so only the
/// words around it tell where it ends. Its groups are what came before the
/// name, the quote if there is one, and the name.
final oldFileWordings = [
  _file('Could not store the imported file ', '; the import continues'),
  _file('Could not read ', ' as a Suunto export'),
  _file('Could not read ', r'(?<=\.[Ff][Ii][Tt]"?): '),
  // The error follows after a colon, so a name is cut at one of its own.
  _file(
    'Could not attach remote photo |Failed to attach bundled photo '
        '|Could not bookmark |Could not check the backup file at '
        '|Photo resolution failed under |Repair scan failed under '
        '|Failed to attach imported (?:file|photo) '
        '|Could not read metadata for |Could not read a dive log at ',
    r': |$',
  ),
  _file(
    'Restore from (?:file|database copy) completed: '
        '|Starting restore from database copy: |Exporting backup to: '
        '|Bundled photo folder is not writable: ',
    r'$',
  ),
  _file('Starting restore from(?: file)?: ', r' \(mode: [^()]*\)$|$'),
  _file('(?:Automatic b|B)ackup completed: ', r' \([^()]*\)$'),
  _file('Failed to prune (?:local copy of|old backup) ', '; will retry'),
  _file('Backup ', ' not removed; retried'),
  _file('Orphan pin marker ', ' not removed: '),
  _file('Could not reclaim ', r': |$'),
  _file('Keyed open of ', r' failed(?: \||$)'),
  _file('Adopted ', ' without a security-scoped'),
  _file(
    r'Could not (?:move|delete) (?="?(?:/|[A-Z]:\\|\\\\))'
        r'|Failed sweeping \.tmp files in '
        '|(?:Repair scan|Watched) root missing: '
        '|Watched scan could not fully list '
        '|(?:Creating|Failed to create) media: '
        r'|(?:Relocated \d+|Failed to relocate) media rows from '
        '|A linked file did not answer in time: '
        '|A video file did not open in time: '
        '|Frame extraction failed for |Could not remove the thumbnail of '
        '|Could not delete a share copy '
        '|Unexpected error while removing copied scan '
        '|Deleted local file: |Kept local file another backup still uses: '
        '|(?:(?:Encrypted t|T)emp e|E)xport completed: '
        '|Restore completed from: |Re-encrypt failed for '
        '|Re-encrypt unsupported for non-filesystem backup: '
        r'|Re-encrypt: (?:old plaintext \.db|old cloud object|extra copy) '
        'could not be (?:deleted, still (?:on disk|present)|replaced): '
        '|(?:Repointing moved|Pruning stale) backup record: '
        '|Deleting backup: |Backup deleted: |Finishing the copies of '
        '|Refused to reclaim |Failed to delete pruned cloud backup '
        '|Pruned backup kept for the next prune, [^:]*: '
        '|(?:Extra|Old main|Main) backup copy (?:left|not deleted)[^:]*: '
        r'|(?:Could not register the preserved newer database; the '
        r'|Pre-migration backup registration failed; )\.db is on disk at ',
    r' \| error: |$',
  ),
  _file('Volume probe failed for ', '; assuming online'),
  // Still written like this: a bucket, or a key or path on the diver's server.
  _file('[A-Z]{3,9} ', r'(?: \(\d+ bytes\))?: attempt \d+ of '),
  _file('Hash budget spent under ', '; the rest is picked up'),
  _file('Skipping already-linked ', ' for dive $_id\$|\$'),
  _file(
    r'localPath did not open \(\w+\), falling back to bookmark: ',
    r' \[item ',
  ),
  _file('Could not remove copied scan ', r' after \d+ attempts'),
  _file('Could not exclude ', ' from backup'),
  _file('Dive log at ', ' is in iCloud only'),
  _file(
    'Startup stopped before opening: dive log at ',
    r' is \w+(?: \| error: |$)',
  ),
  _file(
    'Headless run skipped: no readable database at ',
    r' \(custom location: ',
  ),
  _file('Restore source not found at ', '; the live database'),
  _file('Failed to delete backup file at ', r' \(continuing\)'),
  _file(
    'Could not read the size of the preserved newer database at ',
    '; recording it',
  ),
];

RegExp _file(String before, String after) =>
    RegExp('^($before)("?)(.+?)(?=\\2(?:$after))');

/// The diver's own servers, before they were written as web addresses.
final oldHostWording = RegExp(
  '^((?:WebDAV probe succeeded|Header lookup failed|Motion photo probe failed'
  '|(?:Motion photo|Video) download (?:failed|refused)'
  '|No Synology share session) for |(?:Cached p|P)hoto from '
  r'|Downloading video from |Push of \d+ bytes to '
  '|No motion video in the photo from |Video download from '
  r'|Scan failed for media [\w-]+ \()(?!https?:)([^\s:()]+)',
);
final oldBucketWording = RegExp(r'^(S3 probe succeeded for bucket )(\S+)');
final oldVideoLinkWording = RegExp(
  r'^(Video link for )(?!https?:)(\S+)(?= signed for )',
);

/// Where the depth data was looked up, which is a dive site: as a position, as
/// the key of a cached map, or as the numbers of its tiles.
final oldDepthKeyWording = RegExp(
  '^(getGrid\\(|cache bookkeeping for '
  '|(?:converting tile|tile|Lake imagery tile|Lake tile) )'
  r'(.+?)(?=\) degraded to null| failed(?: \||$))',
);
final oldTileRange = RegExp(
  r'E\[\d+\.\.\d+\] N\[\d+\.\.\d+\](?:: \d+_\d+(?:, \d+_\d+)*)?',
);
final oldDepthWording = RegExp(
  r'((?:rejected|no data|failed|unexpectedly) at )-?\d[\d.e-]*,-?\d[\d.e-]*',
);

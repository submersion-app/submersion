import Foundation

/// What the diver's surface time says at one moment.
enum SurfacePhase {
  /// A flying restriction is in force.
  case noFly
  /// The restriction is over and the last dive still counts.
  case clear
  /// A dive is in progress.
  case inWater
  /// A dive has been in progress for so long that the diver may have
  /// forgotten to say they surfaced.
  case didYouSurface
  /// No dive in the last 48 hours.
  case none
}

/// The diver's surface interval and no-fly time (issue #5255), as the app
/// hands it to the widget and the Live Activity.
///
/// Dart writes it (`surface_status_payload.dart`), labels included: they
/// follow the app's own language. Compiled into the app and the extension.
struct SurfacePayload: Codable, Hashable {
  struct Labels: Codable, Hashable {
    let surfaceInterval: String
    let surfaceIntervalShort: String
    let noFly: String
    let since: String
    let until: String
    let guideline: String?
    let clear: String
    let noRecentDives: String
    let inWater: String
    let didYouSurface: String
  }

  let version: Int
  let lastDiveEnd: Date?
  let noFlyUntil: Date?
  let inWaterSince: Date?
  let use24Hour: Bool
  let language: String
  let rightToLeft: Bool
  let labels: Labels

  static let appGroup = "group.app.submersion"
  static let widgetKind = "SurfaceStatusWidget"

  /// Where a tap leads: `kNoFlyLink` in `no_fly_link_dispatcher.dart`.
  static let link = URL(string: "submersion://no-fly")!

  /// How long a dive counts: `NoFlyService.lookback`.
  private static let lookback: TimeInterval = 48 * 3600
  /// When the app asks about an open dive: `kStaleOpenDraftAfter`.
  private static let staleDraft: TimeInterval = 6 * 3600

  init(json: String) throws {
    self = try Self.decoder.decode(Self.self, from: Data(json.utf8))
  }
}

// MARK: - Time

extension SurfacePayload {
  func phase(at date: Date) -> SurfacePhase {
    if let inWaterSince {
      return date < inWaterSince + Self.staleDraft ? .inWater : .didYouSurface
    }
    if let noFlyUntil, date < noFlyUntil { return .noFly }
    if let lastDiveEnd, date < lastDiveEnd + Self.lookback { return .clear }
    return .none
  }

  /// `date`, and every later moment the phase changes at.
  func timelineDates(from date: Date) -> [Date] {
    let changes =
      if let inWaterSince {
        [inWaterSince + Self.staleDraft]
      } else {
        [noFlyUntil, lastDiveEnd.map { $0 + Self.lookback }].compactMap { $0 }
      }
    return [date] + Set(changes.filter { $0 > date }).sorted()
  }

  /// What the no-fly timer counts down, or nil when it is over.
  func countdownRange(at date: Date) -> ClosedRange<Date>? {
    guard let noFlyUntil, noFlyUntil > date else { return nil }
    return date...noFlyUntil
  }

  /// What the surface interval timer counts up.
  var surfaceRange: ClosedRange<Date>? {
    lastDiveEnd.map { $0...($0 + Self.lookback) }
  }
}

// MARK: - Clock times

extension SurfacePayload {
  /// "Since Wed 14:20".
  func since(in zone: TimeZone = .current) -> String? {
    lastDiveEnd.map { labels.since.replacingOccurrences(of: "{time}", with: clock($0, in: zone)) }
  }

  /// "Until Thu 14:20".
  func until(in zone: TimeZone = .current) -> String? {
    noFlyUntil.map { labels.until.replacingOccurrences(of: "{time}", with: clock($0, in: zone)) }
  }

  /// A weekday and time, in the diver's language and 12 h or 24 h clock.
  func clock(_ date: Date, in zone: TimeZone) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: language)
    formatter.timeZone = zone
    formatter.setLocalizedDateFormatFromTemplate(use24Hour ? "EEEHHmm" : "EEEhmma")
    return formatter.string(from: date)
  }
}

// MARK: - The shared file

extension SurfacePayload {
  enum StorageError: Error {
    /// The build is signed without the App Group.
    case noAppGroup
  }

  /// The app writes it, the widget reads it.
  private static var sharedFile: URL? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
      .appendingPathComponent("surface_status.json")
  }

  static func load() -> SurfacePayload? {
    sharedFile.flatMap(load(from:))
  }

  static func load(from url: URL) -> SurfacePayload? {
    guard let data = try? Data(contentsOf: url) else { return nil }
    return try? decoder.decode(Self.self, from: data)
  }

  /// Whether there is a file, but not one that can be read now: iOS keeps it
  /// closed from a restart until the phone is first unlocked.
  static var isUnreadable: Bool { sharedFile.map(isUnreadable(at:)) ?? false }

  static func isUnreadable(at url: URL) -> Bool {
    FileManager.default.fileExists(atPath: url.path) && load(from: url) == nil
  }

  func save() throws {
    guard let url = Self.sharedFile else { throw StorageError.noAppGroup }
    try save(to: url)
  }

  func save(to url: URL) throws {
    // Readable once the phone was unlocked after a restart: iOS draws the
    // widget while the phone is locked.
    try Self.encoder.encode(self).write(
      to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
  }

  private static let decoder: JSONDecoder = {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .millisecondsSince1970
    return decoder
  }()

  private static let encoder: JSONEncoder = {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .millisecondsSince1970
    return encoder
  }()
}

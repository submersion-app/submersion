import Combine
import Foundation
import WatchKit

/// The watch's dive marks, kept in a file in the app's support folder.
private struct FileMarkStorage: MarkStorage {
    let url: URL

    func load() throws -> Data? {
        do {
            return try Data(contentsOf: url)
        } catch {
            // No file is an empty queue. A file that is there and cannot be
            // read (the watch has not been unlocked since it restarted) is
            // not: the queue waits for it rather than writing over it.
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            throw error
        }
    }

    func save(_ data: Data) {
        try? data.write(to: url, options: .atomic)
    }
}

/// What the screens read and the taps change. All decisions are made by the
/// logic in Core; this class connects it to the system.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var phoneState: PhoneState?
    @Published private(set) var catalog: SiteCatalog?

    /// What the first screen shows, worked out again whenever its inputs
    /// change and every half minute.
    @Published private(set) var status: SurfaceStatus = .notLinked

    /// The watch's own entry with no surfacing yet.
    @Published private(set) var openDive: Mark?

    /// The magnetic bearing the diver is holding, if one is set.
    @Published var setBearing: Double?

    /// True while the watch waits for a GPS fix to send after Surfaced.
    /// The Surfaced mark itself has gone by then.
    @Published private(set) var waitingForFix = false

    /// The recording of the dive that just ended, for its summary.
    @Published var lastSummary: RecordingSummary?

    /// True while a dive session keeps the app alive.
    @Published private(set) var sessionRunning = false

    /// True while the dive's motion is being recorded. A session can run
    /// with no recording: the samples file could not be opened.
    @Published private(set) var recording = false

    /// Set when the first Entered water on a watch not rated for diving
    /// should explain that.
    @Published var showShallowWaterNotice = false

    let location = LocationProvider()

    private let marks: MarkQueue
    private let link = PhoneLink()
    private let session = DiveSession()
    private let recorder = MotionRecorder()
    private let defaults = UserDefaults.standard
    private var tick: AnyCancellable?
    private var timeLimit: Task<Void, Never>?
    private var locationChanges: AnyCancellable?

    private static let stateKey = "phoneState"
    private static let underwaterModeKey = "underwaterMode"
    private static let shallowNoticeKey = "shallowWaterNoticeShown"

    /// How long a dive session runs with no Surfaced tap before it ends on
    /// its own to save the battery. The dive itself stays open.
    static let sessionLimit: TimeInterval = 6 * 3600

    /// How long the watch waits, after Surfaced, for a fix taken after the
    /// tap to send as the dive's exit position.
    static let fixWait: TimeInterval = 60

    /// Whether Entered water starts a dive session, Water Lock and a
    /// recording. Off until the diver turns it on.
    var underwaterMode: Bool {
        get { defaults.bool(forKey: Self.underwaterModeKey) }
        set {
            objectWillChange.send()
            defaults.set(newValue, forKey: Self.underwaterModeKey)
            guard newValue else { return }
            // Said here, not at the first Entered water: by then Water Lock
            // is on and the notice would cover the dive's one screen.
            warnIfNotRatedForDiving()
            Task { await session.requestAuthorization() }
        }
    }

    private static var supportFolder: URL {
        let folder = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static var sitesURL: URL { supportFolder.appendingPathComponent("sites.json") }

    init() {
        marks = MarkQueue(
            storage: FileMarkStorage(url: Self.supportFolder.appendingPathComponent("marks.json")))
        phoneState = defaults.string(forKey: Self.stateKey).flatMap(PhoneState.decode)
        catalog = (try? Data(contentsOf: Self.sitesURL)).flatMap(SiteCatalog.decode)
        openDive = marks.openEntered
        recorder.headingAccuracy = { [weak self] in
            // Read off the main actor: a stale value is harmless here.
            self?.latestAccuracy ?? -1
        }
        refresh()
    }

    /// The newest compass accuracy, mirrored for the recorder's queue.
    nonisolated(unsafe) private var latestAccuracy: Double = -1

    /// Connects to the phone and starts the sensors. Called once at launch.
    func start() {
        link.onState = { [weak self] json in self?.received(stateJSON: json) }
        link.onSites = { [weak self] data in self?.received(sites: data) }
        link.onMarkDelivered = { [weak self] id in self?.delivered(markId: id) }
        link.activate()
        session.onInterrupted = { [weak self] in self?.sessionInterrupted() }
        location.start()
        locationChanges = location.$heading.sink { [weak self] reading in
            self?.latestAccuracy = reading?.accuracyDegrees ?? -1
        }
        tick = Timer.publish(every: 30, on: .main, in: .common).autoconnect().sink {
            [weak self] _ in
            self?.refresh()
            self?.sendMarks()
            self?.askForSitesIfMissing()
        }
        sendMarks()
    }

    // MARK: From the phone

    private func received(stateJSON: String) {
        guard let state = PhoneState.decode(stateJSON) else { return }
        let handedOver = state.isForAnotherDiver(than: phoneState)
        defaults.set(stateJSON, forKey: Self.stateKey)
        phoneState = state
        if !state.enabled || handedOver {
            // The link is off, or it now names another diver (the phone
            // keeps only its latest state, so "off" in between may never
            // arrive). The sites were the last diver's: the list is asked
            // for again, even if it turns out to be the same one.
            catalog = nil
            try? FileManager.default.removeItem(at: Self.sitesURL)
            link.forgetSitesRequest()
        }
        forgetOtherDiversMarks()
        askForSitesIfMissing()
        refresh()
        sendMarks()
    }

    /// The phone has the mark [markId].
    private func delivered(markId: String) {
        marks.confirmSent(id: markId)
        // A mark the last diver made before a hand-over can reach the phone
        // after it. It is not kept for the next diver to be shown.
        forgetOtherDiversMarks()
        refresh()
    }

    /// Forgets the delivered marks that are not this diver's, so the next
    /// diver is not shown the last one's surface interval: every one while
    /// the link is off, and those that name another diver while it is on.
    private func forgetOtherDiversMarks() {
        guard let state = phoneState else { return }
        if !state.enabled {
            marks.forgetDelivered()
        } else if let diverId = state.diverId {
            marks.forgetDelivered(keepingMarksOf: diverId)
        }
    }

    /// Asks the phone for the site list while the watch does not hold the
    /// one the state names. The link asks once per list, and again after a
    /// while if none came.
    private func askForSitesIfMissing() {
        guard let state = phoneState, state.enabled, !state.names(catalog) else { return }
        link.requestSites(hash: state.sitesHash)
    }

    private func received(sites data: Data) {
        // Only the list the phone's state names is kept. Any other was
        // still on its way when the link was switched off or moved to
        // another diver, or is older than the state; the right one is
        // asked for when it is missing.
        guard let decoded = SiteCatalog.decode(data), phoneState?.names(decoded) == true else {
            return
        }
        try? data.write(to: Self.sitesURL, options: .atomic)
        catalog = decoded
    }

    // MARK: Marks

    var isLinked: Bool { phoneState?.enabled == true }

    /// Whether a dive is open for the button to close: the watch's own, or
    /// one opened on the phone that the first screen shows as in the water.
    var diveIsOpen: Bool {
        openDive != nil || SurfaceStatus.phonesOpenDive(status: status, ownOpen: openDive) != nil
    }

    func enterWater() {
        guard isLinked, !diveIsOpen else { return }
        let now = Date()
        // The mark is this diver's from here on, whoever the watch is
        // handed to before it reaches the phone.
        let mark = marks.enter(
            at: now, fix: location.freshFix(now: now), diverId: phoneState?.diverId)
        openDive = marks.openEntered
        refresh()
        sendMarks()
        guard underwaterMode, session.start() else {
            warnIfNotRatedForDiving()
            return
        }
        sessionRunning = true
        recorder.start(enteredMarkId: mark.id, at: now)
        recording = recorder.isRecording
        timeLimit = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.sessionLimit * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.endSession(.timeLimit)
        }
    }

    func surface() {
        guard !waitingForFix else { return }
        if let since = SurfaceStatus.phonesOpenDive(status: status, ownOpen: openDive) {
            // Entered water was tapped on the phone, so the watch has no
            // entry to close. It takes the dive as its own first: an entry
            // at the phone's time and with no position, which the phone
            // joins to its open dive. The Surfaced below then closes that
            // dive and no other.
            _ = marks.enter(at: since, fix: nil, diverId: phoneState?.diverId)
            openDive = marks.openEntered
        }
        guard openDive != nil else { return }
        let tapped = Date()
        // The mark is written and sent at the tap, with no position: the
        // session ends here, so the app can be suspended at any moment
        // after it, and a tap held back for GPS would then not reach the
        // phone until the app was next opened.
        let surfaced = marks.surface(at: tapped, fix: nil)
        openDive = marks.openEntered
        refresh()
        sendMarks()
        lastSummary = endSession(.surfaced)
        guard let surfaced else { return }
        waitingForFix = true
        Task {
            // The last fix is from before the dive, so one from after the
            // tap is waited for. It follows as a second Surfaced, which
            // the phone uses to fill the dive's exit position.
            if let fix = await location.fix(after: tapped, timeout: Self.fixWait),
                marks.addExitFix(fix, to: surfaced) != nil
            {
                sendMarks()
            }
            waitingForFix = false
        }
    }

    private func sendMarks() {
        link.send(marks.unsent)
    }

    // MARK: Dive session

    @discardableResult
    private func endSession(_ reason: RecordingMeta.EndReason) -> RecordingSummary? {
        timeLimit?.cancel()
        timeLimit = nil
        let summary = recorder.finish(reason)
        recording = false
        session.end()
        sessionRunning = false
        return summary
    }

    /// Another app took the watch's one workout session. The recording is
    /// closed and the dive stays open, with its Surfaced button; no session
    /// is started again for it.
    private func sessionInterrupted() {
        timeLimit?.cancel()
        timeLimit = nil
        recorder.finish(.interrupted)
        recording = false
        sessionRunning = false
    }

    private func warnIfNotRatedForDiving() {
        guard WKInterfaceDevice.current().waterResistanceRating != .wr100,
            !defaults.bool(forKey: Self.shallowNoticeKey)
        else { return }
        defaults.set(true, forKey: Self.shallowNoticeKey)
        showShallowWaterNotice = true
    }

    // MARK: Derived

    func refresh() {
        closeDiveThePhoneClosed()
        // The queue may only now have been read (the watch was unlocked
        // after the app started), or have forgotten another diver's marks.
        let open = marks.openEntered
        if openDive != open { openDive = open }
        status = SurfaceStatus.resolve(
            state: phoneState, lastEntered: marks.lastEntered, lastSurfaced: marks.lastSurfaced,
            now: Date())
    }

    /// A dive whose Surfaced was never tapped here stays open on the watch
    /// after the phone has closed it, from its own button or the computer's
    /// download. It is closed here too, at the phone's time, so the button
    /// offers Entered water for the next dive. Nothing is sent for it, and
    /// it waits until the dive's entry has reached the phone.
    private func closeDiveThePhoneClosed() {
        guard !sessionRunning, !waitingForFix, let open = marks.openEntered,
            let closedAt = SurfaceStatus.closedOnPhoneAt(state: phoneState, open: open),
            marks.closeOpenWithoutMark(at: closedAt)
        else { return }
        openDive = nil
    }

    /// Where this diver's open or last dive began, as a target.
    var entryPoint: GeoPoint? { marks.entryPoint(for: phoneState?.diverId) }

    func targets(from here: GeoPoint) -> [Target] {
        Targets.nearest(catalog: catalog, entryPoint: entryPoint, from: here, limit: 30)
    }

    /// The magnetic bearing from [here] to [target], or the target's own
    /// heading when it has no place. Nil for a place while the watch does
    /// not know the declination here.
    func magneticBearing(to target: Target, from here: GeoPoint) -> Double? {
        Targets.magneticBearing(to: target, from: here, declination: location.declination)
    }

    var distanceUnit: DistanceUnit { phoneState?.distanceUnit ?? .kilometers }

    #if DEBUG
        /// Fills the app with fixed values for screenshots, from the
        /// `-demoState <name>` launch argument.
        func seedForDemo(_ name: String) {
            let now = Date()
            // "phoneDive": a dive opened on the phone, with no entry here.
            let dive =
                name == "phoneDive"
                ? "\"inWaterSince\":\(Int(now.timeIntervalSince1970) - 1122),"
                : "\"lastSurfacedAt\":\(Int(now.timeIntervalSince1970) - 4325),"
            let json = """
                {"v":1,"enabled":\(name == "notLinked" ? "false" : "true"),"diverName":"Alex",\
                "computedAt":\(Int(now.timeIntervalSince1970)),\
                \(dive)\
                "noFlyUntil":\(Int(now.timeIntervalSince1970) + 82_000),"noFlyCategory":"deco",\
                "noFlyPreset":"standard","distanceUnit":"kilometers","timeFormat":"h24",\
                "sitesHash":"demo"}
                """
            phoneState = PhoneState.decode(json)
            let here = GeoPoint(lat: 47.6105, lon: -122.3420)
            catalog = SiteCatalog(
                hash: "demo",
                sites: [
                    Site(
                        id: "s1", name: "Octopus Hole",
                        point: GeoPoint(lat: 47.6120, lon: -122.3441), shoreBearingDeg: 275,
                        features: [
                            SiteFeature(
                                id: "f1", name: "North mooring", type: "mooring",
                                point: GeoPoint(lat: 47.6124, lon: -122.3446))
                        ]),
                    Site(
                        id: "s2", name: "Sund Rock North Wall",
                        point: GeoPoint(lat: 47.6301, lon: -122.3610), shoreBearingDeg: nil,
                        features: []),
                ])
            let unreliable = name == "unreliable"
            location.seedForDemo(
                fix: Fix(point: here, accuracyMeters: 6, at: now),
                heading: HeadingReading(
                    magnetic: 247, accuracyDegrees: unreliable ? 60 : 8, fieldMicrotesla: 48),
                declination: 15)
            if ["compass", "unreliable", "underwater"].contains(name) { setBearing = 240 }
            if name == "inWater" || name == "underwater" {
                openDive = Mark(
                    id: "demo", action: .entered, at: now.addingTimeInterval(-1122),
                    enteredId: nil, fix: nil)
                status = .inWater(since: now.addingTimeInterval(-1122))
                sessionRunning = name == "underwater"
                recording = sessionRunning
            } else {
                refresh()
            }
            if name == "summary" {
                lastSummary = RecordingSummary(
                    durationSeconds: 2714, sampleCount: 27_140, longestGapSeconds: 0.2,
                    trustedHeadingShare: 0.83)
            }
        }
    #endif
}

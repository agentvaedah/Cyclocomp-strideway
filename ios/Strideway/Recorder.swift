import AVFoundation
import CoreLocation
import Observation

@MainActor @Observable
final class Recorder: NSObject, @preconcurrency CLLocationManagerDelegate {
    let journal: RideJournal
    let sensors = CyclingSensors()
    private let speech = AVSpeechSynthesizer()
    private var lastInterval: Int?
    private var rerouting: Task<Void,Never>?
    private var retryRoutingAfter = Date.distantPast
    private(set) var routeStatus: String?
    private let manager = CLLocationManager()
    private var timer: Timer?
    private(set) var waitingForPermission = false
    private(set) var needsSettings = false
    private(set) var reducedAccuracy = false
    private(set) var recovered: Bool
    private(set) var storageFailed = false
    var notice: String?
    /// Latest raw fix, shown as the rider's position even before a point is accepted into the track.
    private(set) var position: CLLocationCoordinate2D?

    init(journal: RideJournal) {
        self.journal = journal
        recovered = journal.ride != nil
        super.init()
        manager.delegate = self
        manager.activityType = .fitness
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.pausesLocationUpdatesAutomatically = false
        manager.showsBackgroundLocationIndicator = true
    }

    func requestStart() {
        guard !journal.isRecording, !storageFailed else { return }
        notice = nil
        switch manager.authorizationStatus {
        case .notDetermined:
            waitingForPermission = true
            manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            start()
        default:
            permissionUnavailable()
        }
    }

    private func start() {
        guard persist({ try journal.begin() }) else { return }
        recovered = false
        needsSettings = false
        reducedAccuracy = manager.accuracyAuthorization == .reducedAccuracy
        manager.allowsBackgroundLocationUpdates = true
        manager.startUpdatingLocation()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkpoint() }
        }
    }

    private func stopUpdates() {
        cancelReroute()
        timer?.invalidate()
        timer = nil
        speech.stopSpeaking(at: .immediate)
        lastInterval = nil
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        waitingForPermission = false
        journal.stopClock()
    }

    func pause() {
        stopUpdates()
        recovered = false
        notice = nil
        persist { try journal.savePending() }
    }

    func finish() {
        stopUpdates()
        if persist({ try journal.finish() }) {
            recovered = false
            notice = "Perjalanan disimpan di Riwayat."
        }
    }

    func discard() {
        stopUpdates()
        if persist({ try journal.discard() }) {
            recovered = false
            position = nil
            notice = "Rekaman dibuang."
        }
    }

    func follow(_ route: RouteShape?, budget: EventBudget?) {
        cancelReroute()
        persist { try journal.follow(route, budget: budget) }
    }

    func checkpoint() {
        guard journal.isRecording else { return }
        persist { try journal.checkpoint() }
        if let interval = journal.plan.workout?.current(at: journal.elapsed()), lastInterval != interval.index {
            lastInterval = interval.index
            say("Interval " + String(interval.index) + ". " + interval.step.label)
        }
    }

    @discardableResult
    private func persist(_ action: () throws -> Void) -> Bool {
        do {
            try action()
            return true
        } catch {
            stopUpdates()
            storageFailed = true
            notice = "Gagal menyimpan ke perangkat. Periksa ruang kosong, lalu coba simpan lagi."
            return false
        }
    }

    func retrySave() {
        guard storageFailed, persist({ try journal.savePending() }) else { return }
        storageFailed = false
        recovered = false
        notice = journal.ride == nil ? "Perjalanan disimpan di Riwayat." : "Sesi tersimpan. Anda bisa melanjutkan."
    }

    private func permissionUnavailable() {
        if journal.isRecording { pause() }
        waitingForPermission = false
        needsSettings = true
        if !storageFailed {
            notice = "Lokasi tidak tersedia. Aktifkan Layanan Lokasi dan izinkan Strideway mengakses lokasi saat digunakan."
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        reducedAccuracy = manager.accuracyAuthorization == .reducedAccuracy
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            if needsSettings && !storageFailed { notice = nil }
            needsSettings = false
            if waitingForPermission {
                waitingForPermission = false
                start()
            }
        case .denied, .restricted:
            permissionUnavailable()
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard journal.isRecording else { return }
        if let fix = locations.last, fix.horizontalAccuracy >= 0 { position = fix.coordinate }
        let before = journal.ride?.pointCount
        guard persist({ try journal.append(locations, sensors: sensors) }) else { return }
        if before != journal.ride?.pointCount { notice = nil }
        if let words = journal.announcement { say(words) }
        updateReroute()
    }

    private func cancelReroute() {
        rerouting?.cancel()
        rerouting = nil
        routeStatus = nil
        retryRoutingAfter = .distantPast
    }

    private func updateReroute() {
        guard UserDefaults.standard.bool(forKey: "record.autoReroute"),
              let fix = journal.navigationFix, let destination = journal.plan.route?.samples.last,
              journal.guidance?.needsNewRoute(at: fix.timestamp) == true else {
            cancelReroute()
            return
        }
        guard rerouting == nil, Date.now >= retryRoutingAfter, Date.now.timeIntervalSince(fix.timestamp) <= 15 else { return }
        let start = GeoSample(latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude)
        let sport = journal.plan.sport, revision = journal.planRevision
        routeStatus = "Menghitung ulang rute…"
        rerouting = Task {
            defer { if !Task.isCancelled { rerouting = nil } }
            do {
                let route = try await RoadRouter().calculate(stops: [start,destination], sport: sport, alternative: 0)
                try Task.checkCancellation()
                guard UserDefaults.standard.bool(forKey: "record.autoReroute"), journal.isRecording,
                      journal.planRevision == revision, journal.guidance?.offRoute == true else { routeStatus = nil; return }
                if persist({ try journal.reroute(route) }) { routeStatus = nil; say("Rute baru ke tujuan tersedia.") }
            } catch {
                if !Task.isCancelled {
                    routeStatus = "Rute baru belum tersedia. Percobaan berikutnya dalam satu menit."
                    retryRoutingAfter = .now.addingTimeInterval(60)
                }
            }
        }
    }

    private func say(_ words: String) {
        guard UserDefaults.standard.bool(forKey: "record.voice") else { return }
        let utterance = AVSpeechUtterance(string: words)
        utterance.voice = AVSpeechSynthesisVoice(language: "id-ID")
        speech.speak(utterance)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard journal.isRecording else { return }
        if (error as? CLError)?.code == .denied {
            permissionUnavailable()
        } else {
            notice = "Sinyal GPS belum tersedia. Menunggu pembaruan lokasi."
        }
    }
}

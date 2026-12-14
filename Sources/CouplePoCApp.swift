// CouplePoC - Phase 0 検証用 iOS アプリ（サイドロード版 v1）
// 検証項目: 通話検知 / 位置バックグラウンド / 電池 / ロック解除推定
// 画面時間推定は無料署名で通るか不確実なため v1 では外している（README参照）。
import SwiftUI
import UIKit
import CallKit
import CoreLocation

// MARK: - ログ（通常の UserDefaults。App Group は使わない）
enum PoCLog {
    static func append(_ kind: String, _ detail: String = "") {
        var lines = UserDefaults.standard.stringArray(forKey: "log") ?? []
        let ts = ISO8601DateFormatter().string(from: Date())
        lines.append("\(ts)\t\(kind)\t\(detail)")
        if lines.count > 5000 { lines.removeFirst(lines.count - 5000) }
        UserDefaults.standard.set(lines, forKey: "log")
    }
    static func all() -> [String] {
        UserDefaults.standard.stringArray(forKey: "log") ?? []
    }
}

// MARK: - 通話検知（CXCallObserver）
// 検証ポイント: バックグラウンド/終了状態で拾えるか、isOutgoing が信頼できるか、
// LINE等のCallKit連携通話も拾うか。相手の番号は取得できない（取得しない）。
final class CallWatcher: NSObject, CXCallObserverDelegate {
    private let observer = CXCallObserver()
    private var connectedAt: [UUID: Date] = [:]
    private var started = false
    func start() {
        guard !started else { return }
        started = true
        observer.setDelegate(self, queue: .main)
    }
    func callObserver(_ observer: CXCallObserver, callChanged call: CXCall) {
        let state: String
        if call.hasEnded {
            let dur = connectedAt[call.uuid].map { Int(Date().timeIntervalSince($0)) } ?? 0
            state = "ended duration=\(dur)s"
            connectedAt[call.uuid] = nil
        } else if call.hasConnected {
            if connectedAt[call.uuid] == nil { connectedAt[call.uuid] = Date() }
            state = "connected"
        } else {
            state = call.isOutgoing ? "dialing" : "ringing"
        }
        PoCLog.append("call", "\(state) outgoing=\(call.isOutgoing) id=\(call.uuid.uuidString.prefix(8))")
    }
}

// MARK: - 位置（バックグラウンド）
final class LocationWatcher: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var wantsAlwaysUpgrade = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = 50
        manager.allowsBackgroundLocationUpdates = true
        manager.pausesLocationUpdatesAutomatically = true
    }

    // 「検証開始」を押した時の開始。位置許可はiOSの仕様で2段階
    // （まず「使用中」、その直後に「常に」への格上げ確認）になる。
    // いきなり requestAlwaysAuthorization だけ呼ぶと格上げ確認が
    // アプリ非起動時のタイミングまで先送りされ、検証が進まない。
    func start() {
        wantsAlwaysUpgrade = true
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse:
            manager.requestAlwaysAuthorization()
        default:
            break
        }
        startMonitoring()
    }

    // システムに再起動された時（大きな位置変化・滞在検出）の自動再開。
    // 許可済みの場合だけ監視を再開し、許可ダイアログは出さない。
    func resumeIfAuthorized() {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            startMonitoring()
        default:
            break
        }
    }

    private func startMonitoring() {
        manager.startUpdatingLocation()
        manager.startMonitoringSignificantLocationChanges()
        manager.startMonitoringVisits()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        PoCLog.append("location-auth", "status=\(manager.authorizationStatus.rawValue)")
        if wantsAlwaysUpgrade && manager.authorizationStatus == .authorizedWhenInUse {
            wantsAlwaysUpgrade = false
            manager.requestAlwaysAuthorization()
        }
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        PoCLog.append("location", String(format: "%.5f,%.5f acc=%.0f speed=%.1f",
                                         loc.coordinate.latitude, loc.coordinate.longitude,
                                         loc.horizontalAccuracy, loc.speed))
        // 位置更新のたびにロック状態の推定材料も記録する
        PoCLog.append("lockstate-sample",
                      "protectedData=\(UIApplication.shared.isProtectedDataAvailable) battery=\(Int(UIDevice.current.batteryLevel * 100))% state=\(UIDevice.current.batteryState.rawValue)")
    }
    func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        PoCLog.append("visit", String(format: "%.5f,%.5f arrival=%@ departure=%@",
                                      visit.coordinate.latitude, visit.coordinate.longitude,
                                      "\(visit.arrivalDate)", "\(visit.departureDate)"))
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        PoCLog.append("location-error", "\(error.localizedDescription)")
    }
}

// MARK: - 電池・ロック解除推定
final class DeviceWatcher {
    private var started = false
    func start() {
        guard !started else { return }
        started = true
        UIDevice.current.isBatteryMonitoringEnabled = true
        let nc = NotificationCenter.default
        nc.addObserver(forName: UIDevice.batteryLevelDidChangeNotification, object: nil, queue: .main) { _ in
            PoCLog.append("battery", "\(Int(UIDevice.current.batteryLevel * 100))%")
        }
        nc.addObserver(forName: UIDevice.batteryStateDidChangeNotification, object: nil, queue: .main) { _ in
            PoCLog.append("battery-state", "\(UIDevice.current.batteryState.rawValue)")
        }
        // ロック解除の推定材料。アプリがサスペンド中は届かない想定で、取りこぼし率を測る
        nc.addObserver(forName: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil, queue: .main) { _ in
            PoCLog.append("unlock-estimate", "protectedData available")
        }
        nc.addObserver(forName: UIApplication.protectedDataWillBecomeUnavailableNotification, object: nil, queue: .main) { _ in
            PoCLog.append("lock-estimate", "protectedData unavailable")
        }
    }
}

// MARK: - UI
@main
struct CouplePoCApp: App {
    @StateObject private var model = PoCModel()
    var body: some Scene {
        WindowGroup { ContentView(model: model) }
    }
}

final class PoCModel: ObservableObject {
    let calls = CallWatcher()
    let location = LocationWatcher()
    let device = DeviceWatcher()
    @Published var lines: [String] = []
    init() {
        // システム再起動時も検証を続けられるよう、許可済みなら自動再開する。
        // 初回（未許可）は「検証開始」ボタンまで何も始めない。
        device.start()
        calls.start()
        location.resumeIfAuthorized()
        PoCLog.append("app", "launched")
        lines = PoCLog.all().reversed()
    }
    func startAll() {
        device.start(); calls.start(); location.start()
        PoCLog.append("app", "started")
        refresh()
    }
    func refresh() { lines = PoCLog.all().reversed() }
}

struct ContentView: View {
    @ObservedObject var model: PoCModel
    var body: some View {
        NavigationStack {
            List(Array(model.lines.enumerated()), id: \.offset) { item in
                Text(item.element).font(.caption.monospaced())
            }
                .navigationTitle("連携PoC")
                .toolbar {
                    Button("検証開始") { model.startAll() }
                    Button("更新") { model.refresh() }
                    ShareLink(item: PoCLog.all().joined(separator: "\n")) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
        }
    }
}

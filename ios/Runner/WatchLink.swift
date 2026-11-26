import Flutter
import Foundation
import HealthKit
import WatchConnectivity

/// 러닝 화면(Flutter)과 애플워치 앱을 잇습니다.
/// 폰 → 워치: 1초마다 러닝 상태. 워치가 앱을 열어 두면 바로 보내고(sendMessage),
/// 아니면 마지막 상태만 맡겨 두어(applicationContext) 워치 앱을 열 때 바로 보이게 합니다.
/// 워치 → 폰: 일시정지·다시 시작·종료·음성 안내 버튼.
/// 워치에서 시작한 러닝이 끝나면 워치가 기록을 맡겨 보내요(transferUserInfo). 받은 기록은 먼저
/// 파일로 두고(앱이 꺼져 있다가 받았을 때 잃지 않게), 'runnery/watch_runs' 채널로 Flutter가 가져가 저장해요.
final class WatchLinkChannel: NSObject, WCSessionDelegate {
  private static let shared = WatchLinkChannel()
  private var channel: FlutterMethodChannel?
  private var runsChannel: FlutterMethodChannel?
  private let healthStore = HKHealthStore()

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "jump/watch", binaryMessenger: messenger)
    shared.channel = channel
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "launch":
        shared.launchWatchApp(result: result)
      case "send":
        shared.send(call.arguments as? [String: Any] ?? [:], result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    let runs = FlutterMethodChannel(name: "runnery/watch_runs", binaryMessenger: messenger)
    shared.runsChannel = runs
    runs.setMethodCallHandler { call, result in
      switch call.method {
      case "pending":
        result(shared.pendingRuns())
      case "done":
        if let key = call.arguments as? String { shared.removeRun(key) }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    if WCSession.isSupported() {
      WCSession.default.delegate = shared
      WCSession.default.activate()
    }
  }

  /// 러닝을 시작하면 워치 앱을 깨워 '운동 중' 상태로 열어요(워치 앱이 설치돼 있을 때만).
  /// 결과: 'ok' 또는 안 된 이유. 러닝 진단 기록에 남겨 워치가 안 켜질 때 원인을 찾아요.
  private func launchWatchApp(result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable() else { return result("noHealthData") }
    guard WCSession.isSupported() else { return result("noWatchSupport") }
    let session = WCSession.default
    guard session.activationState == .activated else { return result("notActivated") }
    guard session.isPaired else { return result("notPaired") }
    guard session.isWatchAppInstalled else { return result("watchAppNotInstalled") }
    let config = HKWorkoutConfiguration()
    config.activityType = .running
    config.locationType = .outdoor
    healthStore.startWatchApp(with: config) { success, error in
      let text: String
      if let error = error as NSError? {
        text = "error \(error.domain) \(error.code): \(error.localizedDescription)"
      } else {
        text = success ? "ok" : "failed"
      }
      DispatchQueue.main.async { result(text) }
    }
  }

  /// 결과: 워치가 받은 경로 점 개수(워치가 앱을 열어 두지 않았으면 nil).
  private func send(_ state: [String: Any], result: @escaping FlutterResult) {
    guard WCSession.isSupported() else { return result(nil) }
    let session = WCSession.default
    guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled
    else { return result(nil) }
    // 러닝이 끝나면 워치가 켜져 있어도 맡겨 둔 상태를 '끝남'으로 바꿔요.
    // 안 그러면 손목을 내렸을 때 맡겨 둔 '달리는 중'이 남아, 다음에 워치 앱을 켤 때 지난 기록이 보여요.
    if state["state"] as? String == "ended" {
      var context = state
      context["sentAt"] = Date().timeIntervalSince1970
      try? session.updateApplicationContext(context)
    }
    if session.isReachable {
      session.sendMessage(
        state,
        replyHandler: { reply in
          DispatchQueue.main.async { result(reply["routeCount"] as? Int) }
        },
        errorHandler: { _ in
          DispatchQueue.main.async { result(nil) }
        })
    } else {
      // 맡겨 두는 상태는 작게: 경로는 워치 앱이 열리면 다시 받습니다.
      var context = state
      context.removeValue(forKey: "route")
      context.removeValue(forKey: "routeFrom")
      try? session.updateApplicationContext(context)
      result(nil)
    }
  }

  // MARK: 워치에서 온 버튼

  func session(
    _ session: WCSession, didReceiveMessage message: [String: Any],
    replyHandler: @escaping ([String: Any]) -> Void
  ) {
    replyHandler([:])
    forward(message)
  }

  func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
    forward(message)
  }

  /// 워치가 연결이 끊겨 있을 때 맡겨 둔 진단 기록.
  func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
    forward(userInfo)
  }

  private func forward(_ message: [String: Any]) {
    if let run = message["watchRun"] as? [String: Any] {
      storeRun(run)
      return
    }
    // 워치 쪽 진단 기록(운동 모드 시작 결과 등)은 러닝 진단 기록에 남겨요.
    if let log = message["log"] as? [String: Any] {
      DispatchQueue.main.async { [weak self] in
        self?.channel?.invokeMethod("log", arguments: log)
      }
      return
    }
    guard let action = message["action"] as? String else { return }
    DispatchQueue.main.async { [weak self] in
      self?.channel?.invokeMethod("control", arguments: action)
    }
  }

  // MARK: 워치에서 기록한 러닝

  private static let runsQueue = DispatchQueue(label: "runnery.watchRuns")

  private func runsFolder() -> URL? {
    guard
      let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        .first
    else { return nil }
    let folder = base.appendingPathComponent("watch_runs", isDirectory: true)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
  }

  /// 받은 기록을 파일로 두고 Flutter에 알려요. 같은 러닝은 시작·끝 시각이 같아 한 파일이 돼요.
  private func storeRun(_ run: [String: Any]) {
    Self.runsQueue.sync {
      guard let folder = runsFolder(),
        let data = try? JSONSerialization.data(withJSONObject: run)
      else { return }
      let start = Int(((run["startedAt"] as? Double) ?? 0) * 1000)
      let end = Int(((run["endedAt"] as? Double) ?? 0) * 1000)
      try? data.write(to: folder.appendingPathComponent("run-\(start)-\(end).json"), options: .atomic)
    }
    DispatchQueue.main.async { [weak self] in
      self?.runsChannel?.invokeMethod("arrived", arguments: nil)
    }
  }

  private func pendingRuns() -> [[String: Any]] {
    Self.runsQueue.sync {
      guard let folder = runsFolder(),
        let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path)
      else { return [] }
      return names.filter { $0.hasSuffix(".json") }.sorted().compactMap { name in
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)),
          let run = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return ["key": name, "run": run]
      }
    }
  }

  private func removeRun(_ key: String) {
    Self.runsQueue.sync {
      // 폴더 밖 파일을 지우지 않게 이름만 받아요.
      guard let folder = runsFolder(), !key.contains("/") else { return }
      try? FileManager.default.removeItem(at: folder.appendingPathComponent(key))
    }
  }

  // MARK: WCSessionDelegate

  func session(
    _ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
    error: Error?
  ) {}

  func sessionDidBecomeInactive(_ session: WCSession) {}

  /// 다른 워치로 바꾸면 새 워치와 다시 연결합니다.
  func sessionDidDeactivate(_ session: WCSession) {
    WCSession.default.activate()
  }
}

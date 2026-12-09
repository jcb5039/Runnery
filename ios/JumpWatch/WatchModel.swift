import CoreLocation
import Foundation
import WatchConnectivity
import WatchKit

/// 워치 화면에 보여 줄 러닝 상태. 폰에서 시작한 러닝은 폰이 보낸 상태를 보여 주기만 하고,
/// 워치에서 시작한 러닝([local])은 [WatchRecorder]가 기록한 값을 보여 줘요.
final class WatchModel: NSObject, ObservableObject, WCSessionDelegate {
  static let shared = WatchModel()

  enum Phase { case idle, running, paused, ended }

  @Published private(set) var phase: Phase = .idle
  @Published private(set) var autoPaused = false
  /// 폰에 종료 확인 창이 떠 있는 중.
  @Published private(set) var ending = false
  @Published private(set) var meters: Double = 0
  /// 초/km. 모르면 nil.
  @Published private(set) var pace: Double?
  @Published private(set) var averagePace: Double?
  @Published private(set) var speedKmh: Double = 0
  /// 1km마다 걸린 시간(초).
  @Published private(set) var splits: [Int] = []
  @Published private(set) var voice = true
  @Published private(set) var route: [CLLocationCoordinate2D] = []
  /// 점프 자체 화면 잠금. 버튼이 눌리지 않고, 길게 눌러야 풀려요.
  @Published var locked = false
  /// 워치에서 시작한 러닝을 보여 주는 중. 이때는 폰이 보낸 상태를 무시해요.
  @Published private(set) var local = false

  // 워치 센서 값(폰에서 시작한 러닝에도 보여 줘요).
  /// 지금 심박(bpm). 아직 못 쟀으면 nil.
  @Published private(set) var heartRate: Int?
  /// 최근 심박(그래프용, 오래된 것부터).
  @Published private(set) var heartHistory: [Int] = []
  @Published private(set) var heartAverage: Int?
  @Published private(set) var heartMax: Int?
  /// 1분당 걸음 수.
  @Published private(set) var cadence: Int?
  /// 심박 구간 기준이 되는 최대 심박.
  @Published private(set) var maxHeartRate: Double = 190
  /// 1km를 지날 때 잠깐 띄우는 구간 알림.
  @Published var splitAlert: SplitAlert?
  /// 심박이 5구간(최대 심박 90% 이상)에 들어왔을 때 띄우는 알림(W10)의 심박. 닫으면 nil.
  @Published var heartAlert: Int?
  /// 마지막으로 심박 알림을 띄운 때. 너무 자주 띄우지 않으려고 기억해요.
  private var lastHeartAlertAt: Date?
  /// 러닝이 끝나면 보여 주는 요약(W11). '완료'를 누르면 nil.
  @Published private(set) var summary: RunSummary?
  /// 이번 러닝을 시작한 시각(요약의 시작~끝 시각).
  private var runStartedAt: Date?
  /// 폰이 계산해 보낸 소모 칼로리(폰에서 시작한 러닝).
  private var phoneCalories: Double?
  /// 심박 구간(1~5)마다 머문 시간(초).
  private var zoneSeconds = [Double](repeating: 0, count: 5)
  private var lastHeartAt: Date?
  private var heartSum = 0
  private var heartCount = 0
  private var splitAlertTask: Task<Void, Never>?

  /// 폰이 마지막으로 보낸 운동 시간과 그 시각. 달리는 중이면 워치가 이어서 흐르게 해요.
  private var elapsed: TimeInterval = 0
  private var sentAt = Date()
  private var endedTask: Task<Void, Never>?

  /// 폰이 보낸 지 이만큼(초) 지난 러닝 상태는 지난 러닝으로 봐요.
  private static let staleAfter: TimeInterval = 180

  func activate() {
    guard WCSession.isSupported() else { return }
    WCSession.default.delegate = self
    WCSession.default.activate()
  }

  /// [date] 시점의 운동 시간.
  func elapsed(at date: Date) -> TimeInterval {
    phase == .running ? elapsed + max(0, date.timeIntervalSince(sentAt)) : elapsed
  }

  // MARK: 버튼

  /// 워치에서 러닝을 시작해요. 위치 권한을 거절했으면 false.
  func startLocal() -> Bool {
    guard phase == .idle || phase == .ended, WatchRecorder.shared.locationAllowed else {
      return false
    }
    endedTask?.cancel()
    local = true
    locked = false
    route = []
    splits = []
    meters = 0
    resetSensors()
    WatchRecorder.shared.start()
    log("watchStart")
    return true
  }

  func send(_ action: String) {
    if local { return control(action) }
    // 누르자마자 화면이 바뀌게 먼저 반영하고, 폰 상태가 오면 그 값으로 맞춰요.
    switch action {
    case "pause" where phase == .running:
      elapsed = elapsed(at: Date())
      phase = .paused
    case "resume" where phase == .paused:
      sentAt = Date()
      phase = .running
    case "voice":
      voice.toggle()
    default: break
    }
    guard WCSession.default.activationState == .activated, WCSession.default.isReachable else {
      return
    }
    WCSession.default.sendMessage(["action": action], replyHandler: nil, errorHandler: nil)
  }

  /// 워치에서 시작한 러닝의 버튼.
  private func control(_ action: String) {
    switch action {
    case "pause": WatchRecorder.shared.pause()
    case "resume": WatchRecorder.shared.resume()
    case "end":
      if let run = WatchRecorder.shared.end() { sendRun(run) }
      applyState(["state": "ended"])
    default: break
    }
  }

  // MARK: 받기

  /// 워치에서 시작한 러닝의 상태(폰이 보내던 것과 같은 모양).
  func applyLocal(_ message: [String: Any]) {
    guard local else { return }
    applyState(message)
  }

  /// 폰 상태를 반영하고, 지금 가진 경로 점 수를 돌려줘요.
  /// 워치에서 시작한 러닝 중에는 폰 상태를 무시해요.
  @discardableResult
  private func apply(_ message: [String: Any]) -> Int {
    if local { return route.count }
    return applyState(message)
  }

  @discardableResult
  private func applyState(_ message: [String: Any]) -> Int {
    var state = message["state"] as? String ?? "idle"
    // 달리는 중에는 폰이 1초마다 보내요. 오래된 '달리는 중'은 지난 러닝이 남은 것이라 무시해요
    // (폰 앱이 러닝 중에 꺼져 '끝남'을 못 보낸 경우).
    if state == "running" || state == "paused",
      let sent = message["sentAt"] as? Double,
      Date().timeIntervalSince1970 - sent > Self.staleAfter
    {
      state = "idle"
    }
    endedTask?.cancel()
    let wasRunning = phase == .running || phase == .paused
    switch state {
    case "running", "paused":
      // 새 러닝이 시작되면 지난 러닝의 심박 기록을 비워요.
      if !wasRunning && !local { resetSensors() }
      phase = state == "running" ? .running : .paused
      // 달리는 중에는 워치를 운동 중 상태로 둬서 시계 화면으로 돌아가지 않게 해요.
      WorkoutManager.shared.start()
    case "ended":
      WorkoutManager.shared.end()
      locked = false
      // 달리던 러닝이 끝났으면 경로를 비우기 전에 요약(W11)을 만들어 두고, '완료'를 누를 때까지 보여 줘요.
      if wasRunning, meters > 0 || elapsed > 0 { summary = makeSummary() }
      if phase != .idle { phase = .ended }
      route = []
      splits = []
      splitAlert = nil
      heartAlert = nil
      if summary == nil {
        // 요약이 없으면(달린 게 없으면) 잠깐 '수고했어요'를 보여 준 뒤 기본 화면으로 돌아가요.
        endedTask = Task { @MainActor [weak self] in
          try? await Task.sleep(for: .seconds(4))
          guard !Task.isCancelled, self?.phase == .ended else { return }
          self?.phase = .idle
          self?.local = false
        }
      }
      return 0
    default:
      // 요약을 보는 중에는 폰이 '기다림'을 보내도 '완료'를 누를 때까지 그대로 둬요.
      if phase == .ended, summary != nil { return route.count }
      phase = .idle
      return route.count
    }
    autoPaused = message["autoPaused"] as? Bool ?? false
    ending = message["ending"] as? Bool ?? false
    elapsed = message["elapsed"] as? Double ?? 0
    if let sent = message["sentAt"] as? Double {
      // 폰과 워치 시계가 조금 달라도 미래 시각이면 지금으로 봐요.
      sentAt = min(Date(timeIntervalSince1970: sent), Date())
    }
    meters = message["distance"] as? Double ?? 0
    if let kcal = message["kcal"] as? Double { phoneCalories = kcal }
    if let weight = message["weightKg"] as? Double, weight > 0 {
      UserDefaults.standard.set(weight, forKey: Self.weightKey)
    }
    if runStartedAt == nil { runStartedAt = Date().addingTimeInterval(-elapsed) }
    pace = (message["pace"] as? Double).flatMap { $0 > 0 ? $0 : nil }
    averagePace = (message["avgPace"] as? Double).flatMap { $0 > 0 ? $0 : nil }
    speedKmh = message["speed"] as? Double ?? 0
    let oldSplits = splits.count
    splits = message["splits"] as? [Int] ?? []
    // 달리는 중에 1km를 새로 지났을 때만 알려요(중간에 앱을 열어 한꺼번에 받은 구간은 빼요).
    if wasRunning, splits.count == oldSplits + 1 { showSplitAlert() }
    voice = message["voice"] as? Bool ?? voice
    if let from = message["routeFrom"] as? Int, let flat = message["route"] as? [Double] {
      mergeRoute(from: from, flat: flat)
    }
    return route.count
  }

  // MARK: 러닝 요약(W11)

  /// 요약의 '완료': 기본 화면으로 돌아가요.
  func closeSummary() {
    endedTask?.cancel()
    summary = nil
    phase = .idle
    local = false
  }

  /// 폰이 보낸 마지막 체중을 기억해 두는 키(워치 단독 러닝 칼로리 계산용).
  private static let weightKey = "weightKg"

  private func makeSummary() -> RunSummary {
    let weight = UserDefaults.standard.double(forKey: Self.weightKey)
    let kcal =
      (local ? nil : phoneCalories)
      ?? RunSummary.estimateCalories(
        meters: meters, seconds: elapsed, weightKg: weight > 0 ? weight : RunSummary.defaultWeightKg)
    return RunSummary(
      start: runStartedAt ?? Date().addingTimeInterval(-elapsed), end: Date(),
      meters: meters, seconds: elapsed,
      pace: averagePace ?? (meters > 0 ? elapsed / (meters / 1000) : nil),
      heartAverage: heartAverage, heartMax: heartMax, calories: kcal,
      zoneSeconds: zoneSeconds, route: route)
  }

  // MARK: 심박 · 케이던스 · 구간 알림

  func updateHeart(_ bpm: Double) {
    guard bpm > 0 else { return }
    let value = Int(bpm.rounded())
    heartRate = value
    heartHistory.append(value)
    if heartHistory.count > Self.heartHistoryLimit {
      heartHistory.removeFirst(heartHistory.count - Self.heartHistoryLimit)
    }
    heartSum += value
    heartCount += 1
    heartAverage = heartSum / heartCount
    heartMax = max(heartMax ?? 0, value)
    addZoneTime(value)
    checkHeartAlert(value)
  }

  /// 달리는 중에만, 지난 심박을 받은 뒤 흐른 시간을 지금 구간에 더해요(30초 넘게 비면 30초까지만).
  private func addZoneTime(_ bpm: Int) {
    let now = Date()
    defer { lastHeartAt = now }
    guard phase == .running, let last = lastHeartAt else { return }
    let zone = HeartZone(bpm: Double(bpm), max: maxHeartRate).number
    zoneSeconds[zone - 1] += min(30, now.timeIntervalSince(last))
  }

  /// 달리는 중 심박이 5구간에 들어오면 한 번 알려요. 한 번 띄운 뒤 3분 동안은 다시 띄우지 않아요.
  private func checkHeartAlert(_ bpm: Int) {
    guard phase == .running, heartAlert == nil,
      HeartZone(bpm: Double(bpm), max: maxHeartRate).number == 5
    else { return }
    if let last = lastHeartAlertAt, Date().timeIntervalSince(last) < Self.heartAlertGap { return }
    lastHeartAlertAt = Date()
    heartAlert = bpm
    WKInterfaceDevice.current().play(.notification)
  }

  /// 심박 알림 사이 최소 간격(초).
  static let heartAlertGap: TimeInterval = 180

  func updateCadence(_ stepsPerMinute: Double) {
    cadence = stepsPerMinute > 0 ? Int(stepsPerMinute.rounded()) : nil
  }

  func setMaxHeartRate(_ value: Double) {
    DispatchQueue.main.async { self.maxHeartRate = value }
  }

  /// 지금 심박의 구간(1~5). 모르면 nil.
  var heartZone: HeartZone? {
    heartRate.map { HeartZone(bpm: Double($0), max: maxHeartRate) }
  }

  /// 그래프에 남길 심박 수(약 5초마다 와서 10분 정도).
  private static let heartHistoryLimit = 120

  private func resetSensors() {
    heartRate = nil
    heartHistory = []
    heartAverage = nil
    heartMax = nil
    heartSum = 0
    heartCount = 0
    cadence = nil
    splitAlert = nil
    heartAlert = nil
    lastHeartAlertAt = nil
    zoneSeconds = [Double](repeating: 0, count: 5)
    lastHeartAt = nil
    runStartedAt = nil
    phoneCalories = nil
    summary = nil
  }

  private func showSplitAlert() {
    guard let last = splits.last else { return }
    let previous = splits.dropLast()
    splitAlert = SplitAlert(
      km: splits.count, seconds: last,
      fastest: !previous.isEmpty && last < previous.min()!,
      change: previous.last.map { last - $0 },
      elapsed: elapsed(at: Date()), heartRate: heartRate)
    // 손목을 톡톡 두드려 알려요.
    WKInterfaceDevice.current().play(.notification)
    splitAlertTask?.cancel()
    splitAlertTask = Task { @MainActor [weak self] in
      try? await Task.sleep(for: .seconds(8))
      guard !Task.isCancelled else { return }
      self?.splitAlert = nil
    }
  }

  /// 폰이 [from]번째 점부터 보낸 경로를 이어 붙여요. 0부터 오면 처음부터 다시 받는 거예요.
  private func mergeRoute(from: Int, flat: [Double]) {
    var points: [CLLocationCoordinate2D] = []
    points.reserveCapacity(flat.count / 2)
    var i = 0
    while i + 1 < flat.count {
      points.append(.init(latitude: flat[i], longitude: flat[i + 1]))
      i += 2
    }
    if from == 0 {
      route = points
    } else if from == route.count {
      route += points
    } else if from < route.count {
      let overlap = route.count - from
      if overlap < points.count { route += points[overlap...] }
    }
    // from이 더 크면 중간이 빠진 거라 버려요. 답장으로 받은 개수를 알려 주면 폰이 다시 보내요.
  }

  // MARK: 진단 기록

  /// 폰에 아직 못 보낸 진단 기록. 연결되면 보내요.
  private var pendingLogs: [[String: Any]] = []
  /// 폰에 아직 맡기지 못한 워치 러닝 기록. 연결되면 보내요.
  private var pendingRuns: [[String: Any]] = []

  /// 워치에서 끝낸 러닝을 폰에 맡겨요. 폰이 멀리 있거나 꺼져 있어도, 연결되면 시스템이 전달해요.
  private func sendRun(_ run: [String: Any]) {
    pendingRuns.append(run)
    flushLogs()
  }

  /// 워치 쪽 사건을 폰 러닝 진단 기록에 남겨요(워치 화면이 안 켜질 때 원인 찾기용).
  func log(_ event: String, _ info: [String: Any] = [:]) {
    var entry = info
    entry["event"] = event
    entry["at"] = Date().timeIntervalSince1970
    DispatchQueue.main.async { [self] in
      pendingLogs.append(entry)
      flushLogs()
    }
  }

  private func flushLogs() {
    guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
    let session = WCSession.default
    for run in pendingRuns { session.transferUserInfo(["watchRun": run]) }
    pendingRuns = []
    let logs = pendingLogs
    pendingLogs = []
    for entry in logs {
      let message: [String: Any] = ["log": entry]
      if session.isReachable {
        // 바로 못 보내면 맡겨 뒀다가 폰 앱이 받을 수 있을 때 보내요.
        session.sendMessage(message, replyHandler: nil) { _ in session.transferUserInfo(message) }
      } else {
        session.transferUserInfo(message)
      }
    }
  }

  // MARK: WCSessionDelegate

  func session(
    _ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
    error: Error?
  ) {
    let context = session.receivedApplicationContext
    DispatchQueue.main.async {
      self.flushLogs()
      if !context.isEmpty { self.apply(context) }
    }
  }

  func session(
    _ session: WCSession, didReceiveMessage message: [String: Any],
    replyHandler: @escaping ([String: Any]) -> Void
  ) {
    let count = DispatchQueue.main.sync { apply(message) }
    replyHandler(["routeCount": count])
  }

  func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
    DispatchQueue.main.async { self.apply(context) }
  }
}

// MARK: - 워치에서 시작한 러닝

/// 워치에서 시작한 러닝. 워치 GPS로 좌표를 모으고, 끝나면 폰에 맡겨 폰이 기록으로 저장해요.
/// 좌표를 거르는 기준은 폰(RunningConfig)과 같아요: 오차 25m 초과 버림, 오차 절반(3~10m)보다
/// 적게 움직이면 미룸, 초속 12m보다 빠른 점프는 버리고 3번 이어지면 새 구간.
/// 칼로리·구간·속도 그래프는 폰이 저장할 때 같은 공식으로 계산해요.
final class WatchRecorder: NSObject, CLLocationManagerDelegate {
  static let shared = WatchRecorder()

  static let maxAccuracyMeters = 25.0
  static let minSegmentMeters = 3.0
  static let maxSegmentMeters = 10.0
  static let maxSpeedMetersPerSecond = 12.0
  static let maxConsecutiveOutliers = 3
  /// 지금 페이스를 잴 때 돌아보는 운동 시간과 최소 거리(폰의 워치 표시와 같아요).
  static let paceWindow: TimeInterval = 30
  static let paceMinMeters = 20.0

  /// 좌표 하나: 위도, 경도, 시각(초), 운동 시간(초), 누적 거리(m), 오차(m).
  struct Point {
    let lat, lng, time, moving, meters, accuracy: Double
    var flat: [Double] { [lat, lng, time, moving, meters, accuracy] }
  }

  private let manager = CLLocationManager()
  private(set) var active = false
  private(set) var paused = false
  private var startedAt = Date()
  /// 지난 달리기 구간까지 쌓인 운동 시간과, 지금 달리기 구간이 시작된 시각.
  private var movingBase: TimeInterval = 0
  private var runningSince: Date?
  private var meters = 0.0
  private var anchor: CLLocation?
  private var lastLocation: CLLocation?
  private var outliers = 0
  private var segments: [[Point]] = [[]]
  private var pausePoints: [Point] = []
  private var splits: [Int] = []
  private var lastSplitAt: TimeInterval = 0
  private var samples: [(TimeInterval, Double)] = []
  private var ticker: Timer?
  private var diagnostics: [String: Int] = [:]

  /// 워치 화면이 이미 받은 경로 점 수.
  private var routeShown = 0

  var moving: TimeInterval {
    movingBase + (runningSince.map { Date().timeIntervalSince($0) } ?? 0)
  }

  /// 위치 권한을 거절했으면 false(워치 설정에서 켜야 해요).
  var locationAllowed: Bool {
    switch manager.authorizationStatus {
    case .denied, .restricted: false
    default: true
    }
  }

  func start() {
    guard !active, locationAllowed else { return }
    active = true
    paused = false
    startedAt = Date()
    movingBase = 0
    runningSince = startedAt
    meters = 0
    anchor = nil
    lastLocation = nil
    outliers = 0
    segments = [[]]
    pausePoints = []
    splits = []
    lastSplitAt = 0
    samples = []
    routeShown = 0
    diagnostics = [:]
    manager.delegate = self
    manager.activityType = .fitness
    manager.desiredAccuracy = kCLLocationAccuracyBest
    manager.distanceFilter = kCLDistanceFilterNone
    if manager.authorizationStatus == .notDetermined {
      manager.requestWhenInUseAuthorization()
    }
    manager.startUpdatingLocation()
    // 손목을 내려도 앱이 계속 돌고 GPS를 받게 '운동 중' 상태로 둬요.
    WorkoutManager.shared.start()
    ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
      self?.publish()
    }
    publish()
  }

  func pause() {
    guard active, !paused else { return }
    movingBase = moving
    runningSince = nil
    paused = true
    if let last = lastLocation { pausePoints.append(point(last)) }
    publish()
  }

  func resume() {
    guard active, paused else { return }
    // 멈춘 동안 움직인 거리는 더하지 않고 새 구간으로 시작해요(폰과 같아요).
    anchor = nil
    outliers = 0
    if !(segments.last?.isEmpty ?? true) { segments.append([]) }
    runningSince = Date()
    paused = false
    publish()
  }

  /// 러닝을 끝내고 폰에 보낼 기록을 돌려줘요. 좌표가 하나도 없으면 nil(보낼 것이 없음).
  func end() -> [String: Any]? {
    guard active else { return nil }
    let movingTotal = moving
    let endedAt = Date()
    manager.stopUpdatingLocation()
    ticker?.invalidate()
    ticker = nil
    WorkoutManager.shared.end()
    active = false
    paused = false
    runningSince = nil
    let kept = segments.filter { !$0.isEmpty }
    guard !kept.isEmpty else { return nil }
    var diag: [String: Any] = diagnostics
    diag["source"] = "watch"
    return [
      "startedAt": startedAt.timeIntervalSince1970,
      "endedAt": endedAt.timeIntervalSince1970,
      "moving": movingTotal,
      "distance": meters,
      "segments": kept.map { $0.flatMap(\.flat) },
      "pauses": pausePoints.flatMap(\.flat),
      "diagnostics": diag,
    ]
  }

  // MARK: 좌표 거르기

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    for location in locations {
      count("received")
      lastLocation = location
      if active, !paused { track(location) }
    }
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    WatchModel.shared.log("watchGpsError", ["error": "\(error)"])
  }

  private func track(_ p: CLLocation) {
    guard p.horizontalAccuracy > 0, p.horizontalAccuracy <= Self.maxAccuracyMeters else {
      return count("accuracyDropped")
    }
    guard let anchor else { return setAnchor(p) }
    let seconds = p.timestamp.timeIntervalSince(anchor.timestamp)
    guard seconds > 0 else { return count("droppedStale") }
    let moved = p.distance(from: anchor)
    // 기준점을 유지하므로 천천히 움직여도 기준을 넘는 순간 한꺼번에 더해져요.
    let need = min(max(p.horizontalAccuracy / 2, Self.minSegmentMeters), Self.maxSegmentMeters)
    if moved < need { return }
    if moved / seconds > Self.maxSpeedMetersPerSecond {
      count("droppedOutlier")
      outliers += 1
      if outliers >= Self.maxConsecutiveOutliers {
        // 계속 새 위치를 가리키면 신호 복구로 보고, 거리 없이 새 구간을 시작해요.
        count("recoveries")
        if !(segments.last?.isEmpty ?? true) { segments.append([]) }
        setAnchor(p)
      }
      return
    }
    meters += moved
    setAnchor(p)
  }

  private func setAnchor(_ p: CLLocation) {
    anchor = p
    outliers = 0
    segments[segments.count - 1].append(point(p))
  }

  private func point(_ p: CLLocation) -> Point {
    Point(
      lat: p.coordinate.latitude, lng: p.coordinate.longitude,
      time: p.timestamp.timeIntervalSince1970, moving: moving, meters: meters,
      accuracy: p.horizontalAccuracy)
  }

  private func count(_ key: String) {
    diagnostics[key, default: 0] += 1
  }

  // MARK: 화면에 보여 주기

  /// 1초마다, 그리고 상태가 바뀔 때 워치 화면 값을 새로 만들어요(폰이 보내던 것과 같은 모양).
  private func publish() {
    guard active else { return }
    let elapsed = moving
    while meters >= Double(splits.count + 1) * 1000 {
      splits.append(Int(elapsed - lastSplitAt))
      lastSplitAt = elapsed
    }
    if !paused {
      if samples.last?.0 != elapsed { samples.append((elapsed, meters)) }
      while samples.count > 2, elapsed - samples[1].0 >= Self.paceWindow { samples.removeFirst() }
    }
    var pace: Double = -1
    if let first = samples.first, let last = samples.last {
      let m = last.1 - first.1
      let s = last.0 - first.0
      if m >= Self.paceMinMeters, s > 0 { pace = s / (m / 1000) }
    }
    let avgPace = meters >= 10 && elapsed > 0 ? elapsed / (meters / 1000) : -1
    let all = segments.flatMap { $0 }
    let from = min(routeShown, all.count)
    routeShown = all.count
    WatchModel.shared.applyLocal([
      "state": paused ? "paused" : "running",
      "elapsed": elapsed,
      "sentAt": Date().timeIntervalSince1970,
      "distance": meters,
      "pace": pace,
      "avgPace": avgPace,
      "speed": pace > 0 ? 3600 / pace : 0,
      "splits": splits,
      "routeFrom": from,
      "route": all[from...].flatMap { [$0.lat, $0.lng] },
    ])
  }
}

// MARK: - 심박 구간 · 구간 알림

/// 최대 심박에 대한 비율로 나눈 5구간: 50·60·70·80·90%.
struct HeartZone {
  let number: Int
  /// 전체 구간(최대 심박 50~100%) 안에서 지금 심박의 위치(0~1).
  let position: Double
  let lower: Int
  let upper: Int

  init(bpm: Double, max: Double) {
    let ratio = bpm / max
    number = Swift.min(5, Swift.max(1, Int(((ratio - 0.5) * 10).rounded(.down)) + 1))
    position = Swift.min(1, Swift.max(0, (ratio - 0.5) / 0.5))
    lower = Int((max * (0.4 + 0.1 * Double(number))).rounded())
    upper = Int((max * (0.5 + 0.1 * Double(number))).rounded())
  }

  var name: String {
    ["회복", "지방 연소", "유산소", "젖산 역치", "최대"][number - 1]
  }

  /// 짧은 상태(기본 화면).
  var mood: String {
    ["여유", "여유", "안정적", "힘듦", "최대"][number - 1]
  }

  /// 한 줄 설명(심박 화면).
  var message: String {
    [
      "가볍게 달리고 있어요", "편하게 달리고 있어요", "안정적으로 달리고 있어요",
      "조금 힘들게 달리고 있어요", "속도를 줄여 숨을 골라 보세요",
    ][number - 1]
  }
}

/// 1km를 지날 때 보여 주는 알림 내용.
struct SplitAlert: Equatable {
  let km: Int
  /// 이번 1km에 걸린 시간(초) = 구간 페이스.
  let seconds: Int
  let fastest: Bool
  /// 지난 구간보다 몇 초 느린지(빠르면 음수). 첫 구간이면 nil.
  let change: Int?
  let elapsed: TimeInterval
  let heartRate: Int?

  var message: String {
    if fastest { return "가장 빠른 구간이에요" }
    guard let change else { return "첫 1km를 달렸어요" }
    if change == 0 { return "지난 구간과 같아요" }
    return change < 0 ? "지난 구간보다 \(-change)초 빨라요" : "지난 구간보다 \(change)초 느려요"
  }
}

/// 러닝이 끝난 뒤 워치에 보여 주는 요약(W11).
struct RunSummary {
  let start: Date
  let end: Date
  let meters: Double
  /// 운동 시간(멈춘 시간 제외, 초).
  let seconds: TimeInterval
  let pace: Double?
  let heartAverage: Int?
  let heartMax: Int?
  let calories: Double
  /// 심박 구간 1~5에 머문 시간(초).
  let zoneSeconds: [Double]
  let route: [CLLocationCoordinate2D]

  /// 폰 기록과 같은 기준값(lib/home/running/running_start_page.dart RunningConfig).
  static let defaultWeightKg = 65.0
  static let hetbahnKcal = 315.0
  static let walkRunMetersPerMinute = 7000.0 / 60

  /// 햇반 몇 개(소수 첫째 자리).
  var hetbahn: Double { calories / Self.hetbahnKcal }

  /// 가장 오래 머문 구간(1~5)과 그 비율. 심박을 못 쟀으면 nil.
  var mainZone: (number: Int, percent: Int)? {
    let total = zoneSeconds.reduce(0, +)
    guard total > 0, let i = zoneSeconds.indices.max(by: { zoneSeconds[$0] < zoneSeconds[$1] })
    else { return nil }
    return (i + 1, Int((zoneSeconds[i] / total * 100).rounded()))
  }

  /// 워치 단독 러닝의 활동 칼로리 추정. 폰과 같은 ACSM 공식이지만, 좌표마다가 아니라
  /// 전체 평균 속도로 걷기(0.1)·달리기(0.2)를 한 번 골라요.
  static func estimateCalories(meters: Double, seconds: TimeInterval, weightKg: Double) -> Double {
    guard meters > 0 else { return 0 }
    let perMinute = seconds > 0 ? meters / (seconds / 60) : 0
    let oxygen = perMinute < walkRunMetersPerMinute ? 0.1 : 0.2
    return oxygen * meters * weightKg / 1000 * 5
  }
}

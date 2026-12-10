import CoreLocation
import SwiftUI
import WatchKit

/// 폰 러닝 상태에 따라 화면을 바꿔요: 기다림 → 달리는 중 → 일시정지 → 끝.
struct ContentView: View {
  @ObservedObject var model = WatchModel.shared

  var body: some View {
    GeometryReader { geo in
      let scale = min(1, geo.size.width / WatchTheme.baseWidth)
      Group {
        switch model.phase {
        case .idle: IdleView()
        case .running: RunningPager(scale: scale)
        case .paused: PausedView(scale: scale)
        case .ended:
          if let summary = model.summary {
            RunSummaryView(summary: summary, scale: scale)
          } else {
            EndedView()
          }
        }
      }
      .frame(width: geo.size.width, height: geo.size.height)
      .overlay {
        if model.phase == .running, let alert = model.splitAlert {
          SplitAlertView(alert: alert, scale: scale).transition(.opacity)
        } else if model.phase == .running, let bpm = model.heartAlert {
          HeartAlertView(bpm: bpm, scale: scale).transition(.opacity)
        }
      }
    }
    .background(Color.black)
  }
}

/// 러닝 전 기본 화면(W01). ▶를 누르면 3·2·1 카운트다운(W02) 뒤 워치에서 러닝을 시작해요.
/// 폰에서 시작하면 폰 러닝을 보여 줘요.
struct IdleView: View {
  @State private var locationDenied = false
  @State private var counting = false

  var body: some View {
    GeometryReader { geo in
      let scale = min(1, geo.size.width / WatchTheme.baseWidth)
      if counting {
        CountdownView(scale: scale) {
          counting = false
          if WatchModel.shared.startLocal() {
            WKInterfaceDevice.current().play(.start)
          } else {
            locationDenied = true
          }
        }
      } else {
        VStack(spacing: 0) {
          HStack(spacing: 4 * scale) {
            Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
              .font(.system(size: 11 * scale, weight: .semibold))
            Text("점프").font(WatchTheme.title(14 * scale))
            Spacer()
          }
          Spacer(minLength: 4 * scale)
          Button {
            guard WatchRecorder.shared.locationAllowed else {
              locationDenied = true
              return
            }
            WKInterfaceDevice.current().play(.click)
            counting = true
          } label: {
            Image(systemName: "play.fill")
              .font(.system(size: 30 * scale, weight: .semibold))
              .foregroundStyle(.white)
              .frame(width: 84 * scale, height: 84 * scale)
              .background(Circle().fill(WatchTheme.orange))
          }
          .buttonStyle(.plain)
          Text("러닝 시작")
            .font(WatchTheme.title(16 * scale))
            .padding(.top, 10 * scale)
          HStack(spacing: 6 * scale) {
            Chip(text: "자유 러닝", scale: scale)
            Chip(
              icon: "cellularbars",
              text: WatchRecorder.shared.locationAllowed ? "GPS" : "GPS 꺼짐", scale: scale)
          }
          .padding(.top, 8 * scale)
          Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .frame(width: geo.size.width, height: geo.size.height)
      }
    }
    // 달리기 시작 전에 건강 권한을 미리 물어 둬요(운동 중 상태와 심박에 필요).
    .task { _ = await WorkoutManager.shared.requestAuthorization() }
    .alert("위치 권한이 필요해요", isPresented: $locationDenied) {
      Button("확인", role: .cancel) {}
    } message: {
      Text("워치의 설정 > 개인정보 보호 > 위치 서비스에서 JUMP를 허용해 주세요.")
    }
  }
}

/// 회색 둥근 칩(예: 자유 러닝, GPS).
struct Chip: View {
  var icon: String?
  let text: String
  let scale: CGFloat

  var body: some View {
    HStack(spacing: 3 * scale) {
      if let icon {
        Image(systemName: icon).font(.system(size: 8 * scale, weight: .semibold))
      }
      Text(text).font(WatchTheme.label(10 * scale))
    }
    .foregroundStyle(WatchTheme.label)
    .padding(.horizontal, 8 * scale)
    .padding(.vertical, 4 * scale)
    .background(Capsule().fill(WatchTheme.button))
  }
}

/// 3·2·1 카운트다운(W02). 주황 링이 3초 동안 차요. 화면을 누르면 바로 시작해요.
struct CountdownView: View {
  let scale: CGFloat
  let onDone: () -> Void
  @State private var count = 3
  @State private var progress: CGFloat = 0
  @State private var done = false

  var body: some View {
    VStack(spacing: 10 * scale) {
      ZStack {
        Circle().stroke(Color(white: 0.2), lineWidth: 3 * scale)
        Circle()
          .trim(from: 0, to: progress)
          .stroke(WatchTheme.orange, style: .init(lineWidth: 3 * scale, lineCap: .round))
          .rotationEffect(.degrees(-90))
        Text("\(count)")
          .font(WatchTheme.number(84 * scale))
          .contentTransition(.numericText(countsDown: true))
      }
      .frame(width: 140 * scale, height: 140 * scale)
      Text("곧 시작해요")
        .font(WatchTheme.label(12 * scale))
        .foregroundStyle(WatchTheme.label)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .contentShape(Rectangle())
    .onTapGesture { finish() }
    .task {
      withAnimation(.linear(duration: 3)) { progress = 1 }
      for next in [2, 1] {
        try? await Task.sleep(for: .seconds(1))
        guard !Task.isCancelled, !done else { return }
        WKInterfaceDevice.current().play(.click)
        withAnimation { count = next }
      }
      try? await Task.sleep(for: .seconds(1))
      guard !Task.isCancelled else { return }
      finish()
    }
  }

  private func finish() {
    guard !done else { return }
    done = true
    onDone()
  }
}

/// 1km를 지날 때 잠깐 띄우는 구간 알림(W09). 손목을 톡톡 두드리고, 누르면 닫혀요.
struct SplitAlertView: View {
  @ObservedObject var model = WatchModel.shared
  let alert: SplitAlert
  let scale: CGFloat

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("구간 알림").font(WatchTheme.title(14 * scale)).foregroundStyle(WatchTheme.orange)
      Capsule().fill(WatchTheme.orange)
        .frame(width: 18 * scale, height: 2 * scale)
        .padding(.top, 8 * scale)
      NumberWithUnit(value: "\(alert.km)", unit: "km 통과", size: 26 * scale, unitSize: 13 * scale)
        .padding(.top, 6 * scale)
      HStack(alignment: .firstTextBaseline, spacing: 3) {
        Text(WatchFormat.pace(Double(alert.seconds)))
          .font(WatchTheme.number(56 * scale))
          .foregroundStyle(WatchTheme.orange)
        Text("/km").font(WatchTheme.label(13 * scale)).foregroundStyle(WatchTheme.label)
      }
      .lineLimit(1)
      .minimumScaleFactor(0.6)
      Text(alert.message).font(WatchTheme.title(13 * scale))
      Text(
        WatchFormat.clock(alert.elapsed)
          + (alert.heartRate.map { " · 심박 \($0)" } ?? "")
      )
      .font(WatchTheme.label(11 * scale))
      .foregroundStyle(WatchTheme.label)
      .padding(.top, 2 * scale)
      Spacer(minLength: 0)
      Text("톡톡 · 탭해서 닫기")
        .font(WatchTheme.label(10 * scale))
        .foregroundStyle(WatchTheme.label)
        .frame(maxWidth: .infinity)
    }
    .padding(.horizontal, 4)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Color.black)
    .contentShape(Rectangle())
    .onTapGesture { withAnimation { model.splitAlert = nil } }
  }
}

/// 심박이 5구간(최대 심박 90% 이상)에 들어오면 띄우는 심박 알림(W10). '확인'을 누르면 닫혀요.
struct HeartAlertView: View {
  @ObservedObject var model = WatchModel.shared
  let bpm: Int
  let scale: CGFloat

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("심박 알림").font(WatchTheme.title(14 * scale)).foregroundStyle(WatchTheme.orange)
      HStack(alignment: .center, spacing: 8 * scale) {
        Image(systemName: "heart.fill")
          .font(.system(size: 20 * scale))
          .foregroundStyle(WatchTheme.orange)
        HStack(alignment: .firstTextBaseline, spacing: 4) {
          Text("\(bpm)").font(WatchTheme.number(60 * scale))
          Text("bpm").font(WatchTheme.label(13 * scale)).foregroundStyle(WatchTheme.label)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
      }
      .padding(.top, 8 * scale)
      // 1~5구간 막대. 지금 구간(5)만 주황으로 조금 두껍게.
      HStack(alignment: .center, spacing: 3) {
        ForEach(0..<5, id: \.self) { i in
          RoundedRectangle(cornerRadius: 2)
            .fill(i == 4 ? WatchTheme.orange : Self.zoneColors[i])
            .frame(height: (i == 4 ? 7 : 5) * scale)
        }
      }
      .padding(.top, 10 * scale)
      Text("5구간 · 심박이 높아요")
        .font(WatchTheme.title(15 * scale))
        .padding(.top, 10 * scale)
      Text("잠시 속도를 늦춰 볼까요?")
        .font(WatchTheme.label(12 * scale))
        .foregroundStyle(WatchTheme.label)
        .padding(.top, 2 * scale)
      Spacer(minLength: 4 * scale)
      Button {
        withAnimation { model.heartAlert = nil }
      } label: {
        Text("확인")
          .font(WatchTheme.title(15 * scale))
          .foregroundStyle(.black)
          .frame(maxWidth: .infinity)
          .frame(height: 40 * scale)
          .background(Capsule().fill(Color.white))
      }
      .buttonStyle(.plain)
    }
    .padding(.horizontal, 4)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Color.black)
  }

  /// 시안 W10의 1~4구간 막대 색(어두운 회색에서 밝은 회색으로).
  private static let zoneColors: [Color] = [
    Color(red: 0.18, green: 0.21, blue: 0.24), Color(red: 0.24, green: 0.28, blue: 0.31),
    Color(red: 0.34, green: 0.38, blue: 0.42), Color(red: 0.49, green: 0.53, blue: 0.57),
  ]
}

/// 러닝이 끝나면 보여 주는 러닝 요약(W11). 위아래로 넘겨 보고 '완료'를 누르면 기본 화면으로 가요.
struct RunSummaryView: View {
  @ObservedObject var model = WatchModel.shared
  let summary: RunSummary
  let scale: CGFloat
  @State private var phoneHint = false

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 5 * scale) {
          Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 13 * scale))
          Text("러닝 완료").font(WatchTheme.title(14 * scale))
        }
        .foregroundStyle(WatchTheme.orange)
        Text(Self.dateLine(summary.start, summary.end))
          .font(WatchTheme.label(11 * scale))
          .foregroundStyle(WatchTheme.label)
          .padding(.top, 4 * scale)
        NumberWithUnit(
          value: WatchFormat.km(summary.meters), unit: "km", size: 46 * scale, unitSize: 13 * scale
        )
        .padding(.top, 6 * scale)
        if summary.route.count > 1 {
          RouteSketch(route: summary.route)
            .frame(height: 52 * scale)
            .padding(.vertical, 8 * scale)
        }
        Group {
          row("운동 시간", WatchFormat.clock(summary.seconds), nil)
          row("평균 페이스", WatchFormat.pace(summary.pace), "/km")
          row("평균 심박", summary.heartAverage.map(String.init) ?? "-", "bpm")
          row("최고 심박", summary.heartMax.map(String.init) ?? "-", "bpm")
          row("소모 칼로리", "\(Int(summary.calories.rounded()))", "kcal")
          row("즉석밥", String(format: "%.1f", summary.hetbahn), "개")
        }
        zones.padding(.top, 10 * scale)
        Button {
          model.closeSummary()
        } label: {
          Text("완료")
            .font(WatchTheme.title(15 * scale))
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity)
            .frame(height: 40 * scale)
            .background(Capsule().fill(Color.white))
        }
        .buttonStyle(.plain)
        .padding(.top, 14 * scale)
        Button {
          phoneHint = true
        } label: {
          Text("휴대폰에서 자세히 보기 ›")
            .font(WatchTheme.label(11 * scale))
            .foregroundStyle(WatchTheme.label)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .padding(.top, 10 * scale)
      }
      .padding(.horizontal, 4)
    }
    .background(Color.black)
    .alert("휴대폰에서 보기", isPresented: $phoneHint) {
      Button("확인", role: .cancel) {}
    } message: {
      Text(
        model.local
          ? "폰 근처에서 JUMP를 열면 기록이 저장되고, 기록 탭에서 자세히 볼 수 있어요."
          : "폰의 JUMP 러닝 결과 화면에서 자세히 볼 수 있어요.")
    }
  }

  private func row(_ title: String, _ value: String, _ unit: String?) -> some View {
    VStack(spacing: 0) {
      Rectangle().fill(WatchTheme.divider).frame(height: 1)
      HStack(alignment: .firstTextBaseline) {
        Text(title).font(WatchTheme.label(12 * scale)).foregroundStyle(WatchTheme.label)
        Spacer()
        Text(value).font(WatchTheme.number(20 * scale))
        if let unit {
          Text(unit).font(WatchTheme.label(10 * scale)).foregroundStyle(WatchTheme.label)
        }
      }
      .lineLimit(1)
      .minimumScaleFactor(0.7)
      .padding(.vertical, 8 * scale)
    }
  }

  /// 심박 구간 1~5에 머문 시간. 가장 오래 머문 구간만 주황.
  private var zones: some View {
    let longest = max(summary.zoneSeconds.max() ?? 0, 1)
    let main = summary.mainZone
    return VStack(alignment: .leading, spacing: 6 * scale) {
      Rectangle().fill(WatchTheme.divider).frame(height: 1)
      HStack {
        Text("심박 구간").font(WatchTheme.label(12 * scale)).foregroundStyle(WatchTheme.label)
        Spacer()
        if let main {
          Text("\(main.number)구간 \(main.percent)%")
            .font(WatchTheme.title(12 * scale))
            .foregroundStyle(WatchTheme.orange)
        }
      }
      .padding(.top, 6 * scale)
      ForEach(0..<5, id: \.self) { i in
        let isMain = main?.number == i + 1
        HStack(spacing: 8 * scale) {
          Text("\(i + 1)")
            .font(isMain ? WatchTheme.title(11 * scale) : WatchTheme.label(11 * scale))
            .foregroundStyle(isMain ? .white : WatchTheme.label)
            .frame(width: 10 * scale, alignment: .leading)
          GeometryReader { geo in
            ZStack(alignment: .leading) {
              Capsule().fill(Color(white: 0.17))
              Capsule()
                .fill(isMain ? WatchTheme.orange : Color(white: 0.45))
                .frame(width: geo.size.width * summary.zoneSeconds[i] / longest)
            }
          }
          .frame(height: (isMain ? 5 : 4) * scale)
          Text(WatchFormat.clock(summary.zoneSeconds[i]))
            .font(isMain ? WatchTheme.title(11 * scale) : WatchTheme.label(11 * scale))
            .foregroundStyle(isMain ? .white : WatchTheme.label)
            .frame(width: 34 * scale, alignment: .trailing)
        }
      }
    }
  }

  /// "9월 28일 · 오후 7:42 ~ 8:16"
  static func dateLine(_ start: Date, _ end: Date) -> String {
    let day = DateFormatter(), time = DateFormatter(), short = DateFormatter()
    for f in [day, time, short] { f.locale = Locale(identifier: "ko_KR") }
    day.dateFormat = "M월 d일"
    time.dateFormat = "a h:mm"
    short.dateFormat = "h:mm"
    return "\(day.string(from: start)) · \(time.string(from: start)) ~ \(short.string(from: end))"
  }
}

/// 요약에 그리는 지나온 길. 시작은 흰 점, 끝은 빈 원.
struct RouteSketch: View {
  let route: [CLLocationCoordinate2D]

  var body: some View {
    GeometryReader { geo in
      let pts = Self.fit(route, in: geo.size.insetBy(6))
      ZStack {
        Path { p in
          p.move(to: pts[0])
          for q in pts.dropFirst() { p.addLine(to: q) }
        }
        .offset(x: 6, y: 6)
        .stroke(WatchTheme.orange, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        Circle().fill(Color.white).frame(width: 8, height: 8)
          .position(x: pts[0].x + 6, y: pts[0].y + 6)
        Circle().stroke(Color.white, lineWidth: 2).frame(width: 9, height: 9)
          .position(x: pts[pts.count - 1].x + 6, y: pts[pts.count - 1].y + 6)
      }
    }
  }

  /// 위경도를 가로세로 비율을 지키며 [size] 안에 맞춰요.
  static func fit(_ route: [CLLocationCoordinate2D], in size: CGSize) -> [CGPoint] {
    let k = cos(route[0].latitude * .pi / 180)
    let xs = route.map { $0.longitude * k }, ys = route.map { -$0.latitude }
    let minX = xs.min()!, maxX = xs.max()!, minY = ys.min()!, maxY = ys.max()!
    let w = max(maxX - minX, 1e-9), h = max(maxY - minY, 1e-9)
    let s = min(size.width / w, size.height / h)
    let dx = (size.width - w * s) / 2, dy = (size.height - h * s) / 2
    return zip(xs, ys).map { CGPoint(x: ($0 - minX) * s + dx, y: ($1 - minY) * s + dy) }
  }
}

private extension CGSize {
  func insetBy(_ d: CGFloat) -> CGSize { CGSize(width: max(1, width - 2 * d), height: max(1, height - 2 * d)) }
}

/// 러닝을 저장한 직후 잠깐 보여 줘요.
struct EndedView: View {
  @ObservedObject var model = WatchModel.shared

  var body: some View {
    VStack(spacing: 8) {
      Image(systemName: "checkmark.circle.fill")
        .font(.system(size: 34))
        .foregroundStyle(WatchTheme.orange)
      Text("수고했어요")
        .font(WatchTheme.title(18))
      Text(model.local ? "폰과 연결되면\n폰에 기록이 저장돼요" : "기록은 폰에서 볼 수 있어요")
        .multilineTextAlignment(.center)
        .font(WatchTheme.label(12))
        .foregroundStyle(WatchTheme.label)
    }
  }
}

#Preview {
  ContentView()
}

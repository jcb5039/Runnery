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
        case .ended: EndedView()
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

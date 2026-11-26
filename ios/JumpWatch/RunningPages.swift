import MapKit
import SwiftUI
import WatchKit

/// 달리는 중: 기본 화면에서 오른쪽으로 밀면 조작, 위아래로 넘기면 기본 → 심박 → 페이스 → 지도.
struct RunningPager: View {
  @ObservedObject var model = WatchModel.shared
  let scale: CGFloat
  @State private var tab = 1

  var body: some View {
    if model.locked {
      // 잠겨 있으면 조작 화면 없이 기록만. 위아래 넘기기는 그대로 돼요.
      MetricsPager(scale: scale).lockedOverlay(scale: scale)
    } else {
      TabView(selection: $tab) {
        ControlsPage(scale: scale) {
          // 기록 화면으로 넘기면서 잠가요. 잠겨 있는 동안 기록을 볼 수 있게요.
          withAnimation { model.locked = true }
          tab = 1
        }
        .tag(0)
        MetricsPager(scale: scale).tag(1)
      }
      .tabViewStyle(.page(indexDisplayMode: .never))
    }
  }
}

/// 기본 → 심박 → 페이스 → 지도(위아래로 넘기기, 디지털 크라운).
struct MetricsPager: View {
  let scale: CGFloat

  var body: some View {
    TabView {
      BasicPage(scale: scale)
      HeartPage(scale: scale)
      PacePage(scale: scale)
      MapPage(scale: scale)
    }
    .tabViewStyle(.verticalPage)
  }
}

// MARK: 화면 잠금

extension View {
  /// 잠겨 있을 때: 위에 자물쇠를 띄우고, 짧게 누르면 안내, 1초 길게 누르면 풀려요.
  func lockedOverlay(scale: CGFloat) -> some View {
    modifier(LockedOverlay(scale: scale))
  }
}

struct LockedOverlay: ViewModifier {
  @ObservedObject var model = WatchModel.shared
  let scale: CGFloat
  @State private var pressing = false
  @State private var hint = false
  @State private var hintTask: Task<Void, Never>?

  static let holdSeconds = 1.0

  func body(content: Content) -> some View {
    content
      .overlay(alignment: .top) {
        ZStack {
          Circle().fill(Color.black.opacity(0.75))
          Circle()
            .trim(from: 0, to: pressing ? 1 : 0)
            .stroke(WatchTheme.orange, style: .init(lineWidth: 2.5 * scale, lineCap: .round))
            .rotationEffect(.degrees(-90))
            .animation(
              pressing ? .linear(duration: Self.holdSeconds) : .easeOut(duration: 0.15),
              value: pressing)
          Image(systemName: "lock.fill")
            .font(.system(size: 11 * scale, weight: .semibold))
            .foregroundStyle(.white)
        }
        .frame(width: 26 * scale, height: 26 * scale)
        .allowsHitTesting(false)
      }
      .overlay {
        if hint {
          Text("길게 눌러 잠금 풀기")
            .font(WatchTheme.label(13 * scale))
            .padding(.horizontal, 12 * scale)
            .padding(.vertical, 8 * scale)
            .background(Capsule().fill(Color.black.opacity(0.85)))
            .transition(.opacity)
            .allowsHitTesting(false)
        }
      }
      .onTapGesture { showHint() }
      .onLongPressGesture(minimumDuration: Self.holdSeconds) {
        WKInterfaceDevice.current().play(.click)
        withAnimation { model.locked = false }
      } onPressingChanged: { pressing = $0 }
  }

  private func showHint() {
    WKInterfaceDevice.current().play(.failure)
    withAnimation { hint = true }
    hintTask?.cancel()
    hintTask = Task { @MainActor in
      try? await Task.sleep(for: .seconds(1.5))
      guard !Task.isCancelled else { return }
      withAnimation { hint = false }
    }
  }
}

// MARK: 1 · 기본

/// 거리 · 시간 · 페이스 · 심박을 한 화면에.
struct BasicPage: View {
  @ObservedObject var model = WatchModel.shared
  let scale: CGFloat

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      StatusTitle(text: "러닝", scale: scale)
      TimelineView(.periodic(from: .now, by: 1)) { context in
        Text(WatchFormat.clock(model.elapsed(at: context.date)))
          .font(WatchTheme.number(28 * scale))
      }
      NumberWithUnit(
        value: WatchFormat.km(model.meters), unit: "km", size: 64 * scale, unitSize: 14 * scale)
      Rectangle().fill(WatchTheme.divider).frame(height: 1).padding(.vertical, 6 * scale)
      HStack(alignment: .top, spacing: 0) {
        VStack(alignment: .leading, spacing: 2) {
          Label12(text: "페이스", scale: scale)
          NumberWithUnit(
            value: WatchFormat.pace(model.pace), unit: "/km", size: 26 * scale,
            unitSize: 11 * scale)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        Rectangle().fill(WatchTheme.divider).frame(width: 1, height: 40 * scale)
          .padding(.trailing, 10 * scale)
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 3) {
            Image(systemName: "heart.fill")
              .font(.system(size: 10 * scale))
              .foregroundStyle(WatchTheme.label)
            Label12(text: "심박", scale: scale)
          }
          NumberWithUnit(
            value: model.heartRate.map(String.init) ?? "--", unit: "bpm", size: 26 * scale,
            unitSize: 11 * scale)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      if let zone = model.heartZone {
        ZoneBar(zone: zone, marker: false, scale: scale).padding(.top, 6 * scale)
        HStack {
          Text("\(zone.number)구간 \(zone.name)").font(WatchTheme.label(11 * scale))
          Spacer()
          Text(zone.mood).font(WatchTheme.label(11 * scale)).foregroundStyle(WatchTheme.label)
        }
        .padding(.top, 3 * scale)
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 4)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
}

// MARK: 2 · 심박

/// 지금 심박, 심박 구간, 최근 심박 그래프, 평균 · 최고.
struct HeartPage: View {
  @ObservedObject var model = WatchModel.shared
  let scale: CGFloat

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("심박").font(WatchTheme.title(14 * scale)).foregroundStyle(WatchTheme.orange)
      HStack(alignment: .firstTextBaseline, spacing: 4 * scale) {
        Image(systemName: "heart.fill")
          .font(.system(size: 20 * scale))
          .foregroundStyle(WatchTheme.orange)
        NumberWithUnit(
          value: model.heartRate.map(String.init) ?? "--", unit: "bpm", size: 56 * scale,
          unitSize: 13 * scale)
      }
      if let zone = model.heartZone {
        HStack {
          Text("\(zone.number)구간 · \(zone.name)").font(WatchTheme.title(12 * scale))
          Spacer()
          Text("\(zone.lower)–\(zone.upper)")
            .font(WatchTheme.label(10 * scale))
            .foregroundStyle(WatchTheme.label)
        }
        ZoneBar(zone: zone, marker: true, scale: scale).padding(.top, 4 * scale)
        HeartGraph(values: model.heartHistory)
          .frame(height: 30 * scale)
          .padding(.top, 8 * scale)
        Text(zone.message).font(WatchTheme.label(11 * scale)).padding(.top, 4 * scale)
        if let average = model.heartAverage, let top = model.heartMax {
          Text("평균 \(average) · 최고 \(top) bpm")
            .font(WatchTheme.label(10 * scale))
            .foregroundStyle(WatchTheme.label)
        }
      } else {
        Text("심박을 재고 있어요")
          .font(WatchTheme.label(12 * scale))
          .foregroundStyle(WatchTheme.label)
          .padding(.top, 6 * scale)
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 4)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
}

/// 심박 5구간 막대. 지금 구간은 주황, [marker]면 아래에 지금 심박 위치를 ▲로 표시해요.
struct ZoneBar: View {
  let zone: HeartZone
  let marker: Bool
  let scale: CGFloat

  var body: some View {
    VStack(spacing: 2 * scale) {
      HStack(spacing: 3 * scale) {
        ForEach(1...5, id: \.self) { n in
          Capsule()
            .fill(n == zone.number ? WatchTheme.orange : Color(white: 0.3))
            .frame(height: 3 * scale)
        }
      }
      if marker {
        GeometryReader { geo in
          Image(systemName: "triangle.fill")
            .font(.system(size: 6 * scale))
            .foregroundStyle(.white)
            .position(x: geo.size.width * zone.position, y: 3 * scale)
        }
        .frame(height: 6 * scale)
      }
    }
  }
}

/// 최근 심박 선 그래프. 마지막 점은 주황.
struct HeartGraph: View {
  let values: [Int]

  var body: some View {
    GeometryReader { geo in
      if values.count > 1 {
        let low = Double(values.min()! - 5)
        let high = Double(values.max()! + 5)
        let point = { (i: Int) -> CGPoint in
          CGPoint(
            x: geo.size.width * CGFloat(i) / CGFloat(values.count - 1),
            y: geo.size.height * (1 - CGFloat((Double(values[i]) - low) / (high - low))))
        }
        Path { path in
          path.move(to: point(0))
          for i in 1..<values.count { path.addLine(to: point(i)) }
        }
        .stroke(Color(white: 0.75), style: .init(lineWidth: 1.2, lineJoin: .round))
        Circle()
          .fill(WatchTheme.orange)
          .frame(width: 5, height: 5)
          .position(point(values.count - 1))
      }
    }
  }
}

// MARK: 3 · 페이스

/// 지금 · 평균 페이스, 속도, 1km 구간.
struct PacePage: View {
  @ObservedObject var model = WatchModel.shared
  let scale: CGFloat

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("페이스").font(WatchTheme.title(14 * scale)).foregroundStyle(WatchTheme.orange)
      HStack {
        Label12(text: "지금 페이스", scale: scale)
        Spacer()
        Label12(text: "케이던스 \(model.cadence.map(String.init) ?? "--")", scale: scale)
      }
      .padding(.top, 4 * scale)
      NumberWithUnit(
        value: WatchFormat.pace(model.pace), unit: "/km", size: 56 * scale, unitSize: 14 * scale)
      Rectangle().fill(WatchTheme.divider).frame(height: 1).padding(.vertical, 5 * scale)
      HStack(alignment: .top, spacing: 0) {
        VStack(alignment: .leading, spacing: 1) {
          Label12(text: "평균 페이스", scale: scale)
          NumberWithUnit(
            value: WatchFormat.pace(model.averagePace), unit: "/km", size: 22 * scale,
            unitSize: 11 * scale)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        VStack(alignment: .leading, spacing: 1) {
          Label12(text: "속도", scale: scale)
          NumberWithUnit(
            value: String(format: "%.1f", model.speedKmh), unit: "km/h", size: 22 * scale,
            unitSize: 11 * scale)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      SplitBars(splits: model.splits, scale: scale).padding(.top, 6 * scale)
    }
    .padding(.horizontal, 4)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
}

/// 최근 5개 1km 구간. 빠를수록 높고, 마지막 구간은 주황.
struct SplitBars: View {
  let splits: [Int]
  let scale: CGFloat

  var body: some View {
    let recent = Array(splits.enumerated().suffix(5))
    VStack(alignment: .leading, spacing: 4 * scale) {
      HStack {
        Label12(text: "1 km 구간", scale: scale)
        Spacer()
        if let last = recent.last {
          Text("\(last.offset + 1) km \(WatchFormat.pace(Double(last.element)))")
            .font(WatchTheme.label(12 * scale))
            .foregroundStyle(WatchTheme.orange)
        }
      }
      if recent.isEmpty {
        Text("1km를 달리면 구간이 보여요")
          .font(WatchTheme.label(11 * scale))
          .foregroundStyle(WatchTheme.label)
      } else {
        let fastest = Double(recent.map(\.element).min() ?? 1)
        let slowest = Double(recent.map(\.element).max() ?? 1)
        HStack(alignment: .bottom, spacing: 6 * scale) {
          ForEach(recent, id: \.offset) { item in
            let isLast = item.offset == recent.last?.offset
            VStack(spacing: 2) {
              RoundedRectangle(cornerRadius: 3 * scale)
                .fill(isLast ? WatchTheme.orange : Color(white: 0.3))
                // 가장 빠른 구간이 가장 높고 가장 느린 구간은 40%. 차이가 잘 보이게 이 사이로 늘려요.
                .frame(
                  height: 36 * scale
                    * (slowest > fastest
                      ? 0.4 + 0.6 * (slowest - Double(item.element)) / (slowest - fastest) : 1))
              Text("\(item.offset + 1)")
                .font(WatchTheme.label(10 * scale))
                .foregroundStyle(WatchTheme.label)
            }
            .frame(maxWidth: .infinity)
          }
        }
      }
    }
  }
}

// MARK: 4 · 지도

/// 지금까지 달린 길과 현재 위치.
struct MapPage: View {
  @ObservedObject var model = WatchModel.shared
  let scale: CGFloat

  var body: some View {
    ZStack {
      Map(position: .constant(camera), interactionModes: []) {
        if model.route.count > 1 {
          MapPolyline(coordinates: model.route)
            .stroke(WatchTheme.orange, style: .init(lineWidth: 5, lineCap: .round, lineJoin: .round))
        }
        if let here = model.route.last {
          Annotation("", coordinate: here) {
            Circle()
              .fill(WatchTheme.orange)
              .frame(width: 14, height: 14)
              .overlay(Circle().stroke(.white, lineWidth: 3))
          }
        }
      }
      .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
      .environment(\.colorScheme, .dark)
      .ignoresSafeArea()

      VStack {
        HStack {
          Text("지도").font(WatchTheme.title(14 * scale)).foregroundStyle(WatchTheme.orange)
          Spacer()
        }
        Spacer()
        HStack(spacing: 8 * scale) {
          NumberWithUnit(
            value: WatchFormat.km(model.meters), unit: "km", size: 18 * scale, unitSize: 11 * scale)
          Rectangle().fill(WatchTheme.divider).frame(width: 1, height: 14 * scale)
          NumberWithUnit(
            value: WatchFormat.pace(model.pace), unit: "/km", size: 18 * scale,
            unitSize: 11 * scale)
        }
        .padding(.horizontal, 12 * scale)
        .padding(.vertical, 6 * scale)
        .background(Capsule().fill(Color.black.opacity(0.8)))
      }
      .padding(.horizontal, 4)
    }
  }

  /// 현재 위치를 가운데에 두고 약 400m 범위를 보여 줘요.
  private var camera: MapCameraPosition {
    guard let here = model.route.last else { return .automatic }
    return .camera(MapCamera(centerCoordinate: here, distance: 800))
  }
}

// MARK: 조작

/// 종료 · 일시정지 · 화면 잠금 · 음성 안내.
struct ControlsPage: View {
  @ObservedObject var model = WatchModel.shared
  let scale: CGFloat
  /// 화면 잠금. 기록 화면으로 넘긴 뒤 잠가요.
  let onLock: () -> Void
  @State private var confirmEnd = false

  var body: some View {
    VStack(alignment: .leading, spacing: 8 * scale) {
      Text("조작").font(WatchTheme.title(14 * scale))
      Grid(horizontalSpacing: 14 * scale, verticalSpacing: 8 * scale) {
        GridRow {
          ControlButton(
            icon: "stop.fill", title: "종료", fill: WatchTheme.button, iconColor: .white,
            scale: scale
          ) { confirmEnd = true }
          ControlButton(
            icon: "pause.fill", title: "일시정지", fill: .white, iconColor: .black, scale: scale
          ) { model.send("pause") }
        }
        GridRow {
          ControlButton(
            icon: "lock.fill", title: "화면 잠금", fill: WatchTheme.button, iconColor: .white,
            scale: scale
          ) { onLock() }
          // 음성 안내는 폰이 해요. 워치에서 시작한 러닝에는 없어요.
          if model.local {
            Color.clear.frame(width: 52 * scale, height: 52 * scale)
          } else {
            ControlButton(
              icon: model.voice ? "speaker.wave.2.fill" : "speaker.slash.fill",
              title: model.voice ? "음성 안내" : "음성 꺼짐", fill: WatchTheme.button,
              iconColor: .white, scale: scale
            ) { model.send("voice") }
          }
        }
      }
      .frame(maxWidth: .infinity)
    }
    .padding(.horizontal, 4)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .confirmationDialog("러닝을 끝낼까요?", isPresented: $confirmEnd) {
      Button("끝내기", role: .destructive) { model.send("end") }
      Button("계속 달리기", role: .cancel) {}
    } message: {
      Text(model.local ? "기록은 폰으로 보내 저장해요" : "저장은 폰에서 해요")
    }
  }
}

// MARK: 일시정지

/// 일시정지 중: 시간 · 거리와 종료 · 다시 시작.
struct PausedView: View {
  @ObservedObject var model = WatchModel.shared
  let scale: CGFloat
  @State private var confirmEnd = false

  var body: some View {
    VStack(alignment: .center, spacing: 0) {
      HStack(spacing: 4) {
        Image(systemName: "pause.fill").font(.system(size: 10 * scale))
        Text(model.autoPaused ? "자동 일시정지" : "일시정지").font(WatchTheme.title(14 * scale))
        Spacer()
      }
      .foregroundStyle(WatchTheme.label)
      Text(WatchFormat.clock(model.elapsed(at: Date())))
        .font(WatchTheme.number(48 * scale))
        .padding(.top, 4 * scale)
      HStack(spacing: 8 * scale) {
        NumberWithUnit(
          value: WatchFormat.km(model.meters), unit: "km", size: 20 * scale, unitSize: 11 * scale)
        if let heart = model.heartRate {
          HStack(spacing: 3 * scale) {
            Image(systemName: "heart.fill")
              .font(.system(size: 9 * scale))
              .foregroundStyle(WatchTheme.label)
            Text("\(heart)").font(WatchTheme.number(20 * scale))
          }
        }
      }
      Spacer(minLength: 4)
      if model.locked {
        Text("길게 눌러 잠금 풀기")
          .font(WatchTheme.label(12 * scale))
          .foregroundStyle(WatchTheme.label)
          .frame(maxWidth: .infinity)
          .padding(.bottom, 8 * scale)
      } else if model.ending {
        Text("폰에서 저장을 마쳐 주세요")
          .font(WatchTheme.label(13 * scale))
          .foregroundStyle(.white)
          .frame(maxWidth: .infinity)
          .padding(.bottom, 8 * scale)
      } else {
        HStack {
          ControlButton(
            icon: "stop.fill", title: "종료", fill: WatchTheme.button, iconColor: .white,
            scale: scale
          ) { confirmEnd = true }
          Spacer()
          ControlButton(
            icon: "play.fill", title: "다시 시작", fill: WatchTheme.orange, iconColor: .black,
            scale: scale
          ) { model.send("resume") }
        }
        .padding(.horizontal, 10 * scale)
      }
    }
    .padding(.horizontal, 4)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .modifier(LockIfNeeded(scale: scale))
    .confirmationDialog("러닝을 끝낼까요?", isPresented: $confirmEnd) {
      Button("끝내기", role: .destructive) { model.send("end") }
      Button("취소", role: .cancel) {}
    } message: {
      Text(model.local ? "기록은 폰으로 보내 저장해요" : "저장은 폰에서 해요")
    }
  }
}

/// 잠겨 있을 때만 잠금 표시를 붙여요.
struct LockIfNeeded: ViewModifier {
  @ObservedObject var model = WatchModel.shared
  let scale: CGFloat

  func body(content: Content) -> some View {
    if model.locked { content.lockedOverlay(scale: scale) } else { content }
  }
}

// MARK: 공통

/// 주황 점 + 상태 제목(예: ● 러닝).
struct StatusTitle: View {
  let text: String
  let scale: CGFloat

  var body: some View {
    HStack(spacing: 5 * scale) {
      Circle().fill(WatchTheme.orange).frame(width: 7 * scale, height: 7 * scale)
      Text(text).font(WatchTheme.title(14 * scale)).foregroundStyle(WatchTheme.orange)
    }
  }
}

/// 회색 라벨(Pretendard SemiBold 12).
struct Label12: View {
  let text: String
  let scale: CGFloat

  var body: some View {
    Text(text).font(WatchTheme.label(12 * scale)).foregroundStyle(WatchTheme.label)
  }
}

/// 큰 숫자 + 회색 단위(예: 5.24 km).
struct NumberWithUnit: View {
  let value: String
  let unit: String
  let size: CGFloat
  let unitSize: CGFloat

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 3) {
      Text(value).font(WatchTheme.number(size)).foregroundStyle(.white)
      Text(unit).font(WatchTheme.label(unitSize)).foregroundStyle(WatchTheme.label)
    }
    .lineLimit(1)
    .minimumScaleFactor(0.6)
  }
}

/// 둥근 조작 버튼 + 아래 이름.
struct ControlButton: View {
  let icon: String
  let title: String
  let fill: Color
  let iconColor: Color
  let scale: CGFloat
  let action: () -> Void

  var body: some View {
    VStack(spacing: 4 * scale) {
      Button(action: action) {
        Image(systemName: icon)
          .font(.system(size: 20 * scale, weight: .semibold))
          .foregroundStyle(iconColor)
          .frame(width: 52 * scale, height: 52 * scale)
          .background(Circle().fill(fill))
      }
      .buttonStyle(.plain)
      Text(title).font(WatchTheme.label(11 * scale)).foregroundStyle(WatchTheme.label)
    }
  }
}

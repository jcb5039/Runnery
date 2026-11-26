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
    }
    .background(Color.black)
  }
}

/// 러닝 전 기본 화면. 워치에서 바로 시작하거나, 폰에서 시작하면 폰 러닝을 보여 줘요.
struct IdleView: View {
  @State private var locationDenied = false

  var body: some View {
    VStack(spacing: 6) {
      Text("점프")
        .font(WatchTheme.title(18))
      Button {
        if WatchModel.shared.startLocal() {
          WKInterfaceDevice.current().play(.start)
        } else {
          locationDenied = true
        }
      } label: {
        Image(systemName: "play.fill")
          .font(.system(size: 26, weight: .semibold))
          .foregroundStyle(.black)
          .frame(width: 64, height: 64)
          .background(Circle().fill(WatchTheme.orange))
      }
      .buttonStyle(.plain)
      Text("눌러서 러닝 시작")
        .font(WatchTheme.label(13))
        .foregroundStyle(.white)
      Text("폰에서 시작해도 돼요")
        .font(WatchTheme.label(11))
        .foregroundStyle(WatchTheme.label)
    }
    .padding()
    // 달리기 시작 전에 건강 권한을 미리 물어 둬요(운동 중 상태에 필요).
    .task { _ = await WorkoutManager.shared.requestAuthorization() }
    .alert("위치 권한이 필요해요", isPresented: $locationDenied) {
      Button("확인", role: .cancel) {}
    } message: {
      Text("워치의 설정 > 개인정보 보호 > 위치 서비스에서 JUMP를 허용해 주세요.")
    }
  }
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

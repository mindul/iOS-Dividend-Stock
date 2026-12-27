import SwiftUI

/// 앱을 새로 켰을 때 본 화면 위에 잠깐 덮는 환영 화면. 누르면 바로 넘어간다.
struct WelcomeView: View {
    let duration: Double
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var puppyShown = false
    @State private var textShown = false

    /// 강아지 그림의 배경색. 그림의 경계가 보이지 않도록 똑같이 맞춘다.
    private static let mint = Color(red: 190 / 255, green: 232 / 255, blue: 211 / 255)
    private static let hill = Color(red: 0.09, green: 0.44, blue: 0.31)

    var body: some View {
        GeometryReader { screen in
            let hillHeight = screen.size.height * 0.42
            let puppySize = min(screen.size.width * 0.72, screen.size.height * 0.4)
            ZStack(alignment: .bottom) {
                Self.mint
                // 그림 아래쪽은 몸이 잘려 있어 언덕 뒤에 숨긴다.
                Image(.puppy).resizable().scaledToFit().frame(width: puppySize)
                    .offset(y: puppyShown || reduceMotion ? 0 : puppySize)
                    .opacity(puppyShown || !reduceMotion ? 1 : 0)
                    .padding(.bottom, hillHeight - puppySize * 0.08)
                Ellipse().fill(Self.hill)
                    .frame(width: screen.size.width * 2.4, height: hillHeight * 2)
                    .offset(y: hillHeight)
                VStack(spacing: 10) {
                    Text("배당강아지").font(.system(.largeTitle, design: .rounded, weight: .heavy))
                    Text("오늘도 배당이 차곡차곡").font(.system(.title3, design: .rounded, weight: .medium))
                }
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .padding(.horizontal, 24)
                .frame(width: screen.size.width, height: hillHeight * 0.9)
                .opacity(textShown ? 1 : 0)
                .offset(y: textShown || reduceMotion ? 0 : 24)
            }
            .frame(width: screen.size.width, height: screen.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        // 한 덩어리로 사라지게 해 강아지 그림의 네모난 경계가 비치지 않게 한다.
        .compositingGroup()
        .contentShape(.rect)
        .onTapGesture(perform: onFinish)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("배당강아지, 오늘도 배당이 차곡차곡")
        .accessibilityIdentifier("welcome")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, onFinish)
        .task {
            withAnimation(reduceMotion ? .easeOut(duration: 0.3) : .spring(duration: 0.6, bounce: 0.4)) { puppyShown = true }
            withAnimation(.easeOut(duration: 0.4).delay(0.35)) { textShown = true }
            do { try await Task.sleep(for: .seconds(duration)) } catch { return }
            onFinish()
        }
    }

    /// 0이면 보여 주지 않는다. 예시 데이터로 실행하는 테스트는 `-welcome 초`로 정한다.
    static var launchDuration: Double {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demo") { return UserDefaults.standard.double(forKey: "welcome") }
        #endif
        return 2
    }
}

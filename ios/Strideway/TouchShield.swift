import SwiftUI

struct TouchShield: View {
    let unlock: () -> Void
    @GestureState private var holding = false
    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.08).ignoresSafeArea().contentShape(Rectangle())
            VStack(spacing: 8) {
                Label("Sentuhan terkunci", systemImage: "lock.fill").font(.headline)
                Text("Tahan 2 detik untuk membuka").font(.subheadline)
            }
            .frame(maxWidth: .infinity, minHeight: 68)
            .background(holding ? Color.signal : Color.panel, in: RoundedRectangle(cornerRadius: 14))
            .padding()
            .gesture(LongPressGesture(minimumDuration: 2, maximumDistance: 35)
                .updating($holding) { current, state, _ in state = current }
                .onEnded { _ in unlock() })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Buka kunci sentuhan")
            .accessibilityHint("Ketuk dua kali dengan VoiceOver untuk membuka.")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { unlock() }
        }
    }
}

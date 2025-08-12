import SwiftUI
import SpriteKit

struct ContentView: View {
    @State private var showWelcome = true
    @State private var scene = GameScene()   // keep one scene instance

    var body: some View {
        SpriteView(scene: scene)
            .ignoresSafeArea()
            .onAppear {
                scene.size = UIScreen.main.bounds.size
                scene.scaleMode = .resizeFill
            }
            // New iOS 17+ signature (no deprecation warning)
            .onChange(of: showWelcome, initial: true) { _, newValue in
                scene.isPaused = newValue
            }
            .sheet(isPresented: $showWelcome) {
                WelcomeSheet { showWelcome = false }
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.visible)
                    .interactiveDismissDisabled()
            }
    }
}

private struct WelcomeSheet: View {
    let onDismiss: () -> Void
    var body: some View {
        VStack(spacing: 16) {
            Text("Welcome to the Game").font(.title.bold())
            Text("Tilt to roll. Collect +1, +2, +5. Level up every 50 points.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)

            Button(action: onDismiss) {
                Text("Let’s play")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(12)
            }
            .padding(.top, 8)
        }
        .padding()
    }
}

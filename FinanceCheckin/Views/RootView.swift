import SwiftUI
import FinanceCore

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.isUnlocked {
                MainView()
                    .transition(.opacity)
            } else {
                LockScreen()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: model.isUnlocked)
        .privateWindow(model.isUnlocked ? model.portfolio.settings.hideFromScreenCapture : true)
        .alert("Something went wrong", isPresented: Binding(get: { model.errorMessage != nil && model.isUnlocked }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

struct LockScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            Theme.heroGradient.ignoresSafeArea()
            VStack(spacing: 22) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 64, weight: .semibold))
                    .foregroundStyle(.white)
                    .symbolEffect(.pulse, isActive: model.lockState == .unlocking)
                VStack(spacing: 6) {
                    Text("Finance Checkin").font(.largeTitle.weight(.bold)).foregroundStyle(.white)
                    Text("Your data is encrypted on this Mac and never leaves it.")
                        .foregroundStyle(.white.opacity(0.8))
                }
                Button {
                    Task { await model.unlock() }
                } label: {
                    Label("Unlock with Touch ID or Password", systemImage: "touchid")
                        .font(.headline)
                        .padding(.horizontal, 18).padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .tint(.white.opacity(0.25))
                .keyboardShortcut(.defaultAction)
                .disabled(model.lockState == .unlocking)

                if let error = model.errorMessage {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(.white)
                        .padding(10)
                        .background(.red.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
                        .frame(maxWidth: 460)
                }
                HStack(spacing: 18) {
                    Label("AES-256 encrypted", systemImage: "lock.fill")
                    Label("No network access", systemImage: "wifi.slash")
                    Label("Key in Keychain", systemImage: "key.fill")
                }
                .font(.caption)
                .foregroundStyle(.white.opacity(0.75))
                .padding(.top, 8)
            }
            .padding(40)
        }
        .task {
            // Prompt once at launch; after an auto-lock, wait for the user to click.
            guard !model.didPromptAtLaunch else { return }
            model.didPromptAtLaunch = true
            await model.unlock()
        }
    }
}

import AppKit
import SwiftUI

/// The settings pane: where wallpapers come from, the Unsplash key, and open-at-login.
struct SettingsView: View {
    enum KeyStatus: Equatable {
        case untouched
        case checking
        case accepted
        case removed
        case rejected(String)
    }

    @Environment(BrowserModel.self) private var model
    @State private var keyDraft = ""
    @State private var keyStatus: KeyStatus = .untouched
    @State private var loginProblem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            sourceSection
            keySection
            Divider()
            loginSection
            Divider()
            footer
        }
        .padding(12)
        .onAppear { keyDraft = model.settings.unsplashAccessKey }
    }

    // MARK: - Source

    private var sourceSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Wallpapers from")
                .font(.subheadline.weight(.semibold))
            Picker("Wallpapers from", selection: sourceSelection) {
                ForEach(SourceKind.allCases) { source in
                    Text(source.displayName).tag(source)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(!model.settings.hasUnsplashKey)

            Text(model.settings.hasUnsplashKey
                 ? "Wallhaven has photos and digital art. Unsplash has photos only."
                 : "Wallhaven works right away. To also use Unsplash, add a key below.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var sourceSelection: Binding<SourceKind> {
        Binding(
            get: { model.settings.source },
            set: { chosen in Task { await model.select(source: chosen) } }
        )
    }

    // MARK: - Unsplash key

    private var keySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Unsplash access key")
                .font(.subheadline.weight(.semibold))
            HStack(spacing: 8) {
                SecureField("Paste your access key", text: $keyDraft)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(saveKey)
                Button("Save", action: saveKey)
                    .disabled(keyStatus == .checking || keyDraft == model.settings.unsplashAccessKey)
            }
            keyStatusLine
            Link("Get a free key at unsplash.com/developers", destination: URL(string: "https://unsplash.com/developers")!)
                .font(.caption)
        }
    }

    @ViewBuilder
    private var keyStatusLine: some View {
        switch keyStatus {
        case .untouched:
            EmptyView()
        case .checking:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Checking the key with Unsplash…")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        case .accepted:
            Label("Key works. Unsplash is ready to use.", systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
        case .removed:
            Label("Key removed.", systemImage: "checkmark.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .rejected(let reason):
            NoticeLine(notice: .error(reason))
        }
    }

    private func saveKey() {
        guard keyStatus != .checking else { return }
        let typed = keyDraft
        keyStatus = .checking
        Task {
            if let problem = await model.saveUnsplashKey(typed) {
                keyStatus = .rejected(problem)
            } else {
                keyDraft = model.settings.unsplashAccessKey
                keyStatus = model.settings.hasUnsplashKey ? .accepted : .removed
            }
        }
    }

    // MARK: - Login

    private var loginSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Open at login", isOn: loginSelection)
            if let loginProblem {
                NoticeLine(notice: .error(loginProblem))
            }
        }
    }

    private var loginSelection: Binding<Bool> {
        Binding(
            get: { model.opensAtLogin },
            set: { loginProblem = model.setOpensAtLogin($0) }
        )
    }

    // MARK: - Footer

    private var footer: some View {
        HStack {
            Text("Repaper \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Quit Repaper") {
                NSApplication.shared.terminate(nil)
            }
        }
    }
}

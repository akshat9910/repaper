import AppKit
import SwiftUI

/// The main pane: one wallpaper, with buttons to move, apply, favorite and download.
struct BrowseView: View {
    @Environment(BrowserModel.self) private var model

    var body: some View {
        VStack(spacing: 10) {
            artwork
            caption
            mainButtons
            secondaryButtons
            if let notice = model.notice {
                NoticeLine(notice: notice)
            }
        }
        .padding(12)
    }

    // MARK: - Picture

    private var artwork: some View {
        Rectangle()
            .fill(.quaternary)
            .overlay {
                if let image = model.preview {
                    Image(decorative: image, scale: 2)
                        .resizable()
                        .scaledToFill()
                        // Dimmed while it still shows the previous wallpaper.
                        .opacity(model.previewMatchesCurrent ? 1 : 0.35)
                }
            }
            .overlay { artworkStatus }
            .overlay(alignment: .topTrailing) {
                // The small picture is up; the sharp one is still on its way.
                if model.isPreviewLoading && model.previewMatchesCurrent {
                    ProgressView()
                        .controlSize(.small)
                        .padding(6)
                        .background(.regularMaterial, in: Circle())
                        .padding(8)
                        .help("Loading the full-quality picture")
                }
            }
            .frame(height: 222)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .animation(.easeOut(duration: 0.2), value: model.previewID)
    }

    @ViewBuilder
    private var artworkStatus: some View {
        switch model.phase {
        case .failed(let message):
            VStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                Text(message)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Try again") {
                    Task { await model.reload() }
                }
            }
            .padding(16)
        case .idle, .loading:
            ProgressView()
        case .ready:
            if model.previewFailed {
                Label("This picture did not load", systemImage: "photo")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else if model.isPreviewLoading && !model.previewMatchesCurrent {
                ProgressView()
            }
        }
    }

    // MARK: - Credit line

    private var caption: some View {
        HStack(spacing: 4) {
            if let wallpaper = model.current {
                credit(for: wallpaper)
                Spacer(minLength: 8)
                Text(wallpaper.resolutionText)
                    .monospacedDigit()
            } else {
                Text(" ")
                Spacer()
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    @ViewBuilder
    private func credit(for wallpaper: Wallpaper) -> some View {
        if let author = wallpaper.author {
            Text("Photo by")
            if let profile = author.profileURL {
                Link(author.name, destination: profile)
                    .foregroundStyle(.tint)
            } else {
                Text(author.name)
            }
            Text("on")
        } else {
            Text("From")
        }
        Link(wallpaper.source.displayName, destination: wallpaper.pageURL)
            .foregroundStyle(.tint)
            .help("Open this wallpaper's page in your browser")
    }

    // MARK: - Buttons

    private var mainButtons: some View {
        HStack(spacing: 8) {
            Button {
                model.previous()
            } label: {
                Image(systemName: "chevron.left").frame(width: 22)
            }
            .disabled(!model.canGoBack)
            .keyboardShortcut(.leftArrow, modifiers: [])
            .help("Previous wallpaper (left arrow key)")
            .accessibilityLabel("Previous wallpaper")

            Button {
                Task { await model.apply() }
            } label: {
                applyLabel.frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.current == nil || model.applyingID != nil)
            .keyboardShortcut(.defaultAction)

            Button {
                Task { await model.next() }
            } label: {
                Image(systemName: "chevron.right").frame(width: 22)
            }
            .disabled(model.current == nil)
            .keyboardShortcut(.rightArrow, modifiers: [])
            .help("Next wallpaper (right arrow key)")
            .accessibilityLabel("Next wallpaper")
        }
        .controlSize(.large)
    }

    @ViewBuilder
    private var applyLabel: some View {
        if model.applyingID != nil {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Setting wallpaper…")
            }
        } else if model.isCurrentApplied {
            Label("Wallpaper set", systemImage: "checkmark")
        } else {
            Text("Set as wallpaper")
        }
    }

    private var secondaryButtons: some View {
        HStack(spacing: 8) {
            Button {
                model.toggleFavorite()
            } label: {
                Label(model.isCurrentFavorite ? "In favorites" : "Add to favorites",
                      systemImage: model.isCurrentFavorite ? "heart.fill" : "heart")
                    .frame(maxWidth: .infinity)
            }
            .help(model.isCurrentFavorite ? "Remove from favorites" : "Keep this wallpaper in your favorites")

            Button {
                if let saved = model.savedFileForCurrent {
                    NSWorkspace.shared.activateFileViewerSelecting([saved])
                } else {
                    Task { await model.saveToDownloads() }
                }
            } label: {
                downloadLabel.frame(maxWidth: .infinity)
            }
            .disabled(model.downloadingID != nil)
            .help("Save the full-size picture to your Downloads folder")
        }
        .disabled(model.current == nil)
    }

    @ViewBuilder
    private var downloadLabel: some View {
        if model.downloadingID != nil {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Saving…")
            }
        } else if model.savedFileForCurrent != nil {
            Label("Show in Finder", systemImage: "folder")
        } else {
            Label("Download", systemImage: "arrow.down.circle")
        }
    }
}

struct NoticeLine: View {
    let notice: Notice

    var body: some View {
        Label {
            Text(notice.text)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: notice.kind == .error ? "exclamationmark.triangle.fill" : "info.circle")
                .foregroundStyle(notice.kind == .error ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

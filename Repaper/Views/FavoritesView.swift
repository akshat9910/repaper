import SwiftUI

/// A grid of the wallpapers the user marked with a heart.
struct FavoritesView: View {
    @Environment(BrowserModel.self) private var model

    /// Called after the user picks a favorite, so the window can switch back to the main pane.
    let onPick: () -> Void

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
    ]

    var body: some View {
        if model.favorites.wallpapers.isEmpty {
            ContentUnavailableView(
                "No favorites yet",
                systemImage: "heart",
                description: Text("Press \"Add to favorites\" on a wallpaper you like. It will be kept here.")
            )
            .frame(height: 300)
        } else {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(model.favorites.wallpapers) { wallpaper in
                        FavoriteTile(wallpaper: wallpaper) {
                            model.show(wallpaper)
                            onPick()
                        }
                    }
                }
                .padding(12)
            }
            .frame(height: 340)
        }
    }
}

private struct FavoriteTile: View {
    @Environment(BrowserModel.self) private var model

    let wallpaper: Wallpaper
    let onPick: () -> Void

    @State private var image: CGImage?

    var body: some View {
        Button(action: onPick) {
            Rectangle()
                .fill(.quaternary)
                .aspectRatio(16 / 10, contentMode: .fit)
                .overlay {
                    if let image {
                        Image(decorative: image, scale: 2)
                            .resizable()
                            .scaledToFill()
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .help("Show this wallpaper")
        .accessibilityLabel("Favorite wallpaper, \(wallpaper.resolutionText)")
        .overlay(alignment: .topTrailing) {
            Button {
                model.favorites.remove(wallpaper)
            } label: {
                Image(systemName: "heart.slash.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(.black.opacity(0.55), in: Circle())
            }
            .buttonStyle(.plain)
            .padding(5)
            .help("Remove from favorites")
            .accessibilityLabel("Remove from favorites")
        }
        .task(id: wallpaper.id) {
            image = await model.thumbnail(for: wallpaper)
        }
    }
}

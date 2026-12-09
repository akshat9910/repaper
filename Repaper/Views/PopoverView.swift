import SwiftUI

/// The whole window that drops down from the menu bar icon.
/// It has a header and one of three panes below it.
struct PopoverView: View {
    enum Pane: Hashable {
        case browse
        case favorites
        case settings
    }

    @Environment(BrowserModel.self) private var model
    @State private var pane: Pane

    init(startingPane: Pane = .browse) {
        _pane = State(initialValue: startingPane)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            switch pane {
            case .browse:
                BrowseView()
            case .favorites:
                FavoritesView { pane = .browse }
            case .settings:
                SettingsView()
            }
        }
        .frame(width: 380)
        .task { await model.windowOpened() }
        .onDisappear { model.windowClosed() }
    }

    private var header: some View {
        HStack(spacing: 2) {
            Group {
                switch pane {
                case .browse:
                    CategoryMenu()
                case .favorites:
                    Text("Favorites")
                case .settings:
                    Text("Settings")
                }
            }
            .font(.headline)

            Spacer()

            paneButton(.browse, symbol: "photo", title: "Browse wallpapers")
            paneButton(.favorites, symbol: "heart", title: "Favorites")
            paneButton(.settings, symbol: "gearshape", title: "Settings")
        }
        .padding(.horizontal, 12)
        .frame(height: 42)
    }

    private func paneButton(_ target: Pane, symbol: String, title: String) -> some View {
        let isSelected = pane == target
        return Button {
            pane = target
        } label: {
            Image(systemName: isSelected ? "\(symbol).fill" : symbol)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 30, height: 26)
                .background(isSelected ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        .help(title)
        .accessibilityLabel(title)
    }
}

/// The "Top picks ⌄" menu in the header.
private struct CategoryMenu: View {
    @Environment(BrowserModel.self) private var model

    var body: some View {
        Menu {
            Picker("Category", selection: selection) {
                ForEach(WallpaperCategory.allCases) { category in
                    Label(category.title, systemImage: category.symbolName).tag(category)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Label(model.settings.category.title, systemImage: model.settings.category.symbolName)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Choose a kind of wallpaper")
    }

    private var selection: Binding<WallpaperCategory> {
        Binding(
            get: { model.settings.category },
            set: { chosen in Task { await model.select(category: chosen) } }
        )
    }
}

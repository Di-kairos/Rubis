import DesignSystem
import EscapementCore
import MusicLibrary
import SwiftUI

/// The three views of the Albums section (D-030). Raw values are persisted.
enum AlbumsViewMode: String, CaseIterable, Identifiable {
    case showcase, grid, list

    var id: String { rawValue }

    var title: String { rawValue.capitalized }

    /// View menu shortcut: ⌘1 / ⌘2 / ⌘3.
    var shortcut: KeyEquivalent {
        switch self {
        case .showcase: "1"
        case .grid: "2"
        case .list: "3"
        }
    }

    static let fallback = AlbumsViewMode.showcase
}

/// Albums section: the view switcher on top of the chosen view. `selected` is
/// shared by all three, so switching views keeps the album.
struct AlbumsSection: View {
    @Binding var selected: Album?
    var source: Source?
    @AppStorage(SettingsKey.albumsView) private var mode = AlbumsViewMode.fallback

    var body: some View {
        VStack(spacing: 0) {
            AlbumsModeBar(mode: $mode)
            switch mode {
            case .showcase: AlbumsShowcase(featured: $selected, source: source)
            case .grid: AlbumsGridView(selected: $selected, source: source)
            case .list: AlbumsListView(selected: $selected, source: source)
            }
        }
        .background(DS.Color.bgBase)
    }
}

/// Thin header strip with the segmented switcher.
struct AlbumsModeBar: View {
    @Binding var mode: AlbumsViewMode

    var body: some View {
        VStack(spacing: 0) {
            Picker("Albums view", selection: $mode) {
                ForEach(AlbumsViewMode.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.horizontal, DS.Space.xl)
            .padding(.vertical, DS.Space.sm)
            Rectangle().fill(DS.Color.strokeHairline).frame(height: 1)
        }
    }
}

/// Empty library / empty source message, the same in all three views.
struct AlbumsEmptyState: View {
    var source: Source?

    var body: some View {
        DSText(
            source == nil
                ? "Drop a music folder here, or add one in Settings (⌘,) → Library"
                : "No albums in “\(source?.displayName ?? "")” yet — rescan or add music",
            style: .body,
            color: DS.Color.textMuted
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#if DEBUG
#Preview("Albums mode bar — dark") {
    AlbumsModeBar(mode: .constant(.grid))
        .background(DS.Color.bgBase)
        .preferredColorScheme(.dark)
}

#Preview("Albums mode bar — light") {
    AlbumsModeBar(mode: .constant(.list))
        .background(DS.Color.bgBase)
        .preferredColorScheme(.light)
}
#endif

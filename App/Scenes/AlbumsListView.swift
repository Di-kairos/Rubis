import DesignSystem
import EscapementCore
import MusicLibrary
import SwiftUI

/// Fixed column widths, shared by the header and the rows.
private enum Col {
    static let artist: CGFloat = 200
    static let year: CGFloat = 48
    static let format: CGFloat = 96
    static let tracks: CGFloat = 56
    /// Wide enough for the word DURATION in the `label` style.
    static let duration: CGFloat = 76
}

/// Which columns fit the width: Format goes first, then Tracks, then Year.
struct AlbumColumns: Equatable {
    let year: Bool
    let tracks: Bool
    let format: Bool

    static func fitting(width: CGFloat) -> AlbumColumns {
        AlbumColumns(year: width >= 520, tracks: width >= 620, format: width >= 760)
    }
}

/// List view of Albums (D-030): sortable table with multi-selection; Return or
/// double click plays the first selected album in display order.
struct AlbumsListView: View {
    @Binding var selected: Album?
    var source: Source?
    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorSchemeContrast) private var contrast
    /// Always in display order.
    @State private var rows: [AlbumListRow] = []
    /// False until the first emission: no empty-library message while loading.
    @State private var loaded = false
    @State private var column: AlbumListSort = .album
    @State private var ascending = true
    @State private var selection: Set<Int64> = []

    var body: some View {
        Group {
            if rows.isEmpty {
                // Never an empty branch: modifiers on a Group reach its children
                // only, so with no child the observation task would not start.
                if loaded { AlbumsEmptyState(source: source) } else { DS.Color.bgBase }
            } else {
                GeometryReader { geo in
                    let columns = AlbumColumns.fitting(width: geo.size.width)
                    VStack(spacing: 0) {
                        AlbumListHeader(column: $column, ascending: $ascending, columns: columns)
                        Rectangle()
                            .fill(DS.Contrast.stroke(increased: contrast == .increased))
                            .frame(height: 1)
                        list(columns: columns)
                    }
                }
            }
        }
        .background(DS.Color.bgBase)
        .onChange(of: column) { resort() }
        .onChange(of: ascending) { resort() }
        .task(id: source?.id) {
            do {
                let stream = LibraryObservation.albumRows(db: env.db, sourceId: source?.id)
                for try await list in stream {
                    rows = AlbumListSort.sorted(list, by: column, ascending: ascending)
                    loaded = true
                }
            } catch {
                Log.ui.error("album list observation failed: \(error, privacy: .public)")
            }
        }
    }

    private func list(columns: AlbumColumns) -> some View {
        ScrollViewReader { proxy in
            List(selection: $selection) {
                ForEach(rows) { row in
                    AlbumListRowView(
                        row: row, isSelected: selection.contains(row.id), columns: columns
                    )
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { env.play(album: row.album) }
                    .plainTrackRow()
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .onRowDoubleClick { playSelected() }
            .onKeyPress(.return) {
                guard !selection.isEmpty else { return .ignored }
                playSelected()
                return .handled
            }
            .onAppear {
                guard let id = selected?.id else { return }
                selection = [id]
                proxy.scrollTo(id, anchor: .center)
            }
            // Changed from outside (⌘L): follow it.
            .onChange(of: selected?.id) {
                guard let id = selected?.id, !selection.contains(id) else { return }
                selection = [id]
                proxy.scrollTo(id)
            }
            // ⌘L on an album that is already selected changes nothing above.
            .onChange(of: env.revealCurrentTrigger) { proxy.scrollTo(selected?.id) }
            // The shared album stays while it is part of the selection.
            .onChange(of: selection) {
                if let id = selected?.id, selection.contains(id) { return }
                if let first = rows.first(where: { selection.contains($0.id) }) {
                    selected = first.album
                }
            }
        }
    }

    private func resort() {
        rows = AlbumListSort.sorted(rows, by: column, ascending: ascending)
    }

    private func playSelected() {
        guard let row = rows.first(where: { selection.contains($0.id) }) else { return }
        env.play(album: row.album)
    }
}

/// Column headers: click sorts, a second click reverses (DESIGN §5.2).
struct AlbumListHeader: View {
    @Binding var column: AlbumListSort
    @Binding var ascending: Bool
    let columns: AlbumColumns

    var body: some View {
        HStack(spacing: DS.Space.md) {
            button(.album).frame(maxWidth: .infinity, alignment: .leading)
            button(.artist).frame(maxWidth: Col.artist, alignment: .leading)
            if columns.year {
                button(.year).frame(width: Col.year, alignment: .trailing)
            }
            if columns.format {
                button(.format).frame(width: Col.format, alignment: .trailing)
            }
            if columns.tracks {
                button(.tracks).frame(width: Col.tracks, alignment: .trailing)
            }
            button(.duration).frame(width: Col.duration, alignment: .trailing)
        }
        .padding(.horizontal, DS.Space.md)
        .frame(height: DS.Metrics.trackRowCompact)
    }

    private func button(_ target: AlbumListSort) -> some View {
        Button {
            if column == target {
                ascending.toggle()
            } else {
                column = target
                ascending = true
            }
        } label: {
            HStack(spacing: DS.Space.xs) {
                DSText(
                    target.label, style: .label,
                    color: column == target ? DS.Color.textSecondary : DS.Color.textTertiary)
                if column == target {
                    Image(systemName: ascending ? "chevron.up" : "chevron.down")
                        .font(DS.Font.label)
                        .foregroundStyle(DS.Color.textSecondary)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            column == target
                ? "Sorted by \(target.label), \(ascending ? "ascending" : "descending")"
                : "Sort by \(target.label)")
    }
}

/// One album row. Unknown values are empty cells.
struct AlbumListRowView: View {
    let row: AlbumListRow
    let isSelected: Bool
    let columns: AlbumColumns

    var body: some View {
        DSListRow(isSelected: isSelected) {
            HStack(spacing: DS.Space.md) {
                DSText(row.album.title, style: .headline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                DSText(row.artist, style: .body, color: DS.Color.textSecondary)
                    .frame(maxWidth: Col.artist, alignment: .leading)
                if columns.year {
                    number(row.album.year.flatMap { $0 > 0 ? String($0) : nil } ?? "")
                        .frame(width: Col.year, alignment: .trailing)
                }
                if columns.format {
                    DSText(row.format, style: .caption, color: DS.Color.textMuted)
                        .frame(width: Col.format, alignment: .trailing)
                }
                if columns.tracks {
                    number("\(row.trackCount)")
                        .frame(width: Col.tracks, alignment: .trailing)
                }
                number(row.duration > 0 ? AlbumDetail.format(duration: row.duration) : "")
                    .frame(width: Col.duration, alignment: .trailing)
            }
        }
    }

    private func number(_ text: String) -> some View {
        DSText(text, style: .numeric, color: DS.Color.textMuted)
    }
}

#if DEBUG
private struct AlbumListPreview: View {
    @State private var column: AlbumListSort = .album
    @State private var ascending = true
    private let columns = AlbumColumns(year: true, tracks: true, format: true)

    var body: some View {
        VStack(spacing: 0) {
            AlbumListHeader(column: $column, ascending: $ascending, columns: columns)
            Rectangle().fill(DS.Color.strokeHairline).frame(height: 1)
            row("Kind of Blue", year: 1959, format: "FLAC · 96", isSelected: true)
            row("Untitled", year: nil, format: "Mixed", isSelected: false)
        }
        .frame(width: 720)
        .background(DS.Color.bgBase)
    }

    private func row(_ title: String, year: Int?, format: String, isSelected: Bool) -> some View {
        AlbumListRowView(
            row: AlbumListRow(
                album: Album(title: title, sortTitle: title, year: year),
                artist: "Miles Davis", trackCount: 5, duration: 2730, format: format),
            isSelected: isSelected, columns: columns)
    }
}

#Preview("Albums list — dark") {
    AlbumListPreview().preferredColorScheme(.dark)
}

#Preview("Albums list — light") {
    AlbumListPreview().preferredColorScheme(.light)
}
#endif

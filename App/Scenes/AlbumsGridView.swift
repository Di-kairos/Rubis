import AppKit
import DesignSystem
import EscapementCore
import MusicLibrary
import SwiftUI

/// Grid view of Albums (D-030): click opens the album in place, double click
/// plays it. The grid stays mounted under the opened album, so going back
/// returns to the same scroll position.
struct AlbumsGridView: View {
    @Binding var selected: Album?
    var source: Source?
    @Environment(AppEnvironment.self) private var env
    @State private var albums: [Album] = []
    /// False until the first emission: no empty-library message while loading.
    @State private var loaded = false
    /// Album chosen by the last click; the grid does not scroll for it.
    @State private var clickedId: Int64?
    @State private var isOpen = false
    @State private var pendingOpen: Task<Void, Never>?
    @State private var columns = 1

    var body: some View {
        Group {
            if albums.isEmpty {
                // Never an empty branch: modifiers on a Group reach its children
                // only, so with no child the observation task would not start.
                if loaded { AlbumsEmptyState(source: source) } else { DS.Color.bgBase }
            } else {
                grid
                    .disabled(isOpen)
                    .accessibilityHidden(isOpen)
                    .overlay {
                        if isOpen, let album = selected {
                            VStack(spacing: 0) {
                                AlbumsBackBar { isOpen = false }
                                AlbumDetail(album: album).id(album.id)
                            }
                            .background(DS.Color.bgBase)
                        }
                    }
            }
        }
        .background(DS.Color.bgBase)
        // The grid keeps key focus under the opened album, so the focus change
        // that normally flips the flag never comes: ←→ seek while an album is
        // open and move through the grid again once it is closed.
        .onChange(of: isOpen) { env.shelfFocused = !isOpen }
        .onChange(of: source?.id) {
            pendingOpen?.cancel()
            isOpen = false
        }
        .onDisappear { pendingOpen?.cancel() }
        .task(id: source?.id) {
            do {
                let stream = LibraryObservation.albums(db: env.db, sourceId: source?.id)
                for try await list in stream {
                    albums = list
                    loaded = true
                    if !list.contains(where: { $0.id == selected?.id }) { isOpen = false }
                }
            } catch {
                Log.ui.error("album observation failed: \(error, privacy: .public)")
            }
        }
    }

    private var grid: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(
                    columns: [
                        GridItem(
                            .adaptive(minimum: DS.Metrics.albumGridCover),
                            spacing: DS.Metrics.albumGridGap)
                    ],
                    spacing: DS.Space.xl
                ) {
                    ForEach(albums) { album in
                        AlbumCard(album: album, isSelected: selected?.id == album.id)
                            .id(album.id)
                            .onClick(select: { open(album) }) { play(album) }
                            // One element per card for VoiceOver, not card plus face.
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(album.title), \(album.albumArtist ?? "")")
                            .accessibilityAddTraits(
                                selected?.id == album.id ? [.isButton, .isSelected] : .isButton
                            )
                            .accessibilityAction {
                                selected = album
                                isOpen = true
                            }
                            .accessibilityAction(named: "Play") { play(album) }
                    }
                }
                .padding(DS.Space.xl)
            }
            // Column count of the adaptive grid above, for ↑↓.
            .onGeometryChange(for: Int.self) {
                let width = $0.size.width - DS.Space.xl * 2 + DS.Metrics.albumGridGap
                return max(1, Int(width / (DS.Metrics.albumGridCover + DS.Metrics.albumGridGap)))
            } action: {
                columns = $0
            }
            // Zero count while an album is open: the grid gives up key focus.
            .keyboardNavigable(
                count: isOpen ? 0 : albums.count, horizontal: true, columns: columns,
                index: focusIndex
            ) { index in
                // Return opens, as a click does; the keyboard has no other way in.
                selected = albums[index]
                isOpen = true
            }
            .onAppear { proxy.scrollTo(selected?.id, anchor: .center) }
            // A clicked card stays put: scrolling it away would send the second
            // click of a double click to a neighbour.
            .onChange(of: selected?.id) {
                if selected?.id != clickedId { proxy.scrollTo(selected?.id) }
                clickedId = nil
            }
            // ⌘L on an album that is already selected changes nothing above.
            .onChange(of: env.revealCurrentTrigger) { proxy.scrollTo(selected?.id) }
        }
    }

    /// The keyboard position is the selection itself, so it cannot go stale.
    private var focusIndex: Binding<Int?> {
        Binding(
            get: { albums.firstIndex { $0.id == selected?.id } },
            set: { index in
                if let index, albums.indices.contains(index) { selected = albums[index] }
            })
    }

    /// Opening waits out the system double-click interval: an immediate switch
    /// would swap the card away before the second click could reach it.
    private func open(_ album: Album) {
        clickedId = album.id
        selected = album
        pendingOpen?.cancel()
        pendingOpen = Task {
            try? await Task.sleep(for: .seconds(NSEvent.doubleClickInterval))
            if !Task.isCancelled { isOpen = true }
        }
    }

    private func play(_ album: Album) {
        pendingOpen?.cancel()
        clickedId = album.id
        selected = album
        env.play(album: album)
    }
}

/// "‹ Albums" control above an album opened from the grid; Esc works too.
struct AlbumsBackBar: View {
    let back: () -> Void

    var body: some View {
        Button(action: back) {
            HStack(spacing: DS.Space.xs) {
                Image(systemName: "chevron.left")
                    .font(DS.Font.label)
                    .foregroundStyle(DS.Color.textSecondary)
                    .accessibilityHidden(true)
                DSText("Albums", style: .body, color: DS.Color.textSecondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
        .accessibilityLabel("Back to Albums")
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DS.Space.xl)
        .padding(.top, DS.Space.md)
    }
}

#if DEBUG
private struct AlbumsGridPreview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.lg) {
            AlbumsBackBar {}
            HStack(alignment: .top, spacing: DS.Metrics.albumGridGap) {
                AlbumCardFace(title: "Kind of Blue", artist: "Miles Davis", isSelected: true)
                AlbumCardFace(title: "Blue Train", artist: "John Coltrane", isSelected: false)
            }
            .padding(DS.Space.xl)
        }
        .background(DS.Color.bgBase)
    }
}

#Preview("Albums grid — dark") {
    AlbumsGridPreview().preferredColorScheme(.dark)
}

#Preview("Albums grid — light") {
    AlbumsGridPreview().preferredColorScheme(.light)
}
#endif

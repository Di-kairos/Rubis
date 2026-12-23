import EscapementCore
import MusicLibrary
import Testing

@testable import Rubis_Music

/// Albums list sorting and the persisted view mode (D-030).
struct AlbumListSortTests {
    private func row(
        _ id: Int64, _ title: String, artist: String = "", year: Int? = nil, tracks: Int = 1,
        duration: Double = 1, format: String = ""
    ) -> AlbumListRow {
        AlbumListRow(
            album: Album(id: id, title: title, sortTitle: title, year: year),
            artist: artist, trackCount: tracks, duration: duration, format: format)
    }

    private func ids(_ rows: [AlbumListRow], _ field: AlbumListSort, _ ascending: Bool = true)
        -> [Int64]
    {
        AlbumListSort.sorted(rows, by: field, ascending: ascending).map(\.id)
    }

    @Test func titleIgnoresCase() {
        #expect(ids([row(1, "beta"), row(2, "Alpha"), row(3, "Gamma")], .album) == [2, 1, 3])
    }

    @Test func emptyValuesStayLastInBothDirections() {
        let rows = [row(1, "a"), row(2, "b", year: 1990), row(3, "c", year: 1970)]
        #expect(ids(rows, .year) == [3, 2, 1])
        #expect(ids(rows, .year, false) == [2, 3, 1])
        let artists = [row(1, "a"), row(2, "b", artist: "zed"), row(3, "c", artist: "Abba")]
        #expect(ids(artists, .artist, false) == [2, 3, 1])
    }

    @Test func tiesAreBrokenByTitle() {
        let rows = [row(1, "b", artist: "X"), row(2, "a", artist: "x")]
        #expect(ids(rows, .artist) == [2, 1])
        #expect(ids(rows, .artist, false) == [2, 1])
    }

    @Test func numbersCompareByValue() {
        let formats = [row(1, "a", format: "FLAC · 192"), row(2, "b", format: "FLAC · 96")]
        #expect(ids(formats, .format) == [2, 1])
        let counts = [row(1, "a", tracks: 10), row(2, "b", tracks: 9)]
        #expect(ids(counts, .tracks) == [2, 1])
        let lengths = [row(1, "a", duration: 0), row(2, "b", duration: 50)]
        #expect(ids(lengths, .duration) == [2, 1])
    }

    @Test func viewModePersistenceContract() {
        #expect(AlbumsViewMode.allCases.map(\.rawValue) == ["showcase", "grid", "list"])
        #expect(AlbumsViewMode.fallback == .showcase)
        #expect(SettingsKey.albumsView == "ui.albumsView")
    }
}

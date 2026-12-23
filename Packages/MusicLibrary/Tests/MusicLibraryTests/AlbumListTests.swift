import EscapementCore
import Foundation
import GRDB
import Testing

@testable import MusicLibrary

/// Aggregates behind the Albums list view (D-030).
struct AlbumListTests {
    private let db: TestDatabase
    private let local = Source(kind: .local, displayName: "L")
    private let server = Source(kind: .local, displayName: "S")

    init() throws {
        db = try AppDatabase.inMemory()
        try SourceRepository(db: db).upsert(local)
        try SourceRepository(db: db).upsert(server)
    }

    private func album(_ title: String, year: Int? = nil, albumArtist: String? = nil) throws
        -> Album
    {
        try AlbumRepository(db: db).insert(
            Album(title: title, sortTitle: title.lowercased(), albumArtist: albumArtist, year: year)
        )
    }

    private func add(
        _ album: Album, _ path: String, source: Source? = nil, duration: Double = 10,
        codec: String = "flac", rate: Int = 96_000
    ) throws {
        _ = try TrackRepository(db: db).insert([
            Track(
                sourceId: (source ?? local).id, relativePath: path, title: path,
                albumId: album.id, duration: duration, codec: codec, sampleRate: rate)
        ])
    }

    private func rows(source: String? = nil) throws -> [AlbumListRow] {
        try db.reader.read { try LibraryObservation.fetchAlbumRows($0, sourceId: source) }
    }

    @Test func countsDurationYearAndFormat() throws {
        let a = try album("A", year: 1959, albumArtist: "Miles")
        try add(a, "1", duration: 100)
        try add(a, "2", duration: 50.5)
        _ = try album("Empty")

        let all = try rows()
        #expect(all.map(\.album.title) == ["A"])
        let row = try #require(all.first)
        #expect(row.trackCount == 2)
        #expect(row.duration == 150.5)
        #expect(row.album.year == 1959)
        #expect(row.artist == "Miles")
        #expect(row.format == "FLAC · 96")
    }

    @Test func mixedAndUnknownFormat() throws {
        let rates = try album("A")
        try add(rates, "1", rate: 44_100)
        try add(rates, "2", rate: 96_000)
        let codecs = try album("B")
        try add(codecs, "3", codec: "flac")
        try add(codecs, "4", codec: "alac")
        let unknown = try album("C")
        try add(unknown, "5", rate: 0)
        let cd = try album("D")
        try add(cd, "6", rate: 44_100)

        let all = try rows()
        #expect(all.map(\.format) == ["Mixed", "Mixed", "", "FLAC · 44.1"])
        #expect(all.allSatisfy { $0.album.year == nil && $0.artist.isEmpty })
    }

    @Test func sourceFilterNarrowsAlbumsButKeepsWholeAlbumTotals() throws {
        let both = try album("Both")
        try add(both, "1")
        try add(both, "2", source: server)
        let localOnly = try album("Local")
        try add(localOnly, "3")

        let filtered = try rows(source: server.id)
        #expect(filtered.map(\.album.title) == ["Both"])
        #expect(filtered.first?.trackCount == 2)
        #expect(try rows().count == 2)
    }

    @Test func dsdIsNamedByItsRate() {
        #expect(AlbumListRow.formatLabel(codec: "dsf", sampleRate: 11_289_600) == "DSD256")
        #expect(AlbumListRow.formatLabel(codec: "dsf", sampleRate: 2_822_400) == "DSD64")
        #expect(AlbumListRow.formatLabel(codec: "flac", sampleRate: 44_100) == "FLAC · 44.1")
        // An absurd server-supplied rate must not trap.
        let huge = (Int.max / 2_822_400) * 2_822_400
        #expect(AlbumListRow.formatLabel(codec: "dsf", sampleRate: huge).hasPrefix("DSD"))
    }
}

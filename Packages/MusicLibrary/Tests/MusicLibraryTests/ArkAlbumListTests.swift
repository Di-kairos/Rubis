import EscapementCore
import Foundation
import Testing

@testable import MusicLibrary

/// Экспорт для ковчега (ark-hub D-006, D-026): контракт ark-album-list v1.
struct ArkAlbumListTests {
    private static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/ark-album-list")

    private func json(_ data: Data) throws -> NSDictionary {
        try #require(try JSONSerialization.jsonObject(with: data) as? NSDictionary)
    }

    private func export(_ db: some DatabaseAccess) throws -> (ArkAlbumList.Selection, Data) {
        let names = Dictionary(
            uniqueKeysWithValues: try ArtistRepository(db: db).all().compactMap { a in
                a.id.map { ($0, a.name) }
            })
        let selection = ArkAlbumList.select(
            albums: try AlbumRepository(db: db).withAvailableLocalTracks(), artistNames: names)
        return (selection, try ArkAlbumList.encode(selection.entries))
    }

    /// Библиотека с одним «настоящим» альбомом каждого рода и альбомами,
    /// которые в файл попадать не должны.
    @Test func libraryExportEqualsContractExample() throws {
        let db = try AppDatabase.inMemory()
        let local = Source(kind: .local, displayName: "L")
        let server = Source(kind: .subsonic, displayName: "S", serverUrl: "http://localhost")
        let off = Source(kind: .local, displayName: "Off", enabled: false)
        let sources = SourceRepository(db: db)
        for source in [local, server, off] { try sources.upsert(source) }
        let artists = ArtistRepository(db: db)
        let miles = try artists.findOrCreate(name: "Miles Davis")
        let umm = try artists.findOrCreate(name: "Umm Kulthum")
        let albums = AlbumRepository(db: db)
        // Альбомный артист из тега; у второго его нет — берётся Artist.name.
        let blue = try albums.insert(
            Album(
                title: "Kind of Blue", sortTitle: "kind of blue", artistId: miles.id,
                albumArtist: "Miles Davis", year: 1959))
        let omri = try albums.insert(
            Album(title: "Enta Omri", sortTitle: "enta omri", artistId: umm.id, year: 1964))
        let remote = try albums.insert(
            Album(title: "Bitches Brew", sortTitle: "bitches brew", artistId: miles.id, year: 1970))
        let lost = try albums.insert(
            Album(title: "Sketches of Spain", sortTitle: "sketches of spain", artistId: miles.id))
        let disabled = try albums.insert(
            Album(title: "Milestones", sortTitle: "milestones", artistId: miles.id))
        func track(_ source: Source, _ path: String, _ album: Album, unavailable: Bool = false)
            -> Track
        {
            Track(
                sourceId: source.id, relativePath: path, title: path, albumId: album.id,
                duration: 1, codec: "flac", sampleRate: 44_100, unavailable: unavailable)
        }
        _ = try TrackRepository(db: db).insert([
            track(local, "1.flac", blue),
            track(server, "r1", blue),
            track(local, "2.flac", omri),
            track(local, "3.flac", omri, unavailable: true),
            track(server, "r2", remote),
            track(local, "4.flac", lost, unavailable: true),
            track(off, "5.flac", disabled),
        ])

        let (selection, data) = try export(db)
        #expect(selection.skipped == 0)
        let example = try Data(
            contentsOf: Self.fixtures.appendingPathComponent("ark-album-list.v1.example.json"))
        #expect(try json(data) == json(example))
        // Ничего сверх трёх полей и шапки.
        let text = try #require(String(data: data, encoding: .utf8))
        for leak in ["flac", "localhost", "relative", "path", "id\""] {
            #expect(!text.contains(leak))
        }
    }

    @Test func orderIsArtistTitleYearRegardlessOfInput() throws {
        func album(_ artist: String, _ title: String, _ year: Int?) -> Album {
            Album(title: title, sortTitle: title, albumArtist: artist, year: year)
        }
        let input = [
            album("b", "x", nil), album("a", "y", 2000), album("a", "x", 2001),
            album("a", "x", nil), album("a", "x", 1999), album("B", "x", nil),
        ]
        let expected = ["B|x|-", "a|x|-", "a|x|1999", "a|x|2001", "a|y|2000", "b|x|-"]
        for shuffled in [input, input.reversed(), input.shuffled()] {
            let entries = ArkAlbumList.select(albums: shuffled, artistNames: [:]).entries
            #expect(
                entries.map { "\($0.artist)|\($0.title)|\($0.year.map(String.init) ?? "-")" }
                    == expected)
            let data = try ArkAlbumList.encode(entries)
            let albums = try #require(try json(data)["albums"] as? [NSDictionary])
            #expect(albums.map { $0["artist"] as? String } == entries.map(\.artist))
        }
    }

    @Test func blankFieldsAreSkippedAndCounted() {
        let names: [Int64: String] = [1: "Nina Simone", 2: "   "]
        let result = ArkAlbumList.select(
            albums: [
                Album(title: "  ", sortTitle: "", artistId: 1),
                Album(title: "No Artist", sortTitle: "no artist"),
                Album(title: "Blank Artist", sortTitle: "", artistId: 2),
                Album(title: String(repeating: "é", count: 301), sortTitle: "", artistId: 1),
                // Тег альбомного артиста длиннее предела — пропуск, не Artist.name.
                Album(
                    title: "Too Long", sortTitle: "", artistId: 1,
                    albumArtist: String(repeating: "x", count: 301)),
                // Пустой альбомный артист — берётся Artist.name.
                Album(
                    title: " Pastel Blues\n", sortTitle: "", artistId: 1, albumArtist: " ",
                    year: 1965),
                Album(
                    title: String(repeating: "é", count: 300), sortTitle: "", artistId: 1, year: 999
                ),
            ], artistNames: names)
        #expect(result.skipped == 5)
        #expect(result.entries.map(\.artist) == ["Nina Simone", "Nina Simone"])
        #expect(result.entries[0].title == "Pastel Blues")
        #expect(result.entries[0].year == 1965)
        #expect(result.entries[1].year == nil)  // 999 вне контракта — «неизвестно»
    }

    /// Случай из общего cases.json: bidi-символ — альбом не уходит в файл.
    @Test func bidiCasesFromContractAreSkipped() throws {
        let cases = try json(
            Data(contentsOf: Self.fixtures.appendingPathComponent("ark-album-list.v1.cases.json")))
        let match = try #require(cases["match"] as? [NSDictionary])
        let bidi = try #require(
            match.first { $0["name"] as? String == "bidi control rejected" }?["album"]
                as? NSDictionary)
        let artist = try #require(bidi["artist"] as? String)
        #expect(artist.unicodeScalars.contains("\u{202E}"))
        let result = ArkAlbumList.select(
            albums: [
                Album(
                    title: try #require(bidi["title"] as? String), sortTitle: "",
                    albumArtist: artist),
                Album(title: "Kind of Blue\u{2066}", sortTitle: "", albumArtist: "Miles Davis"),
            ], artistNames: [:])
        #expect(result.entries.isEmpty)
        #expect(result.skipped == 2)
    }

    @Test func duplicatesCollapseAfterNFC() throws {
        let decomposed = "Cafe\u{301} Society"
        let result = ArkAlbumList.select(
            albums: [
                Album(
                    title: "Caf\u{E9} Society", sortTitle: "", albumArtist: "Jos\u{E9}", year: 2000),
                Album(title: decomposed, sortTitle: "", albumArtist: "Jose\u{301}", year: 2000),
                Album(title: decomposed, sortTitle: "", albumArtist: "Jose\u{301}", year: 2001),
            ], artistNames: [:])
        #expect(result.entries.count == 2)
        let data = try ArkAlbumList.encode(result.entries)
        let text = try #require(String(data: data, encoding: .utf8))
        #expect(text.unicodeScalars.contains("\u{E9}"))
        #expect(!text.unicodeScalars.contains("\u{301}"))
    }

    @Test func limitsAreCheckedBeforeWriting() throws {
        let many = (0...ArkAlbumList.maxAlbums).map {
            ArkAlbumList.Entry(artist: "a", title: "\($0)", year: nil)
        }
        #expect(throws: ArkAlbumList.Failure.tooManyAlbums(20_001)) {
            try ArkAlbumList.encode(many)
        }
        let long = String(repeating: "x", count: ArkAlbumList.maxStringLength)
        let heavy = (0..<ArkAlbumList.maxAlbums).map {
            ArkAlbumList.Entry(artist: long, title: "\($0)\(long.dropFirst(6))", year: 2000)
        }
        #expect {
            try ArkAlbumList.encode(heavy)
        } throws: { error in
            if case ArkAlbumList.Failure.fileTooLarge(let size) = error {
                return size > ArkAlbumList.maxFileBytes
            }
            return false
        }
        #expect(try ArkAlbumList.encode(Array(many.prefix(ArkAlbumList.maxAlbums))).count > 0)
    }

    @Test func headerMatchesContract() throws {
        let root = try json(try ArkAlbumList.encode([]))
        #expect(root["format"] as? String == "ark-album-list")
        #expect(root["version"] as? Int == 1)
        #expect(root["generator"] as? String == "Rubis")
        #expect((root["albums"] as? [Any])?.isEmpty == true)
    }
}

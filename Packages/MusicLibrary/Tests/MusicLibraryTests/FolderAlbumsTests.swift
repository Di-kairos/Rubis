import EscapementCore
import Foundation
import GRDB
import Testing

@testable import MusicLibrary

/// Живой баг S25: сборник Untinted без ALBUMARTIST и COMPILATION распался на
/// 11 альбомов по одному треку.
struct FolderAlbumsTests {
    private let folder = "Various Artists/Untinted (2003)"

    private func fixture(
        _ artistsByTrack: [String], folder: String? = nil
    ) throws -> (TestDatabase, Source) {
        let db = try AppDatabase.inMemory()
        let source = Source(kind: .local, displayName: "L")
        try SourceRepository(db: db).upsert(source)
        try add(artistsByTrack, folder: folder ?? self.folder, to: db, source: source)
        return (db, source)
    }

    /// Пишет треки так, как их пишет скан без ALBUMARTIST: альбом на артиста.
    private func add(
        _ artistsByTrack: [String], folder: String, title: String = "Untinted (2003)",
        to db: TestDatabase, source: Source
    ) throws {
        let artists = ArtistRepository(db: db)
        let albums = AlbumRepository(db: db)
        for (index, name) in artistsByTrack.enumerated() {
            let artist = try artists.findOrCreate(name: name)
            let album =
                try db.reader.read {
                    try Album.filter(Column("artist_id") == artist.id)
                        .filter(Column("title") == title).fetchOne($0)
                }
                ?? albums.insert(
                    Album(
                        title: title, sortTitle: title.lowercased(), artistId: artist.id,
                        albumArtist: name))
            _ = try TrackRepository(db: db).insert([
                Track(
                    sourceId: source.id, relativePath: "\(folder)/\(index) \(name).flac",
                    title: name, artistId: artist.id, albumId: album.id, duration: 1,
                    codec: "flac", sampleRate: 44_100)
            ])
        }
    }

    private func albums(_ db: TestDatabase) throws -> [Album] {
        try db.reader.read { try Album.order(Column("id")).fetchAll($0) }
    }

    private func trackAlbums(_ db: TestDatabase) throws -> Set<Int64> {
        try db.reader.read { Set(try Int64.fetchAll($0, sql: "SELECT album_id FROM track")) }
    }

    @Test func splitCompilationBecomesOneVariousArtistsAlbum() throws {
        let (db, source) = try fixture([
            "Gene Harris", "Donald Byrd", "Ronnie Foster", "Donald Byrd", "Horace Silver",
        ])

        try db.writer.write { try FolderAlbums.run($0, sourceID: source.id) }

        let left = try albums(db)
        #expect(left.count == 1)
        let album = try #require(left.first)
        #expect(album.isCompilation)
        #expect(album.albumArtist == "Various Artists")
        #expect(try trackAlbums(db) == [try #require(album.id)])

        // Перечитанный файл скан снова кладёт в альбом артиста — следующая
        // уборка возвращает его в тот же сборник, а не заводит второй.
        try add(["Herbie Hancock"], folder: folder, to: db, source: source)
        try db.writer.write { try FolderAlbums.run($0, sourceID: source.id) }
        #expect(try albums(db).map(\.id) == [album.id])
        #expect(try trackAlbums(db) == [try #require(album.id)])
    }

    @Test func guestTrackJoinsTheAlbumOfMostTracks() throws {
        let (db, source) = try fixture([
            "Bonobo", "Bonobo", "Bonobo", "Bonobo feat. Andreya Triana",
        ])

        try db.writer.write { try FolderAlbums.run($0, sourceID: source.id) }

        let left = try albums(db)
        #expect(left.map(\.albumArtist) == ["Bonobo"])
        #expect(left.first?.isCompilation == false)
    }

    @Test func sameTitleInDifferentFoldersStaysApart() throws {
        let (db, source) = try fixture(["Miles Davis"], folder: "Miles Davis/Greatest Hits")
        try add(["Nina Simone"], folder: "Nina Simone/Greatest Hits", to: db, source: source)

        try db.writer.write { try FolderAlbums.run($0, sourceID: source.id) }

        #expect(try albums(db).map(\.albumArtist) == ["Miles Davis", "Nina Simone"])
    }
}

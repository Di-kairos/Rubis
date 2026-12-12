import Foundation
import GRDB
import SFBAudioEngine
import Testing

@testable import EscapementCore
@testable import MusicLibrary

/// Название диска из тега DISCSUBTITLE — подпись секции многодискового альбома.
struct DiscSubtitleTests {

    @Test func keyIsMatchedInAnyCaseAndBlankIsIgnored() {
        #expect(MetadataReader.discSubtitle(in: ["discsubtitle": " Autobahn "]) == "Autobahn")
        #expect(MetadataReader.discSubtitle(in: ["DISCSUBTITLE": "  "]) == nil)
        #expect(MetadataReader.discSubtitle(in: ["SUBTITLE": "Live"]) == nil)
        #expect(MetadataReader.discSubtitle(in: nil) == nil)
    }

    @Test(.enabled(if: ScannerTests.fixturesAvailable)) func flacTagIsRead() throws {
        let source = try #require(
            FileManager.default.contentsOfDirectory(
                at: ScannerTests.fixturesDir, includingPropertiesForKeys: nil
            ).first { $0.pathExtension == "flac" })
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("disc-subtitle-\(UUID().uuidString).flac")
        try FileManager.default.copyItem(at: source, to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let file = try AudioFile(readingPropertiesAndMetadataFrom: url)
        file.metadata.discNumber = 3
        file.metadata.additionalMetadata = ["DISCSUBTITLE": "Trans-Europe Express"]
        try file.writeMetadata()

        let meta = try MetadataReader.read(url: url)
        #expect(meta.discNo == 3)
        #expect(meta.discSubtitle == "Trans-Europe Express")
    }

    /// Нетронутые файлы скан не перечитывает: миграция снимает mtime только
    /// у треков многодисковых альбомов, чтобы они один раз прочитались заново.
    @Test func migrationForcesRereadOfMultiDiscAlbumsOnly() throws {
        let queue = try DatabaseQueue()
        try Migrations.migrator.migrate(queue, upTo: "v4_track_content_hash")
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO source (id, kind, display_name) VALUES ('s', 'folder', 'S');
                    INSERT INTO album (id, title, sort_title) VALUES (1, 'Box', 'box'), (2, 'Single', 'single');
                    INSERT INTO track (source_id, relative_path, modified_at, title, album_id, disc_no,
                                       duration, codec, sample_rate, channels, added_at) VALUES
                      ('s', 'a1.flac', '2026-01-01', 'A1', 1, 1, 1, 'flac', 44100, 2, '2026-01-01'),
                      ('s', 'a2.flac', '2026-01-01', 'A2', 1, 2, 1, 'flac', 44100, 2, '2026-01-01'),
                      ('s', 'b1.flac', '2026-01-01', 'B1', 2, 1, 1, 'flac', 44100, 2, '2026-01-01'),
                      ('s', 'b2.flac', '2026-01-01', 'B2', 2, 1, 1, 'flac', 44100, 2, '2026-01-01');
                    """)
        }
        try Migrations.migrator.migrate(queue)
        let rows = try queue.read {
            try Row.fetchAll($0, sql: "SELECT title, modified_at FROM track ORDER BY title")
        }
        let cleared = rows.filter { ($0["modified_at"] as String?) == nil }.map { $0["title"] as String }
        #expect(cleared == ["A1", "A2"])
        let tracks = try queue.read { try Track.fetchAll($0) }
        #expect(tracks.allSatisfy { $0.discSubtitle == nil })
    }
}

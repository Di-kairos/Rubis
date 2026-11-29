import EscapementCore
import Foundation
import GRDB

/// Сборка альбомов, распавшихся по артистам, в конце скана.
///
/// Без ALBUMARTIST и COMPILATION исполнителем альбома становится ARTIST
/// трека (SPEC §5.3), и сборник из одной папки распадается на альбом на
/// каждого артиста (S25: Untinted — 11 альбомов по треку). Папка и название
/// альбома вместе говорят, что это один релиз.
enum FolderAlbums {
    /// Треки источника из одной папки с одним названием альбома, разошедшиеся
    /// по нескольким альбомам, переезжают в один. Цель — уже имеющийся
    /// сборник; иначе альбом, где больше половины треков (гость в «feat.»
    /// возвращается к хозяину); иначе новый альбом «Various Artists».
    /// Опустевшие альбомы удаляются.
    /// ponytail: сплит, где у одного названия в одной папке разные ALBUMARTIST
    /// стоят намеренно, тоже сольётся — откуда взят альбомный артист, база не
    /// хранит. Хранить, если такой сплит встретится.
    static func run(_ database: Database, sourceID: String) throws {
        let rows = try Row.fetchAll(
            database,
            sql: """
                SELECT track.id, track.relative_path, album.id, album.title, album.is_compilation
                FROM track JOIN album ON album.id = track.album_id
                WHERE track.source_id = ? AND track.relative_path IS NOT NULL
                """,
            arguments: [sourceID])
        var groups: [String: [(track: Int64, album: Int64, compilation: Bool)]] = [:]
        for row in rows {
            let folder = ((row[1] as String) as NSString).deletingLastPathComponent
            let title: String = row[3]
            groups["\(folder)\u{1F}\(title)", default: []].append((row[0], row[2], row[4]))
        }

        var cache: [String: Int64] = [:]
        var vacated: Set<Int64> = []
        for members in groups.values {
            let albumIDs = Set(members.map(\.album))
            guard albumIDs.count > 1, let earliest = albumIDs.min() else { continue }
            let counts = Dictionary(members.map { ($0.album, 1) }, uniquingKeysWith: +)
            let target: Int64
            if let compilation = members.filter(\.compilation).map(\.album).min() {
                target = compilation
            } else if let major = counts.first(where: { $0.value * 2 > members.count })?.key {
                target = major
            } else {
                // Новая строка, а не переписанный кусок: кусок может быть
                // самостоятельным альбомом артиста из другой папки (тот же
                // ключ «артист + название»), и он стал бы сборником вместе с
                // чужими треками (аудит Codex S25).
                guard var compilation = try Album.fetchOne(database, key: earliest) else {
                    continue
                }
                compilation.id = nil
                compilation.artistId = try LibraryScanner.resolveArtist(
                    name: "Various Artists", cache: &cache, database: database)
                compilation.albumArtist = "Various Artists"
                compilation.isCompilation = true
                compilation.coverHash = nil
                try compilation.insert(database)
                guard let id = compilation.id else { continue }
                target = id
            }
            let others = albumIDs.subtracting([target])
            let marks = others.map { _ in "?" }.joined(separator: ",")
            // Обложка не теряется, если её нашли только у куска.
            try database.execute(
                sql: """
                    UPDATE album SET cover_hash = (
                        SELECT cover_hash FROM album WHERE id IN (\(marks))
                          AND cover_hash IS NOT NULL LIMIT 1)
                    WHERE id = ? AND cover_hash IS NULL
                    """,
                arguments: StatementArguments(Array(others) + [target]))
            let moved = members.filter { $0.album != target }.map(\.track)
            try database.execute(
                sql: """
                    UPDATE track SET album_id = ?
                    WHERE id IN (\(moved.map { _ in "?" }.joined(separator: ",")))
                    """,
                arguments: StatementArguments([target] + moved))
            vacated.formUnion(others)
        }
        guard !vacated.isEmpty else { return }
        try database.execute(
            sql: """
                DELETE FROM album
                WHERE id IN (\(vacated.map { _ in "?" }.joined(separator: ",")))
                  AND id NOT IN (SELECT album_id FROM track WHERE album_id IS NOT NULL)
                """,
            arguments: StatementArguments(Array(vacated)))
    }
}

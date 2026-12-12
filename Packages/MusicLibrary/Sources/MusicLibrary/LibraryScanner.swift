import EscapementCore
import Foundation
import GRDB

/// Scan progress for the sidebar strip (SPEC §5.2 — no modal windows).
public enum ScanProgress: Sendable {
    case enumerating(found: Int)
    case reading(done: Int, total: Int)
    case finished(ScanSummary)
}

public struct ScanSummary: Sendable, Equatable {
    public var added = 0
    public var updated = 0
    /// Файл узнан под новым путём (size+mtime) — id, плейлисты и история целы.
    public var moved = 0
    /// Файлов не найдено — треки помечены недоступными, а не удалены.
    public var unavailable = 0
    /// Файл вернулся на место — пометка снята.
    public var restored = 0
    /// Недоступные двойники, снятые после переезда файла в другой источник.
    public var deduplicated = 0
    public var unchanged = 0
    /// Paths that failed to read — the Problem files list.
    public var failed: [String] = []
}

/// Local-folder scanner (SPEC §5.2): security-scoped bookmarks, mtime+size
/// incrementality, parallel metadata reads, batched single-writer commits.
public actor LibraryScanner {
    public static let audioExtensions: Set<String> = [
        "flac", "m4a", "wav", "aiff", "aif", "dsf", "dff",
        "opus", "ogg", "mp3", "aac", "wv", "ape",
    ]
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "webp"]
    /// Имена файлов обложки в порядке убывания важности: front.jpg побеждает back.jpg.
    static let artFilters = ["front", "cover", "folder", "album"]
    static let batchSize = 500

    private let db: any DatabaseAccess
    private let covers: CoverCache
    private let logURL: URL

    /// Кэши разрешённых артистов/альбомов на время одного скана.
    private var artistCache: [String: Int64] = [:]
    private var albumCache: [String: Int64] = [:]
    /// Обложки из папок на время скана: путь директории → байты картинки.
    private var folderArtCache: [String: Data?] = [:]

    public init(db: any DatabaseAccess, covers: CoverCache, logURL: URL? = nil) {
        self.db = db
        self.covers = covers
        self.logURL =
            logURL
            ?? FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/Escapement/scan.log")
    }

    /// Строка трека глазами скана: чего хватает, чтобы решить судьбу файла,
    /// не вычитывая всю таблицу.
    struct KnownTrack: Codable, FetchableRecord {
        var id: Int64
        var relativePath: String
        var title: String
        var albumId: Int64?
        var fileSize: Int64?
        var modifiedAt: Date?
        var unavailable: Bool
        var cueStart: Double?
        /// Имя исполнителя строки — чтобы правка PERFORMER в листе была видна.
        var artistName: String?
        /// Отпечаток содержимого (F03); `nil` — строка старше миграции.
        var contentHash: String?

        static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy
            .convertFromSnakeCase
    }

    /// Строка для поиска двойников: подпись файла плюс имя и начало сегмента.
    struct Twin: Codable, FetchableRecord {
        var id: Int64
        var sourceId: String
        var relativePath: String
        var fileSize: Int64
        var modifiedAt: Date
        var cueStart: Double?
        var contentHash: String

        static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy
            .convertFromSnakeCase

        /// Строки без отпечатка не участвуют: тождество без него недоказуемо (F03).
        static func query(unavailable: Bool) -> String {
            """
            SELECT id, source_id, relative_path, file_size, modified_at, cue_start, content_hash
            FROM track WHERE unavailable = \(unavailable ? 1 : 0)
              AND file_size IS NOT NULL AND modified_at IS NOT NULL AND content_hash IS NOT NULL
            """
        }

        /// Подпись — та же, что у переезда (шаг 4): mtime до секунды, иначе копия
        /// с ФС другой точности не сворачивалась бы в живую строку.
        var key: String {
            let name = relativePath.split(separator: "/").last.map(String.init) ?? relativePath
            let signature = LibraryScanner.signature(
                size: fileSize, mtime: modifiedAt, hash: contentHash)
            return "\(signature)|\(cueStart ?? -1)|\(name)"
        }
    }

    /// Снимает строки в пользу выжившей: элементы плейлистов переезжают на
    /// неё, потом строки удаляются. Без переноса каскад `playlist_item` молча
    /// вычищал бы плейлисты — так терялось содержимое при дедупликации и
    /// перестройке CUE.
    static func retire(_ ids: [Int64], into survivor: Int64?, database: Database) throws {
        guard !ids.isEmpty else { return }
        if let survivor {
            let marks = ids.map { _ in "?" }.joined(separator: ",")
            try database.execute(
                sql: "UPDATE playlist_item SET track_id = ? WHERE track_id IN (\(marks))",
                arguments: StatementArguments([survivor] + ids))
        }
        try Track.deleteAll(database, keys: ids)
    }

    /// Лист и его дорожки, привязанные к аудиофайлу (D-013).
    struct CueContext: Sendable {
        var sheet: CueSheet
        var tracks: [CueSheet.Track]

        /// Файл режется на дорожки — рип диска одним куском. У листа «дорожка
        /// в файл» резать нечего: он остаётся только источником метаданных
        /// (у нетегированных рипов другого нет).
        var isSegmented: Bool {
            tracks.count > 1 || (tracks.first.map { $0.start > 0 } ?? false)
        }

        /// Сколько строк в базе даёт этот файл.
        var rowCount: Int { isSegmented ? tracks.count : 1 }

        /// Лист разошёлся с тем, что уже лежит в базе?
        ///
        /// Сравниваем разобранные значения, а не дату файла: архив, синхронизация
        /// или правка во время самого скана оставляют прежний mtime, и тогда новое
        /// название или сдвинутый INDEX не доезжали до базы никогда (R06,
        /// перепроверка аудита 13.09.2026).
        func diverges(from rows: [KnownTrack]) -> Bool {
            guard isSegmented else {
                guard let row = rows.first, let track = tracks.first else { return false }
                if let title = track.title, row.title != title { return true }
                if let performer = track.performer ?? sheet.performer, row.artistName != performer {
                    return true
                }
                return false
            }
            guard rows.count == tracks.count else { return true }
            let stored = rows.sorted { ($0.cueStart ?? 0) < ($1.cueStart ?? 0) }
            let ordered = tracks.sorted { $0.start < $1.start }
            for (row, track) in zip(stored, ordered) {
                // С точностью до кадра CD (1/75 с): обе стороны — в целые кадры,
                // и правка INDEX на один кадр видна, а округление Double — нет.
                // Полсекундный допуск терял десятки кадров (F02).
                if Self.frames(row.cueStart ?? -1) != Self.frames(track.start) { return true }
                if let title = track.title, row.title != title { return true }
                // Исполнитель строки — из дорожки или из шапки листа; строка без
                // того и другого берёт тег файла, и сравнивать её не с чем.
                if let performer = track.performer ?? sheet.performer, row.artistName != performer {
                    return true
                }
            }
            return false
        }

        private static func frames(_ seconds: Double) -> Int64 {
            Int64((seconds * 75).rounded())
        }
    }

    /// Разбирает найденные `.cue` и раскладывает их по путям аудиофайлов.
    ///
    /// Один лист описывает один диск, но ссылаться может на несколько файлов
    /// (рип «дорожка в файл»): каждый FILE получает свои дорожки. Пути,
    /// которых нет на диске, отбрасываются здесь же — дальше по коду CUE уже
    /// означает «файл существует».
    static func cueSegments(
        from cueURLs: [URL], root: URL,
        onDisk: [String: (url: URL, size: Int64, mtime: Date)]
    ) -> [String: CueContext] {
        var result: [String: CueContext] = [:]
        for cueURL in cueURLs {
            guard let sheet = (try? CueSheet.read(contentsOf: cueURL)) ?? nil else { continue }
            let directory = cueURL.deletingLastPathComponent()
            for file in sheet.files {
                guard !file.tracks.isEmpty,
                    let relative = locate(file.name, in: directory, root: root, onDisk: onDisk)
                else { continue }
                result[relative] = CueContext(sheet: sheet, tracks: file.tracks)
            }
        }
        return result
    }

    /// Путь аудиофайла из строки `FILE`.
    ///
    /// Лист пишут до конвертации: EAC ссылается на `.wav`, а на диске под тем
    /// же именем лежит `.flac`. Не нашли точного совпадения — ищем по основе
    /// имени среди звуковых расширений, иначе лист теряется вместе со всеми
    /// названиями дорожек.
    private static func locate(
        _ name: String, in directory: URL, root: URL,
        onDisk: [String: (url: URL, size: Int64, mtime: Date)]
    ) -> String? {
        let url = directory.appendingPathComponent(name)
        let exact = relativePath(of: url, root: root)
        if onDisk[exact] != nil { return exact }
        let base = url.deletingPathExtension()
        for ext in audioExtensions.sorted() {
            let candidate = relativePath(of: base.appendingPathExtension(ext), root: root)
            if onDisk[candidate] != nil { return candidate }
        }
        return nil
    }

    private static func relativePath(of url: URL, root: URL) -> String {
        String(url.path.dropFirst(root.path.count).drop(while: { $0 == "/" }))
    }

    // MARK: - Bookmarks (SPEC §5.2)

    public static func makeBookmark(for url: URL) throws -> Data {
        try url.bookmarkData(
            options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    public static func resolveBookmark(_ data: Data) throws -> URL {
        var stale = false
        let url = try URL(
            resolvingBookmarkData: data, options: [.withSecurityScope],
            relativeTo: nil, bookmarkDataIsStale: &stale)
        return url
    }

    // MARK: - Scan

    /// Полный/инкрементальный скан источника. Прогресс — колбэком; для UI
    /// есть обёртка scanStream(source:).
    @discardableResult
    public func scan(
        source: Source,
        onProgress: (@Sendable (ScanProgress) -> Void)? = nil
    ) async throws -> ScanSummary {
        guard let bookmark = source.bookmark else {
            throw PlaybackError.fileNotFound("source \(source.displayName) has no bookmark")
        }
        let rootURL = try Self.resolveBookmark(bookmark)
        let accessing = rootURL.startAccessingSecurityScopedResource()
        defer { if accessing { rootURL.stopAccessingSecurityScopedResource() } }

        artistCache.removeAll()
        albumCache.removeAll()
        folderArtCache.removeAll()
        var summary = ScanSummary()

        // 1. Обход дерева
        var onDisk: [String: (url: URL, size: Int64, mtime: Date)] = [:]
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        guard
            let enumerator = FileManager.default.enumerator(
                at: rootURL, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
        else {
            throw PlaybackError.fileNotFound(rootURL.path)
        }
        var cueURLs: [URL] = []
        /// Папки, где обход встретил картинку, — вместе с родительской: так
        /// папка альбома считается «с обложкой», когда сканы лежат вложенно.
        var artDirectories: Set<String> = []
        while let next = enumerator.nextObject() {
            guard let url = next as? URL else { continue }
            let ext = url.pathExtension.lowercased()
            if ext == "cue" {
                cueURLs.append(url)
                continue
            }
            if Self.imageExtensions.contains(ext) {
                let directory = url.deletingLastPathComponent()
                artDirectories.insert(directory.path)
                artDirectories.insert(directory.deletingLastPathComponent().path)
                continue
            }
            guard Self.audioExtensions.contains(ext) else { continue }
            let values = try? url.resourceValues(forKeys: Set(keys))
            guard values?.isRegularFile == true else { continue }
            let relative = String(url.path.dropFirst(rootURL.path.count).drop(while: { $0 == "/" }))
            onDisk[relative] = (
                url, Int64(values?.fileSize ?? 0), values?.contentModificationDate ?? .distantPast
            )
            if onDisk.count % 1000 == 0 {
                onProgress?(.enumerating(found: onDisk.count))
            }
        }
        onProgress?(.enumerating(found: onDisk.count))

        // 1b. CUE-листы: рип диска одним файлом плюс границы дорожек (D-013).
        //     Лист, чей аудиофайл не найден, молча пропускается — рядом с
        //     .cue часто лежит ссылка на .wav, которого давно нет.
        let cues = Self.cueSegments(from: cueURLs, root: rootURL, onDisk: onDisk)

        // 2. Что уже в базе. Путь больше не ключ: у рипа с CUE на один файл
        //    приходится столько строк, сколько в листе дорожек.
        let knownRows: [KnownTrack] = try await db.reader.read { database in
            try KnownTrack.fetchAll(
                database,
                sql: """
                    SELECT id, relative_path, title, album_id, file_size, modified_at, unavailable, cue_start,
                           content_hash,
                           (SELECT name FROM artist WHERE artist.id = track.artist_id) AS artist_name
                    FROM track WHERE source_id = ?
                    """,
                arguments: [source.id])
        }
        let known: [String: [KnownTrack]] = Dictionary(grouping: knownRows, by: \.relativePath)
        // Альбомы, оставшиеся без обложки: их файлы перечитываем даже
        // нетронутыми, если картинка в папке всё-таки есть — она могла приехать
        // после скана или начать находиться (папка сканов). Нет картинки рядом
        // — нет и перечитывания.
        // Кэш обложек живёт в ~/Library/Caches — его чистит система или
        // «чистильщик», а cover_hash в базе остаётся висячим и альбом навсегда
        // считается с обложкой. Такие альбомы этого источника обнуляем и
        // перечитываем даже без картинки рядом: она может быть в теге. Не
        // нашлась нигде — пустой хеш даёт синку сервера досыпать свою.
        // ponytail: прерванный скан оставит альбом без обложки до появления
        // картинки в папке; хранить «потерянные» отдельно, если это всплывёт.
        let lostCovers = try await dropLostCovers(source: source)
        let coverlessAlbums: Set<Int64> = try await db.reader.read { database in
            Set(try Int64.fetchAll(database, sql: "SELECT id FROM album WHERE cover_hash IS NULL"))
        }

        // 3. Инкрементальность: только новые и изменённые (mtime или size)
        var toRead: [(relative: String, url: URL, existingID: Int64?, hash: String?)] = []
        /// Вернувшиеся файлы — снять пометку недоступности.
        var restoredIDs: [Int64] = []
        /// Нетронутые файлы, чьи строки старше миграции v4: отпечаток досыпаем
        /// без перечитывания тегов, иначе они никогда не научатся переезжать.
        var unfingerprinted: [(url: URL, ids: [Int64])] = []
        /// Файлы, у которых пропал (или перестал резать) лист: в базе лежат
        /// сегменты, а писать надо одну строку. Лишние строки уйдут при записи
        /// — вместе с переносом ссылок плейлистов на выжившую.
        var collapsing: Set<String> = []
        for (relative, info) in onDisk {
            let rows = known[relative] ?? []
            if !rows.isEmpty {
                let sameSize = rows[0].fileSize == info.size
                let sameTime =
                    rows[0].modifiedAt.map {
                        abs($0.timeIntervalSince(info.mtime)) < 1.0
                    } ?? false
                // Файл не тронут, но рядом появился (или пропал) CUE-лист —
                // строк в базе столько же, сколько дорожек в листе, только
                // если разбор уже случился. Иначе перечитываем.
                let expected = cues[relative]?.rowCount ?? 1
                // Лист «дорожка в файл» мог приехать позже самих файлов: строк
                // столько же, а названия из листа в строке ещё нет.
                let cueTitle = cues[relative].flatMap {
                    $0.isSegmented ? nil : $0.tracks.first?.title
                }
                let directory = info.url.deletingLastPathComponent().path
                let needsCover =
                    (rows[0].albumId.map(coverlessAlbums.contains) ?? false)
                    && (artDirectories.contains(directory)
                        || rows[0].albumId.map(lostCovers.contains) == true)
                // Лист разошёлся с базой — перечитываем, даже если аудиофайл и
                // число строк те же: иначе новое название или сдвинутый INDEX
                // никогда не доедут до базы.
                let sheetDiverged = cues[relative].map { $0.diverges(from: rows) } ?? false
                if sameSize && sameTime && rows.count == expected, !needsCover, !sheetDiverged,
                    cueTitle == nil || cueTitle == rows[0].title
                {
                    summary.unchanged += rows.count
                    restoredIDs.append(contentsOf: rows.filter(\.unavailable).map(\.id))
                    let blank = rows.filter { $0.contentHash == nil }.map(\.id)
                    if !blank.isEmpty { unfingerprinted.append((info.url, blank)) }
                    continue
                }
                if cues[relative]?.isSegmented == true {
                    // Сегменты CUE сопоставляются по началу дорожки при записи.
                    toRead.append((relative, info.url, nil, nil))
                } else {
                    // Обычный трек: id строки «весь файл» сохраняем вместе с
                    // плейлистами и историей. Если файл раньше был порезан
                    // листом, первый сегмент становится этой строкой, остальные
                    // сворачиваются в неё при записи.
                    let whole = rows.first { $0.cueStart == nil }
                    let firstSegment = rows.filter { $0.cueStart != nil }
                        .min { ($0.cueStart ?? 0) < ($1.cueStart ?? 0) }
                    if whole == nil || rows.count > 1 { collapsing.insert(relative) }
                    toRead.append((relative, info.url, (whole ?? firstSegment)?.id, nil))
                }
            } else {
                toRead.append((relative, info.url, nil, nil))
            }
        }

        // 3b. Досыпка отпечатков строкам старше миграции v4 — один раз на
        //     библиотеку, по 64 КиБ на файл.
        //     ponytail: последовательно; на десятках тысяч файлов — в TaskGroup.
        if !unfingerprinted.isEmpty {
            let stamped = unfingerprinted.compactMap { item in
                ContentHash.compute(url: item.url).map { (hash: $0, ids: item.ids) }
            }
            try await db.writer.write { database in
                for item in stamped {
                    try database.execute(
                        sql: """
                            UPDATE track SET content_hash = ?
                            WHERE id IN (\(item.ids.map { _ in "?" }.joined(separator: ",")))
                            """,
                        arguments: StatementArguments([item.hash] + item.ids.map { $0 }))
                }
            }
        }

        /// Отпечаток нового файла — считается лениво, только когда есть с чем
        /// сравнивать; результат едет дальше в запись строки.
        func fingerprint(_ index: Int) -> String? {
            if let hash = toRead[index].hash { return hash }
            let hash = ContentHash.compute(url: toRead[index].url)
            toRead[index].hash = hash
            return hash
        }

        // 4. Пропавшие пути: сначала ищем перенос — тот же size+mtime и тот же
        //    отпечаток содержимого под новым именем. Узнали → трек сохраняет
        //    id (а с ним плейлисты и историю), просто меняет путь. Не узнали →
        //    помечаем недоступным, не удаляем: том мог быть отключён (D-002),
        //    файл может вернуться. Строка без отпечатка не узнаётся (F03).
        var missing = known.filter { onDisk[$0.key] == nil }.flatMap(\.value)
        if !missing.isEmpty {
            var newIndexBySignature: [String: Int] = [:]
            for (index, item) in toRead.enumerated() where item.existingID == nil {
                if let info = onDisk[item.relative], cues[item.relative]?.isSegmented != true,
                    let hash = fingerprint(index)
                {
                    newIndexBySignature[
                        Self.signature(size: info.size, mtime: info.mtime, hash: hash)] = index
                }
            }
            var stillMissing: [KnownTrack] = []
            for candidate in missing {
                // Сегменты одного файла делят подпись на всех: узнать по ней
                // переезд нельзя. Переехавший рип с CUE войдёт заново, а
                // прежние строки погасит уборка двойников ниже.
                guard candidate.cueStart == nil,
                    let size = candidate.fileSize, let mtime = candidate.modifiedAt,
                    let hash = candidate.contentHash,
                    let index =
                        newIndexBySignature
                        .removeValue(forKey: Self.signature(size: size, mtime: mtime, hash: hash))
                else {
                    stillMissing.append(candidate)
                    continue
                }
                toRead[index].existingID = candidate.id
                summary.moved += 1
            }
            missing = stillMissing
        }

        // 4b. Файл мог переехать в ДРУГОЙ источник — так бывает, когда папки
        //     источников разложены по направлениям музыки. В базе он висит
        //     недоступным под старым источником; узнаём по той же подписи и
        //     забираем строку себе: id, плейлисты и история переживают переезд,
        //     призрак в прежнем источнике не остаётся. Только при совпадении
        //     отпечатка: сирота без него остаётся сиротой (F03).
        //     Сегменты CUE делят подпись файла на всех (как в шаге 4): ни
        //     сирота-сегмент, ни порезанный листом новичок по ней не узнаются,
        //     иначе целый файл забрал бы id одной дорожки (аудит Codex S25).
        let arrivalIndices = toRead.indices.filter {
            toRead[$0].existingID == nil && onDisk[toRead[$0].relative] != nil
                && cues[toRead[$0].relative]?.isSegmented != true
        }
        if !arrivalIndices.isEmpty {
            let orphans: [KnownTrack] = try await db.reader.read { database in
                try KnownTrack.fetchAll(
                    database,
                    sql: """
                        SELECT id, relative_path, title, album_id, file_size, modified_at, unavailable,
                               content_hash
                        FROM track WHERE unavailable = 1 AND source_id <> ?
                          AND content_hash IS NOT NULL AND cue_start IS NULL
                        """,
                    arguments: [source.id])
            }
            var orphanBySignature: [String: Int64] = [:]
            for orphan in orphans {
                guard let size = orphan.fileSize, let mtime = orphan.modifiedAt,
                    let hash = orphan.contentHash
                else { continue }
                orphanBySignature[Self.signature(size: size, mtime: mtime, hash: hash)] = orphan.id
            }
            for index in arrivalIndices where !orphanBySignature.isEmpty {
                guard let info = onDisk[toRead[index].relative], let hash = fingerprint(index),
                    let id = orphanBySignature.removeValue(
                        forKey: Self.signature(size: info.size, mtime: info.mtime, hash: hash))
                else { continue }
                toRead[index].existingID = id
                summary.moved += 1
            }
        }

        if !missing.isEmpty {
            let ids = missing.map(\.id)
            try await db.writer.write { database in
                try database.execute(
                    sql: """
                        UPDATE track SET unavailable = 1
                        WHERE id IN (\(ids.map { _ in "?" }.joined(separator: ",")))
                        """,
                    arguments: StatementArguments(ids))
            }
            summary.unavailable = ids.count
        }
        let restored = restoredIDs
        if !restored.isEmpty {
            try await db.writer.write { database in
                try database.execute(
                    sql: """
                        UPDATE track SET unavailable = 0
                        WHERE id IN (\(restored.map { _ in "?" }.joined(separator: ",")))
                        """,
                    arguments: StatementArguments(restored))
            }
            summary.restored = restored.count
        }

        // 5. Параллельное чтение метаданных + батчевая запись
        let total = toRead.count
        var done = 0
        var batch: [(relative: String, existingID: Int64?, hash: String?, meta: FileMetadata)] =
            []

        try await withThrowingTaskGroup(
            of: (String, Int64?, String?, Result<FileMetadata, Error>).self
        ) { group in
            var nextIndex = 0
            let width = ProcessInfo.processInfo.activeProcessorCount
            var inFlight = 0

            func addNext() {
                guard nextIndex < toRead.count else { return }
                let item = toRead[nextIndex]
                nextIndex += 1
                inFlight += 1
                group.addTask {
                    let hash = item.hash ?? ContentHash.compute(url: item.url)
                    let result = Result { try MetadataReader.read(url: item.url) }
                    return (item.relative, item.existingID, hash, result)
                }
            }
            for _ in 0..<width { addNext() }

            while inFlight > 0 {
                guard let (relative, existingID, hash, result) = try await group.next() else {
                    break
                }
                inFlight -= 1
                addNext()
                done += 1
                if done % 50 == 0 || done == total {
                    onProgress?(.reading(done: done, total: total))
                }
                switch result {
                case .success(let meta):
                    // Без отпечатка строка не переезжает и не сливается (F03);
                    // нетронутый файл получит его на следующем скане (3b).
                    if hash == nil { log("no fingerprint: \(relative)") }
                    batch.append((relative, existingID, hash, meta))
                    if batch.count >= Self.batchSize {
                        try await commit(
                            batch: batch, cues: cues, collapsing: collapsing, source: source,
                            summary: &summary)
                        batch.removeAll(keepingCapacity: true)
                    }
                case .failure(let error):
                    summary.failed.append(relative)
                    log("problem file: \(relative) — \(error)")
                }
            }
        }
        if !batch.isEmpty {
            try await commit(
                batch: batch, cues: cues, collapsing: collapsing, source: source,
                summary: &summary)
        }

        // 6. Уборка двойников. Пункт 4b ловит переезд, только когда старый
        //    источник просканирован раньше нового. При обратном порядке файл
        //    успевает войти новой строкой, а старая остаётся недоступной —
        //    два трека на один файл. Совпали подпись, имя файла и разные
        //    источники, причём живой экземпляр найден → недоступный
        //    сворачивается в живой: плейлисты переезжают, строка уходит.
        //    Имя файла и отпечаток содержимого в ключе — чтобы два разных
        //    файла одного размера и времени не сливались по слабой подписи;
        //    строка без отпечатка в уборку не попадает вовсе (F03).
        summary.deduplicated = try await db.writer.write { database -> Int in
            let ghosts = try Twin.fetchAll(database, sql: Twin.query(unavailable: true))
            guard !ghosts.isEmpty else { return 0 }
            var liveByKey: [String: Twin] = [:]
            for twin in try Twin.fetchAll(database, sql: Twin.query(unavailable: false)) {
                if liveByKey[twin.key] == nil { liveByKey[twin.key] = twin }
            }
            var merged = 0
            for ghost in ghosts {
                guard let live = liveByKey[ghost.key], live.sourceId != ghost.sourceId
                else { continue }
                try Self.retire([ghost.id], into: live.id, database: database)
                merged += 1
            }
            return merged
        }

        try await db.writer.write { database in
            try database.execute(
                sql: "UPDATE source SET last_scan_at = ? WHERE id = ?",
                arguments: [Date(), source.id])
            try FolderAlbums.run(database, sourceID: source.id)
            try ArtistTidy.run(database)
        }
        log(
            "scan \(source.displayName): +\(summary.added) ~\(summary.updated) →\(summary.moved) ?\(summary.unavailable) ↩\(summary.restored) ×\(summary.deduplicated) =\(summary.unchanged) !\(summary.failed.count)"
        )
        onProgress?(.finished(summary))
        return summary
    }

    /// AsyncStream-обёртка для UI (TASKS фазы 4).
    public nonisolated func scanStream(source: Source) -> AsyncThrowingStream<ScanProgress, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    _ = try await self.scan(source: source) { progress in
                        continuation.yield(progress)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Whether any album's cover is missing from the cache (purged under the
    /// app). The app rescans on launch when it is: a scan restores them.
    public func hasLostCovers() async throws -> Bool {
        let hashes = try await db.reader.read { database in
            try String.fetchAll(
                database,
                sql: "SELECT DISTINCT cover_hash FROM album WHERE cover_hash IS NOT NULL")
        }
        return hashes.contains { covers.url(hash: $0) == nil }
    }

    /// Обнуляет cover_hash альбомов источника, чьего файла нет в кэше;
    /// возвращает их id.
    private func dropLostCovers(source: Source) async throws -> Set<Int64> {
        let withCover: [(id: Int64, hash: String)] = try await db.reader.read { database in
            try Row.fetchAll(
                database,
                sql: """
                    SELECT DISTINCT album.id, album.cover_hash FROM album
                    JOIN track ON track.album_id = album.id
                    WHERE track.source_id = ? AND album.cover_hash IS NOT NULL
                    """,
                arguments: [source.id]
            ).map { ($0[0], $0[1]) }
        }
        let lost = Set(withCover.filter { covers.url(hash: $0.hash) == nil }.map(\.id))
        guard !lost.isEmpty else { return lost }
        let ids = lost.map(String.init).joined(separator: ",")
        try await db.writer.write { database in
            try database.execute(sql: "UPDATE album SET cover_hash = NULL WHERE id IN (\(ids))")
        }
        log("covers lost from cache: \(lost.count) albums, rereading")
        return lost
    }

    // MARK: - Запись батча (одна транзакция, SPEC §5.2)

    private func commit(
        batch: [(relative: String, existingID: Int64?, hash: String?, meta: FileMetadata)],
        cues: [String: CueContext],
        collapsing: Set<String>,
        source: Source,
        summary: inout ScanSummary
    ) async throws {
        // Снимки кэшей внутрь Sendable-замыкания, результат — наружу.
        let artistsSnapshot = artistCache
        let albumsSnapshot = albumCache
        let coverCache = covers
        let batchValues = batch.map { item in
            (
                item.relative, item.existingID, item.hash, item.meta,
                onDiskValues(for: item.relative, source: source),
                item.meta.embeddedCover == nil
                    ? folderArt(for: item.relative, source: source) : nil
            )
        }

        let result: (added: Int, updated: Int, artists: [String: Int64], albums: [String: Int64]) =
            try await db.writer.write { database in
                var artists = artistsSnapshot
                var albums = albumsSnapshot
                var added = 0
                var updated = 0
                for (relative, existingID, hash, meta, diskValues, folderCover) in batchValues {
                    let item = (relative: relative, existingID: existingID, meta: meta)
                    let values = diskValues
                    // Лист главнее тегов файла: у рипа одним куском теги
                    // описывают весь диск, а названия дорожек есть только в CUE.
                    let cue = cues[relative]
                    let meta = item.meta
                    // Лист, ни одна дорожка которого не попадает в файл, —
                    // от другого рипа или битый. Строки файла остаются как
                    // были: иначе уборка ниже удалила бы их вместе с местами
                    // в плейлистах (аудит Codex S25). Новый файл с таким листом
                    // ждёт исправленного листа.
                    if let cue, cue.isSegmented, meta.duration > 0,
                        !cue.tracks.contains(where: { $0.start < meta.duration })
                    {
                        continue
                    }
                    // Лист «дорожка в файл»: резать нечего, но название и
                    // исполнитель дорожки есть только в нём.
                    let cueTrack = cue?.isSegmented == false ? cue?.tracks.first : nil
                    let albumTitleTag = cue?.sheet.title ?? meta.albumTitle
                    let artistTag = cueTrack?.performer ?? cue?.sheet.performer ?? meta.artist
                    let yearTag = cue?.sheet.date ?? meta.year
                    // Тег важнее файла в папке (SPEC §5.4).
                    let cover = meta.embeddedCover ?? folderCover

                    // Артист трека
                    let trackArtistID = try Self.resolveArtist(
                        name: artistTag,
                        cache: &artists, database: database)

                    // Album artist по правилам §5.3
                    let albumArtistName =
                        cue?.sheet.performer ?? meta.albumArtistTag
                        ?? (meta.isCompilationTagged ? "Various Artists" : artistTag)
                    let albumArtistID = try Self.resolveArtist(
                        name: albumArtistName,
                        cache: &artists, database: database)

                    // Альбом
                    var albumID: Int64?
                    if let albumTitle = albumTitleTag {
                        let key = "\(albumArtistName ?? "")\u{1F}\(albumTitle)"
                        if let cached = albums[key] {
                            albumID = cached
                        } else {
                            let sortTitle = meta.albumSortTag ?? Normalize.sortName(for: albumTitle)
                            var album =
                                try Album
                                .filter(Column("sort_title") == sortTitle)
                                .filter(Column("artist_id") == albumArtistID)
                                .fetchOne(database)
                            if album == nil {
                                var new = Album(
                                    title: albumTitle, sortTitle: sortTitle,
                                    artistId: albumArtistID,
                                    albumArtist: albumArtistName, year: yearTag, date: meta.date,
                                    discCount: nil, isCompilation: meta.isCompilationTagged)
                                if let cover, let hash = try? coverCache.store(cover) {
                                    new.coverHash = hash
                                }
                                try new.insert(database)
                                album = new
                            } else if album?.coverHash == nil, let cover,
                                let hash = try? coverCache.store(cover)
                            {
                                // Альбом уже был без обложки — досыпаем найденную.
                                album?.coverHash = hash
                                try album?.update(database)
                            }
                            albumID = album?.id
                            if let id = album?.id { albums[key] = id }
                        }
                    }

                    if let cue, cue.isSegmented {
                        // Рип с CUE: строк столько, сколько дорожек в листе.
                        // Прежние строки этого файла узнаются по началу
                        // сегмента — так правка листа не плодит двойников и не
                        // теряет id (а с ним плейлисты и историю).
                        let rowsForPath =
                            try Track
                            .filter(Column("source_id") == source.id)
                            .filter(Column("relative_path") == item.relative)
                            .fetchAll(database)
                        var existing: [Double: Track] = [:]
                        var whole: Track?
                        for row in rowsForPath {
                            if let start = row.cueStart {
                                existing[start] = row
                            } else {
                                whole = row
                            }
                        }
                        // Дорожки за концом файла — лист от другого рипа или
                        // битый: регион отдал бы пустоту. Пропускаем.
                        // ponytail: строк тогда меньше, чем дорожек в листе, и
                        // этот файл перечитывается каждым сканом — один файл.
                        let entries = cue.tracks.filter {
                            meta.duration <= 0 || $0.start < meta.duration
                        }
                        var written: [(start: Double, id: Int64)] = []
                        for entry in entries {
                            let end = entry.end
                            let performer = entry.performer ?? artistTag
                            let artistID = try Self.resolveArtist(
                                name: performer, cache: &artists,
                                database: database)
                            // Строка «весь файл» становится первой дорожкой:
                            // её id, а с ним плейлисты и история, переживают
                            // появление листа.
                            var reuse = existing[entry.start]?.id
                            if reuse == nil, written.isEmpty, let wholeID = whole?.id {
                                reuse = wholeID
                                whole = nil
                            }
                            var segment = Track(
                                id: reuse,
                                sourceId: source.id,
                                relativePath: item.relative,
                                fileSize: values.size,
                                modifiedAt: values.mtime,
                                title: entry.title ?? "\(meta.title) (\(entry.number))",
                                artistId: artistID,
                                albumId: albumID,
                                trackNo: entry.number,
                                discNo: meta.discNo,
                                duration: (end ?? meta.duration) - entry.start,
                                codec: meta.codec,
                                sampleRate: meta.sampleRate,
                                bitDepth: meta.bitDepth,
                                channels: meta.channels,
                                bitrate: meta.bitrate,
                                replaygainTrack: meta.replaygainTrack,
                                replaygainAlbum: meta.replaygainAlbum,
                                cueStart: entry.start,
                                cueEnd: end,
                                contentHash: hash,
                                discSubtitle: meta.discSubtitle)
                            if segment.id != nil {
                                try segment.update(database)
                                updated += 1
                            } else {
                                try segment.insert(database)
                                added += 1
                            }
                            if let id = segment.id { written.append((entry.start, id)) }
                        }
                        // Строки без дорожки: исчезнувшие из листа сегменты и
                        // не пристроенный «весь файл». Ссылки плейлистов
                        // переезжают на дорожку, в которую попадает их прежнее
                        // начало, — а не пропадают каскадом.
                        let survivors = written.sorted { $0.start < $1.start }
                        let kept = Set(survivors.map(\.id))
                        for row in rowsForPath {
                            guard let id = row.id, !kept.contains(id) else { continue }
                            let start = row.cueStart ?? 0
                            let survivor = survivors.last { $0.start <= start } ?? survivors.first
                            try Self.retire([id], into: survivor?.id, database: database)
                        }
                        continue
                    }

                    var track = Track(
                        id: item.existingID,
                        sourceId: source.id,
                        relativePath: item.relative,
                        fileSize: values.size,
                        modifiedAt: values.mtime,
                        title: cueTrack?.title ?? meta.title,
                        artistId: trackArtistID,
                        albumId: albumID,
                        trackNo: cueTrack?.number ?? meta.trackNo,
                        discNo: meta.discNo,
                        duration: meta.duration,
                        codec: meta.codec,
                        sampleRate: meta.sampleRate,
                        bitDepth: meta.bitDepth,
                        channels: meta.channels,
                        bitrate: meta.bitrate,
                        replaygainTrack: meta.replaygainTrack,
                        replaygainAlbum: meta.replaygainAlbum,
                        contentHash: hash,
                        discSubtitle: meta.discSubtitle)
                    if item.existingID != nil {
                        try track.update(database)
                        updated += 1
                    } else {
                        try track.insert(database)
                        added += 1
                    }
                    // Лист пропал: остальные сегменты сворачиваются в эту
                    // строку, их элементы плейлистов — вместе с ними. Иначе
                    // альбом показывал бы дорожки и целый файл разом, а
                    // следующий скан падал бы на UNIQUE по пути.
                    if collapsing.contains(item.relative), let keep = track.id {
                        let leftovers = try Int64.fetchAll(
                            database,
                            sql:
                                "SELECT id FROM track WHERE source_id = ? AND relative_path = ? AND id <> ?",
                            arguments: [source.id, item.relative, keep])
                        try Self.retire(leftovers, into: keep, database: database)
                    }
                }
                return (added, updated, artists, albums)
            }
        artistCache = result.artists
        albumCache = result.albums
        summary.added += result.added
        summary.updated += result.updated
    }

    /// Подпись файла для распознавания переноса: размер + mtime с точностью
    /// до секунды (mv сохраняет оба) + отпечаток содержимого (F03) — без него
    /// два разных файла одного размера и времени получали чужой id.
    fileprivate static func signature(size: Int64, mtime: Date, hash: String) -> String {
        "\(size)-\(Int(mtime.timeIntervalSince1970.rounded()))-\(hash)"
    }

    /// Обложка из папки трека, кэш на директорию (тег важнее, зовётся только
    /// когда встроенной картинки нет).
    private func folderArt(for relative: String, source: Source) -> Data? {
        guard let bookmark = source.bookmark,
            let root = try? Self.resolveBookmark(bookmark)
        else { return nil }
        let directory = root.appendingPathComponent(relative).deletingLastPathComponent()
        if let cached = folderArtCache[directory.path] { return cached }
        let data = Self.folderArt(in: directory) ?? Self.folderArtInSubdirectories(of: directory)
        folderArtCache[directory.path] = data
        return data
    }

    /// Обложка из вложенной папки — у рипов картинки часто лежат отдельно
    /// («Сканы», «Scans», «Artwork»), а в самой папке альбома их нет вовсе.
    /// Спускаемся ровно на уровень: глубже начинается чужое дерево.
    static func folderArtInSubdirectories(of directory: URL) -> Data? {
        guard
            let entries = try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles])
        else { return nil }
        for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard (try? entry.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true,
                let art = folderArt(in: entry)
            else { continue }
            return art
        }
        return nil
    }

    /// Выбор картинки в директории: фильтры имён по важности, затем имя без
    /// уточнения и без номера страницы, среди совпавших — самый большой файл.
    /// Совпадений нет — самая большая из всех.
    static func folderArt(in directory: URL) -> Data? {
        guard
            let entries = try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.fileSizeKey],
                options: [.skipsHiddenFiles])
        else { return nil }
        let images = entries.filter { imageExtensions.contains($0.pathExtension.lowercased()) }
        guard !images.isEmpty else { return nil }

        var candidates: [URL] = []
        for filter in artFilters {
            candidates = images.filter {
                $0.deletingPathExtension().lastPathComponent.lowercased().contains(filter)
            }
            if !candidates.isEmpty { break }
        }
        // Развёртка сканов подписана однообразно: лицо диска — имя без
        // уточнения в скобках и без номера страницы («Nocturnal.jpg» против
        // «Nocturnal (back).jpg» и «Nocturnal 003.jpg»). Размер тут врёт:
        // разворот буклета тяжелее лицевой стороны.
        if candidates.isEmpty {
            candidates = images.filter { url in
                let name = url.deletingPathExtension().lastPathComponent
                return !name.contains("(") && !(name.last?.isNumber ?? true)
            }
        }
        if candidates.isEmpty { candidates = images }

        let biggest = candidates.max { left, right in
            let leftSize = (try? left.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            let rightSize = (try? right.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return leftSize < rightSize
        }
        return biggest.flatMap { try? Data(contentsOf: $0) }
    }

    /// mtime/size для записи в БД — повторный stat дешевле таскания через TaskGroup.
    private func onDiskValues(
        for relative: String, source: Source
    ) -> (size: Int64?, mtime: Date?) {
        guard let bookmark = source.bookmark,
            let root = try? Self.resolveBookmark(bookmark)
        else { return (nil, nil) }
        let url = root.appendingPathComponent(relative)
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        return (values?.fileSize.map(Int64.init), values?.contentModificationDate)
    }

    static func resolveArtist(
        name: String?, cache: inout [String: Int64], database: Database
    ) throws -> Int64? {
        guard let name, !name.isEmpty else { return nil }
        // Ключ — только имя: сырой ARTISTSORT давал второй ключ тому же
        // артисту, и у дорожки и альбома выходили разные строки (S23).
        let sortName = Normalize.sortName(for: name)
        if let cached = cache[sortName] { return cached }
        if let existing = try Artist.filter(Column("sort_name") == sortName).fetchOne(database) {
            cache[sortName] = existing.id
            return existing.id
        }
        var artist = Artist(name: name, sortName: sortName)
        try artist.insert(database)
        cache[sortName] = artist.id
        return artist.id
    }

    // MARK: -

    private func log(_ message: String) {
        Log.library.info("\(message, privacy: .public)")
        let line = "[\(ISO8601DateFormatter().string(from: Date()))] \(message)\n"
        if let data = line.data(using: .utf8) {
            try? FileManager.default.createDirectory(
                at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let handle = try? FileHandle(forWritingTo: logURL) {
                handle.seekToEndOfFile()
                handle.write(data)
                try? handle.close()
            } else {
                try? data.write(to: logURL)
            }
        }
    }
}

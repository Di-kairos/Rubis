import EscapementCore
import Foundation

/// Список альбомов для «Цифрового ковчега» Offline Kit — контракт
/// `ark-album-list` v1 (ark-hub D-006, Rubis D-026).
///
/// В файл уходят только артист, название и год. Ни путей, ни треков, ни
/// источников, ни дат: файл покидает плеер, и в нём нет ничего, кроме того,
/// что владелец видит на экране просмотра.
public enum ArkAlbumList {
    /// Пределы контракта. Экспорт проверяет их до записи: файл, который
    /// импорт отвергнет целиком, не создаётся.
    public static let maxFileBytes = 8_388_608
    public static let maxAlbums = 20_000
    public static let maxStringLength = 300
    public static let years = 1000...2100

    public struct Entry: Codable, Hashable, Sendable {
        public let artist: String
        public let title: String
        /// `nil` — год неизвестен; в файл ключ не пишется.
        public let year: Int?

        public init(artist: String, title: String, year: Int?) {
            self.artist = artist
            self.title = title
            self.year = year
        }
    }

    public struct Selection: Equatable, Sendable {
        /// Без дублей, отсортировано по артисту, названию, году.
        public let entries: [Entry]
        /// Альбомы без названия или артиста, длиннее предела контракта или с
        /// управляющими символами направления текста.
        public let skipped: Int
    }

    public enum Failure: Error, Equatable {
        case tooManyAlbums(Int)
        case fileTooLarge(Int)
    }

    /// Отбирает поля и нормализует список. Альбомы на входе — уже
    /// отобранные по наличию локальных треков
    /// (`AlbumRepository.withAvailableLocalTracks()`).
    ///
    /// Название альбома сканер берёт только из тега альбома (без него альбом не
    /// заводится), артиста — из тегов; из имени файла поля альбома не
    /// выводятся, поэтому «выведено из файла» сводится к «пусто».
    public static func select(albums: [Album], artistNames: [Int64: String]) -> Selection {
        var seen = Set<Entry>()
        var entries: [Entry] = []
        var skipped = 0
        for album in albums {
            // Artist.name — только если тега альбомного артиста нет; негодный
            // тег пропускает альбом, а не подменяет артиста.
            let tag = album.albumArtist.flatMap { isBlank($0) ? nil : $0 }
            guard let title = clean(album.title),
                let artist = clean(tag ?? album.artistId.flatMap { artistNames[$0] })
            else {
                skipped += 1
                continue
            }
            let entry = Entry(
                artist: artist, title: title,
                year: album.year.flatMap { years.contains($0) ? $0 : nil })
            if seen.insert(entry).inserted { entries.append(entry) }
        }
        entries.sort(by: precedes)
        return Selection(entries: entries, skipped: skipped)
    }

    /// Файл контракта. Ключи отсортированы, как в эталоне.
    public static func encode(_ entries: [Entry]) throws -> Data {
        guard entries.count <= maxAlbums else { throw Failure.tooManyAlbums(entries.count) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(
            Document(albums: entries, format: "ark-album-list", generator: "Rubis", version: 1))
        guard data.count <= maxFileBytes else { throw Failure.fileTooLarge(data.count) }
        return data
    }

    private struct Document: Encodable {
        let albums: [Entry]
        let format: String
        let generator: String
        let version: Int
    }

    /// NFC, без крайних пробелов; пустое, длиннее предела или с bidi-символами — `nil`.
    static func clean(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .precomposedStringWithCanonicalMapping
        // `count` — графемные кластеры, как считает контракт.
        guard !value.isEmpty, value.count <= maxStringLength,
            !value.unicodeScalars.contains(where: isBidiControl)
        else { return nil }
        return value
    }

    private static func isBlank(_ s: String) -> Bool {
        s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// U+202A–202E, U+2066–2069: импорт ковчега отвергает их, а в окне
    /// просмотра они переворачивают текст — владелец увидел бы не то, что в файле.
    private static func isBidiControl(_ s: Unicode.Scalar) -> Bool {
        (0x202A...0x202E).contains(s.value) || (0x2066...0x2069).contains(s.value)
    }

    /// Сравнение строк Swift не зависит от локали Mac: один и тот же
    /// список даёт один и тот же файл на любой машине. Порядок БД не утекает.
    static func precedes(_ a: Entry, _ b: Entry) -> Bool {
        if a.artist != b.artist { return a.artist < b.artist }
        if a.title != b.title { return a.title < b.title }
        switch (a.year, b.year) {
        case (nil, .some): return true
        case (.some(let x), .some(let y)): return x < y
        default: return false
        }
    }
}

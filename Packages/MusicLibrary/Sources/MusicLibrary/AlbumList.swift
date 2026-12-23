import EscapementCore
import Foundation
import GRDB

/// One row of the Albums list view: the album plus aggregates over its tracks.
public struct AlbumListRow: Identifiable, Equatable, Sendable {
    public let album: Album
    /// Album artist tag, else the linked artist's name; empty when unknown.
    public let artist: String
    public let trackCount: Int
    /// Sum of track durations, seconds.
    public let duration: Double
    /// "FLAC · 96", "Mixed" when tracks disagree, empty when the rate is unknown.
    public let format: String

    /// "FLAC · 96" for PCM; DSD is named by its multiple of 2.8224 MHz
    /// ("DSD256"), since "DSF · 11289.6" reads as noise.
    static func formatLabel(codec: String, sampleRate: Int) -> String {
        let dsd64 = 2_822_400
        if ["dsf", "dff"].contains(codec.lowercased()), sampleRate % dsd64 == 0 {
            // Divide first: a rate from a server can be any integer, and
            // multiplying first would trap on overflow.
            return "DSD\(64 * (sampleRate / dsd64))"
        }
        return "\(codec.uppercased()) · \(String(format: "%g", Double(sampleRate) / 1000))"
    }

    /// Rows come from the database, where the id is always set.
    public var id: Int64 { album.id ?? -1 }

    public init(album: Album, artist: String, trackCount: Int, duration: Double, format: String) {
        self.album = album
        self.artist = artist
        self.trackCount = trackCount
        self.duration = duration
        self.format = format
    }
}

extension LibraryObservation {
    /// Live list-view rows. Same album set as `albums(db:sourceId:)`; the
    /// aggregates cover all tracks of an album, as the album screen does.
    public static func albumRows(db: any DatabaseAccess, sourceId: String? = nil)
        -> AsyncValueObservation<[AlbumListRow]>
    {
        ValueObservation
            .tracking { try fetchAlbumRows($0, sourceId: sourceId) }
            .values(in: db.reader, scheduling: .mainActor)
    }

    static func fetchAlbumRows(_ database: Database, sourceId: String?) throws -> [AlbumListRow] {
        let filter =
            sourceId == nil
            ? ""
            : """
            WHERE EXISTS (SELECT 1 FROM track AS own \
            WHERE own.album_id = album.id AND own.source_id = ?)
            """
        let sql = """
            SELECT album.*, artist.name AS artist_name,
                COUNT(*) AS track_count, SUM(track.duration) AS total_duration,
                MIN(track.codec) AS any_codec, MIN(track.sample_rate) AS any_rate,
                COUNT(DISTINCT LOWER(track.codec)) AS codec_count,
                COUNT(DISTINCT track.sample_rate) AS rate_count
            FROM album
            JOIN track ON track.album_id = album.id
            LEFT JOIN artist ON artist.id = album.artist_id
            \(filter)
            GROUP BY album.id
            ORDER BY album.sort_title
            """
        let arguments: StatementArguments = sourceId.map { [$0] } ?? []
        return try Row.fetchAll(database, sql: sql, arguments: arguments).map { row in
            let album = try Album(row: row)
            let codecs: Int = row["codec_count"]
            let rates: Int = row["rate_count"]
            let codec: String = row["any_codec"] ?? ""
            let rate: Int = row["any_rate"] ?? 0
            let format: String
            if codecs > 1 || rates > 1 {
                format = "Mixed"
            } else if codec.isEmpty || rate <= 0 {
                format = ""
            } else {
                format = AlbumListRow.formatLabel(codec: codec, sampleRate: rate)
            }
            let tag: String = album.albumArtist ?? ""
            return AlbumListRow(
                album: album, artist: tag.isEmpty ? row["artist_name"] ?? "" : tag,
                trackCount: row["track_count"], duration: row["total_duration"] ?? 0,
                format: format)
        }
    }
}

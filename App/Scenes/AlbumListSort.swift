import Foundation
import MusicLibrary

/// Column order of the Albums list view. Pure, so it is testable.
enum AlbumListSort: String, CaseIterable {
    case album, artist, year, format, tracks, duration

    var label: String { rawValue.capitalized }

    /// Empty values go last in both directions; ties are broken by title.
    ///
    /// ponytail: sorted on the caller's thread — albums number in the
    /// thousands at most; move off main if a header click ever stutters.
    static func sorted(_ rows: [AlbumListRow], by field: AlbumListSort, ascending: Bool)
        -> [AlbumListRow]
    {
        rows.sorted { lhs, rhs in
            let (a, b) = (field.isEmpty(lhs), field.isEmpty(rhs))
            if a != b { return b }
            let order = a ? .orderedSame : field.compare(lhs, rhs)
            if order != .orderedSame {
                return ascending ? order == .orderedAscending : order == .orderedDescending
            }
            let title = text(lhs.album.sortTitle, rhs.album.sortTitle)
            return title == .orderedSame ? lhs.id < rhs.id : title == .orderedAscending
        }
    }

    private func isEmpty(_ row: AlbumListRow) -> Bool {
        switch self {
        case .album: row.album.sortTitle.isEmpty
        case .artist: row.artist.isEmpty
        case .year: (row.album.year ?? 0) <= 0
        case .format: row.format.isEmpty
        case .tracks: false
        case .duration: !(row.duration > 0)
        }
    }

    private func compare(_ lhs: AlbumListRow, _ rhs: AlbumListRow) -> ComparisonResult {
        switch self {
        case .album: Self.text(lhs.album.sortTitle, rhs.album.sortTitle)
        case .artist: Self.text(lhs.artist, rhs.artist)
        case .year: Self.number(lhs.album.year ?? 0, rhs.album.year ?? 0)
        case .format: Self.text(lhs.format, rhs.format)
        case .tracks: Self.number(lhs.trackCount, rhs.trackCount)
        case .duration: Self.number(lhs.duration, rhs.duration)
        }
    }

    /// Case-insensitive, digits by value ("96" before "192").
    private static func text(_ lhs: String, _ rhs: String) -> ComparisonResult {
        lhs.compare(rhs, options: [.caseInsensitive, .numeric], range: nil, locale: .current)
    }

    private static func number<T: Comparable>(_ lhs: T, _ rhs: T) -> ComparisonResult {
        if lhs == rhs { return .orderedSame }
        return lhs < rhs ? .orderedAscending : .orderedDescending
    }
}

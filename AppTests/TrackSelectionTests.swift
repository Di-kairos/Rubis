import EscapementCore
import Testing

@testable import Rubis_Music

/// Мультивыделение в альбоме и плейлисте: что играет и что уходит в меню
/// определяет порядок списка, а не порядок набора выделения.
struct TrackSelectionTests {
    private let tracks = (1...4).map {
        Track(
            id: Int64($0), sourceId: "test", title: "T\($0)", duration: 1, codec: "flac",
            sampleRate: 44100)
    }

    @Test func selectionKeepsListOrder() {
        #expect(tracks.selected(by: [4, 2]).map(\.title) == ["T2", "T4"])
    }

    @Test func playStartsAtTopmostSelectedRow() {
        #expect(tracks.firstSelectedIndex([4, 2]) == 1)
    }

    @Test func emptySelectionPlaysNothing() {
        #expect(tracks.firstSelectedIndex([]) == nil)
        #expect(tracks.selected(by: []).isEmpty)
    }

    @Test func idsOutsideTheListAreIgnored() {
        #expect(tracks.firstSelectedIndex([99]) == nil)
        #expect(tracks.selected(by: [3, 99]).map(\.title) == ["T3"])
    }

    @Test func selectionOfThePlayingTrackFollowsTheNext() {
        let only: Set<Int64> = [3]
        #expect(only.followingPlay(from: 3, to: 4) == [4])
    }

    @Test func manualSelectionStaysPut() {
        let several: Set<Int64> = [1, 3]
        #expect(several.followingPlay(from: 3, to: 4) == nil)
        let other: Set<Int64> = [2]
        #expect(other.followingPlay(from: 3, to: 4) == nil)
        let empty: Set<Int64> = []
        #expect(empty.followingPlay(from: 3, to: 4) == nil)
        let only: Set<Int64> = [3]
        #expect(only.followingPlay(from: 3, to: nil) == nil)
    }
}

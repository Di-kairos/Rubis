import AppKit
import DesignSystem
import EscapementCore
import SwiftUI

/// Значок «файла нет на месте» с путём в тултипе (SPEC §9).
/// Пустое место, когда с треком всё в порядке.
struct UnavailableMark: View {
    let track: Track

    var body: some View {
        if track.unavailable {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 11))
                .foregroundStyle(DS.Color.warning)
                .help(track.relativePath ?? "server is not answering")
                .accessibilityLabel(
                    track.relativePath == nil ? "Server unavailable" : "File not found")
        }
    }
}

/// ◆-маркер играющего трека — единственный гранат в интерфейсе (DESIGN §2.3, D-007).
/// Держит ширину и для молчащих строк, чтобы список не дёргался.
struct PlayingMark: View {
    let isPlaying: Bool

    var body: some View {
        Image(systemName: "diamond.fill")
            .font(.system(size: 7))
            .foregroundStyle(DS.Color.gem)
            .frame(width: 10)
            .opacity(isPlaying ? 1 : 0)
            .accessibilityHidden(!isPlaying)
            .accessibilityLabel("Now playing")
    }
}

extension Track {
    /// Цвет названия в списках: играющий → акцент, пропавший → приглушённый.
    func titleColor(isPlaying: Bool) -> SwiftUI.Color {
        if unavailable { return DS.Color.textDisabled }
        return isPlaying ? DS.Color.accent : DS.Color.textPrimary
    }
}

extension Array where Element == Track {
    /// Выделенные треки в порядке списка, а не в порядке набора выделения.
    func selected(by ids: Set<Int64>) -> [Track] {
        // Строки приходят из БД, где id есть; -1 — недостижимая заглушка.
        filter { ids.contains($0.id ?? -1) }
    }

    /// Верхняя выделенная строка: с неё играют Return и двойной клик —
    /// порядок, в котором набрали выделение, значения не имеет.
    func firstSelectedIndex(_ ids: Set<Int64>) -> Int? {
        indices.first { ids.contains(self[$0].id ?? -1) }
    }
}

extension View {
    /// Строка трека внутри `List`: своя подложка и никаких системных вставок
    /// и разделителей — выделение рисует `DSListRow` токенами (DESIGN §5.2).
    func plainTrackRow() -> some View {
        listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(DS.Color.bgBase)
    }

    /// Клик выделяет, двойной клик — запускает. Счёт кликов берётся у AppKit,
    /// а не у `onTapGesture(count: 2)`: у жеста SwiftUI своё окно ожидания,
    /// короче системного порога двойного клика (0.5 с по умолчанию). Обычный
    /// неспешный двойной клик (~0.45 с) он считал двумя одиночными — строка
    /// выделялась и не играла. `NSEvent.clickCount` считает система по её
    /// порогу, как в `List` и Finder. В SwiftUI счёта кликов нет — отсюда AppKit.
    func onClick(select: @escaping () -> Void, activate: @escaping () -> Void) -> some View {
        onTapGesture {
            if (NSApp.currentEvent?.clickCount ?? 1) >= 2 { activate() } else { select() }
        }
    }

    /// Контекстное меню очереди — одинаковое во всех списках треков.
    func trackQueueMenu(_ track: Track, env: AppEnvironment) -> some View {
        contextMenu {
            QueueMenuItems(tracks: [track], env: env)
        }
    }
}

/// Пункты «в очередь» — отдельно, чтобы их можно было доложить в чужое меню.
struct QueueMenuItems: View {
    let tracks: [Track]
    let env: AppEnvironment

    var body: some View {
        Button("Play Next") { env.playNext(tracks: tracks) }
        Button("Add to Queue") { env.addToQueue(tracks: tracks) }
        Divider()
        Menu("Add to Playlist") {
            Button("New Playlist") { env.addToNewPlaylist(tracks: tracks) }
            // ponytail: список читается при построении меню — запрос по
            // крошечной таблице; кэш в окружении, если меню начнёт тормозить.
            let playlists = (try? env.playlistRepo.all()) ?? []
            if !playlists.isEmpty { Divider() }
            ForEach(playlists) { playlist in
                Button(playlist.name) { env.add(tracks: tracks, to: playlist) }
            }
        }
    }
}

extension Set where Element == Int64 {
    /// Выделение, которое идёт за играющим треком (S28): подсветка
    /// застревала на первом включённом треке, пока ромб уходил дальше. Идёт
    /// только выделение ровно из прежнего играющего трека — ручной выбор
    /// строк не трогаем. nil — оставить как есть.
    func followingPlay(from old: Int64?, to new: Int64?) -> Set<Int64>? {
        guard let old, let new, old != new, self == [old] else { return nil }
        return [new]
    }
}

extension View {
    /// Подключает `followingPlay` к списку с выделением.
    func selectionFollowsPlaying(_ selection: Binding<Set<Int64>>, env: AppEnvironment) -> some View
    {
        onChange(of: env.currentTrack?.id) { old, new in
            if let next = selection.wrappedValue.followingPlay(from: old, to: new) {
                selection.wrappedValue = next
            }
        }
    }
}

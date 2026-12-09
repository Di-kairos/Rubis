import AppKit
import DesignSystem
import MusicLibrary
import SwiftUI

/// File → Export Albums for Ark… (D-026, ark-hub D-006): список альбомов
/// для «Цифрового ковчега» Offline Kit. Сначала просмотр — в тегах бывают
/// семейные имена, — затем системная панель сохранения. Сети нет.
@MainActor
enum ArkExport {
    static func run(env: AppEnvironment) {
        let selection: ArkAlbumList.Selection
        let data: Data
        do {
            let names = Dictionary(
                try env.artistRepo.all().compactMap { a in a.id.map { ($0, a.name) } },
                uniquingKeysWith: { first, _ in first })
            selection = ArkAlbumList.select(
                albums: try env.albumRepo.withAvailableLocalTracks(), artistNames: names)
            // Пределы — до панели сохранения: файл, который ковчег отвергнет,
            // не пишется.
            data = try ArkAlbumList.encode(selection.entries)
        } catch {
            show("Can't export albums", message(for: error))
            return
        }
        guard !selection.entries.isEmpty else {
            show(
                "No albums to export",
                "Only albums with at least one available track in a local folder go into the file."
                    + (selection.skipped > 0 ? " Skipped: \(selection.skipped)." : ""))
            return
        }
        guard confirm(selection) else { return }

        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Rubis albums.ark.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            show("Can't save the file", error.localizedDescription)
        }
    }

    /// Экран-просмотр: весь список, который уйдёт в файл, и число пропусков.
    private static func confirm(_ selection: ArkAlbumList.Selection) -> Bool {
        let alert = NSAlert()
        alert.messageText =
            "These albums will go into the file: \(selection.entries.count), skipped \(selection.skipped)"
        alert.informativeText =
            "Only artist, album title and year are saved — no paths, tracks or sources. "
            + "Albums without a title or artist tag are skipped. "
            + "Tags sometimes hold private names: check the list before saving."
        let list = NSHostingView(rootView: ArkExportList(entries: selection.entries))
        list.frame = NSRect(x: 0, y: 0, width: 420, height: 260)
        alert.accessoryView = list
        alert.addButton(withTitle: "Save…")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private static func message(for error: any Error) -> String {
        switch error as? ArkAlbumList.Failure {
        case .tooManyAlbums(let count):
            return "\(count) albums — the Ark accepts at most \(ArkAlbumList.maxAlbums)."
        case .fileTooLarge(let bytes):
            return "The file would be \(bytes) bytes — the Ark accepts at most \(ArkAlbumList.maxFileBytes)."
        case nil:
            return error.localizedDescription
        }
    }

    private static func show(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }
}

/// Список экрана-просмотра: строка на альбом, как она уйдёт в файл.
struct ArkExportList: View {
    let entries: [ArkAlbumList.Entry]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: DS.Space.xs) {
                ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                    HStack(alignment: .firstTextBaseline, spacing: DS.Space.sm) {
                        // Без обрезки: имя в конце длинного тега должно быть видно.
                        DSText("\(entry.artist) — \(entry.title)", style: .body, lines: .max)
                        Spacer()
                        DSText(
                            entry.year.map(String.init) ?? "", style: .numeric,
                            color: DS.Color.textSecondary)
                    }
                }
            }
            .padding(DS.Space.sm)
        }
        .background(DS.Color.bgRaised)
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.small))
    }
}

#Preview("Light") {
    ArkExportList(entries: [
        .init(artist: "Miles Davis", title: "Kind of Blue", year: 1959),
        .init(artist: "Umm Kulthum", title: "Enta Omri", year: nil),
    ])
    .frame(width: 420, height: 260)
    .preferredColorScheme(.light)
}

#Preview("Dark") {
    ArkExportList(entries: [
        .init(artist: "Miles Davis", title: "Kind of Blue", year: 1959),
        .init(artist: "Umm Kulthum", title: "Enta Omri", year: nil),
    ])
    .frame(width: 420, height: 260)
    .preferredColorScheme(.dark)
}

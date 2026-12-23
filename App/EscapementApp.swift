import AppKit
import DesignSystem
import EscapementCore
import MusicLibrary
import Sparkle
import SwiftUI

/// App entry point. Thin wrapper — all logic lives in Packages/ (SPEC §3.1).
@main
struct EscapementApp: App {
    /// Бюджет §12: холодный старт < 800 мс. Точка отсчёта — exec процесса
    /// (kinfo_proc), т.е. метрика включает dyld и весь путь до первого кадра.
    static func processStartDate() -> Date? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return nil }
        let tv = info.kp_proc.p_starttime
        return Date(
            timeIntervalSince1970: Double(tv.tv_sec) + Double(tv.tv_usec) / 1_000_000)
    }

    @Environment(\.openWindow) private var openWindow
    @State private var env: AppEnvironment
    @State private var media: MediaIntegration?
    @State private var menuBar: MenuBarPresence?
    @AppStorage(SettingsKey.menuBarIcon) private var menuBarIcon = false
    @AppStorage(SettingsKey.globalMediaKeys) private var globalMediaKeys = false
    @AppStorage(SettingsKey.miniPlayerOnTop) private var miniPlayerOnTop = false
    @AppStorage(SettingsKey.appearance) private var appearance = AppAppearance.system.rawValue
    @AppStorage(SettingsKey.albumsView) private var albumsView = AlbumsViewMode.fallback
    /// Sparkle (D-005): проверка и установка обновлений из rubis-releases.
    /// Делегат нужен ради журнала соединений — проверка обновления такой же
    /// исходящий запрос, как и всё остальное.
    private let updateLedger: UpdateLedgerDelegate
    private let updater: SPUStandardUpdaterController

    init() {
        // Композиция руками, без синглтонов: журнал рождается вместе со средой
        // и оттуда же попадает в делегат Sparkle.
        let environment = Self.makeEnvironment()
        _env = State(initialValue: environment)
        let delegate = UpdateLedgerDelegate(ledger: environment.networkLedger)
        updateLedger = delegate
        updater = SPUStandardUpdaterController(
            startingUpdater: true, updaterDelegate: delegate, userDriverDelegate: nil)
        // Первый запуск: обновления ставятся сами. Дальше решает галка в
        // Settings → General — трогаем только пока выбора не было.
        if UserDefaults.standard.object(forKey: "SUAutomaticallyUpdate") == nil {
            updater.updater.automaticallyDownloadsUpdates = true
        }
    }

    private static func makeEnvironment() -> AppEnvironment {
        do {
            return try AppEnvironment()
        } catch {
            // Без БД приложение бессмысленно, но крэш-репорт — не объяснение.
            // Файл не трогаем: битую или чужую базу владелец откладывает сам,
            // диалог показывает, где она лежит.
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = "Rubis Music can't open its library"
            alert.informativeText =
                "\(error.localizedDescription)\n\n\(AppDatabase.standardURL.path)\n\n"
                + "Nothing was changed. Move the file aside to start with an empty library, "
                + "or restore it from a backup."
            alert.addButton(withTitle: "Quit")
            alert.addButton(withTitle: "Show in Finder")
            if alert.runModal() == .alertSecondButtonReturn {
                NSWorkspace.shared.activateFileViewerSelecting([AppDatabase.standardURL])
            }
            exit(1)
        }
    }

    var body: some Scene {
        Window("Rubis Music", id: "main") {
            MainWindow()
                .environment(env)
                .task {
                    AppAppearance.apply(appearance)
                    // Проверка при каждом запуске. Фоновая — молчит, когда
                    // обновления нет, и показывает окно, когда оно есть:
                    // «you're up to date» при старте никому не нужно.
                    if updater.updater.automaticallyChecksForUpdates {
                        updater.updater.checkForUpdatesInBackground()
                    }
                    if let start = Self.processStartDate() {
                        let ms = Int(Date().timeIntervalSince(start) * 1000)
                        Log.ui.info("launch to interactive window: \(ms, privacy: .public) ms")
                    }
                    if media == nil { media = MediaIntegration(env: env) }
                    media?.update()
                    // Окно может появиться повторно — второй статус-айтем
                    // и второй монитор нам не нужны.
                    if menuBar == nil {
                        let presence = MenuBarPresence(env: env)
                        presence.setEnabled(menuBarIcon)
                        menuBar = presence
                        env.globalMediaKeys?.setEnabled(globalMediaKeys)
                    }
                    #if DEBUG
                    DebugHarness.startIfRequested()
                    #endif
                }
                .onChange(of: env.playbackState) { media?.update() }
                .onChange(of: menuBarIcon) { menuBar?.setEnabled(menuBarIcon) }
                .onChange(of: globalMediaKeys) {
                    env.globalMediaKeys?.setEnabled(globalMediaKeys)
                }
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { updater.updater.checkForUpdates() }
                Button("Check It Yourself") { openWindow(id: "check-it-yourself") }
            }
            CommandGroup(after: .importExport) {
                Button("Export Albums for Ark…") { ArkExport.run(env: env) }
            }
            CommandGroup(after: .toolbar) {
                // Пункты без модификаторов гасим на время набора текста —
                // иначе меню съедает пробел и стрелки до текстового поля.
                Button("Play/Pause") { env.togglePlayPause() }
                    .keyboardShortcut(.space, modifiers: [])
                    .disabled(env.isEditingText)
                Button("Stop") { env.stop() }
                    .keyboardShortcut(".", modifiers: [.command])
                Button("Next Track") { env.next() }
                    .keyboardShortcut(.rightArrow, modifiers: [.command])
                Button("Previous Track") { env.previous() }
                    .keyboardShortcut(.leftArrow, modifiers: [.command])
                Button("Rescan Sources") { env.rescanAll() }
                    .keyboardShortcut("r", modifiers: [.command])
                Button("Seek Forward") { env.seek(by: 5) }
                    .keyboardShortcut(.rightArrow, modifiers: [])
                    .disabled(env.isEditingText || env.shelfFocused)
                Button("Seek Backward") { env.seek(by: -5) }
                    .keyboardShortcut(.leftArrow, modifiers: [])
                    .disabled(env.isEditingText || env.shelfFocused)
                Button("Search") { env.searchFocusTrigger += 1 }
                    .keyboardShortcut("f", modifiers: [.command])
                Button("Show Current Track") { env.revealCurrentTrack() }
                    .keyboardShortcut("l", modifiers: [.command])
                Button("New Playlist") { env.createPlaylist() }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                Divider()
                // Toggles, not buttons: the menu ticks the current view.
                ForEach(AlbumsViewMode.allCases) { mode in
                    Toggle(
                        "as \(mode.title)",
                        isOn: Binding(
                            get: { albumsView == mode },
                            set: { _ in
                                albumsView = mode
                                env.showAlbumsTrigger += 1
                            })
                    )
                    .keyboardShortcut(mode.shortcut, modifiers: [.command])
                }
            }
        }

        Settings {
            SettingsScene(updater: updater.updater)
                .environment(env)
        }

        // SPEC §7.6 хочет ⌘⌥M, но система держит его; берём ⌘⇧M (kickoff S02).
        Window("Mini Player", id: "mini-player") {
            MiniPlayer()
                .environment(env)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .keyboardShortcut("m", modifiers: [.command, .shift])
        .windowLevel(miniPlayerOnTop ? .floating : .normal)

        // Экран честности: как проверить обещания плеера. Фиксированная
        // ширина — читаемая строка; по вертикали окно прокручивается.
        // ASSUMPTION: размеры окна — литералы, как ширина Settings (520):
        // токенов размеров окон в DesignSystem нет.
        Window("Check It Yourself", id: "check-it-yourself") {
            CheckYourselfView()
                .frame(minWidth: 580, maxWidth: 580, minHeight: 480, idealHeight: 760)
        }
        .windowResizability(.contentSize)

        #if DEBUG
        Window("Design Gallery", id: "design-gallery") {
            DesignSystemGallery()
        }
        // ⌘⌥D from TASKS is taken by the system Dock toggle; ⌘⇧D is free.
        .keyboardShortcut("d", modifiers: [.command, .shift])
        #endif
    }
}

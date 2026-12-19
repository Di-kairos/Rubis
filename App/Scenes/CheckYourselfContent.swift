import AppKit
import DesignSystem
import SwiftUI

/// Соединение, которое приложение открывает само (раздел 2 экрана).
struct AppConnection: Equatable {
    let title: String
    let when: String
    /// Хосты из `NetworkHosts` — экран не вводит свои литералы.
    let hosts: [String]
    /// Добавка к хостам: адреса, которых заранее не знаем.
    let hostsNote: String?

    /// Строка, как она показана под пояснением.
    var hostLine: String {
        (hosts + [hostsNote].compactMap { $0 }).joined(separator: ", ")
    }
}

/// Тексты и данные экрана «Check It Yourself». Отдельно от вёрстки, чтобы тест
/// видел список соединений, не поднимая окно.
enum CheckYourselfContent {
    /// Экран строится из этого списка; тест сверяет его с `NetworkHosts`:
    /// новый хост без строки — дефект.
    static let connections: [AppConnection] = [
        AppConnection(
            title: "Updates",
            when: "On its own: at launch and about once an hour. Sends the app's name and "
                + "version. Turn off in Settings → General → Updates.",
            hosts: [NetworkHosts.updateFeed, NetworkHosts.updateDownload],
            hostsNote: "The update itself downloads from GitHub's file servers."),
        AppConnection(
            title: "Album notes",
            when: "Off until you switch it on. Sends the album's title and artist to Wikipedia, "
                + "once per album. If Wikipedia has nothing and you added your own access key, "
                + "the AI service you chose gets the title, artist and year.",
            hosts: [NetworkHosts.wikipedia, NetworkHosts.anthropic, NetworkHosts.deepseek],
            hostsNote: nil),
        AppConnection(
            title: "Your music server",
            when: "Only if you added one in Settings → Server. Rubis signs in to that server "
                + "with your username and asks it for the list of music and the tracks you "
                + "play. Your password itself is not sent.",
            hosts: [],
            hostsNote: "Goes only to the address you entered."),
    ]

    static let bundleID = "com.dikairos.escapement"
    static let teamID = "TA24A89R8H"
    static let appPath = "/Applications/Rubis Music.app"

    /// Ключ подписи обновлений из бандла (Info.plist, SUPublicEDKey).
    static var updateKey: String {
        (Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String)
            ?? "Not available in this build"
    }

    /// Тесты проигрывателя: README «Verify» — loopback BlackHole и сгенерированные фикстуры.
    static let verifyPlayerCommand = """
        brew install blackhole-2ch ffmpeg
        git clone https://github.com/Di-kairos/Rubis
        Rubis/Tools/make-fixtures.sh
        "\(appPath)/Contents/MacOS/audio-verify" Rubis/Fixtures
        """

    static let verifyReceiptCommand =
        "\"\(appPath)/Contents/MacOS/audio-verify\" --verify-receipt receipt.txt"

    /// Проверена запуском на установленной копии (отчёт сессии).
    static let verifyAppCommand = """
        A="\(appPath)"; codesign --verify --strict -R='anchor apple generic and certificate leaf[subject.OU] = "\(teamID)" and identifier "\(bundleID)"' "$A" && echo "signature OK: team \(teamID), \(bundleID)" && spctl -a -vv "$A" && plutil -extract CFBundleShortVersionString raw "$A/Contents/Info.plist" && plutil -extract CFBundleVersion raw "$A/Contents/Info.plist"
        """

    /// Таблица «утверждение → место в коде» из MANIFESTO.en.md («Check my work»).
    static let claims: [(claim: String, place: String)] = [
        (
            "The device follows the track's rate; the mixer steps aside under exclusive access",
            "PlaybackEngine/Player.prepareDevice, SPEC §4.2"
        ),
        (
            "Volume is hardware, not software",
            "Player.deviceVolume / setDeviceVolume, SPEC §4.4"
        ),
        (
            "The badge and popover report the real path, resampling and shared output included",
            "App/Scenes/TransportBar.swift, OutputStatus"
        ),
        (
            "Refusing to play instead of altering the audio, off by default",
            "SampleRatePolicy, rateFallback = .refuse"
        ),
        (
            "24 fixtures: 44.1–192 kHz × 16/24 bit × sine and noise",
            "Tools/make-fixtures.sh, Tools/audio-verify"
        ),
        (
            "The signal path receipt is signed with a per-install Ed25519 key",
            "D-012, EscapementCore/ReceiptSigning, audio-verify --verify-receipt"
        ),
        (
            "The ledger of outgoing connections",
            "Settings → Network, EscapementCore/NetworkLedger"
        ),
        (
            "Album notes are off by default",
            "Settings → General → Album notes"
        ),
        (
            "A missing file dims but survives in playlists and history",
            "D-004, track.unavailable"
        ),
        (
            "A silent server dims only its own tracks",
            "SPEC §6.3, TrackRepository.setUnavailable"
        ),
        (
            "Startup in 208–219 ms",
            "measured on a MacBook Pro M5 Max, SPEC §12"
        ),
    ]
}

/// Кнопка копирования: на пару секунд подтверждает «Copied» — словом, не цветом.
struct CopyButton: View {
    let title: String
    let value: String
    @State private var copied = false

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(value, forType: .string)
            copied = true
            // Смена подписи на кнопке в фокусе VoiceOver не озвучивает — говорим сами.
            AccessibilityNotification.Announcement("Copied").post()
            Task {
                try? await Task.sleep(for: .seconds(2))
                copied = false
            }
        } label: {
            Text(copied ? "Copied" : title)
        }
        .accessibilityLabel(copied ? "Copied" : title)
    }
}

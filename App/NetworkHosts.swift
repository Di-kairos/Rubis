import Foundation

/// Единственный список хостов, к которым приложение ходит само. Из него
/// строятся адреса в `AlbumInfo` и строки экрана «Check It Yourself»; тест
/// сверяет экран с этим списком — хост нельзя использовать, не показав его.
/// Свой сервер Subsonic сюда не входит: адрес вводит пользователь.
enum NetworkHosts {
    static let wikipedia = "en.wikipedia.org"
    static let anthropic = "api.anthropic.com"
    static let deepseek = "api.deepseek.com"
    /// Запасное значение, если SUFeedURL не читается из бандла.
    static let updateFeedFallback = "raw.githubusercontent.com"
    /// Образ обновления лежит в релизах GitHub (url в appcast, Tools/sign-appcast.sh).
    static let updateDownload = "github.com"

    /// Хост ленты обновлений — из Info.plist (SUFeedURL), как его читает Sparkle.
    static var updateFeed: String {
        (Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String)
            .flatMap { URL(string: $0)?.host } ?? updateFeedFallback
    }

    /// Всё, что приложение открывает само и что обязан показывать экран.
    static var all: [String] {
        [wikipedia, anthropic, deepseek, updateFeed, updateDownload]
    }
}

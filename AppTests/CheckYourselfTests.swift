import Foundation
import Testing

@testable import Rubis_Music

/// Экран «Check It Yourself» не отстаёт от кода: каждый хост, к которому
/// приложение ходит само, обязан стоять в списке соединений.
struct CheckYourselfTests {
    @Test func everyKnownHostIsListed() {
        let listed = Set(CheckYourselfContent.connections.flatMap(\.hosts))
        for host in NetworkHosts.all {
            #expect(listed.contains(host), "\(host) is not on the Check It Yourself screen")
        }
    }

    @Test func everyConnectionSaysWhereItGoes() {
        #expect(!CheckYourselfContent.connections.isEmpty)
        for connection in CheckYourselfContent.connections {
            #expect(!connection.when.isEmpty, "\(connection.title) has no explanation")
            #expect(!connection.hostLine.isEmpty, "\(connection.title) names no host")
        }
    }

    @Test func updateFeedHostComesFromTheBundleOrFallback() {
        #expect(!NetworkHosts.updateFeed.isEmpty)
    }
}

/// Украинская и русская локализации экрана: каталог App/CheckYourself.xcstrings попал в сборку
/// и заголовки переведены (а не остались ключами).
struct CheckYourselfLocalizationTests {
    @Test func ukrainianTitlesAreTranslated() throws {
        let path = try #require(Bundle.main.path(forResource: "uk", ofType: "lproj"))
        let uk = try #require(Bundle(path: path))
        let expected = [
            "Check It Yourself": "Перевір сам",
            "1 · Does the music reach your sound device unchanged":
                "1 · Чи доходить музика до вашого пристрою без змін",
            "2 · Where the app goes online": "2 · Куди застосунок виходить в інтернет",
            "3 · What we don't promise": "3 · Чого ми не обіцяємо",
            "4 · Who signed the app": "4 · Хто підписав застосунок",
        ]
        // Отдельная таблица, а не Localizable: иначе SwiftUI перевёл бы те же слова на
        // других экранах (пункт меню, заголовки в Settings), которые остаются английскими.
        #expect(uk.path(forResource: "Localizable", ofType: "strings") == nil)
        for (key, value) in expected {
            #expect(uk.localizedString(forKey: key, value: nil, table: "CheckYourself") == value, "\(key)")
        }
    }

    @Test func russianTitlesAreTranslated() throws {
        let path = try #require(Bundle.main.path(forResource: "ru", ofType: "lproj"))
        let ru = try #require(Bundle(path: path))
        let expected = [
            "Check It Yourself": "Проверь сам",
            "1 · Does the music reach your sound device unchanged":
                "1 · Доходит ли музыка до вашего звукового устройства без изменений",
            "2 · Where the app goes online": "2 · Куда приложение выходит в интернет",
            "3 · What we don't promise": "3 · Чего мы не обещаем",
            "4 · Who signed the app": "4 · Кто подписал приложение",
        ]
        #expect(ru.path(forResource: "Localizable", ofType: "strings") == nil)
        for (key, value) in expected {
            #expect(ru.localizedString(forKey: key, value: nil, table: "CheckYourself") == value, "\(key)")
        }
    }
}

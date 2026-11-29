import Foundation
import Testing

@testable import EscapementCore

/// R01: смена адреса не должна уносить только что сохранённый пароль.
struct SubsonicCredentialKeyTests {
    private func key(_ url: String, _ user: String = "dan") -> SubsonicCredentialKey {
        SubsonicCredentialKey(serverURL: url, username: user)
    }

    @Test func portPathSchemeAndSlashKeepTheSameRecord() {
        let old = key("https://music.example:4533")
        for changed in [
            "https://music.example:4534",  // порт
            "https://music.example:4533/music",  // путь
            "http://music.example:4533",  // схема
            "https://music.example:4533/",  // завершающий слеш
            "  https://music.example:4533  ",  // пробелы по краям
        ] {
            let new = key(changed)
            #expect(new == old, "\(changed) — та же запись связки")
            #expect(SubsonicCredentialKey.stale(old: old, new: new) == nil, "\(changed) — не удалять")
        }
    }

    @Test func otherHostOrUserIsADifferentRecord() {
        let old = key("https://music.example:4533")
        let otherHost = key("https://other.example:4533")
        let otherUser = key("https://music.example:4533", "mia")
        #expect(SubsonicCredentialKey.stale(old: old, new: otherHost) == old)
        #expect(SubsonicCredentialKey.stale(old: old, new: otherUser) == old)
    }

    @Test func noOldRecordOrUnparsableAddressDeletesNothing() {
        let new = key("https://music.example")
        #expect(SubsonicCredentialKey.stale(old: nil, new: new) == nil)
        #expect(SubsonicCredentialKey.stale(old: key("не адрес"), new: new) == nil)
    }
}

/// Аудит Codex S25 №4: другой сервер под тем же источником переписывал
/// плейлисты чужими треками с теми же id.
struct SubsonicCatalogIDTests {
    private func id(_ url: String, _ user: String = "di") -> SubsonicCatalogID {
        SubsonicCatalogID(serverURL: url, username: user)
    }

    @Test func spellingOfTheSameAddressIsTheSameCatalog() {
        #expect(id("https://Music.example.com/") == id("https://music.example.com"))
        #expect(id("https://music.example.com:443") == id("https://music.example.com"))
        #expect(id(" http://nas.local:4533/ ") == id("http://nas.local:4533"))
    }

    @Test func anotherHostPortPathOrUserIsAnotherCatalog() {
        let base = id("https://host.example.com/music-a")
        #expect(base != id("https://other.example.com/music-a"))
        #expect(base != id("https://host.example.com:8443/music-a"))
        #expect(base != id("https://host.example.com/music-b"))
        #expect(base != id("http://host.example.com/music-a"))
        #expect(base != id("https://host.example.com/music-a", "guest"))
    }
}

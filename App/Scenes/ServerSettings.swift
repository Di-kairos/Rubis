import AppKit
import DesignSystem
import EscapementCore
import MusicLibrary
import SubsonicKit
import SwiftUI

/// Settings → Server (SPEC §6.1, §8): адрес Navidrome, логин и пароль.
/// Пароль уходит в связку ключей, всё остальное — в таблицу `source`.
/// В v1 сервер один: второй адрес заменяет первый, чтобы не плодить
/// полусохранённые источники.
struct ServerSettings: View {
    @Environment(AppEnvironment.self) private var env

    @State private var serverURL = ""
    @State private var username = ""
    @State private var password = ""
    @State private var status = Status.idle
    @State private var existing: Source?
    /// Идёт синхронизация каталога — кнопка занята.
    @State private var syncing = false
    @AppStorage(SettingsKey.streamCacheSizeGB) private var cacheLimitGB = SettingsKey
        .defaultStreamCacheSizeGB
    /// Занятое кэшем место в байтах — считается по файлам, не хранится.
    @State private var cacheSize: Int64 = 0

    /// Результат «Test connection» — явный, как требует acceptance фазы 6.
    private enum Status: Equatable {
        case idle
        case testing
        case ok(String)
        case failed(String)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.lg) {
            Form {
                TextField("Server URL", text: $serverURL, prompt: Text("https://music.example.com"))
                    .textContentType(.URL)
                TextField("Username", text: $username)
                    .textContentType(.username)
                SecureField("Password", text: $password)
                    .textContentType(.password)
            }
            .onChange(of: serverURL) { status = .idle }
            .onChange(of: username) { status = .idle }
            .onChange(of: password) { status = .idle }

            HStack(spacing: DS.Space.md) {
                Button("Test connection") { test() }
                    .disabled(!isFilled || status == .testing)
                // Сохранение во время синхронизации заменило бы источник под
                // идущей записью каталога.
                Button("Save") { save() }
                    .disabled(!isFilled || syncing)
                if let existing {
                    // Каталог тянется по явной команде: приложение не ходит
                    // в сеть само (SPEC §1.2). ⌘R делает то же для всех источников.
                    Button(syncing ? "Syncing…" : "Sync now") { syncNow(existing) }
                        .disabled(syncing)
                    Button("Remove", role: .destructive) { remove() }
                }
                Spacer()
            }

            statusLine

            Divider()
            cacheSection
        }
        .padding(DS.Space.xl)
        .frame(width: 520, alignment: .leading)
        .task { load() }
        .task { await refreshCacheSize() }
    }

    /// Кэш скачанного (SPEC §6.2): треки с сервера играют файлами, поэтому
    /// место на диске тратится по-настоящему — потолок и очистка на виду.
    private var cacheSection: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            DSText("Downloaded tracks", style: .caption, color: DS.Color.textSecondary)
            HStack(spacing: DS.Space.md) {
                Stepper(
                    "Keep up to \(cacheLimitGB) GB",
                    value: $cacheLimitGB, in: 1...512)
                Button("Clear now") { clearCache() }
                    .disabled(cacheSize == 0)
                Spacer()
            }
            DSText(cacheSizeLine, style: .caption, color: DS.Color.textMuted)
        }
        .onChange(of: cacheLimitGB) { _, value in
            Task { await env.remote.setCacheLimit(gigabytes: value) }
            Task { await refreshCacheSize() }
        }
    }

    private var cacheSizeLine: String {
        guard cacheSize > 0 else { return "Nothing downloaded yet" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return "\(formatter.string(fromByteCount: cacheSize)) on disk"
    }

    @ViewBuilder
    private var statusLine: some View {
        switch status {
        case .idle:
            // Место под строку держится всегда — иначе кнопки прыгают
            // в момент появления результата (урок 0.8.4 про указатель).
            DSText(" ", style: .caption, color: DS.Color.textMuted)
        case .testing:
            DSText("Checking…", style: .caption, color: DS.Color.textSecondary)
        case .ok(let text):
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "checkmark.circle").foregroundStyle(DS.Color.accent)
                    .accessibilityHidden(true)
                DSText(text, style: .caption, color: DS.Color.textSecondary, lines: 3)
            }
        case .failed(let text):
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(DS.Color.warning)
                    .accessibilityHidden(true)
                DSText(text, style: .caption, color: DS.Color.textSecondary, lines: 3)
            }
        }
    }

    private var isFilled: Bool {
        !serverURL.trimmingCharacters(in: .whitespaces).isEmpty && !username.isEmpty
            && !password.isEmpty
    }

    // MARK: - Действия

    /// Синхронизация каталога по кнопке. Прогресс показывает та же полоска
    /// в сайдбаре, что и скан папок.
    private func syncNow(_ source: Source) {
        syncing = true
        Task {
            await env.sync(server: source)
            syncing = false
        }
    }

    private func load() {
        existing = (try? env.sourceRepo.all())?.first { $0.kind == .subsonic }
        guard let source = existing else { return }
        serverURL = source.serverUrl ?? ""
        username = source.username ?? ""
        password =
            SubsonicPasswordStore.load(
                host: SubsonicAccount.host(of: serverURL), username: username) ?? ""
    }

    private func test() {
        status = .testing
        let url = serverURL
        let user = username
        let secret = password
        Task {
            var client: SubsonicClient?
            do {
                client = try SubsonicClient(serverURL: url, username: user, password: secret)
                try await client?.ping()
                status = .ok("Connected as \(user)")
            } catch {
                status = .failed(
                    (error as? SubsonicError)?.errorDescription ?? error.localizedDescription)
            }
            // Проверка — тоже исходящий запрос: в журнал, как и всё остальное.
            if let host = client?.host {
                let succeeded = if case .ok = status { true } else { false }
                await env.networkLedger.record(
                    host: host, purpose: "Server check", succeeded: succeeded, bytes: 0)
            }
        }
    }

    private func save() {
        let trimmed = serverURL.trimmingCharacters(in: .whitespaces)
        let host = SubsonicAccount.host(of: trimmed)
        // Те же правила, что у клиента: схема, хост, никакого пароля в адресе —
        // иначе он лёг бы в таблицу источников открытым текстом.
        guard !host.isEmpty,
            (try? SubsonicClient(serverURL: trimmed, username: username, password: password))
                != nil
        else {
            status = .failed(SubsonicError.invalidServerURL.errorDescription ?? "")
            return
        }
        // Другой адрес или пользователь — другой каталог: те же remote id там
        // значат другие треки, и Sync переписал бы ими плейлисты (аудит Codex
        // S25). Такой сервер заменяет прежний, как Remove + новый, с тем же
        // подтверждением; правка пароля остаётся правкой.
        let replacing =
            existing.map { old in
                SubsonicCatalogID(serverURL: old.serverUrl ?? "", username: old.username ?? "")
                    != SubsonicCatalogID(serverURL: trimmed, username: username)
            } ?? false
        if replacing, let old = existing, !confirmReplacing(old) { return }
        // Новый секрет сначала подтверждается связкой; старый убирается потом.
        let stored = SubsonicPasswordStore.save(password, host: host, username: username)
        guard stored == errSecSuccess else {
            status = .failed(
                "Keychain refused the password: \(SubsonicPasswordStore.message(for: stored))")
            return
        }
        // Ключ связки — (host, username), а не строка адреса: смена порта, пути, схемы
        // или слеша оставляет запись прежней, и прежнее сравнение строк стирало только
        // что сохранённый пароль (R01). Удаление — ниже, после успешного upsert: при
        // отказе БД источник остаётся старым, и его пароль должен уцелеть.
        let newKey = SubsonicCredentialKey(host: host, username: username)
        let oldKey = existing.flatMap { old -> SubsonicCredentialKey? in
            guard let oldURL = old.serverUrl, let oldUser = old.username else { return nil }
            return SubsonicCredentialKey(serverURL: oldURL, username: oldUser)
        }

        var source =
            (replacing ? nil : existing)
            ?? Source(kind: .subsonic, displayName: host, serverUrl: trimmed)
        source.displayName = host
        source.serverUrl = trimmed
        source.username = username
        do {
            if replacing, let old = existing {
                try env.sourceRepo.replace(old.id, with: source)
                Task { await env.remote.unregister(sourceId: old.id) }
                env.sourcesDidChange()
            } else {
                try env.sourceRepo.upsert(source)
            }
            existing = source
            status = .ok("Saved")
            if let stale = SubsonicCredentialKey.stale(old: oldKey, new: newKey) {
                let removed = SubsonicPasswordStore.delete(
                    host: stale.host, username: stale.username)
                if removed != errSecSuccess {
                    status = .failed(
                        "Saved, but the old password could not be removed from Keychain: "
                            + SubsonicPasswordStore.message(for: removed))
                }
            }
            // Живой клиент воспроизведения — на новые адрес и пароль сразу,
            // а не после перезапуска или следующего Sync.
            Task { await env.remote.register(source: source) }
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    /// Тот же разговор, что у Remove: треки прежнего сервера уходят из
    /// библиотеки и плейлистов.
    private func confirmReplacing(_ old: Source) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Replace server “\(old.displayName)”?"
        alert.informativeText =
            "This is a different server or account. Tracks of “\(old.displayName)” leave the "
            + "library and every playlist; the new server's catalog arrives with the next Sync."
        alert.addButton(withTitle: "Replace")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func refreshCacheSize() async {
        cacheSize = await env.remote.cacheSize()
    }

    private func clearCache() {
        Task {
            await env.remote.clearCache()
            await refreshCacheSize()
        }
    }

    private func remove() {
        guard let source = existing else { return }
        // То же подтверждение, что у локального источника (SPEC §9): вместе с
        // сервером уходят его треки, их места в плейлистах и пароль.
        let alert = NSAlert()
        alert.messageText = "Remove server “\(source.displayName)”?"
        alert.informativeText =
            "Its tracks leave the library and every playlist; the saved password is deleted. "
            + "Downloaded files stay in the cache until it is cleared."
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        // Алерт обещал удалить пароль: связка отказала — сервер остаётся, обещание не нарушено.
        var passwordRemoved = false
        if let url = source.serverUrl, let user = source.username {
            let removed = SubsonicPasswordStore.delete(
                host: SubsonicAccount.host(of: url), username: user)
            guard removed == errSecSuccess else {
                status = .failed(
                    "Server not removed — its password could not be removed from Keychain: "
                        + SubsonicPasswordStore.message(for: removed))
                return
            }
            passwordRemoved = true
        }
        do {
            try env.sourceRepo.delete(id: source.id)
        } catch {
            status = .failed(
                "The server is still in the library: \(error.localizedDescription)"
                    + (passwordRemoved ? " Its password is no longer in Keychain." : ""))
            return
        }
        Task { await env.remote.unregister(sourceId: source.id) }
        env.sourcesDidChange()
        existing = nil
        serverURL = ""
        username = ""
        password = ""
        status = .idle
    }
}

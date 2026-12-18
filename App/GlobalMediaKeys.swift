import AppKit
import EscapementCore

/// Глобальные медиа-клавиши (TASKS фаза 7): работают, когда активно чужое
/// приложение. Тем же перехватом клавиши громкости крутят ЦАП (D-031). Без них медиа-клавиши всё равно ходят через
/// `MPRemoteCommandCenter`, но только пока Now Playing принадлежит нам.
///
/// Accessibility спрашиваем ТОЛЬКО при включении функции — не на старте
/// приложения и не «на всякий случай».
@MainActor
final class GlobalMediaKeys {
    private let env: AppEnvironment
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    init(env: AppEnvironment) {
        self.env = env
    }

    var isEnabled: Bool { tap != nil }

    /// Уже выданное разрешение — проверка без диалога.
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Показывает системный диалог Accessibility. Возвращает состояние на
    /// момент вызова: разрешение обычно выдают уже после, в System Settings.
    @discardableResult
    static func requestTrust() -> Bool {
        // Строкой, а не через `kAXTrustedCheckOptionPrompt`: та константа —
        // глобальная `var` и под strict concurrency недоступна. Значение
        // ключа зафиксировано в API и не меняется.
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    /// Включение без разрешения бессмысленно: перехват молча не получал бы
    /// событий. Возвращает, удалось ли включить.
    ///
    /// Активный `CGEventTap`, а не глобальный монитор (D-031): клавишу
    /// громкости, которую мы обработали, надо поглотить, иначе система
    /// поменяла бы ещё и громкость своего выхода. Медиа-клавиши по-прежнему
    /// только наблюдаем.
    ///
    /// Снятие перехвата — только отсюда: `deinit` под strict concurrency не
    /// имеет права трогать это состояние. Объект живёт столько же, сколько
    /// `AppEnvironment`, поэтому указатель на него в перехвате не повисает.
    @discardableResult
    func setEnabled(_ enabled: Bool) -> Bool {
        guard enabled else {
            removeTap()
            return false
        }
        guard tap == nil else { return true }
        guard Self.isTrusted else { return false }
        // NX_SYSDEFINED = 14: у `CGEventType` нет такого случая.
        guard
            let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: CGEventMask(1 << 14),
                callback: { _, type, event, userInfo in
                    let pass = Unmanaged.passUnretained(event)
                    guard let userInfo else { return pass }
                    let keys = Unmanaged<GlobalMediaKeys>.fromOpaque(userInfo)
                        .takeUnretainedValue()
                    // Перехват на главном run loop — колбэк приходит на главном потоке.
                    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                        MainActor.assumeIsolated { keys.reenable() }
                        return pass
                    }
                    // Медиа-клавиши и громкость — системные события подтипа 8.
                    guard let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8
                    else { return pass }
                    let data1 = ns.data1
                    let fine = ns.modifierFlags.isSuperset(of: [.option, .shift])
                    let consumed = MainActor.assumeIsolated {
                        keys.handle(data1: data1, fine: fine)
                    }
                    return consumed ? nil : pass
                },
                userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return false }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.tap = tap
        self.source = source
        return true
    }

    private func removeTap() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(tap)
        self.tap = nil
        source = nil
    }

    /// Система снимает перехват, если колбэк задержался; без этого клавиши
    /// молча перестали бы работать до перезапуска.
    private func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    /// true — событие поглощено.
    private func handle(data1: Int, fine: Bool) -> Bool {
        if let key = VolumeKey.from(data1: data1) {
            return env.handleVolumeKey(key, fine: fine)
        }
        // Пока Rubis впереди, медиа-клавиши уже приходят через
        // `MPRemoteCommandCenter` — второй раз не жмём (как глобальный монитор,
        // который своё приложение не видел).
        guard !NSApp.isActive, let key = MediaKey.from(data1: data1) else { return false }
        switch key {
        case .playPause: env.togglePlayPause()
        case .next: env.next()
        case .previous: env.previous()
        }
        return false
    }
}

import Foundation

/// Медиа-клавиша клавиатуры, разобранная из системного события.
///
/// AppKit отдаёт такие нажатия одним `NSEvent` типа `.systemDefined` с
/// подтипом 8, где всё упаковано в `data1`. Разбор — чистая арифметика,
/// поэтому живёт здесь и проверяется тестом, а не глазами на живой клавиатуре.
public enum MediaKey: Equatable, Sendable {
    case playPause
    case next
    case previous

    /// Коды из IOKit (`NX_KEYTYPE_*`), которые нас интересуют.
    private static let playPauseCode = 16
    private static let nextCode = 19
    private static let previousCode = 20

    /// nil, если это не медиа-клавиша или это отпускание — реагируем только
    /// на нажатие, иначе каждое нажатие срабатывало бы дважды.
    public static func from(data1: Int) -> MediaKey? {
        let keyCode = (data1 & 0xFFFF_0000) >> 16
        let keyFlags = data1 & 0x0000_FFFF
        let isKeyDown = ((keyFlags & 0xFF00) >> 8) == 0x0A
        guard isKeyDown else { return nil }
        switch keyCode {
        case playPauseCode: return .playPause
        case nextCode: return .next
        case previousCode: return .previous
        default: return nil
        }
    }
}

/// Клавиша громкости Mac (D-031), разобранная из того же системного события,
/// что и `MediaKey`. Автоповтор при удержании приходит такими же key down.
public enum VolumeKey: Equatable, Sendable {
    case up
    case down
    case mute

    /// nil, если это не клавиша громкости или отпускание.
    public static func from(data1: Int) -> VolumeKey? {
        let keyCode = (data1 & 0xFFFF_0000) >> 16
        let isKeyDown = ((data1 & 0xFF00) >> 8) == 0x0A
        guard isKeyDown else { return nil }
        switch keyCode {
        case 0: return .up
        case 1: return .down
        case 7: return .mute
        default: return nil
        }
    }

    /// Новая аппаратная громкость 0…1: шаг 1/16, с ⌥⇧ — 1/64, как в macOS.
    /// nil для Mute — у него нет шага.
    public func adjusted(_ current: Float, fine: Bool) -> Float? {
        let step: Float = fine ? 1 / 64 : 1 / 16
        switch self {
        case .up: return min(current + step, 1)
        case .down: return max(current - step, 0)
        case .mute: return nil
        }
    }

    /// Перехватываем только когда системные клавиши ЦАП не достанут: Rubis
    /// держит устройство монопольно (default ушёл на другой выход), и у
    /// устройства есть аппаратная ручка. Без ручки — клавиша у системы,
    /// софтверного гейна нет (SPEC §4.4).
    public static func shouldIntercept(
        isActive: Bool, isExclusive: Bool, hasHardwareVolume: Bool
    ) -> Bool {
        isActive && isExclusive && hasHardwareVolume
    }
}

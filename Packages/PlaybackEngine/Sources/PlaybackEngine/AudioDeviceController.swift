import CAAudioHardware
import CoreAudio
import EscapementCore
import Foundation

/// HAL access for output devices (SPEC §4.2): enumeration, sample rates,
/// hog mode, mixing, hardware volume, death observation.
/// An actor because CAAudioHardware objects are not Sendable — all HAL
/// traffic is serialized here; calls are cheap and infrequent.
public actor AudioDeviceController {
    public struct DeviceInfo: Sendable, Equatable, Identifiable {
        public let id: UInt32
        public let uid: String
        public let name: String
    }

    public init() {}

    // MARK: - Enumeration

    public func outputDevices() throws -> [DeviceInfo] {
        try AudioDevice.devices
            .filter { (try? $0.streams(inScope: .output).isEmpty == false) ?? false }
            .map { try info(for: $0) }
    }

    public func defaultOutputDevice() throws -> DeviceInfo? {
        guard let device = try AudioDevice.defaultOutputDevice else { return nil }
        return try info(for: device)
    }

    public func device(uid: String) throws -> DeviceInfo? {
        guard let device = try AudioDevice.makeDevice(forUID: uid) else { return nil }
        return try info(for: device)
    }

    private func info(for device: AudioDevice) throws -> DeviceInfo {
        DeviceInfo(
            id: device.objectID,
            uid: (try? device.deviceUID) ?? "",
            name: (try? device.name) ?? "Unknown Device")
    }

    // MARK: - Sample rates

    /// Standard rates the device supports, flattened from HAL ranges.
    public func availableSampleRates(deviceID: UInt32) throws -> [Double] {
        let device = try requireDevice(deviceID)
        let ranges = try device.availableNominalSampleRates
        let candidates = SampleRatePolicy.family44 + SampleRatePolicy.family48
        return candidates.filter { rate in ranges.contains { $0.contains(rate) } }.sorted()
    }

    public func nominalSampleRate(deviceID: UInt32) throws -> Double {
        try requireDevice(deviceID).nominalSampleRate
    }

    public func setNominalSampleRate(deviceID: UInt32, rate: Double) throws {
        try requireDevice(deviceID).setNominalSampleRate(rate)
    }

    /// Ставит выходным потокам самый глубокий целочисленный формат на `rate`.
    /// HAL сам разрядность не поднимает: FiiO QX13 держал 16 бит на любой
    /// частоте, 24-бит PCM урезался, а DoP-маркеры (старший байт 24-бит слова)
    /// терялись — ЦАП играл пакеты шумом (S23). Возвращает, менялся ли формат.
    @discardableResult
    public func selectDeepestFormat(deviceID: UInt32, rate: Double) throws -> Bool {
        var changed = false
        for stream in try requireDevice(deviceID).streams(inScope: .output) {
            let current = try stream.physicalFormat
            guard
                let best = Self.deepestFormat(
                    in: try stream.availablePhysicalFormats, at: rate,
                    channels: current.mChannelsPerFrame),
                best.mBitsPerChannel != current.mBitsPerChannel
                    || best.mFormatFlags != current.mFormatFlags
                    || current.mSampleRate != rate
            else { continue }
            try stream.setPhysicalFormat(best)
            changed = true
        }
        return changed
    }

    /// Применённый физический формат выхода.
    public struct OutputPrecision: Sendable, Equatable {
        public let bits: Int
        public let isFloat: Bool

        public init(bits: Int, isFloat: Bool) {
            self.bits = bits
            self.isFloat = isFloat
        }

        /// Сколько бит целого сэмпла формат проносит точно: Float32 — 24.
        var integerCapacity: Int { isFloat ? min(bits, 32) - 8 : bits }
    }

    /// Применённые форматы всех выходных потоков. Сводить их к одному
    /// «самому узкому» нельзя: Float32 и int32 узки по-разному (аудит Codex
    /// S25), поэтому источник сверяется с каждым.
    public func outputPrecisions(deviceID: UInt32) throws -> [OutputPrecision] {
        try requireDevice(deviceID).streams(inScope: .output).map { stream in
            let format = try stream.physicalFormat
            return OutputPrecision(
                bits: Int(format.mBitsPerChannel),
                isFloat: format.mFormatFlags & kAudioFormatFlagIsFloat != 0)
        }
    }

    /// Линейный PCM на `rate` с тем же числом каналов: целое прежде float,
    /// затем больше бит. Целое — потому что ЦАП ждёт сэмплы как есть.
    static func deepestFormat(
        in available: [(AudioStreamBasicDescription, ClosedRange<Double>)],
        at rate: Double, channels: UInt32
    ) -> AudioStreamBasicDescription? {
        // Сколько бит целого сэмпла формат несёт точно (Float32 — 24), и при
        // равенстве — целое: int16 не должен обойти Float32, иначе DoP и 24-бит
        // PCM уходили бы урезанными (аудит Codex S25).
        func rank(_ f: AudioStreamBasicDescription) -> (Int, Int) {
            let isFloat = f.mFormatFlags & kAudioFormatFlagIsFloat != 0
            let precision = OutputPrecision(bits: Int(f.mBitsPerChannel), isFloat: isFloat)
            return (precision.integerCapacity, isFloat ? 0 : 1)
        }
        let candidates = available.filter { format, range in
            format.mFormatID == kAudioFormatLinearPCM
                && format.mChannelsPerFrame == channels
                && (format.mSampleRate == rate || (format.mSampleRate == 0 && range.contains(rate)))
        }
        guard var best = candidates.map(\.0).max(by: { rank($0) < rank($1) }) else { return nil }
        best.mSampleRate = rate
        return best
    }

    // MARK: - Hog mode & mixing

    /// Attempts exclusive access. Returns true on success; failure is a
    /// degradation, not an error (SPEC §4.2.1 — show status, keep playing).
    /// True for the machine's built-in output (speakers/headphone jack).
    /// Unknown transport reads as built-in: hogging is only proven safe on
    /// external/virtual devices, so doubt errs toward not hogging.
    public func isBuiltInDevice(deviceID: UInt32) -> Bool {
        guard let device = try? requireDevice(deviceID),
            let transport = try? device.transportType
        else { return true }
        return transport == .builtIn || transport == .unknown
    }

    public func startHogging(deviceID: UInt32) -> Bool {
        guard let device = try? requireDevice(deviceID) else { return false }
        do {
            try device.startHogging()
            return try device.isHogOwner
        } catch {
            Log.audio.info("hog mode unavailable for device \(deviceID)")
            return false
        }
    }

    public func stopHogging(deviceID: UInt32) {
        guard let device = try? requireDevice(deviceID),
            (try? device.isHogOwner) == true
        else { return }
        try? device.stopHogging()
    }

    public func isHogOwner(deviceID: UInt32) -> Bool {
        ((try? requireDevice(deviceID).isHogOwner) ?? false)
    }

    /// Disables the HAL mixer where supported (SPEC §4.2.2). CAAudioHardware
    /// has no wrapper for this property — thin raw HAL write, as the spec allows.
    @discardableResult
    public func disableMixing(deviceID: UInt32) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertySupportsMixing,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(deviceID, &address) else { return false }
        var value: UInt32 = 0
        let status = AudioObjectSetPropertyData(
            deviceID, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
        return status == noErr
    }

    /// Один физический PCM-формат выходного потока: частота (или диапазон,
    /// если поток объявляет «любую»), разрядность и число каналов вместе.
    public struct PhysicalFormat: Sendable, Equatable {
        public let sampleRates: ClosedRange<Double>
        public let bitsPerChannel: Int
        public let channels: Int

        /// Годится ли формат для DoP на этой частоте: точная частота, не меньше
        /// 24 бит и стерео — в одном формате, а не как независимые максимумы.
        public func carriesDoP(at rate: Double) -> Bool {
            sampleRates.contains(rate) && bitsPerChannel >= 24 && channels >= 2
        }
    }

    /// Физические PCM-форматы выходных потоков устройства.
    public func physicalFormats(deviceID: UInt32) throws -> [PhysicalFormat] {
        let device = try requireDevice(deviceID)
        var result: [PhysicalFormat] = []
        for stream in (try? device.streams(inScope: .output)) ?? [] {
            for (format, range) in (try? stream.availablePhysicalFormats) ?? []
            where format.mFormatID == kAudioFormatLinearPCM {
                let rates = format.mSampleRate > 0 ? format.mSampleRate...format.mSampleRate : range
                result.append(
                    PhysicalFormat(
                        sampleRates: rates, bitsPerChannel: Int(format.mBitsPerChannel),
                        channels: Int(format.mChannelsPerFrame)))
            }
        }
        return result
    }

    // MARK: - Досье устройства (фишка B)

    /// Физический формат DSD объявляется четырёхсимвольным кодом `dsd `.
    /// Константы для него в SDK нет, поэтому код собран руками.
    /// ponytail: признак эвристический — драйверы без родного DSD везут
    /// поток через DoP и в списке форматов его не показывают.
    private static let dsdFormatID: UInt32 = 0x6473_6420

    /// Опрос железа: частоты, разрядности, DSD, ручка громкости, микшер.
    /// Ничего не переключает — только читает.
    public func dossier(deviceID: UInt32) throws -> DeviceDossier {
        let device = try requireDevice(deviceID)
        let ranges = try device.availableNominalSampleRates
        let rates = DeviceDossier.probedRates.filter { rate in
            ranges.contains { $0.contains(rate) }
        }

        var depths: Set<Int> = []
        var nativeDSD = false
        for stream in (try? device.streams(inScope: .output)) ?? [] {
            for (format, _) in (try? stream.availablePhysicalFormats) ?? [] {
                if format.mFormatID == kAudioFormatLinearPCM, format.mBitsPerChannel > 0 {
                    depths.insert(Int(format.mBitsPerChannel))
                }
                if format.mFormatID == Self.dsdFormatID { nativeDSD = true }
            }
        }

        return DeviceDossier(
            name: (try? device.name) ?? "Unknown Device",
            uid: (try? device.deviceUID) ?? "",
            transport: (try? device.transportType)?.debugDescription ?? "Unknown",
            sampleRates: rates,
            bitDepths: depths.sorted(),
            nativeDSD: nativeDSD,
            hardwareVolume: hasVolumeControl(deviceID: deviceID),
            mixingControl: supportsMixingControl(deviceID: deviceID),
            builtIn: isBuiltInDevice(deviceID: deviceID))
    }

    /// Отдаёт ли устройство эксклюзивный доступ. Проверка настоящая: берём
    /// hog и тут же отпускаем. Если он уже наш (идёт воспроизведение) —
    /// отвечаем «да», не отпуская: иначе проверка глушила бы музыку.
    public func probeHogging(deviceID: UInt32) -> Bool {
        if isHogOwner(deviceID: deviceID) { return true }
        guard startHogging(deviceID: deviceID) else { return false }
        stopHogging(deviceID: deviceID)
        return true
    }

    /// Есть ли у HAL рычаг микшера — читаем наличие свойства, не трогая его.
    public func supportsMixingControl(deviceID: UInt32) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertySupportsMixing,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
        return AudioObjectHasProperty(deviceID, &address)
    }

    // MARK: - Hardware volume (SPEC §4.4 — never software gain)

    public func hasVolumeControl(deviceID: UInt32) -> Bool {
        guard let device = try? requireDevice(deviceID) else { return false }
        return (try? device.volumeScalar(inScope: .output)) != nil
    }

    public func volumeScalar(deviceID: UInt32) -> Float? {
        try? requireDevice(deviceID).volumeScalar(inScope: .output)
    }

    public func setVolumeScalar(deviceID: UInt32, value: Float) throws {
        try requireDevice(deviceID).setVolumeScalar(
            min(max(value, 0), 1), inScope: .output)
    }

    /// nil — у устройства нет аппаратного Mute.
    public func mute(deviceID: UInt32) -> Bool? {
        try? requireDevice(deviceID).mute(inScope: .output)
    }

    public func setMute(deviceID: UInt32, value: Bool) throws {
        try requireDevice(deviceID).setMute(value, inScope: .output)
    }

    // MARK: - Death observation (SPEC §9 — pause, no auto-resume)

    private var observedDevice: AudioDevice?

    /// Fires once when the observed device disappears.
    public func observeDeviceDeath(
        deviceID: UInt32, onDeath: @escaping @Sendable () -> Void
    ) throws {
        stopObservingDeviceDeath()
        let device = try requireDevice(deviceID)
        try device.whenSelectorChanges(.deviceIsAlive) { _ in
            onDeath()
        }
        observedDevice = device
    }

    public func stopObservingDeviceDeath() {
        if let device = observedDevice {
            try? device.whenSelectorChanges(.deviceIsAlive, perform: nil)
        }
        observedDevice = nil
    }

    // MARK: -

    private func requireDevice(_ id: UInt32) throws -> AudioDevice {
        guard let device = try AudioDevice.devices.first(where: { $0.objectID == id }) else {
            throw PlaybackError.deviceUnavailable
        }
        return device
    }
}

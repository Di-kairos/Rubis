import AVFoundation
import CoreAudio
import EscapementCore
import Foundation
import SFBAudioEngine
import Synchronization
import Testing

@testable import PlaybackEngine

/// Живой баг S23: DSD256 DSF не открывался вовсе — апстримный SFBDSFDecoder
/// принимает только DSD64/128. Тест держит пин на форк `0.13.0-rubis.1`:
/// вернись зависимость на апстрим — он упадёт.
struct DSD256Tests {
    /// Минимальный стерео DSF: заголовок, `fmt `, один блок 4096 байт на канал.
    /// ffmpeg DSF не пишет, поэтому файл собирается здесь (спецификация DSF 1.01).
    static func makeDSF(rate: UInt32) throws -> URL {
        let block = 4096
        let channels = 2
        var data = Data()
        func u32(_ v: UInt32) {
            withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) }
        }
        func u64(_ v: UInt64) {
            withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) }
        }
        let payload = block * channels
        data.append(contentsOf: Array("DSD ".utf8))
        u64(28)
        u64(UInt64(28 + 52 + 12 + payload))
        u64(0)
        data.append(contentsOf: Array("fmt ".utf8))
        u64(52)
        u32(1)  // format version
        u32(0)  // DSD raw
        u32(2)  // channel type: stereo
        u32(UInt32(channels))
        u32(rate)
        u32(1)  // bits per sample, LSB first
        u64(UInt64(block * 8))  // samples per channel
        u32(UInt32(block))
        u32(0)
        data.append(contentsOf: Array("data".utf8))
        u64(UInt64(12 + payload))
        data.append(Data(repeating: 0x69, count: payload))  // DSD silence pattern
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("dsd\(rate)-\(UUID().uuidString).dsf")
        try data.write(to: url)
        return url
    }

    @Test func dsd256DsfGoesOutAsDoPAt705k() throws {
        let url = try Self.makeDSF(rate: 11_289_600)
        defer { try? FileManager.default.removeItem(at: url) }

        let dop = try DoPDecoder(decoder: try DSDDecoder(url: url))
        try dop.open()
        #expect(dop.processingFormat.sampleRate == 705_600)
        let buffer = try #require(
            AVAudioPCMBuffer(pcmFormat: dop.processingFormat, frameCapacity: 512))
        try dop.decode(into: buffer, length: 512)
        #expect(buffer.frameLength == 512)
    }

    /// Живой баг S23, вторая половина: форк открыл файл, но план не выбрал
    /// DoP — список частот устройства обрезался семействами PCM на 384 кГц,
    /// и 705.6 кГц у FiiO QX13 до проверки не доходил. DSD256 уходил в
    /// PCM-конверсию, которая DSD256 не умеет.
    @Test func dsd256PlansDoPWhenOnlyThePhysicalFormatListsTheRate() async throws {
        let url = try Self.makeDSF(rate: 11_289_600)
        defer { try? FileManager.default.removeItem(at: url) }
        let devices = DoPDevices()
        let player = Player(
            devices: devices,
            configuration: AudioConfiguration(dopConfirmedDeviceUIDs: [DoPDevices.dac.uid]),
            engine: SilentEngine())
        let track = Track(
            id: 1, sourceId: "s", relativePath: url.lastPathComponent, title: "Money",
            duration: 1, codec: "dsf", sampleRate: 11_289_600)

        await player.play(items: [PlaybackItem(track: track, url: url)])

        let status = try #require(await player.outputStatus)
        #expect(status.dsdPath == .dop)
        #expect(devices.rate == 705_600)
        #expect(devices.deepened == [705_600])
    }

    /// Аудит Codex S25: HAL не взял 24-битный формат — DoP-пакеты ушли бы
    /// урезанными. Отказ с объяснением, а не шум из ЦАП.
    @Test func doPOnANarrowAppliedFormatIsRefused() async throws {
        let url = try Self.makeDSF(rate: 11_289_600)
        defer { try? FileManager.default.removeItem(at: url) }
        let player = Player(
            devices: DoPDevices(applied: [.init(bits: 16, isFloat: false)]),
            configuration: AudioConfiguration(dopConfirmedDeviceUIDs: [DoPDevices.dac.uid]),
            engine: SilentEngine())
        let track = Track(
            id: 1, sourceId: "s", relativePath: url.lastPathComponent, title: "Money",
            duration: 1, codec: "dsf", sampleRate: 11_289_600)

        await player.play(items: [PlaybackItem(track: track, url: url)])

        guard case .failed(_, let error) = await player.state else {
            Issue.record("DoP на 16-битном выходе не должен играть")
            return
        }
        #expect(error == PlaybackError.dopTruncated(device: DoPDevices.dac.name))
    }

    /// Живой баг S28: DSD128 без подтверждённого DoP висел «играет 0:00» —
    /// SFB переводит в PCM только DSD64. Отказ с подсказкой, частота ЦАП не
    /// трогается.
    @Test func dsd128WithoutDoPIsRefusedBeforeTheRateChanges() async throws {
        let url = try Self.makeDSF(rate: 5_644_800)
        defer { try? FileManager.default.removeItem(at: url) }
        let devices = DoPDevices()
        let player = Player(devices: devices, configuration: AudioConfiguration(), engine: SilentEngine())
        let track = Track(
            id: 1, sourceId: "s", relativePath: url.lastPathComponent, title: "Pardon",
            duration: 1, codec: "dsf", sampleRate: 5_644_800)

        await player.play(items: [PlaybackItem(track: track, url: url)])

        guard case .failed(_, let error) = await player.state else {
            Issue.record("DSD128 без DoP не должен «играть»")
            return
        }
        #expect(error == PlaybackError.dsdNeedsDoP(dsd: 128, device: DoPDevices.dac.name))
        #expect(devices.rate == 44_100)
    }

    /// DSD64 без DoP по-прежнему уходит в PCM-конверсию.
    @Test func dsd64WithoutDoPStillConvertsToPCM() async throws {
        let url = try Self.makeDSF(rate: 2_822_400)
        defer { try? FileManager.default.removeItem(at: url) }
        let player = Player(devices: DoPDevices(), configuration: AudioConfiguration(), engine: SilentEngine())
        let track = Track(
            id: 1, sourceId: "s", relativePath: url.lastPathComponent, title: "Pardon",
            duration: 1, codec: "dsf", sampleRate: 2_822_400)

        await player.play(items: [PlaybackItem(track: track, url: url)])

        let status = try #require(await player.outputStatus)
        #expect(status.dsdPath == .pcmConversion)
    }

    /// Живой баг S28, вторая половина: декодер, не открывшийся в потоке
    /// декодирования SFB, приходит не в `encounteredError`, а в
    /// `decodingAborted`. Без него плеер стоял на «играет 0:00».
    @Test func decodingAbortedFailsTheCurrentTrack() async throws {
        let url = try Self.makeDSF(rate: 2_822_400)
        defer { try? FileManager.default.removeItem(at: url) }
        let engine = DelegateCapturingEngine()
        let player = Player(devices: DoPDevices(), configuration: AudioConfiguration(), engine: engine)
        let track = Track(
            id: 1, sourceId: "s", relativePath: url.lastPathComponent, title: "Pardon",
            duration: 1, codec: "dsf", sampleRate: 2_822_400)
        await player.play(items: [PlaybackItem(track: track, url: url)])
        let delegate = try #require(engine.delegate as? AudioPlayer.Delegate)
        let decoder = try #require(engine.played)

        delegate.audioPlayer?(
            AudioPlayer(), decodingAborted: decoder,
            error: NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "broken"]),
            framesRendered: 0)

        for _ in 0..<100 {
            if case .failed = await player.state { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        guard case .failed(_, let error) = await player.state else {
            Issue.record("прерванное декодирование должно останавливать трек")
            return
        }
        #expect(error == PlaybackError.decodingFailed("broken"))
    }

    /// Живой баг S28: Play после выдернутого ЦАПа шёл с начала, а не с 1:04.
    /// Seek движка сразу после `play` молча не срабатывает, пока декодер не
    /// стал активным; двойник это и изображает — `seek` у него всегда false.
    @Test func startFromAnOffsetSeeksTheDecoderBeforePlay() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("resume-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2))
        do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100))
            buffer.frameLength = 44_100
            try file.write(from: buffer)
        }
        let engine = DelegateCapturingEngine()
        let player = Player(
            devices: DoPDevices(), configuration: AudioConfiguration(), engine: engine)
        let track = Track(
            id: 1, sourceId: "s", relativePath: url.lastPathComponent, title: "Train",
            duration: 1, codec: "wav", sampleRate: 44_100)

        await player.restore(items: [PlaybackItem(track: track, url: url)], at: 0, offset: 0.5)
        await player.togglePlayPause()

        let decoder = try #require(engine.played)
        #expect(decoder.position == 22_050)
    }

    /// Аудит Codex S25: целое обходило Float32 при любой ширине, и при выборе
    /// из int16 и Float32 побеждал int16 — урезая 24-бит PCM и DoP.
    @Test func float32BeatsANarrowerInteger() throws {
        func pcm(_ bits: UInt32, float: Bool) -> (AudioStreamBasicDescription, ClosedRange<Double>) {
            var f = AudioStreamBasicDescription()
            f.mFormatID = kAudioFormatLinearPCM
            f.mFormatFlags = float ? kAudioFormatFlagIsFloat : kAudioFormatFlagIsSignedInteger
            f.mSampleRate = 176_400
            f.mBitsPerChannel = bits
            f.mChannelsPerFrame = 2
            return (f, 176_400...176_400)
        }
        let narrow = try #require(
            AudioDeviceController.deepestFormat(
                in: [pcm(16, float: false), pcm(32, float: true)], at: 176_400, channels: 2))
        #expect(narrow.mFormatFlags & kAudioFormatFlagIsFloat != 0)
        let tie = try #require(
            AudioDeviceController.deepestFormat(
                in: [pcm(32, float: true), pcm(24, float: false)], at: 176_400, channels: 2))
        #expect(tie.mBitsPerChannel == 24, "при равной точности — целое")
    }

    /// Живой баг S23, третья половина: FiiO стоял на 16 бит, DoP-маркеры
    /// обрезались, и ЦАП играл шум. Выбор — 32-бит целое, не 16 и не float.
    @Test func deepestFormatPicksWidestIntegerAtTheRate() throws {
        func pcm(_ rate: Double, _ bits: UInt32, float: Bool = false, ch: UInt32 = 2)
            -> (AudioStreamBasicDescription, ClosedRange<Double>)
        {
            var f = AudioStreamBasicDescription()
            f.mFormatID = kAudioFormatLinearPCM
            f.mFormatFlags = float ? kAudioFormatFlagIsFloat : kAudioFormatFlagIsSignedInteger
            f.mSampleRate = rate
            f.mBitsPerChannel = bits
            f.mChannelsPerFrame = ch
            return (f, rate...rate)
        }
        let fiio = [
            pcm(705_600, 16), pcm(705_600, 32), pcm(44_100, 32), pcm(705_600, 32, float: true),
            pcm(705_600, 32, ch: 8),
        ]
        let best = try #require(
            AudioDeviceController.deepestFormat(in: fiio, at: 705_600, channels: 2))
        #expect(best.mBitsPerChannel == 32)
        #expect(best.mFormatFlags & kAudioFormatFlagIsFloat == 0)
        #expect(best.mChannelsPerFrame == 2)
        #expect(AudioDeviceController.deepestFormat(in: fiio, at: 96_000, channels: 2) == nil)
    }
}

/// FiiO QX13 глазами плеера: номинальные частоты — как их отдаёт
/// `availableSampleRates` (семейства PCM, до 384 кГц), физический формат
/// 705.6 кГц / 32 бит при этом есть.
private final class DoPDevices: AudioDevicesProviding {
    static let dac = AudioDeviceController.DeviceInfo(id: 104, uid: "fiio", name: "FIIO QX13")
    private let current = Mutex<Double>(44_100)
    private let deepenedRates = Mutex<[Double]>([])
    /// Что HAL отдаёт как применённый формат после выбора самого глубокого.
    let applied: [AudioDeviceController.OutputPrecision]
    var rate: Double { current.withLock { $0 } }

    init(applied: [AudioDeviceController.OutputPrecision] = [.init(bits: 32, isFloat: false)]) {
        self.applied = applied
    }
    var deepened: [Double] { deepenedRates.withLock { $0 } }

    func defaultOutputDevice() async throws -> AudioDeviceController.DeviceInfo? { Self.dac }
    func device(uid: String) async throws -> AudioDeviceController.DeviceInfo? { Self.dac }
    func isBuiltInDevice(deviceID: UInt32) async -> Bool { false }
    func startHogging(deviceID: UInt32) async -> Bool { true }
    func stopHogging(deviceID: UInt32) async {}
    func disableMixing(deviceID: UInt32) async -> Bool { true }
    func availableSampleRates(deviceID: UInt32) async throws -> [Double] {
        [44_100, 48_000, 88_200, 96_000, 176_400, 192_000, 352_800, 384_000]
    }
    func physicalFormats(deviceID: UInt32) async throws -> [AudioDeviceController.PhysicalFormat] {
        [352_800.0, 705_600.0].map {
            AudioDeviceController.PhysicalFormat(
                sampleRates: $0...$0, bitsPerChannel: 32, channels: 2)
        }
    }
    func nominalSampleRate(deviceID: UInt32) async throws -> Double { rate }
    func setNominalSampleRate(deviceID: UInt32, rate: Double) async throws {
        current.withLock { $0 = rate }
    }
    func selectDeepestFormat(deviceID: UInt32, rate: Double) async throws -> Bool {
        deepenedRates.withLock { $0.append(rate) }
        return true
    }
    func outputPrecisions(deviceID: UInt32) async throws -> [AudioDeviceController.OutputPrecision] {
        applied
    }
    func hasVolumeControl(deviceID: UInt32) async -> Bool { false }
    func volumeScalar(deviceID: UInt32) async -> Float? { nil }
    func setVolumeScalar(deviceID: UInt32, value: Float) async throws {}
    func mute(deviceID: UInt32) async -> Bool? { nil }
    func setMute(deviceID: UInt32, value: Bool) async throws {}
    func observeDeviceDeath(deviceID: UInt32, onDeath: @escaping @Sendable () -> Void) async throws
    {}
    func stopObservingDeviceDeath() async {}
}

private final class SilentEngine: PlaybackEngineDriving, Sendable {
    var outputDeviceID: AudioObjectID { DoPDevices.dac.id }
    var nowPlayingID: ObjectIdentifier? { nil }
    var queueIsEmpty: Bool { true }
    var currentTime: TimeInterval? { 0 }
    var totalTime: TimeInterval? { 1 }
    func play(_ decoder: any PCMDecoding) throws { try decoder.open() }
    func enqueue(_ decoder: any PCMDecoding) throws {}
    func clearQueue() {}
    @discardableResult func pause() -> Bool { true }
    @discardableResult func resume() -> Bool { true }
    func stop() {}
    @discardableResult func seek(time: TimeInterval) -> Bool { true }
    func setOutputDeviceID(_ id: AudioObjectID) throws {}
    func install(delegate: AnyObject?) {}
}

private final class DelegateCapturingEngine: PlaybackEngineDriving, @unchecked Sendable {
    // Тестовый двойник: пишется и читается из одного теста последовательно.
    var delegate: AnyObject?
    var played: (any PCMDecoding)?
    var outputDeviceID: AudioObjectID { DoPDevices.dac.id }
    var nowPlayingID: ObjectIdentifier? { nil }
    var queueIsEmpty: Bool { true }
    var currentTime: TimeInterval? { 0 }
    var totalTime: TimeInterval? { 1 }
    func play(_ decoder: any PCMDecoding) throws { played = decoder }
    func enqueue(_ decoder: any PCMDecoding) throws {}
    func clearQueue() {}
    @discardableResult func pause() -> Bool { true }
    @discardableResult func resume() -> Bool { true }
    func stop() {}
    @discardableResult func seek(time: TimeInterval) -> Bool { false }
    func setOutputDeviceID(_ id: AudioObjectID) throws {}
    func install(delegate: AnyObject?) { self.delegate = delegate }
}

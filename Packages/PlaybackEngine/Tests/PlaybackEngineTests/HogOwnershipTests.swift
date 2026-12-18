import CoreAudio
import EscapementCore
import Foundation
import SFBAudioEngine
import Synchronization
import Testing

@testable import PlaybackEngine

private let dac = AudioDeviceController.DeviceInfo(id: 7, uid: "usb-dac", name: "USB DAC")
private let speakers = AudioDeviceController.DeviceInfo(id: 9, uid: "built-in", name: "Speakers")

/// Шлюз: вызов HAL висит, пока тест его не отпустит. Так видно, что успело
/// случиться на акторе за время ожидания.
private final class Gate: Sendable {
    private let state = Mutex<(armed: Bool, entered: Bool, waiter: CheckedContinuation<Void, Never>?)>(
        (false, false, nil))

    func arm() { state.withLock { $0.armed = true } }

    /// Держит только первый вызов после `arm()`: остальные проходят сразу.
    func pass() async {
        let caught = state.withLock { state -> Bool in
            defer { state.armed = false }
            return state.armed
        }
        guard caught else { return }
        await withCheckedContinuation { continuation in
            state.withLock {
                $0.entered = true
                $0.waiter = continuation
            }
        }
    }

    var entered: Bool { state.withLock { $0.entered } }

    func open() {
        let waiter = state.withLock { state -> CheckedContinuation<Void, Never>? in
            defer { state.waiter = nil }
            return state.waiter
        }
        waiter?.resume()
    }

    func waitUntilEntered() async {
        while !entered { await Task.yield() }
    }
}

/// Внешний ЦАП с настоящим учётом hog: захвачен ли он процессом сейчас.
private final class HogLedgerDevices: AudioDevicesProviding {
    let hogged = Mutex(false)
    let acquire = Gate()
    let unobserve = Gate()
    let lookup = Gate()
    /// Ожидание сдвига default после hog (`settleAfterHog`).
    let settle = Gate()
    /// Уводит ли hog default на динамики (как CoreAudio с default-ЦАП).
    let movesDefault = Mutex(false)
    /// Движок, уходящий за default (AVAudioEngine так и делает).
    let follower = Mutex<RoutedEngine?>(nil)

    func defaultOutputDevice() async throws -> AudioDeviceController.DeviceInfo? {
        // После hog CoreAudio уводит default на динамики — как в жизни.
        guard movesDefault.withLock({ $0 }), hogged.withLock({ $0 }) else { return dac }
        await settle.pass()
        return speakers
    }
    func device(uid: String) async throws -> AudioDeviceController.DeviceInfo? { dac }
    func isBuiltInDevice(deviceID: UInt32) async -> Bool {
        await lookup.pass()
        return false
    }
    func startHogging(deviceID: UInt32) async -> Bool {
        await acquire.pass()
        hogged.withLock { $0 = true }
        if movesDefault.withLock({ $0 }) { follower.withLock { $0?.followDefault(to: speakers.id) } }
        return true
    }
    func stopHogging(deviceID: UInt32) async { hogged.withLock { $0 = false } }
    func disableMixing(deviceID: UInt32) async -> Bool { true }
    func availableSampleRates(deviceID: UInt32) async throws -> [Double] { [44100, 176400] }
    func physicalFormats(deviceID: UInt32) async throws -> [AudioDeviceController.PhysicalFormat] {
        []
    }
    func nominalSampleRate(deviceID: UInt32) async throws -> Double { 176400 }
    func setNominalSampleRate(deviceID: UInt32, rate: Double) async throws {}
    func selectDeepestFormat(deviceID: UInt32, rate: Double) async throws -> Bool { false }
    func outputPrecisions(deviceID: UInt32) async throws -> [AudioDeviceController.OutputPrecision] {
        [.init(bits: 24, isFloat: false)]
    }
    func hasVolumeControl(deviceID: UInt32) async -> Bool { false }
    func volumeScalar(deviceID: UInt32) async -> Float? { nil }
    func setVolumeScalar(deviceID: UInt32, value: Float) async throws {}
    func mute(deviceID: UInt32) async -> Bool? { nil }
    func setMute(deviceID: UInt32, value: Bool) async throws {}
    func observeDeviceDeath(deviceID: UInt32, onDeath: @escaping @Sendable () -> Void) async throws
    {}
    func stopObservingDeviceDeath() async { await unobserve.pass() }
}

/// Движок, который помнит, куда его переключали.
private final class RoutedEngine: PlaybackEngineDriving, Sendable {
    let switches = Mutex<[AudioObjectID]>([])
    private let device = Mutex<AudioObjectID>(speakers.id)

    var nowPlayingID: ObjectIdentifier? { nil }
    var queueIsEmpty: Bool { true }
    var currentTime: TimeInterval? { 0 }
    var totalTime: TimeInterval? { 5 }
    func play(_ decoder: any PCMDecoding) throws {}
    func enqueue(_ decoder: any PCMDecoding) throws {}
    func clearQueue() {}
    @discardableResult func pause() -> Bool { true }
    @discardableResult func resume() -> Bool { true }
    func stop() {}
    @discardableResult func seek(time: TimeInterval) -> Bool { true }
    var outputDeviceID: AudioObjectID { device.withLock { $0 } }
    func setOutputDeviceID(_ id: AudioObjectID) throws {
        device.withLock { $0 = id }
        switches.withLock { $0.append(id) }
    }
    func followDefault(to id: AudioObjectID) { device.withLock { $0 = id } }
    func install(delegate: AnyObject?) {}
}

private final class SilentEngine: PlaybackEngineDriving, Sendable {
    var nowPlayingID: ObjectIdentifier? { nil }
    var queueIsEmpty: Bool { true }
    var currentTime: TimeInterval? { 0 }
    var totalTime: TimeInterval? { 5 }
    func play(_ decoder: any PCMDecoding) throws {}
    func enqueue(_ decoder: any PCMDecoding) throws {}
    func clearQueue() {}
    @discardableResult func pause() -> Bool { true }
    @discardableResult func resume() -> Bool { true }
    func stop() {}
    @discardableResult func seek(time: TimeInterval) -> Bool { true }
    var outputDeviceID: AudioObjectID { dac.id }
    func setOutputDeviceID(_ id: AudioObjectID) throws {}
    func install(delegate: AnyObject?) {}
}

/// Аудит Codex S25 №7: захват и отпуск ЦАП ждут HAL вне актора, и команда,
/// обогнавшая их за это время, не должна оставить ЦАП ни захваченным зря,
/// ни отпущенным из-под новой команды.
struct HogOwnershipTests {
    private func rig() throws -> (Player, HogLedgerDevices, [PlaybackItem]) {
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Fixtures")
        let url = try #require(
            try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "flac" }.sorted { $0.path < $1.path }.first)
        let devices = HogLedgerDevices()
        let player = Player(devices: devices, engine: SilentEngine())
        let item = PlaybackItem(
            track: Track(
                id: 1, sourceId: "s", relativePath: url.lastPathComponent, title: "A",
                duration: 5, codec: "flac", sampleRate: 176400),
            url: url)
        return (player, devices, [item])
    }

    @Test func stopDuringTheAcquireLeavesTheDacFree() async throws {
        let (player, devices, items) = try rig()
        devices.acquire.arm()
        let starting = Task { await player.play(items: items, startAt: 0) }
        await devices.acquire.waitUntilEntered()

        await player.stop()
        devices.acquire.open()
        await starting.value

        #expect(devices.hogged.withLock { $0 } == false, "остановленный плеер ЦАП не держит")
    }

    /// Второй круг аудита: Stop успел, пока старт ещё только спрашивал HAL об
    /// устройстве, — устаревший старт не должен потом заводить захват.
    @Test func stopBeforeTheAcquireStartsLeavesTheDacFree() async throws {
        let (player, devices, items) = try rig()
        devices.lookup.arm()
        let starting = Task { await player.play(items: items, startAt: 0) }
        await devices.lookup.waitUntilEntered()

        await player.stop()
        devices.lookup.open()
        await starting.value

        #expect(devices.hogged.withLock { $0 } == false, "устаревший старт ЦАП не захватил")
    }

    /// Третий круг аудита: Stop, пока старт ждёт сдвига default после hog.
    /// Устаревшая команда не должна потом переключать движок на свой выход.
    @Test func stopDuringTheSettleDoesNotRerouteTheEngine() async throws {
        let (_, devices, items) = try rig()
        let engine = RoutedEngine()
        let player = Player(devices: devices, engine: engine)
        devices.movesDefault.withLock { $0 = true }
        devices.follower.withLock { $0 = engine }
        devices.settle.arm()
        let starting = Task { await player.play(items: items, startAt: 0) }
        await devices.settle.waitUntilEntered()

        await player.stop()
        let switchesAtStop = engine.switches.withLock { $0.count }
        devices.settle.open()
        await starting.value

        #expect(engine.switches.withLock { $0.count } == switchesAtStop, "после Stop выход не трогают")
    }

    @Test func anOldReleaseDoesNotFreeTheNewCommandsHog() async throws {
        let (player, devices, items) = try rig()
        await player.play(items: items, startAt: 0)
        #expect(devices.hogged.withLock { $0 })

        devices.unobserve.arm()
        let stopping = Task { await player.stop() }
        await devices.unobserve.waitUntilEntered()

        await player.play(items: items, startAt: 0)
        devices.unobserve.open()
        await stopping.value

        #expect(devices.hogged.withLock { $0 }, "новый старт держит ЦАП эксклюзивно")
    }
}

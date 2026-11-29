// audio-verify — CLI подтверждения bit-perfect тракта (SPEC §4.6).
//
// Схема: каждый файл из Fixtures/ проигрывается через PlaybackEngine в
// loopback-устройство (BlackHole 2ch), одновременно вход BlackHole пишется
// в память, затем запись побитово сравнивается с эталонной декодировкой файла.
// Acceptance фазы 3 — совпадение для 44.1–192 кГц, 16 и 24 бит.

import AVFoundation
import CoreAudio
import EscapementCore
import Foundation
import PlaybackEngine
import SFBAudioEngine

// MARK: - Reference decode

/// Декодирует файл целиком в интерливленный Float32 (точное представление
/// для источников ≤ 24 бит — сравнение по битам корректно).
func decodeReference(url: URL) throws -> (samples: [Float], format: AVAudioFormat) {
    let decoder = try AudioDecoder(url: url)
    try decoder.open()
    let format = decoder.processingFormat
    if ProcessInfo.processInfo.environment["VERIFY_DEBUG"] != nil {
        FileHandle.standardError.write(
            Data("debug: format=\(format) length=\(decoder.length)\n".utf8))
    }
    var all: [Float] = []
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 65536)!
    while true {
        try decoder.decode(into: buffer, length: 65536)
        if buffer.frameLength == 0 { break }
        let channels = Int(format.channelCount)
        let frames = Int(buffer.frameLength)
        if let data = buffer.floatChannelData {
            // deinterleaved float → interleave as-is
            for frame in 0..<frames {
                for ch in 0..<channels {
                    all.append(data[ch][frame])
                }
            }
        } else if let data = buffer.int32ChannelData {
            // SFB decodes FLAC to high-aligned integer PCM in 4-byte containers.
            // CoreAudio's exact int→float mapping is int32 / 2^31; results fit
            // Float32's 24-bit mantissa losslessly for ≤24-bit sources.
            for frame in 0..<frames {
                for ch in 0..<channels {
                    all.append(Float(Double(data[ch][frame]) / 2_147_483_648.0))
                }
            }
        } else {
            throw VerifyError.playbackFailed("unsupported decode buffer layout: \(format)")
        }
    }
    return (all, format)
}

// MARK: - Loopback capture

/// Пишет вход loopback-устройства напрямую через HAL IOProc — без
/// AVAudioEngine, значит без скрытых конвертаций формата на пути захвата.
/// BlackHole отдаёт на входе ровно те Float32-биты, что пришли на выход.
final class LoopbackRecorder {
    private let deviceID: AudioDeviceID
    private var procID: AudioDeviceIOProcID?
    private let lock = NSLock()
    private var samples: [Float] = []
    private var signalHostTime: UInt64?
    /// Следующий ожидаемый `mSampleTime` HAL: разрыв значит, что захват
    /// потерял циклы, и сравнение могло их не заметить (аудит Codex S25).
    private var expectedSampleTime: Double?
    private var gaps = 0
    /// Цикл не влез в заранее выделенный буфер: расти на IO-потоке нельзя.
    private var overflows = 0
    private var captured = 0

    /// Разрывы захвата, переполнения и всего захвачено сэмплов.
    var integrity: (gaps: Int, overflows: Int, captured: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (gaps, overflows, captured)
    }

    /// Host time of the first non-zero captured sample (for `MEASURE=1`).
    var firstSignalHostTime: UInt64? {
        lock.lock()
        defer { lock.unlock() }
        return signalHostTime
    }

    /// Device rate, used only to place the first signal inside a chunk.
    var sampleRate: Double = 48000

    init(deviceID: AudioDeviceID) {
        self.deviceID = deviceID
    }

    func start() throws {
        // Room for 10 s of 192 kHz stereo up front: growing the array inside
        // the IOProc copies megabytes on the device's IO thread, the cycle
        // (2.7 ms at 192 kHz) is missed and 512 frames record as silence.
        samples.reserveCapacity(192_000 * 2 * 10)
        var procID: AudioDeviceIOProcID?
        let status = AudioDeviceCreateIOProcIDWithBlock(&procID, deviceID, nil) {
            [weak self] _, inInputData, inInputTime, _, _ in
            guard let self else { return }
            let abl = UnsafeMutableAudioBufferListPointer(
                UnsafeMutablePointer(mutating: inInputData))
            // Каналы — либо один интерливленный буфер, либо буфер на канал.
            // Пишем прямо в заранее выделенный `samples`: никаких массивов на
            // IO-потоке.
            // ponytail: замок остаётся — drain держит его на время swap;
            // lock-free кольцо, если захват когда-нибудь споткнётся о него.
            guard abl.count > 0, let firstData = abl[0].mData else { return }
            let perBuffer = Int(abl[0].mDataByteSize) / MemoryLayout<Float>.size
            let channels = abl.count == 1 ? 2 : abl.count
            let total = perBuffer * abl.count
            let time = inInputTime.pointee
            self.lock.lock()
            defer { self.lock.unlock() }
            if time.mFlags.contains(.sampleTimeValid) {
                if let expected = self.expectedSampleTime, abs(time.mSampleTime - expected) > 0.5 {
                    self.gaps += 1
                }
                self.expectedSampleTime = time.mSampleTime + Double(total / channels)
            }
            guard self.samples.count + total <= self.samples.capacity else {
                self.overflows += 1
                return
            }
            let base = self.samples.count
            if abl.count == 1 {
                self.samples.append(
                    contentsOf: UnsafeBufferPointer(
                        start: firstData.assumingMemoryBound(to: Float.self), count: perBuffer))
            } else {
                for frame in 0..<perBuffer {
                    for channel in 0..<abl.count {
                        let data = abl[channel].mData ?? firstData
                        self.samples.append(data.assumingMemoryBound(to: Float.self)[frame])
                    }
                }
            }
            self.captured += total
            if self.signalHostTime == nil, time.mFlags.contains(.hostTimeValid),
                let index = self.samples[base...].firstIndex(where: { $0 != 0 })
            {
                // Chunk start + offset of the first non-zero frame.
                let frames = Double((index - base) / channels)
                self.signalHostTime = time.mHostTime + nanosToHost(frames / self.sampleRate * 1e9)
            }
        }
        guard status == noErr, let procID else {
            throw VerifyError.captureSetupFailed("AudioDeviceCreateIOProcID: \(status)")
        }
        self.procID = procID
        let startStatus = AudioDeviceStart(deviceID, procID)
        guard startStatus == noErr else {
            throw VerifyError.captureSetupFailed("AudioDeviceStart: \(startStatus)")
        }
    }

    /// Hands over what was captured so far. `spare` must be reserved like
    /// `samples`: the swap keeps the IO thread on a buffer that never grows.
    func drain(swappingWith spare: inout [Float]) {
        spare.removeAll(keepingCapacity: true)
        lock.lock()
        swap(&samples, &spare)
        lock.unlock()
    }

    func stop() -> [Float] {
        if let procID {
            AudioDeviceStop(deviceID, procID)
            AudioDeviceDestroyIOProcID(deviceID, procID)
        }
        procID = nil
        lock.lock()
        defer { lock.unlock() }
        return samples
    }
}

// MARK: - Comparison

/// Ищет референс в записи (запись начинается с тишины/мусора) и сравнивает
/// побитово весь остаток. Возвращает nil при успехе, иначе описание ошибки.
func compare(reference: [Float], recording: [Float], channels: Int) -> String? {
    guard !reference.isEmpty else { return "empty reference" }
    guard recording.count >= reference.count else {
        return "recording shorter than reference (\(recording.count) < \(reference.count))"
    }
    // Окно поиска — первые 2048 сэмплов референса, пропуская нулевой хвост.
    let window = min(2048, reference.count)
    var offset: Int?
    let searchLimit = recording.count - reference.count
    outer: for candidate in 0...max(searchLimit, 0) {
        if recording[candidate] == reference[0] {
            for i in 1..<window where recording[candidate + i] != reference[i] {
                continue outer
            }
            offset = candidate
            break
        }
    }
    guard let start = offset else { return "reference pattern not found in recording" }

    // Хвост записи может обрезаться на не-кратной границе буфера — допускаем
    // недостающие последние < 1 буфер (4096×ch) сэмплов.
    let tailSlack = 4096 * channels
    let comparable = min(reference.count, recording.count - start)
    guard reference.count - comparable <= tailSlack else {
        return "recording truncated: only \(comparable)/\(reference.count) samples captured"
    }
    for i in 0..<comparable where recording[start + i] != reference[i] {
        return
            "first mismatch at sample \(i) (offset \(start)): ref \(reference[i]) rec \(recording[start + i])"
    }
    return nil
}

// MARK: - Device discovery

enum VerifyError: Error, CustomStringConvertible {
    case loopbackNotFound
    case captureSetupFailed(String)
    case playbackFailed(String)

    var description: String {
        switch self {
        case .loopbackNotFound:
            return """
                Loopback device not found. Install BlackHole 2ch:
                  brew install blackhole-2ch
                (перезагрузка coreaudiod: sudo killall coreaudiod)
                """
        case .captureSetupFailed(let reason): return "capture setup failed: \(reason)"
        case .playbackFailed(let reason): return "playback failed: \(reason)"
        }
    }
}

func findLoopbackDevice(_ controller: AudioDeviceController) async throws
    -> AudioDeviceController.DeviceInfo
{
    let devices = try await controller.outputDevices()
    guard
        let loopback = devices.first(where: {
            $0.name.localizedCaseInsensitiveContains("BlackHole")
        })
    else { throw VerifyError.loopbackNotFound }
    return loopback
}

// MARK: - Single-file verification

struct FixtureResult {
    let name: String
    let passed: Bool
    let detail: String
}

func parseFixture(url: URL) -> (rate: Int, bits: Int)? {
    // имя вида sine-176400-24.flac
    let parts = url.deletingPathExtension().lastPathComponent.split(separator: "-")
    guard parts.count == 3, let rate = Int(parts[1]), let bits = Int(parts[2]) else { return nil }
    return (rate, bits)
}

func verifyFixture(
    url: URL, loopback: AudioDeviceController.DeviceInfo,
    controller: AudioDeviceController
) async -> FixtureResult {
    let name = url.lastPathComponent
    guard let meta = parseFixture(url: url) else {
        return FixtureResult(name: name, passed: false, detail: "unparseable fixture name")
    }
    do {
        let (reference, refFormat) = try decodeReference(url: url)
        let channels = Int(refFormat.channelCount)

        // Частоту выставляем ДО старта захвата и воспроизведения; Player увидит
        // совпадение и не будет вставлять паузу смены частоты. Ждём, пока HAL
        // реально подтвердит новую частоту — большие даунсвитчи (192k→44.1k)
        // применяются не мгновенно, ранний старт глотает первые сэмплы.
        try await controller.setNominalSampleRate(
            deviceID: loopback.id, rate: Double(meta.rate))
        var settleWaited = 0
        while settleWaited < 2000 {
            let actual = try await controller.nominalSampleRate(deviceID: loopback.id)
            if actual == Double(meta.rate) { break }
            try await Task.sleep(for: .milliseconds(50))
            settleWaited += 50
        }
        try await Task.sleep(for: .milliseconds(500))

        let player = Player(
            devices: controller,
            configuration: AudioConfiguration(
                exclusiveAccess: false,  // BlackHole делит вход и выход — hog ломает захват
                sampleRateChangeDelay: .milliseconds(150),
                rateFallback: .refuse,
                preferredDeviceUID: loopback.uid))

        let track = Track(
            sourceId: "audio-verify", title: name, duration: 5,
            codec: "flac", sampleRate: meta.rate, bitDepth: meta.bits)
        let item = PlaybackItem(track: track, url: url)

        // Прогревочный проход: после смены частоты аудио-граф глотает первые
        // ~100 мс. Первый прогон греет тракт, записываем второй.
        await player.play(items: [item])
        if case .failed(_, let error) = await player.state {
            return FixtureResult(name: name, passed: false, detail: "warm-up: \(error)")
        }
        var warmWaited = 0
        while warmWaited < 8000 {
            if case .idle = await player.state { break }
            try await Task.sleep(for: .milliseconds(100))
            warmWaited += 100
        }

        let recorder = LoopbackRecorder(deviceID: loopback.id)
        try recorder.start()
        try await Task.sleep(for: .milliseconds(200))

        await player.play(items: [item])
        if case .failed(_, let error) = await player.state {
            _ = recorder.stop()
            return FixtureResult(name: name, passed: false, detail: "playback: \(error)")
        }

        // Ждём конца воспроизведения (фикстура 5 с + запас).
        var waited = 0
        while waited < 8000 {
            if case .idle = await player.state { break }
            try await Task.sleep(for: .milliseconds(100))
            waited += 100
        }
        try await Task.sleep(for: .milliseconds(300))
        let recording = recorder.stop()
        await player.stop()

        if let mismatch = compare(reference: reference, recording: recording, channels: channels) {
            var detail = mismatch
            if ProcessInfo.processInfo.environment["VERIFY_DEBUG"] != nil {
                let peakRec = recording.map(abs).max() ?? 0
                let peakRef = reference.prefix(20000).map(abs).max() ?? 0
                let nonzero = recording.lazy.filter { $0 != 0 }.count
                detail +=
                    " [rec: \(recording.count) samples, peak \(peakRec), nonzero \(nonzero); ref peak \(peakRef), ref[0..4]=\(Array(reference.prefix(4))), recNZ[0..4]=\(Array(recording.drop(while: { $0 == 0 }).prefix(4)))]"
            }
            return FixtureResult(name: name, passed: false, detail: detail)
        }
        return FixtureResult(name: name, passed: true, detail: "bit-perfect")
    } catch {
        return FixtureResult(name: name, passed: false, detail: "\(error)")
    }
}

// MARK: - Budgets (SPEC §12)

func nanosToHost(_ nanos: Double) -> UInt64 {
    var info = mach_timebase_info_data_t()
    mach_timebase_info(&info)
    return UInt64(nanos * Double(info.denom) / Double(info.numer))
}

func hostToMillis(_ ticks: UInt64) -> Double {
    var info = mach_timebase_info_data_t()
    mach_timebase_info(&info)
    return Double(ticks) * Double(info.numer) / Double(info.denom) / 1e6
}

/// Core-seconds this process has burned (user + system), like Activity Monitor.
func cpuSeconds() -> Double {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    func seconds(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1e6 }
    return seconds(usage.ru_utime) + seconds(usage.ru_stime)
}

func waitIdle(_ player: Player, limitMillis: Int) async throws {
    var waited = 0
    while waited < limitMillis {
        if case .idle = await player.state { return }
        try await Task.sleep(for: .milliseconds(50))
        waited += 50
    }
}

/// `MEASURE=1 audio-verify` — the two SPEC §12 budgets that need no DAC:
/// Play → first sample (rate already matched, so no rate-change pause) and
/// CPU while playing FLAC 24/96. Latency is seen at the loopback input, so it
/// includes the device's own output buffering — an upper bound.
@MainActor
func measureBudgets(
    fixtures: [URL], loopback: AudioDeviceController.DeviceInfo,
    controller: AudioDeviceController
) async {
    guard let url = fixtures.first(where: { $0.lastPathComponent == "noise-96000-24.flac" })
    else {
        report("noise-96000-24.flac missing — run Tools/make-fixtures.sh")
        return
    }
    do {
        try await controller.setNominalSampleRate(deviceID: loopback.id, rate: 96000)
        try await Task.sleep(for: .milliseconds(800))
        let player = Player(
            devices: controller,
            configuration: AudioConfiguration(
                exclusiveAccess: false, sampleRateChangeDelay: .milliseconds(150),
                rateFallback: .refuse, preferredDeviceUID: loopback.uid))
        let track = Track(
            sourceId: "audio-verify", title: url.lastPathComponent, duration: 5,
            codec: "flac", sampleRate: 96000, bitDepth: 24)
        let item = PlaybackItem(track: track, url: url)

        // Warm-up: first run opens the device and the graph.
        await player.play(items: [item])
        try await waitIdle(player, limitMillis: 8000)

        var latencies: [Double] = []
        for _ in 0..<7 {
            let recorder = LoopbackRecorder(deviceID: loopback.id)
            recorder.sampleRate = 96000
            try recorder.start()
            try await Task.sleep(for: .milliseconds(300))
            let pressed = mach_absolute_time()
            await player.play(items: [item])
            try await Task.sleep(for: .milliseconds(600))
            await player.stop()
            _ = recorder.stop()
            if let first = recorder.firstSignalHostTime, first > pressed {
                latencies.append(hostToMillis(first - pressed))
            }
            try await Task.sleep(for: .milliseconds(300))
        }
        latencies.sort()
        let median = latencies.isEmpty ? 0 : latencies[latencies.count / 2]
        report(
            String(
                format:
                    "Play → first sample: median %.1f ms, min %.1f, max %.1f (%d/7 runs) — budget < 150 ms",
                median, latencies.first ?? 0, latencies.last ?? 0, latencies.count))

        // CPU: six copies back to back, ~30 s of FLAC 24/96, no capture running.
        let queue = Array(repeating: item, count: 6)
        let cpuStart = cpuSeconds()
        let wallStart = mach_absolute_time()
        await player.play(items: queue)
        try await waitIdle(player, limitMillis: 45000)
        let wall = hostToMillis(mach_absolute_time() - wallStart) / 1000
        let percent = (cpuSeconds() - cpuStart) / wall * 100
        report(
            String(
                format:
                    "CPU while playing FLAC 24/96: %.2f%% of one core over %.1f s — budget < 3%%",
                percent, wall))
    } catch {
        report("measure failed: \(error)")
    }
}

// MARK: - Soak (SPEC §12: no dropouts over 8 hours)

/// Checks a capture of one file played back to back against its decode, sample
/// by sample, without keeping the capture. Gapless joins make the output exactly
/// periodic, so any dropped or inserted sample breaks the period.
struct PeriodicChecker {
    let reference: [Float]
    /// Index into `reference` of the next expected sample; nil until locked on.
    private var phase: Int?
    private var pending: [Float] = []
    private(set) var checkedSamples = 0
    private(set) var dropouts = 0

    init(reference: [Float]) {
        self.reference = reference
    }

    mutating func feed(_ chunk: [Float]) {
        var start = 0
        while start < chunk.count {
            guard var index = phase else {
                pending.append(contentsOf: chunk[start...])
                lockOn()
                return
            }
            var i = start
            while i < chunk.count, chunk[i] == reference[index] {
                index += 1
                if index == reference.count { index = 0 }
                i += 1
            }
            checkedSamples += i - start
            if i == chunk.count {
                phase = index
                return
            }
            // ponytail: re-lock waits for the next period start, so up to one
            // period (5 s) after each dropout goes unchecked; fine while 0 is the goal.
            dropouts += 1
            if ProcessInfo.processInfo.environment["VERIFY_DEBUG"] != nil {
                let ctx = chunk[max(i - 4, 0)..<min(i + 6, chunk.count)]
                print(
                    "DBG mismatch: checked=\(checkedSamples) refIndex=\(index)/\(reference.count) got=\(Array(ctx)) want=\(Array(reference[max(index - 4, 0)..<min(index + 6, reference.count)]))"
                )
            }
            phase = nil
            start = i
        }
    }

    /// Finds the start of a period in `pending` and checks everything after it.
    private mutating func lockOn() {
        let window = min(2048, reference.count)
        guard pending.count >= window else { return }
        var candidate = 0
        while candidate + window <= pending.count {
            if pending[candidate] == reference[0],
                pending[candidate..<candidate + window].elementsEqual(reference[0..<window])
            {
                let rest = Array(pending[candidate...])
                pending = []
                phase = 0
                feed(rest)
                return
            }
            candidate += 1
        }
        // Keep only the tail that may still hold the start of a window.
        pending.removeFirst(pending.count - window + 1)
    }
}

/// `SOAK=<hours> audio-verify` — FLAC 24/96 queued back to back into the
/// loopback for that long, every captured sample checked. Queue copies, not
/// repeat-track: the player does not arm a gapless join from a track to itself.
/// Exit 0 only with zero dropouts.
@MainActor
func soak(
    hours: Double, fixtures: [URL], loopback: AudioDeviceController.DeviceInfo,
    controller: AudioDeviceController
) async -> Bool {
    guard let url = fixtures.first(where: { $0.lastPathComponent == "noise-96000-24.flac" })
    else {
        report("noise-96000-24.flac missing — run Tools/make-fixtures.sh")
        return false
    }
    do {
        let (reference, _) = try decodeReference(url: url)
        try await controller.setNominalSampleRate(deviceID: loopback.id, rate: 96000)
        try await Task.sleep(for: .milliseconds(800))
        let player = Player(
            devices: controller,
            configuration: AudioConfiguration(
                exclusiveAccess: false, sampleRateChangeDelay: .milliseconds(150),
                rateFallback: .refuse, preferredDeviceUID: loopback.uid))
        let track = Track(
            sourceId: "audio-verify", title: url.lastPathComponent, duration: 5,
            codec: "flac", sampleRate: 96000, bitDepth: 24)

        let recorder = LoopbackRecorder(deviceID: loopback.id)
        try recorder.start()
        try await Task.sleep(for: .milliseconds(300))
        // 5 s per copy, plus slack so the queue outlasts the run.
        let copies = Int(hours * 3600 / 5) + 10
        await player.play(
            items: Array(repeating: PlaybackItem(track: track, url: url), count: copies))

        var checker = PeriodicChecker(reference: reference)
        var spare: [Float] = []
        spare.reserveCapacity(192_000 * 2 * 10)
        let started = Date()
        var nextReport = 600.0
        var stoppedEarly: String?
        while Date().timeIntervalSince(started) < hours * 3600 {
            try await Task.sleep(for: .seconds(1))
            if case .failed(_, let error) = await player.state {
                stoppedEarly = "player failed: \(error)"
                break
            }
            recorder.drain(swappingWith: &spare)
            checker.feed(spare)
            let elapsed = Date().timeIntervalSince(started)
            if elapsed >= nextReport {
                nextReport += 600
                report(soakLine(elapsed: elapsed, checker: checker))
            }
        }
        // Anything captured after the last drain is dropped: stopping the
        // player puts silence into it.
        await player.stop()
        _ = recorder.stop()
        let elapsed = Date().timeIntervalSince(started)
        if let stoppedEarly { report("STOPPED: \(stoppedEarly)") }
        report("\nSOAK " + soakLine(elapsed: elapsed, checker: checker))
        // Не проверено может быть только тишина перед стартом и захват после
        // последнего drain (до секунды). Прежний допуск 10% пропускал выпавший целиком период:
        // детектор снова попадал в фазу (аудит Codex S25). Разрыв или
        // переполнение захвата — тоже провал: потерянное сравнение не видит.
        let integrity = recorder.integrity
        let unchecked = Double(integrity.captured - checker.checkedSamples) / 2 / 96000
        // Захват, переставший приходить совсем, разрыва не покажет — следующего
        // цикла нет. Поэтому ещё и сверка с часами: захвачено не меньше, чем
        // прошло времени (второй круг аудита Codex S25).
        let capturedSeconds = Double(integrity.captured) / 2 / 96000
        report(
            "capture: \(integrity.gaps) gaps, \(integrity.overflows) overflows, "
                + String(
                    format: "%.2f s unchecked, %.2f s captured of %.2f s", unchecked,
                    capturedSeconds, elapsed))
        return stoppedEarly == nil && checker.dropouts == 0 && checker.checkedSamples > 0
            && integrity.gaps == 0 && integrity.overflows == 0 && unchecked <= 3
            && capturedSeconds >= elapsed - 1
    } catch {
        report("soak failed: \(error)")
        return false
    }
}

/// The detector must see a clean stream as clean and one lost sample as a
/// dropout — otherwise a night of "0 dropouts" proves nothing.
func checkerSelfTest() -> Bool {
    let reference = (0..<10_000).map { Float(($0 * 7919) % 10_007) / 10_007 + 0.001 }
    let silence = [Float](repeating: 0, count: 3000)
    let clean = silence + Array(repeating: reference, count: 5).flatMap { $0 }
    var lost = clean
    lost.remove(at: 25_000)
    var a = PeriodicChecker(reference: reference)
    var b = PeriodicChecker(reference: reference)
    // Uneven chunks, like IO cycles.
    for chunk in stride(from: 0, to: clean.count, by: 777) {
        a.feed(Array(clean[chunk..<min(chunk + 777, clean.count)]))
    }
    for chunk in stride(from: 0, to: lost.count, by: 777) {
        b.feed(Array(lost[chunk..<min(chunk + 777, lost.count)]))
    }
    return a.dropouts == 0 && a.checkedSamples == 50_000 && b.dropouts == 1
}

func soakLine(elapsed: Double, checker: PeriodicChecker) -> String {
    String(
        format: "%.2f h: %d dropouts, %.2f h of audio checked bit for bit",
        elapsed / 3600, checker.dropouts, Double(checker.checkedSamples) / 2 / 96000 / 3600)
}

// MARK: - Entry point

// Проверка чужого отчёта о тракте (D-012): `audio-verify --verify-receipt
// <файл>`. Живёт здесь, а не отдельной утилитой, потому что бинарь и так едет
// в бандле — подписанный отчёт должен проверяться тем, что уже есть у слушателя.
if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "--verify-receipt" {
    guard CommandLine.arguments.count > 2,
        let text = try? String(contentsOfFile: CommandLine.arguments[2], encoding: .utf8)
    else {
        print("usage: audio-verify --verify-receipt <receipt.txt>")
        exit(2)
    }
    guard let parsed = ReceiptSigning.parse(receipt: text) else {
        print("No signature in this receipt — nothing to verify.")
        exit(2)
    }
    if ReceiptSigning.verify(body: parsed.body, signature: parsed.signature) {
        // Сказать «отчёт подлинный» здесь было бы враньём: ключ печатается в
        // том же файле, и подделыватель подпишет свой текст своим ключом.
        // Проверка отвечает ровно на один вопрос — не правили ли текст после
        // подписи вот этим ключом.
        print("OK — unchanged since it was signed by this key:")
        print("Key  \(parsed.signature.publicKey)")
        print("Compare that key with the one you saw in earlier receipts from the same install.")
        exit(0)
    }
    print("FAILED — the text does not match its signature.")
    exit(1)
}

// Каталог фикстур: argv[1] или ./Fixtures. argv[2] — файл-отчёт (для запуска
// через LaunchServices, где stdout уходит в системный лог).
let fixturesDir =
    CommandLine.arguments.count > 1
    ? URL(fileURLWithPath: CommandLine.arguments[1])
    : URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent("Fixtures")
let reportPath = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : nil
var reportLines: [String] = []
@MainActor
func report(_ line: String) {
    print(line)
    reportLines.append(line)
    if let reportPath {
        try? reportLines.joined(separator: "\n").write(
            toFile: reportPath, atomically: true, encoding: .utf8)
    }
}

guard
    let fixtureURLs = try? FileManager.default.contentsOfDirectory(
        at: fixturesDir, includingPropertiesForKeys: nil
    )
    .filter({ $0.pathExtension == "flac" })
    .sorted(by: { $0.lastPathComponent < $1.lastPathComponent }),
    !fixtureURLs.isEmpty
else {
    print("No fixtures in \(fixturesDir.path). Run Tools/make-fixtures.sh first.")
    exit(2)
}

// Захват аудио-входа требует microphone-permission (TCC) даже для loopback.
// Запрашиваем явно (вшитый Info.plist даёт usage description для промпта),
// но не блокируемся: решает фактический захват.
let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
print("mic permission status: \(micStatus.rawValue) (3=authorized)")
if micStatus != .authorized {
    let granted = await AVCaptureDevice.requestAccess(for: .audio)
    print("mic request result: \(granted)")
}

let controller = AudioDeviceController()
let loopback: AudioDeviceController.DeviceInfo
do {
    loopback = try await findLoopbackDevice(controller)
} catch {
    print("\(error)")
    exit(2)
}

report("Loopback: \(loopback.name) [\(loopback.uid)]")
report("Fixtures: \(fixtureURLs.count)\n")

if ProcessInfo.processInfo.environment["MEASURE"] != nil {
    await measureBudgets(fixtures: fixtureURLs, loopback: loopback, controller: controller)
    exit(0)
}

if let value = ProcessInfo.processInfo.environment["SOAK"] {
    guard let hours = Double(value), hours > 0 else {
        print("SOAK takes hours, e.g. SOAK=8")
        exit(2)
    }
    guard checkerSelfTest() else {
        report("dropout detector self-test FAILED — soak would not catch a dropout")
        exit(2)
    }
    let passed = await soak(
        hours: hours, fixtures: fixtureURLs, loopback: loopback, controller: controller)
    exit(passed ? 0 : 1)
}

var results: [FixtureResult] = []
for url in fixtureURLs {
    let result = await verifyFixture(url: url, loopback: loopback, controller: controller)
    let mark = result.passed ? "PASS" : "FAIL"
    report("[\(mark)] \(result.name) — \(result.detail)")
    results.append(result)
}

let failed = results.filter { !$0.passed }
report("\n\(results.count - failed.count)/\(results.count) bit-perfect")
exit(failed.isEmpty ? 0 : 1)

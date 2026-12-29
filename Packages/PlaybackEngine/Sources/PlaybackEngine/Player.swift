import EscapementCore
import Foundation
import SFBAudioEngine

/// A queue entry: the library track plus a resolved playable URL.
/// URL resolution (bookmarks, stream cache) is the app's job — the engine
/// never touches the database or the network.
public struct PlaybackItem: Sendable, Equatable {
    public let track: Track
    public let url: URL

    public init(track: Track, url: URL) {
        self.track = track
        self.url = url
    }
}

/// Playback facade (SPEC §4.2, §4.5): queue, gapless, device preparation,
/// honest OutputStatus. All real-time audio stays inside SFBAudioEngine —
/// nothing here runs on the render thread.
public actor Player {
    public private(set) var state: PlaybackState = .idle {
        didSet { stateContinuations.values.forEach { $0.yield(state) } }
    }
    public private(set) var outputStatus: OutputStatus? {
        didSet { statusContinuations.values.forEach { $0.yield(outputStatus) } }
    }
    /// Set when the output device vanished mid-play (SPEC §9): paused, badge red,
    /// cleared on the next successful play. Never auto-resumes.
    public private(set) var outputDeviceLost = false
    /// Секунда, на которой пропал выход — с неё Play поднимает трек заново.
    private var lostAtOffset: TimeInterval?

    private let engine: any PlaybackEngineDriving
    private let devices: any AudioDevicesProviding
    private var config: AudioConfiguration
    private var bridge: DelegateBridge?
    /// События движка идут одним потоком в порядке прихода: `renderingComplete`
    /// и `endOfAudio` рождаются в одном замыкании render-треда, и отдельная
    /// `Task` на каждое событие могла бы поменять их местами.
    private var eventPump: Task<Void, Never>?

    /// Порядок, в котором очередь пришла — база для выключения shuffle.
    private var sourceQueue: [PlaybackItem] = []
    /// Фактический порядок воспроизведения.
    private var queue: [PlaybackItem] = []
    /// Позиция в `sourceQueue` для каждой позиции `queue`: shuffle различает
    /// вхождения, а не треки — `[A, B, A]` остаётся тремя элементами, и
    /// выключение shuffle возвращает именно то вхождение, что играло.
    private var sourceIndices: [Int] = []
    private var index = 0
    public private(set) var repeatMode: RepeatMode = .off
    public private(set) var shuffleMode: ShuffleMode = .off
    private var random = SystemRandomNumberGenerator()
    private var currentDeviceID: UInt32? {
        didSet { pin.set(currentDeviceID) }
    }
    /// Держит движок на `currentDeviceID`, когда AVAudioEngine уходит за default.
    private let pin = OutputPin()
    /// Устройство, у которого держим hog, — чтобы отпустить ровно его, в том
    /// числе когда exclusive выключили, не меняя выход.
    private var hoggedDeviceID: UInt32?
    /// Последнее намерение по hog: какое устройство захватываем, или `nil` —
    /// отпускаем. Захват и отпуск ждут HAL вне актора; вернувшись, каждый
    /// сверяется с этим намерением, а не с тем, что видел до ожидания, —
    /// иначе Stop посреди захвата оставлял ЦАП занятым, а старый отпуск
    /// снимал hog новой команды (аудит Codex S25).
    private var hogIntent: (epoch: UInt64, device: UInt32?) = (0, nil)

    /// Поколение транспортной команды: растёт на каждом старте и стопе.
    /// Команда, пережившая `await`, сверяет своё поколение и молча выходит,
    /// если её обогнала следующая — иначе медленный старт A доигрывал бы
    /// поверх уже выбранного B, а задержанный stop гасил бы новый трек.
    private var generation: UInt64 = 0
    /// Декодер, который играет сейчас.
    private var currentDecoderID: ObjectIdentifier?
    /// Декодер, заряженный на gapless, и поколение, при котором его ставили.
    /// `nowPlayingChanged` двигает индекс только для него: событие от ручного
    /// старта не должно двигать очередь — иначе клик по треку «играет
    /// следующий».
    /// Заряженный переход. `source` — позиция вхождения в исходной очереди:
    /// она переживает Play Next, Shuffle и Repeat, а индекс в `queue` — нет.
    /// Без неё переход публиковал вставленный X, пока звучал заряженный B (R03).
    private var armed:
        (
            decoder: ObjectIdentifier, generation: UInt64, status: OutputStatus, source: Int,
            proxy: ArmedDecoder
        )?
    /// Последний декодер, который движок дорендерил до конца. `endOfAudio`
    /// не несёт идентичности, поэтому признаётся только вслед за концом
    /// текущего декодера — опоздавшее событие прежнего трека не двигает
    /// очередь.
    private var renderedOut: ObjectIdentifier?
    /// Set by prepareDevice when the current track goes out as DoP packets.
    private var currentUsesDoP = false
    /// Тракт без потерь сам по себе: hog, точная частота, движок на выходе.
    /// Донесёт ли он биты конкретного файла — решает ещё `outputPrecision`.
    private var pathIsExact = false
    /// Применённые физические форматы выходных потоков (после
    /// `selectDeepestFormat`).
    private var outputPrecisions: [AudioDeviceController.OutputPrecision] = []
    /// Позиция из прошлого запуска: применяется к первому же старту и гасится.
    private var pendingSeek: TimeInterval?

    private var stateContinuations: [UUID: AsyncStream<PlaybackState>.Continuation] = [:]
    private var statusContinuations: [UUID: AsyncStream<OutputStatus?>.Continuation] = [:]

    /// Команда устарела: пока она ждала устройство, пришла следующая.
    private struct Superseded: Error {}

    public init(devices: AudioDeviceController, configuration: AudioConfiguration = .init()) {
        self.devices = devices
        self.config = configuration
        self.engine = SFBEngineAdapter()
    }

    /// Инициализатор для тестов: подменяет движок и слой устройств управляемыми
    /// адаптерами, чтобы проверять порядок событий у стыка без железа (R03).
    init(
        devices: any AudioDevicesProviding, configuration: AudioConfiguration = .init(),
        engine: any PlaybackEngineDriving
    ) {
        self.devices = devices
        self.config = configuration
        self.engine = engine
    }

    // MARK: - Streams for the UI

    public func stateStream() -> AsyncStream<PlaybackState> {
        let id = UUID()
        return AsyncStream { continuation in
            stateContinuations[id] = continuation
            continuation.yield(state)
            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeStateContinuation(id) }
            }
        }
    }

    public func statusStream() -> AsyncStream<OutputStatus?> {
        let id = UUID()
        return AsyncStream { continuation in
            statusContinuations[id] = continuation
            continuation.yield(outputStatus)
            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeStatusContinuation(id) }
            }
        }
    }

    private func removeStateContinuation(_ id: UUID) { stateContinuations[id] = nil }
    private func removeStatusContinuation(_ id: UUID) { statusContinuations[id] = nil }

    // MARK: - Configuration

    public func update(configuration: AudioConfiguration) {
        config = configuration
    }

    // MARK: - Transport

    /// Replaces the queue and starts playback at the given position.
    public func play(items: [PlaybackItem], startAt position: Int = 0) async {
        installBridgeIfNeeded()
        sourceQueue = items
        // Пользователь сам выбрал, что играть — позиция из прошлого запуска
        // больше не относится ни к чему.
        pendingSeek = nil
        let start = min(max(position, 0), max(items.count - 1, 0))
        applyOrder(currentSourceIndex: items.isEmpty ? nil : start)
        await startCurrent()
    }

    /// Восстановление очереди при запуске: состав и позиция без старта звука.
    /// `offset` — секунды внутри трека, с которых продолжить: первый Play
    /// стартует трек и сразу перематывает туда.
    /// `items` — исходный порядок, `order` — позиция очереди → позиция в
    /// `items` (как `queueOrder()`), `position` — позиция в очереди. Режимы
    /// возвращаются без перетасовки: очередь звучит в том же порядке, что до
    /// выхода, а выключенный shuffle вернёт исходный.
    public func restore(
        items: [PlaybackItem], order: [Int]? = nil, at position: Int, offset: TimeInterval = 0,
        shuffleMode: ShuffleMode = .off, repeatMode: RepeatMode = .off
    ) {
        installBridgeIfNeeded()
        let valid = order.map { $0.sorted() == Array(items.indices) } ?? false
        sourceQueue = items
        sourceIndices = valid ? order ?? [] : Array(items.indices)
        queue = sourceIndices.map { items[$0] }
        index = min(max(position, 0), max(items.count - 1, 0))
        pendingSeek = offset > 0 ? offset : nil
        self.shuffleMode = shuffleMode
        self.repeatMode = repeatMode
    }

    /// Исходный порядок и перестановка очереди — для снимка между запусками.
    public func queueOrder() -> (items: [PlaybackItem], order: [Int]) {
        (sourceQueue, sourceIndices)
    }

    /// Старт текущего элемента восстановленной очереди (Play из idle).
    /// Единственный путь, который применяет позицию из прошлого запуска.
    public func playCurrent() async {
        guard !queue.isEmpty else { return }
        let offset = pendingSeek
        pendingSeek = nil
        await startCurrent(seekTo: offset)
    }

    public func currentIndex() -> Int { index }

    /// Повторная попытка склеить с следующим треком. Нужна серверным трекам
    /// (SPEC §6.2): в момент старта текущего файл следующего ещё качается,
    /// поэтому склейка не собирается — приложение зовёт это, когда файл лёг.
    public func rearmGapless() async {
        guard case .playing = state else { return }
        await armGapless()
    }

    /// Треки сразу после текущего — не трогая остальную очередь.
    public func playNext(items: [PlaybackItem]) async {
        guard !items.isEmpty else { return }
        let insertion = queue.isEmpty ? 0 : index + 1
        let firstSource = sourceQueue.count
        queue.insert(contentsOf: items, at: insertion)
        sourceQueue.append(contentsOf: items)
        sourceIndices.insert(
            contentsOf: firstSource..<(firstSource + items.count), at: insertion)
        await armGapless()
    }

    /// Треки в конец очереди.
    public func enqueue(items: [PlaybackItem]) async {
        guard !items.isEmpty else { return }
        let firstSource = sourceQueue.count
        queue.append(contentsOf: items)
        sourceQueue.append(contentsOf: items)
        sourceIndices.append(contentsOf: firstSource..<(firstSource + items.count))
        await armGapless()
    }

    public func queuedItems() -> [PlaybackItem] { queue }

    // MARK: - Порядок обхода (SPEC §7.3 транспорт)

    public func setRepeatMode(_ mode: RepeatMode) async {
        repeatMode = mode
        // Repeat меняет, что идёт после текущего трека; заряженный переход
        // должен это отражать, а не звучать по прежнему плану. На паузе — тоже:
        // иначе снятый repeat всё равно отдаст движку лишний круг на Play.
        switch state {
        case .playing, .paused: await armGapless()
        default: break
        }
    }

    /// Меняет режим и перестраивает остаток очереди, не трогая текущий трек.
    public func setShuffleMode(_ mode: ShuffleMode) async {
        shuffleMode = mode
        let currentSource = sourceIndices.indices.contains(index) ? sourceIndices[index] : nil
        applyOrder(currentSourceIndex: currentSource)
        await armGapless()
    }

    /// Раскладывает `sourceQueue` в `queue` по текущему режиму. Текущее
    /// вхождение (позиция в `sourceQueue`) остаётся тем, что играет.
    private func applyOrder(currentSourceIndex: Int?) {
        if shuffleMode == .off {
            queue = sourceQueue
            sourceIndices = Array(sourceQueue.indices)
            index = currentSourceIndex ?? 0
        } else {
            sourceIndices = PlaybackOrder.shuffledIndices(
                items: sourceQueue, currentIndex: currentSourceIndex, mode: shuffleMode,
                using: &random)
            queue = sourceIndices.map { sourceQueue[$0] }
            index = 0
        }
    }

    public func pause() {
        guard case .playing(let track) = state else { return }
        _ = engine.pause()
        state = .paused(track)
    }

    public func resume() async {
        guard case .paused(let track) = state else { return }
        switch ResumePolicy.decide(deviceLost: outputDeviceLost, offset: lostAtOffset) {
        case .continueEngine:
            _ = engine.resume()
            state = .playing(track)
        case .restart(let offset):
            await startCurrent(seekTo: offset)
        }
    }

    public func togglePlayPause() async {
        switch state {
        case .playing: pause()
        case .paused: await resume()
        case .idle: await playCurrent()  // восстановленная очередь: Play её будит
        default: break
        }
    }

    public func stop() async {
        generation &+= 1
        let mine = generation
        armed = nil
        engine.stop()
        await releaseDevice()
        // Пока отпускали устройство, мог начаться новый старт — `.idle`
        // поверх него писать нельзя (R02, вторая часть).
        guard mine == generation else { return }
        state = .idle
        outputStatus = nil
    }

    public func next() async {
        guard
            let position = PlaybackOrder.manualNext(
                after: index, count: queue.count, repeatMode: repeatMode)
        else { return }
        index = position
        await startCurrent()
    }

    public func previous() async {
        guard
            let position = PlaybackOrder.previous(
                before: index, count: queue.count, repeatMode: repeatMode)
        else { return }
        index = position
        await startCurrent()
    }

    @discardableResult
    public func seek(to seconds: TimeInterval) -> Bool {
        engine.seek(time: seconds)
    }

    public func playbackTime() -> (current: TimeInterval, total: TimeInterval)? {
        guard let current = engine.currentTime, let total = engine.totalTime
        else { return nil }
        return (current, total)
    }

    // MARK: - Hardware volume passthrough (SPEC §4.4)

    public func deviceHasVolumeControl() async -> Bool {
        guard let id = currentDeviceID else { return false }
        return await devices.hasVolumeControl(deviceID: id)
    }

    public func deviceVolume() async -> Float? {
        guard let id = currentDeviceID else { return nil }
        return await devices.volumeScalar(deviceID: id)
    }

    public func setDeviceVolume(_ value: Float) async {
        guard let id = currentDeviceID else { return }
        try? await devices.setVolumeScalar(deviceID: id, value: value)
    }

    /// nil — нет устройства или у него нет аппаратного Mute.
    public func deviceMute() async -> Bool? {
        guard let id = currentDeviceID else { return nil }
        return await devices.mute(deviceID: id)
    }

    public func setDeviceMute(_ value: Bool) async {
        guard let id = currentDeviceID else { return }
        try? await devices.setMute(deviceID: id, value: value)
    }

    // MARK: - Engine internals

    /// `seekTo` заполняет только `playCurrent()` — продолжение с места остановки.
    /// Любой другой старт (клик по треку, next, previous) играет с начала.
    private func startCurrent(seekTo offset: TimeInterval? = nil) async {
        generation &+= 1
        let mine = generation
        // The charge stays in the engine until `engine.play` below replaces
        // the queue, and device preparation can outlast the sounding track:
        // closed here, the charged track cannot sound in that window.
        _ = armed?.proxy.revoke()
        armed = nil
        guard queue.indices.contains(index) else {
            await stop()
            return
        }
        let item = queue[index]
        state = .loading(item.track)
        outputDeviceLost = false
        lostAtOffset = nil
        do {
            // Формат — из открытого декодера, а не из каталога: сервер мог не
            // знать частоту, теги — соврать. План устройства и badge строятся
            // на том, что файл содержит на самом деле.
            let source = try openSource(for: item)
            try await prepareDevice(for: source.probe, generation: mine)
            let decoder = try finishDecoder(source)
            if let offset { try Self.preseek(decoder, to: offset) }
            currentDecoderID = ObjectIdentifier(decoder as AnyObject)
            try engine.play(decoder)
            state = .playing(item.track)
            await armGapless()
        } catch is Superseded {
            // Следующая команда уже ведёт транспорт — ей и состояние.
            return
        } catch let error as PlaybackError {
            await fail(item.track, with: error, generation: mine)
        } catch {
            await fail(
                item.track, with: .decodingFailed(error.localizedDescription), generation: mine)
        }
    }

    /// Ошибка старта не оставляет за собой ни звука, ни hog: прежний трек мог
    /// ещё играть, устройство — оставаться захваченным.
    private func fail(_ track: Track, with error: PlaybackError, generation mine: UInt64)
        async
    {
        guard mine == generation else { return }
        engine.stop()
        await releaseDevice()
        guard mine == generation else { return }
        state = .failed(track, error)
        outputStatus = nil
    }

    /// Device preparation per SPEC §4.2: resolve device, hog, kill mixer,
    /// match sample rate, compute honest OutputStatus. Каждое ожидание
    /// сверяет поколение: за это время очередь могла смениться.
    private func prepareDevice(for source: AudioProbe.Format, generation mine: UInt64)
        async throws
    {
        let info: AudioDeviceController.DeviceInfo?
        if let uid = config.preferredDeviceUID {
            info = try await devices.device(uid: uid)
        } else {
            info = try await devices.defaultOutputDevice()
        }
        try checkCurrent(mine)
        guard let device = info else { throw PlaybackError.deviceUnavailable }

        if currentDeviceID != device.id {
            await releaseDevice()
            try checkCurrent(mine)
            try engine.setOutputDeviceID(device.id)
            currentDeviceID = device.id
            try? await devices.observeDeviceDeath(deviceID: device.id) { [weak self] in
                Task { await self?.handleDeviceLoss() }
            }
            try checkCurrent(mine)
        }

        var exclusive = false
        var mixingDisabled: Bool?
        // Hog only external/virtual devices. Hogging the built-in output makes
        // CoreAudio republish the device mid-flight; AVAudioEngine's config-change
        // notification then sees an invalid output format and SFB's noexcept
        // handler dies on NSException (IsFormatSampleRateAndChannelCountValid)
        // → SIGABRT. Bit-perfect through built-in speakers is fiction anyway —
        // the badge honestly shows Shared.
        let builtIn = await devices.isBuiltInDevice(deviceID: device.id)
        try checkCurrent(mine)
        if config.exclusiveAccess, !builtIn {
            if hoggedDeviceID == device.id {
                exclusive = true
            } else {
                let wasDefault = (try? await devices.defaultOutputDevice())?.id == device.id
                // Stop, успевший за эти ожидания, уже отпустил выход: устаревшая
                // команда не должна заводить новое намерение захвата.
                try checkCurrent(mine)
                exclusive = await acquireHog(device.id)
                if exclusive, wasDefault { await settleAfterHog(device.id, generation: mine) }
            }
            if exclusive {
                // Результат — в снимок: «микшер снят» пишется только когда HAL
                // это подтвердил, а не потому что hog получен.
                mixingDisabled = await devices.disableMixing(deviceID: device.id)
            }
        } else if let hogged = hoggedDeviceID {
            // Exclusive выключили, выход тот же: hog отпускается, а не висит до
            // смены устройства.
            hoggedDeviceID = nil
            let epoch = claimHog(nil)
            await releaseHog(hogged, epoch: epoch)
        }
        try checkCurrent(mine)

        let available = try await devices.availableSampleRates(deviceID: device.id)
        let formats = source.isDSD ? try await devices.physicalFormats(deviceID: device.id) : []
        let plan = try ratePlan(
            for: source, available: available, formats: formats, device: device)
        currentUsesDoP = plan.usesDoP

        let currentRate = try await devices.nominalSampleRate(deviceID: device.id)
        try checkCurrent(mine)
        var applied = currentRate
        if currentRate != plan.target {
            try await devices.setNominalSampleRate(deviceID: device.id, rate: plan.target)
            // Silence gap only when the rate really changed (SPEC §4.2.4).
            try await Task.sleep(for: config.sampleRateChangeDelay)
            try checkCurrent(mine)
            // Снимок — из HAL, а не из плана: устройство могло не принять
            // частоту, и тогда bit-perfect не заявляется (#12, §13.3).
            applied = try await devices.nominalSampleRate(deviceID: device.id)
            try checkCurrent(mine)
        }
        // Разрядность — после частоты и на каждом треке: HAL держит прежнюю
        // (16 бит у FiiO), а смена формата — та же пауза, что смена частоты.
        if try await devices.selectDeepestFormat(deviceID: device.id, rate: applied) {
            try await Task.sleep(for: config.sampleRateChangeDelay)
        }
        try checkCurrent(mine)
        let rateApplied = applied == plan.target
        outputPrecisions = (try? await devices.outputPrecisions(deviceID: device.id)) ?? []
        try checkCurrent(mine)
        // DoP-маркер живёт в старшем байте 24-битного слова: выход, который его
        // не донесёт, играл бы пакеты шумом. Отказ, а не PCM-обход: частота
        // выставлена под DoP, и конверсия в PCM ушла бы через ресемплинг.
        if plan.usesDoP, !carries(.integer(24)) {
            throw PlaybackError.dopTruncated(device: device.name)
        }
        // Бейдж про выход верен, только если движок на нём и стоит.
        pathIsExact = exclusive && plan.exact && rateApplied && engine.outputDeviceID == device.id

        outputStatus = OutputStatus(
            deviceName: device.name,
            deviceUID: device.uid,
            deviceSampleRate: applied,
            sourceSampleRate: source.sampleRate,
            sourceBitDepth: source.bitDepth,
            sourceChannels: source.channels,
            isExclusive: exclusive,
            mixingDisabled: mixingDisabled,
            dsdPath: plan.isDSD ? (plan.usesDoP ? .dop : .pcmConversion) : nil,
            ratePolicy: config.rateFallback.rawValue,
            isBitPerfect: pathIsExact && carries(source.precision))
    }

    /// Hog системного default-выхода: CoreAudio через ~50 мс уводит default
    /// на другое устройство, AVAudioEngine уходит следом (см. `OutputPin`).
    /// Ждём этого сдвига до первого сэмпла и возвращаем движок — иначе он
    /// случился бы посреди трека выпадением звука.
    /// Не бросает: hog уже взят и должен попасть в `hoggedDeviceID`, а
    /// обогнавшую команду поймает следующая же сверка поколения. Движок не
    /// вернулся — бейдж это покажет, bit-perfect не заявится.
    /// ponytail: опрос 5 мс с потолком 250 мс; не сдвинулся — колбэк смены
    /// конфигурации всё равно вернёт движок, но уже с выпадением.
    private func settleAfterHog(_ id: UInt32, generation mine: UInt64) async {
        for _ in 0..<50 {
            let current = try? await devices.defaultOutputDevice()
            // Сверка — сразу после ожидания: иначе выход по `break` вёл
            // устаревшую команду к переключению движка новой обратно на её
            // выход (аудит Codex S25).
            guard mine == generation else { return }
            if current?.id != id { break }
            try? await Task.sleep(for: .milliseconds(5))
            guard mine == generation else { return }
        }
        if engine.outputDeviceID != id { try? engine.setOutputDeviceID(id) }
    }

    private func checkCurrent(_ mine: UInt64) throws {
        if mine != generation { throw Superseded() }
    }

    private struct RatePlan {
        let target: Double
        /// Signal leaves the app unmodified (exact PCM rate or DoP passthrough).
        let exact: Bool
        let isDSD: Bool
        let usesDoP: Bool
    }

    /// Device rate plan for a source (SPEC §4.2.3 PCM, §4.2.6 DSD).
    ///
    /// DoP — только для ЦАПа, про который владелец подтвердил разбор
    /// DoP-маркеров (по UID), и только если один физический формат выхода
    /// даёт нужную частоту, ≥24 бит и стерео разом. Наличие 176.4 кГц в списке
    /// частот доказывает транспорт, не приёмник: PCM-only ЦАП сыграл бы
    /// пакеты шумом. Иначе — PCM-конверсия, и снимок так и скажет.
    private func ratePlan(
        for source: AudioProbe.Format, available: [Double],
        formats: [AudioDeviceController.PhysicalFormat],
        device: AudioDeviceController.DeviceInfo
    ) throws -> RatePlan {
        if source.isDSD {
            // DoP carries DSD in PCM frames at dsdRate/16 (DSD64 → 176.4k).
            let dopRate = source.sampleRate / 16.0
            // Частоту проверяет физический формат, а не `available`: тот
            // собран из семейств PCM и кончается на 384 кГц, так что DSD256
            // (705.6 кГц) до DoP не доходил никогда (S23, FiiO QX13).
            let dopAllowed =
                config.dsdMode == .dopIfAvailable
                && config.dopConfirmedDeviceUIDs.contains(device.uid)
                && formats.contains { $0.carriesDoP(at: dopRate) }
            if dopAllowed {
                return RatePlan(target: dopRate, exact: true, isDSD: true, usesDoP: true)
            }
            // Конверсия SFBAudioEngine — только DSD64 (8:1); DSD128+ она не
            // откроет, и плеер стоял бы на «играет 0:00» (S28, QX13). Отказ —
            // до смены частоты ЦАП.
            // ponytail: своя децимация DSD128/256 → PCM, если понадобится
            // DSD на ЦАПе без DoP.
            if source.sampleRate != 2_822_400 {
                throw PlaybackError.dsdNeedsDoP(
                    dsd: Int((source.sampleRate / 44_100).rounded()), device: device.name)
            }
            // Conversion path: DSD → PCM 24/176.4 (SPEC §4.2.6), never bit-perfect.
            switch SampleRatePolicy.choose(
                source: 176400, available: available, fallback: config.rateFallback)
            {
            case .exact(let rate), .familyMultiple(let rate), .crossFamily(let rate):
                return RatePlan(target: rate, exact: false, isDSD: true, usesDoP: false)
            case .refuse:
                throw PlaybackError.rateRefused(source: 176_400, device: device.name)
            }
        }
        switch SampleRatePolicy.choose(
            source: source.sampleRate, available: available, fallback: config.rateFallback)
        {
        case .exact(let rate):
            return RatePlan(target: rate, exact: true, isDSD: false, usesDoP: false)
        case .familyMultiple(let rate), .crossFamily(let rate):
            return RatePlan(target: rate, exact: false, isDSD: false, usesDoP: false)
        case .refuse:
            throw PlaybackError.rateRefused(source: source.sampleRate, device: device.name)
        }
    }

    /// Источник, открытый до настройки устройства: PCM-декодер уже готов
    /// играть, DSD пока только измерен — его цепочка (DoP или PCM) зависит от
    /// плана устройства.
    private enum OpenedSource {
        case pcm(any PCMDecoding, AudioProbe.Format)
        case dsd(URL, AudioProbe.Format)

        var probe: AudioProbe.Format {
            switch self {
            case .pcm(_, let probe), .dsd(_, let probe): return probe
            }
        }
    }

    /// Открывает файл и снимает его настоящий формат.
    private func openSource(for item: PlaybackItem) throws -> OpenedSource {
        let isDSD = item.track.codec == "dsf" || item.track.codec == "dff"
        if isDSD {
            // Пробный декодер только ради формата: SFB не обещает, что
            // DoP/PCM-обёртка примет уже открытый DSD-декодер.
            let probe = try DSDDecoder(url: item.url)
            try probe.open()
            let format = probe.processingFormat
            try? probe.close()
            let rate = format.sampleRate > 0 ? format.sampleRate : Double(item.track.sampleRate)
            return .dsd(
                item.url,
                // DoP несёт 24-битные слова — их и должен донести выход.
                AudioProbe.Format(
                    sampleRate: rate, bitDepth: 1, channels: Int(format.channelCount), isDSD: true,
                    precision: .integer(24)))
        }
        // Дорожка внутри общего файла (рип с CUE, D-013). Регион считает
        // SFBAudioEngine — декодер сам сообщает конец на границе сегмента,
        // поэтому и очередь, и склейка gapless работают как с обычным файлом.
        // ponytail: DSD-рип с CUE играет файлом целиком — DSDDecoder региона
        // не умеет, а DSD раздают образом SACD, а не диском с листом.
        let decoder: any PCMDecoding
        if let region = CueRegion(track: item.track) {
            decoder = try region.decoder(url: item.url)
        } else {
            decoder = try AudioDecoder(url: item.url)
        }
        if !decoder.isOpen { try decoder.open() }
        let format = decoder.processingFormat
        return .pcm(
            decoder,
            AudioProbe.Format(
                sampleRate: format.sampleRate, bitDepth: AudioProbe.bitDepth(of: decoder),
                channels: Int(format.channelCount), isDSD: false,
                precision: AudioProbe.precision(of: decoder)))
    }

    /// Позиция ставится в самом декодере до `play`: SFB начинает с его
    /// `position`, а seek движка сразу после `play` молча не срабатывает, пока
    /// декодер не стал активным (S28: Play после выдернутого ЦАПа шёл с нуля).
    private static func preseek(_ decoder: any PCMDecoding, to offset: TimeInterval) throws {
        if !decoder.isOpen { try decoder.open() }
        guard decoder.supportsSeeking else { return }
        let frame = AVAudioFramePosition(offset * decoder.processingFormat.sampleRate)
        let length = decoder.length
        guard frame > 0, length == unknownFrameLength || frame < length else { return }
        try decoder.seek(to: frame)
    }

    /// Достраивает цепочку по плану: plain PCM, DoP passthrough, or DSD→PCM.
    private func finishDecoder(_ source: OpenedSource) throws -> any PCMDecoding {
        switch source {
        case .pcm(let decoder, _):
            return decoder
        case .dsd(let url, _):
            let dsd = try DSDDecoder(url: url)
            return currentUsesDoP
                ? try DoPDecoder(decoder: dsd) as any PCMDecoding
                : try DSDPCMDecoder(decoder: dsd) as any PCMDecoding
        }
    }

    /// Preloads the next queue item for gapless transition when the sample
    /// rate matches (SPEC §4.2.5) — SFBAudioEngine handles the seam.
    ///
    /// Идемпотентно относительно прежнего заряда. `enqueue` движка только
    /// добавляет декодер в очередь, поэтому каждый вызов сперва убирает
    /// прежний. Но очередь движка — не весь путь: decoding thread забирает
    /// декодер в active, как только текущий *додекодирован*, задолго до того,
    /// как он дозвучал. Прежний заряд, уже ушедший в active, `clearQueue` не
    /// достаёт — такой B зазвучал бы после X при UI, который его не ждёт.
    /// Отсюда три ветки: B уже слышен → это состоявшийся переход; B ушёл в
    /// active, но не слышен → текущий трек перезапускается с той же секунды,
    /// что сбрасывает весь pipeline движка (короткая пауза принята явно, тихо
    /// сыграть удалённый B нельзя); B ещё в очереди → просто очистка.
    /// ponytail: окно «B ушёл в active между проверкой и очисткой» остаётся —
    /// закрывать выборочной отменой, если движок её опубликует.
    private func armGapless() async {
        // A start in flight arms by itself once its decoder is in the engine.
        switch state {
        case .playing, .paused: break
        default: return
        }
        let nextIndex = PlaybackOrder.next(after: index, count: queue.count, repeatMode: repeatMode)
        // `repeat track` даёт next == index: то же вхождение открывается вторым
        // декодером и склеивается с самим собой (D-023). Частота совпадает по
        // определению, поэтому повтор идёт без сброса pipeline.
        let nextSource: Int? = nextIndex.flatMap { next in
            guard sourceIndices.indices.contains(next) else { return nil }
            return sourceIndices[next]
        }
        if let previous = armed {
            if engine.nowPlayingID == previous.decoder {
                // Стык уже слышен: это состоявшийся переход, а не правка будущего.
                armed = nil
                advance(to: previous.decoder, status: previous.status, source: previous.source)
                // Позиция сдвинулась: следующий считается от неё, иначе
                // заряжался бы снова тот же трек (аудит Codex S25).
                await armGapless()
                return
            } else if let nextSource, nextSource == previous.source {
                // Следующим остаётся то же вхождение — заряд верен, движок не трогаем.
                return
            } else {
                armed = nil
                engine.clearQueue()
                // Доказательство — в самом декодере (F01): отзыв под замком
                // гарантирует ноль кадров с этого момента. Ушли ли кадры до
                // отзыва, знает только он; если ушли — честен лишь сброс.
                if previous.proxy.revoke() {
                    await resyncPipeline()
                    return
                }
            }
        }
        // `engine.play` only queues the decoder; the decoding thread takes it
        // later, and the engine can clear nothing but its whole queue. So the
        // next track is charged only once the current one is out of the queue
        // and sounding: `nowPlayingChanged` calls back here. Charging earlier
        // meant clearing the queue with the just-started track still in it —
        // the engine stopped with the next track loaded while the state said
        // "playing" (owner's recording, 2026-12-29).
        guard engine.nowPlayingID == currentDecoderID else { return }
        guard let nextIndex, nextSource != nil, queue.indices.contains(nextIndex) else { return }
        let next = queue[nextIndex]
        // Gapless only at the same real rate; DSD transitions restart cleanly.
        // Частота — из открытого декодера, а не из каталога; снимок тракта
        // для стыка готовится здесь же: устройство то же, источник другой.
        guard next.track.codec != "dsf", next.track.codec != "dff",
            let status = outputStatus,
            let opened = try? openSource(for: next),
            case .pcm(let decoder, let probe) = opened,
            probe.sampleRate == status.sourceSampleRate
        else { return }
        let proxy = ArmedDecoder(decoder)
        if (try? engine.enqueue(proxy)) != nil {
            armed = (
                ObjectIdentifier(proxy as AnyObject), generation,
                status.withSource(
                    sampleRate: probe.sampleRate, bitDepth: probe.bitDepth,
                    channels: probe.channels,
                    bitPerfect: pathIsExact && carries(probe.precision)),
                sourceIndices.indices.contains(nextIndex) ? sourceIndices[nextIndex] : nextIndex,
                proxy
            )
        }
    }

    /// Согласованный сброс pipeline: заряженный декодер уже не достать из очереди
    /// движка, поэтому текущий трек поднимается заново с той же секунды. Пауза
    /// сохраняется — правка очереди на паузе не должна включать звук.
    ///
    /// ponytail: перезапуск слышен короткой паузой; убрать её можно только
    /// выборочной отменой на стороне движка, публичного API для неё нет.
    private func resyncPipeline() async {
        let wasPaused: Bool = if case .paused = state { true } else { false }
        await startCurrent(seekTo: engine.currentTime)
        guard wasPaused, case .playing(let track) = state else { return }
        _ = engine.pause()
        state = .paused(track)
    }

    /// Заряженный переход состоялся: очередь двигается на следующий элемент,
    /// снимок тракта — на его формат (16/44.1 → 24/44.1 виден сразу).
    private func advance(to decoderID: ObjectIdentifier, status: OutputStatus, source: Int) {
        // Позиция берётся по самому вхождению: между зарядом и переходом очередь
        // могли отредактировать, и пересчёт «следующего» указывал бы на вставленный
        // трек, пока звучит заряженный (R03).
        guard let position = sourceIndices.firstIndex(of: source),
            queue.indices.contains(position)
        else { return }
        index = position
        currentDecoderID = decoderID
        armed = nil
        outputStatus = status
        // Переход публикуется, но транспорт не включается: стык, состоявшийся
        // на паузе, оставляет паузу.
        if case .paused = state {
            state = .paused(queue[index].track)
        } else {
            state = .playing(queue[index].track)
        }
    }

    private func handleDeviceLoss() async {
        switch state {
        case .playing(let track):
            // Позиция снимается ДО паузы: у мёртвого устройства время читается,
            // пока движок ещё держит текущий декодер.
            lostAtOffset = engine.currentTime
            _ = engine.pause()
            state = .paused(track)
        case .paused:
            // Выход выдернули на паузе: Play обязан поднять трек заново на
            // новом устройстве, а не продолжать движок в никуда.
            lostAtOffset = engine.currentTime
        default:
            return
        }
        outputDeviceLost = true
        await devices.stopObservingDeviceDeath()
        currentDeviceID = nil
        hoggedDeviceID = nil
        outputStatus = nil
        Log.audio.error("output device lost — playback paused")
    }

    /// Отпускает выход целиком и ждёт этого: наблюдение снято, hog отдан,
    /// идентичность сброшена — следующий старт заново установит и то, и
    /// другое. Отложенная очистка в отдельной задаче пересекалась с новой
    /// настройкой, а не сброшенный `currentDeviceID` оставлял Stop→Play без
    /// наблюдения за пропажей устройства.
    private func releaseDevice() async {
        // Идентичность снимается ДО ожиданий: команда, начавшаяся за это время,
        // выставит свою, и старое освобождение её не затрёт.
        let hogged = hoggedDeviceID
        hoggedDeviceID = nil
        currentDeviceID = nil
        // Намерение — тоже до ожиданий: захват, ещё висящий в HAL, увидит его
        // и отдаст ЦАП сам.
        let epoch = claimHog(nil)
        await devices.stopObservingDeviceDeath()
        if let hogged {
            await releaseHog(hogged, epoch: epoch)
        }
    }

    /// Дойдут ли сэмплы источника до ЦАП без изменения битов. Сомнение — нет.
    private func carries(_ precision: AudioProbe.SamplePrecision?) -> Bool {
        guard let precision, !outputPrecisions.isEmpty else { return false }
        return outputPrecisions.allSatisfy { precision.survives($0) }
    }

    private func claimHog(_ device: UInt32?) -> UInt64 {
        hogIntent = (hogIntent.epoch &+ 1, device)
        return hogIntent.epoch
    }

    /// Захват с учётом обогнавших команд. `true` — hog наш и записан.
    private func acquireHog(_ id: UInt32) async -> Bool {
        let epoch = claimHog(id)
        let acquired = await devices.startHogging(deviceID: id)
        if hogIntent.device == id {
            // Намерение то же (наше или более новой команды на этот ЦАП):
            // hog записывается сразу, до любых ожиданий, — Stop его найдёт.
            if acquired {
                hoggedDeviceID = id
            } else if hogIntent.epoch == epoch {
                hoggedDeviceID = nil
            }
            return acquired && hogIntent.epoch == epoch
        }
        // Обогнали отпуском или другим выходом: захват никому не нужен.
        if acquired { await devices.stopHogging(deviceID: id) }
        return false
    }

    /// Отпуск, который не снимает hog, взятый на этот ЦАП более новой командой.
    private func releaseHog(_ id: UInt32, epoch: UInt64) async {
        guard hogIntent.epoch == epoch || hogIntent.device != id else { return }
        await devices.stopHogging(deviceID: id)
    }

    // MARK: - Delegate events

    private enum EngineEvent: Sendable {
        case nowPlayingChanged(ObjectIdentifier)
        case renderingComplete(ObjectIdentifier)
        case endOfAudio
        case error(String)
        case decodingAborted(ObjectIdentifier, String)
    }

    private func installBridgeIfNeeded() {
        guard bridge == nil else { return }
        let (stream, continuation) = AsyncStream.makeStream(of: EngineEvent.self)
        let bridge = DelegateBridge(pin: pin) { event in continuation.yield(event) }
        engine.install(delegate: bridge)
        self.bridge = bridge
        eventPump = Task { [weak self] in
            for await event in stream {
                guard let self else { return }
                await self.handle(event)
            }
        }
    }

    private func handle(_ event: EngineEvent) async {
        switch event {
        case .nowPlayingChanged(let decoderID):
            // Стык принимается и на паузе: движок переходит на заряженный
            // декодер в своём потоке, и Pause может опередить callback. Бросить
            // событие значит разойтись с движком — `currentDecoderID` остался бы
            // на прежнем декодере, и `endOfAudio` нового уже не двинул бы очередь.
            let transportIsLive: Bool =
                switch state {
                case .playing, .paused: true
                default: false
                }
            if armed == nil, decoderID == currentDecoderID, transportIsLive {
                // The started track is sounding: now its successor is charged.
                await armGapless()
                return
            }
            guard let armed, decoderID == armed.decoder, armed.generation == generation,
                transportIsLive
            else { return }
            advance(to: decoderID, status: armed.status, source: armed.source)
            await armGapless()
        case .renderingComplete(let decoderID):
            renderedOut = decoderID
        case .endOfAudio:
            // Конец звука без идентичности принимаем только вслед за концом
            // текущего декодера: событие прежнего pipeline, опоздавшее к
            // новому старту, иначе двигало бы очередь на трек вперёд.
            guard renderedOut == currentDecoderID else { return }
            if let position = PlaybackOrder.next(
                after: index, count: queue.count, repeatMode: repeatMode),
                queue.indices.contains(position)
            {
                index = position
                await startCurrent()
            } else {
                // endOfAudio fires when the last frame is rendered into the
                // engine, not when the device drains its buffer (~100 ms).
                // Immediate stop() would clip the audible tail of the last track.
                let mine = generation
                try? await Task.sleep(for: .milliseconds(250))
                // Play во время этих 250 мс — новый трек не гасим.
                guard mine == generation else { return }
                await stop()
            }
        case .decodingAborted(let decoderID, let message):
            // Заряженный на стык следующий трек не гасит текущий: до него
            // дойдёт очередь, и он откажет уже как текущий.
            guard decoderID == currentDecoderID, queue.indices.contains(index) else { return }
            await fail(queue[index].track, with: .decodingFailed(message), generation: generation)
        case .error(let message):
            if queue.indices.contains(index) {
                await fail(
                    queue[index].track, with: .decodingFailed(message), generation: generation)
            }
        }
    }

    private final class DelegateBridge: NSObject, AudioPlayer.Delegate {
        private let onEvent: @Sendable (EngineEvent) -> Void
        private let pin: OutputPin

        init(pin: OutputPin, onEvent: @escaping @Sendable (EngineEvent) -> Void) {
            self.pin = pin
            self.onEvent = onEvent
        }

        /// Синхронно, на очереди AVAudioEngine: через актор движок успел бы
        /// отыграть кусок трека в динамики.
        func audioPlayer(
            _ audioPlayer: AudioPlayer, audioEngineConfigurationChange userInfo: [AnyHashable: Any]?
        ) {
            if let pinned = pin.drift(from: audioPlayer.outputDeviceID) {
                try? audioPlayer.setOutputDeviceID(pinned)
            }
        }

        func audioPlayer(
            _ audioPlayer: AudioPlayer, nowPlayingChanged nowPlaying: (any PCMDecoding)?
        ) {
            if let nowPlaying {
                onEvent(.nowPlayingChanged(ObjectIdentifier(nowPlaying as AnyObject)))
            }
        }

        func audioPlayer(_ audioPlayer: AudioPlayer, renderingComplete decoder: any PCMDecoding) {
            onEvent(.renderingComplete(ObjectIdentifier(decoder as AnyObject)))
        }

        func audioPlayerEndOfAudio(_ audioPlayer: AudioPlayer) {
            onEvent(.endOfAudio)
        }

        /// Декодер, не открывшийся или упавший в потоке декодирования, SFB
        /// сообщает здесь, а не в `encounteredError`.
        func audioPlayer(
            _ audioPlayer: AudioPlayer, decodingAborted decoder: any PCMDecoding,
            error: any Error, framesRendered: AVAudioFramePosition
        ) {
            onEvent(.decodingAborted(ObjectIdentifier(decoder as AnyObject), error.localizedDescription))
        }

        func audioPlayer(_ audioPlayer: AudioPlayer, encounteredError error: any Error) {
            onEvent(.error(error.localizedDescription))
        }
    }
}

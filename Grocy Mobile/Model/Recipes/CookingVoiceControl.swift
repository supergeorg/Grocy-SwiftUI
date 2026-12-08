//
//  CookingVoiceControl.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 05.12.26.
//

import AVFoundation
import Foundation
import Speech

/// Hands-free control of the cooking mode: listens for short commands ("next", "repeat", "how much flour",
/// "timer for 5 minutes", see `CookingVoiceCommandParser`) without "Hey Siri", carries them out on the
/// `CookingSession` and says the answer.
///
/// Speech is recognized on the device where the language supports it. The microphone is only used while the person
/// has turned the voice control on in the cooking mode; it's off again when the cooking mode closes.
///
/// The cook can interrupt the reading ("barge-in"): the microphone runs with the system's voice processing (echo
/// cancellation), and the speech is played through the same audio engine (`SpeechPlayback`), so the app doesn't hear
/// itself and keeps listening while it reads. A command stops the reading. Where voice processing isn't available
/// (the Mac), it listens too, but ignores commands made only of words it's reading (its own echo).
@Observable
final class CookingVoiceControl {
    enum Phase: Equatable {
        case off
        case starting
        case listening
        case speaking
        /// The voice control can't run; `problem` says why.
        case unavailable
    }

    private(set) var state: Phase = .off
    /// Why the voice control can't run, to show the person.
    private(set) var problem: LocalizedStringResource?
    /// What the person said last, shown while listening so they see what was understood.
    private(set) var heard: String = ""

    var isOn: Bool {
        switch state {
        case .starting, .listening, .speaking: true
        case .off, .unavailable: false
        }
    }

    /// The time without new words after which an utterance counts as finished.
    private static let pauseBeforeCommand: Duration = .milliseconds(700)
    /// A transcript this long is dropped (a new recognition task starts), so it doesn't grow while people talk.
    /// Commands are found at its end, so this only bounds the work.
    private static let maximumWordsWithoutCommand = 40

    @ObservationIgnored private var session: CookingSession?
    @ObservationIgnored private var locale = Locale.current
    @ObservationIgnored private var recognizer: SFSpeechRecognizer?
    /// The audio engine and the speech player. Started off the main thread (`startEngine`).
    @ObservationIgnored private let graph: AudioGraph
    private var audioEngine: AVAudioEngine { graph.engine }
    private var playback: SpeechPlayback { graph.playback }
    @ObservationIgnored private var recognitionTask: SFSpeechRecognitionTask?
    @ObservationIgnored private var bufferSink: SpeechBufferSink?
    @ObservationIgnored private var pendingCommand: Task<Void, Never>?
    @ObservationIgnored private var recognitionGeneration = 0
    @ObservationIgnored private var recentFailures: [Date] = []
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private var speakingGeneration = 0
    /// Whether the microphone cancels the app's own speech, so it can listen while it speaks.
    @ObservationIgnored private var hasEchoCancellation = false
    @ObservationIgnored private var audioObservers: [any NSObjectProtocol] = []
    @ObservationIgnored private var isResumingAudio = false
    /// The engine is starting in the background; it isn't used meanwhile.
    @ObservationIgnored private var isStartingEngine = false
    /// Voice processing kept the engine from starting once; it isn't tried again on this device while the app runs.
    @ObservationIgnored private var voiceProcessingFailed = false
    /// The last activation or deactivation of the audio session, which run off the main thread.
    @ObservationIgnored private var audioSessionChange: Task<Void, Never>?

    init() {
        graph = AudioGraph(playback: SpeechPlayback())
        playback.setOnFinish { [weak self] generation in
            Task { @MainActor in self?.didFinishSpeaking(generation: generation) }
        }
    }

    /// Whether a transcript is listened to now: while listening and while speaking (the cook can interrupt).
    private var acceptsSpeech: Bool {
        state == .listening || state == .speaking
    }

    /// The words the app says (or just said), to tell its own voice from the cook's where the echo isn't cancelled.
    @ObservationIgnored private var spokenWords: Set<String> = []
    /// Until when the microphone may still hear the app's own voice.
    @ObservationIgnored private var echoPossibleUntil: Date = .distantPast
    /// How long the app's voice may still be heard (and recognized) after it stopped.
    private static let echoTail: TimeInterval = 1.5

    // MARK: Starting and stopping

    /// Asks for the microphone and speech recognition permissions (once) and starts listening.
    func start(session: CookingSession, localizationKey: String) async {
        guard !isOn else { return }
        self.session = session
        state = .starting
        problem = nil
        heard = ""

        guard await Self.requestSpeechAuthorization() == .authorized else {
            fail("Allow speech recognition for Grocy Mobile in Settings to control the cooking mode by voice.")
            return
        }
        guard await Self.requestMicrophonePermission() else {
            fail("Allow microphone access for Grocy Mobile in Settings to control the cooking mode by voice.")
            return
        }
        // The app's language, if speech recognition supports it, otherwise the device's.
        locale = Self.recognitionLocale(for: Locale(identifier: localizationKey))
        guard let recognizer = SFSpeechRecognizer(locale: locale) ?? SFSpeechRecognizer(), recognizer.isAvailable else {
            fail("Speech recognition isn't available right now.")
            return
        }
        self.recognizer = recognizer
        locale = recognizer.locale

        do {
            try await startAudio()
        } catch is CancellationError {
            return
        } catch {
            GrocyLogger.error("Starting the audio for the cooking voice control failed. \(error)")
            fail("The microphone couldn't be started.")
            return
        }
        observeAudioInterruptions()
        state = .listening
        startRecognition()
        GrocyLogger.info(
            "Cooking voice control started (\(locale.identifier), on device: \(recognizer.supportsOnDeviceRecognition), echo cancellation: \(hasEchoCancellation))."
        )
    }

    private func fail(_ message: LocalizedStringResource) {
        problem = message
        state = .unavailable
    }

    func stop() {
        guard state != .off else { return }
        pendingCommand?.cancel()
        // While the engine starts in the background, it's left alone; `startAudio` stops it when it's done.
        if !isStartingEngine {
            stopRecognition()
            stopSpeaking()
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        for observer in audioObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        audioObservers = []
        #if os(iOS)
            audioSessionChange = Task { [previous = audioSessionChange, graph] in
                await previous?.value
                // With voice processing on, iOS keeps the microphone in use (and its indicator on) as long as the
                // engine exists, also after it stopped. Turned off here, so leaving the cooking mode releases it.
                await Self.releaseEngine(graph)
                do {
                    try await Self.deactivateAudioSession()
                } catch {
                    GrocyLogger.warning("Deactivating the audio session of the cooking voice control failed. \(error)")
                }
            }
        #endif
        session = nil
        heard = ""
        state = .off
        GrocyLogger.info("Cooking voice control stopped.")
    }

    // MARK: Audio

    private func startAudio() async throws {
        #if os(iOS)
            // After a deactivation that may still be running (the voice control was just turned off).
            await audioSessionChange?.value
            try await Self.activateAudioSession()
            // Turned off meanwhile.
            guard isOn else { throw CancellationError() }
        #endif
        // Starting the engine and switching voice processing wait for Core Audio, so off the main thread.
        isStartingEngine = true
        defer { isStartingEngine = false }
        let result = try await Self.startEngine(graph, tryVoiceProcessing: Self.usesVoiceProcessing && !voiceProcessingFailed)
        guard isOn else {
            // Turned off while the engine started.
            #if os(iOS)
                // After the release `stop()` started, which may have run before the engine was up.
                await audioSessionChange?.value
                await Self.releaseEngine(graph)
            #else
                audioEngine.stop()
            #endif
            throw CancellationError()
        }
        for warning in result.warnings {
            GrocyLogger.warning(warning)
        }
        hasEchoCancellation = result.hasEchoCancellation
        if result.voiceProcessingFailed {
            voiceProcessingFailed = true
        }
    }

    /// Voice processing (echo cancellation) on iOS only. On the Mac it keeps the engine from starting with many audio
    /// devices (-10875), and an engine whose voice processing was turned off again doesn't get the microphone's audio.
    /// There the voice control doesn't listen while it speaks.
    private static var usesVoiceProcessing: Bool {
        #if os(iOS)
            true
        #else
            false
        #endif
    }

    /// In a detached task of default priority: Core Audio waits for its own threads of that priority while the engine
    /// starts, so a higher priority would only wait on them (a priority inversion).
    private nonisolated static func startEngine(_ graph: AudioGraph, tryVoiceProcessing: Bool) async throws -> AudioGraph.StartResult {
        try await Task.detached(priority: .medium) {
            try graph.start(tryVoiceProcessing: tryVoiceProcessing)
        }.value
    }

    /// Stops the engine and turns its voice processing off, which releases the microphone. Off the main thread, like
    /// the start. The next start turns voice processing on again.
    private nonisolated static func releaseEngine(_ graph: AudioGraph) async {
        let warning = await Task.detached(priority: .medium) {
            graph.release()
        }.value
        if let warning {
            await GrocyLogger.warning(warning)
        }
    }

    /// Siri, a call or other headphones stop the audio engine; it starts again once they're done.
    private func observeAudioInterruptions() {
        var names: [Notification.Name] = [.AVAudioEngineConfigurationChange]
        #if os(iOS)
            names.append(AVAudioSession.interruptionNotification)
        #endif
        audioObservers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(500))
                    await self?.resumeAfterInterruption()
                }
            }
        }
    }

    private func resumeAfterInterruption() async {
        guard isOn, !audioEngine.isRunning, !isResumingAudio else { return }
        isResumingAudio = true
        defer { isResumingAudio = false }
        stopSpeaking()
        do {
            try await startAudio()
            guard isOn else { return }
            startRecognition()
            GrocyLogger.info("Cooking voice control resumed after an audio interruption.")
        } catch {
            // Still interrupted (Siri is listening, for example); the end of the interruption tries again.
            GrocyLogger.debug("Resuming the cooking voice control failed. \(error)")
        }
    }

    // MARK: Recognition

    private func startRecognition() {
        guard let recognizer, isOn else { return }
        stopRecognition()
        heard = ""

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .confirmation
        request.addsPunctuation = false
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        // The ingredients' names are often unusual words; naming them helps the recognizer.
        request.contextualStrings = (session?.ingredients.map(\.name) ?? []) + ["Timer", "Mise en place"]

        let sink = SpeechBufferSink(request: request)
        bufferSink = sink
        let inputNode = audioEngine.inputNode
        inputNode.removeTap(onBus: 0)
        Self.installTap(on: inputNode, sink: sink)

        recognitionGeneration += 1
        let generation = recognitionGeneration
        recognitionTask = Self.recognitionTask(recognizer: recognizer, request: request) { [weak self] update in
            Task { @MainActor in self?.handle(update, generation: generation) }
        }
    }

    private func stopRecognition() {
        pendingCommand?.cancel()
        pendingCommand = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        bufferSink?.request.endAudio()
        bufferSink = nil
        audioEngine.inputNode.removeTap(onBus: 0)
    }

    private func handle(_ update: SpeechUpdate, generation: Int) {
        // Results of a task that was already replaced, or that arrive while the app speaks without echo cancellation.
        guard generation == recognitionGeneration, acceptsSpeech else { return }

        if let transcript = update.transcript {
            heard = transcript
            pendingCommand?.cancel()
            if update.isFinal {
                // The task ends with its final result: listen on with a new one.
                if !evaluate(transcript) {
                    startRecognition()
                }
            } else {
                pendingCommand = Task { [weak self] in
                    try? await Task.sleep(for: Self.pauseBeforeCommand)
                    guard !Task.isCancelled else { return }
                    self?.evaluate(transcript)
                }
            }
            return
        }

        if update.isFinal || update.failed {
            // The recognizer ends a task after a pause or about a minute; listen on with a new one,
            // unless it keeps failing (no network for a server-based language, for example).
            let now = Date.now
            recentFailures = recentFailures.filter { now.timeIntervalSince($0) < 10 } + (update.failed ? [now] : [])
            if recentFailures.count >= 5 {
                GrocyLogger.error("Cooking voice control stopped: speech recognition keeps failing.")
                stop()
                fail("Speech recognition isn't available right now.")
            } else {
                startRecognition()
            }
        }
    }

    /// Carries out the command in the transcript. Returns whether it took care of the recognition (a command, or a
    /// new task for a long transcript without one).
    @discardableResult
    private func evaluate(_ transcript: String) -> Bool {
        guard acceptsSpeech, let session else { return false }
        // At the end of the transcript: what the cook said last, also after other talk or a remaining echo.
        guard let found = CookingVoiceCommandParser.commandAndWords(atEndOf: transcript) else {
            if CookingVoiceCommandParser.normalizedWords(transcript).count > Self.maximumWordsWithoutCommand {
                startRecognition()
                return true
            }
            return false
        }
        let command = found.command
        // Without echo cancellation the microphone also hears the app's own voice: words it's reading aren't a command.
        if !hasEchoCancellation, Date.now < echoPossibleUntil, found.words.allSatisfy(spokenWords.contains) {
            return false
        }
        GrocyLogger.debug("Cooking voice command: \(command)")
        if command == .stopListening {
            stop()
            return true
        }
        // A command while the app reads interrupts it. Listen on (a fresh transcript), so the next command can
        // interrupt the answer too.
        stopSpeaking()
        startRecognition()
        Task {
            if let answer = await session.perform(command) {
                speak(answer)
            } else {
                startRecognition()
            }
        }
        return true
    }

    // MARK: Speaking

    private func speak(_ resource: LocalizedStringResource) {
        guard isOn else { return }
        stopSpeaking()
        var resource = resource
        resource.locale = locale
        let utterance = AVSpeechUtterance(string: String(localized: resource))
        utterance.voice =
            AVSpeechSynthesisVoice(language: locale.identifier(.bcp47))
            ?? locale.language.languageCode.flatMap { AVSpeechSynthesisVoice(language: $0.identifier) }
        state = .speaking
        spokenWords = Set(CookingVoiceCommandParser.normalizedWords(utterance.speechString))
        echoPossibleUntil = .distantFuture
        let generation = playback.begin()
        speakingGeneration = generation
        Self.write(utterance, with: synthesizer, to: playback, generation: generation)
    }

    /// Stops the reading, if the app reads.
    private func stopSpeaking() {
        synthesizer.stopSpeaking(at: .immediate)
        playback.cancel()
        if state == .speaking {
            state = .listening
            echoPossibleUntil = .now.addingTimeInterval(Self.echoTail)
        }
    }

    private func didFinishSpeaking(generation: Int) {
        guard state == .speaking, generation == speakingGeneration else { return }
        state = .listening
        echoPossibleUntil = .now.addingTimeInterval(Self.echoTail)
        if !audioEngine.isRunning {
            Task { await resumeAfterInterruption() }
        } else if !hasEchoCancellation {
            // A fresh transcript without the app's voice in it.
            startRecognition()
        }
    }

    // MARK: System calls
    // Nonisolated, so their callbacks (on the audio thread or the recognizer's queue) aren't treated as main-actor code.

    private nonisolated static func requestSpeechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        let current = SFSpeechRecognizer.authorizationStatus()
        guard current == .notDetermined else { return current }
        return await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
    }

    #if os(iOS)
        /// Recording and speaking, out of the loudspeaker (not the earpiece), and other audio gets quieter meanwhile.
        /// Off the main thread: configuring and activating the session can block.
        @concurrent private nonisolated static func activateAudioSession() async throws {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .duckOthers])
            // `.notifyOthersOnDeactivation` only applies when deactivating.
            try audioSession.setActive(true)
        }

        /// Lets other apps' audio play again. Off the main thread, like the activation.
        @concurrent private nonisolated static func deactivateAudioSession() async throws {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    #endif

    private nonisolated static func requestMicrophonePermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    /// Renders the utterance into buffers (on the synthesizer's thread) and plays them through the engine.
    private nonisolated static func write(
        _ utterance: AVSpeechUtterance,
        with synthesizer: AVSpeechSynthesizer,
        to playback: SpeechPlayback,
        generation: Int
    ) {
        synthesizer.write(utterance) { buffer in
            playback.receive(buffer, generation: generation)
        }
    }

    private nonisolated static func installTap(on node: AVAudioInputNode, sink: SpeechBufferSink) {
        let format = node.outputFormat(forBus: 0)
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            sink.append(buffer)
        }
    }

    private nonisolated static func recognitionTask(
        recognizer: SFSpeechRecognizer,
        request: SFSpeechAudioBufferRecognitionRequest,
        onUpdate: @escaping @Sendable (SpeechUpdate) -> Void
    ) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            onUpdate(
                SpeechUpdate(
                    transcript: result?.bestTranscription.formattedString,
                    isFinal: result?.isFinal ?? false,
                    failed: error != nil
                )
            )
        }
    }

    /// A supported locale of the language, preferring the device's region ("de" on a Swiss device is "de-CH").
    private nonisolated static func recognitionLocale(for appLocale: Locale) -> Locale {
        let supported = SFSpeechRecognizer.supportedLocales()
        if supported.contains(appLocale) { return appLocale }
        guard let language = appLocale.language.languageCode else { return Locale.current }
        let candidates = supported.filter { $0.language.languageCode == language }
        let region = Locale.current.region
        return candidates.first { $0.region == region } ?? candidates.sorted { $0.identifier < $1.identifier }.first ?? Locale.current
    }
}

// MARK: - Supporting types

/// A converted buffer on its way to the playback queue. Nothing else uses it once it's handed over.
private nonisolated struct ScheduledBuffer: @unchecked Sendable {
    let buffer: AVAudioPCMBuffer
}

private nonisolated enum CookingVoiceControlError: Error {
    case noMicrophone
}

/// A recognition result, reduced to what the voice control needs, so it can be sent to the main actor.
private nonisolated struct SpeechUpdate: Sendable {
    var transcript: String?
    var isFinal: Bool
    var failed: Bool
}

/// Hands the microphone's buffers to the recognition request, from the audio thread.
/// The request is documented to take buffers from any thread.
private nonisolated final class SpeechBufferSink: @unchecked Sendable {
    let request: SFSpeechAudioBufferRecognitionRequest

    init(request: SFSpeechAudioBufferRecognitionRequest) {
        self.request = request
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        request.append(buffer)
    }
}

/// The voice control's audio engine with the speech player. It's started in a background task, because starting the
/// engine and switching voice processing wait for Core Audio and would block the main thread (a priority inversion).
/// The voice control waits for the start and never uses the engine from two places at once.
private nonisolated final class AudioGraph: @unchecked Sendable {
    struct StartResult: Sendable {
        var hasEchoCancellation: Bool
        var voiceProcessingFailed = false
        var warnings: [String] = []
    }

    let engine = AVAudioEngine()
    let playback: SpeechPlayback

    init(playback: SpeechPlayback) {
        self.playback = playback
    }

    /// Starts the engine, with voice processing (echo cancellation) if it works.
    func start(tryVoiceProcessing: Bool) throws -> StartResult {
        var warnings: [String] = []
        // The engine only has the microphone in its graph if `inputNode` is used before it starts; otherwise it has no
        // input or output node and `prepare()` raises an Objective-C exception ("inputNode != nullptr || outputNode != nullptr").
        let inputNode = engine.inputNode
        // Echo cancellation, so the app doesn't hear its own speech and the cook can interrupt it. Only while the engine
        // is stopped, and before reading the formats (voice processing changes them).
        if tryVoiceProcessing, !inputNode.isVoiceProcessingEnabled {
            do {
                try inputNode.setVoiceProcessingEnabled(true)
            } catch {
                warnings.append("Voice processing for the cooking voice control isn't available. \(error)")
            }
        }
        do {
            try connectAndStart()
            return StartResult(hasEchoCancellation: inputNode.isVoiceProcessingEnabled, warnings: warnings)
        } catch {
            guard inputNode.isVoiceProcessingEnabled else { throw error }
            // Voice processing can keep the engine from starting, on the Mac for example with some audio devices
            // (kAudioUnitErr_FailedInitialization, -10875). Then without echo cancellation: the voice control doesn't
            // listen while it speaks.
            warnings.append("Starting the audio engine with voice processing failed, starting it without. \(error)")
            engine.stop()
            engine.reset()
            try inputNode.setVoiceProcessingEnabled(false)
            try connectAndStart()
            return StartResult(hasEchoCancellation: false, voiceProcessingFailed: true, warnings: warnings)
        }
    }

    /// Stops the engine, removes the microphone's tap and turns voice processing off, so the microphone is free again.
    /// Returns a warning to log if voice processing couldn't be turned off.
    func release() -> String? {
        engine.stop()
        let inputNode = engine.inputNode
        inputNode.removeTap(onBus: 0)
        var warning: String?
        if inputNode.isVoiceProcessingEnabled {
            do {
                try inputNode.setVoiceProcessingEnabled(false)
            } catch {
                warning = "Turning off voice processing of the cooking voice control failed. \(error)"
            }
        }
        engine.reset()
        return warning
    }

    /// Checks the microphone, connects the speech player and starts the engine.
    private func connectAndStart() throws {
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            // No microphone (a Mac without one, for example): installing a tap would raise an exception too.
            throw CookingVoiceControlError.noMicrophone
        }

        // The speech is played through the engine, so the voice processing knows it and cancels its echo.
        if playback.player.engine == nil {
            engine.attach(playback.player)
        }
        let outputRate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        if let playbackFormat = AVAudioFormat(standardFormatWithSampleRate: outputRate > 0 ? outputRate : 48_000, channels: 1) {
            playback.format = playbackFormat
            engine.connect(playback.player, to: engine.mainMixerNode, format: playbackFormat)
        }

        engine.prepare()
        try engine.start()
    }
}

/// Plays the synthesizer's speech through the voice control's audio engine (instead of the synthesizer's own output),
/// so the microphone's voice processing knows the speech and cancels its echo.
///
/// The synthesizer delivers buffers on its own thread, in its voice's format; they're converted to the player's format
/// and scheduled there. A zero-length buffer ends the utterance; `onFinish` is called once all of it was played.
/// Each utterance has a generation, so buffers and completions of a cancelled one are dropped.
private nonisolated final class SpeechPlayback: @unchecked Sendable {
    let player = AVAudioPlayerNode()

    /// Stopping and starting the player waits for Core Audio's default-priority threads, so it happens on a queue of
    /// that priority, not on the main thread (a priority inversion). Serial, so a stop never hits the next utterance.
    private let queue = DispatchQueue(label: "georgappdev.Grocy.speechPlayback", qos: .default)
    private let lock = NSLock()
    private var onFinish: (@Sendable (Int) -> Void)?
    private var playbackFormat: AVAudioFormat?
    private var generation = 0
    private var pendingBuffers = 0
    private var hasAllBuffers = false
    /// Only used on the synthesizer's thread.
    private var converter: AVAudioConverter?

    /// Called (on any thread) with the generation of an utterance once all of it was played.
    func setOnFinish(_ onFinish: @escaping @Sendable (Int) -> Void) {
        lock.withLock { self.onFinish = onFinish }
    }

    /// The player's format. Set while the engine is stopped.
    var format: AVAudioFormat? {
        get { lock.withLock { playbackFormat } }
        set { lock.withLock { playbackFormat = newValue } }
    }

    /// Starts a new utterance and returns its generation.
    func begin() -> Int {
        lock.withLock {
            generation += 1
            pendingBuffers = 0
            hasAllBuffers = false
            return generation
        }
    }

    /// Drops what's scheduled and what's still coming of the current utterance.
    func cancel() {
        lock.withLock { generation += 1 }
        queue.async { [self] in
            player.stop()
        }
    }

    func receive(_ buffer: AVAudioBuffer, generation bufferGeneration: Int) {
        guard let buffer = buffer as? AVAudioPCMBuffer else { return }
        lock.lock()
        guard bufferGeneration == generation, let format = playbackFormat else {
            lock.unlock()
            return
        }
        if buffer.frameLength == 0 {
            hasAllBuffers = true
            let finish = pendingBuffers == 0 ? onFinish : nil
            lock.unlock()
            finish?(bufferGeneration)
            return
        }
        pendingBuffers += 1
        lock.unlock()

        guard let converted = convert(buffer, to: format) else {
            didPlay(generation: bufferGeneration)
            return
        }
        let scheduled = ScheduledBuffer(buffer: converted)
        queue.async { [self] in
            // Cancelled meanwhile.
            guard lock.withLock({ bufferGeneration == generation }) else { return }
            player.scheduleBuffer(scheduled.buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                self?.didPlay(generation: bufferGeneration)
            }
            if player.engine?.isRunning == true, !player.isPlaying {
                player.play()
            }
        }
    }

    private func didPlay(generation bufferGeneration: Int) {
        lock.lock()
        guard bufferGeneration == generation else {
            lock.unlock()
            return
        }
        pendingBuffers -= 1
        let finish = pendingBuffers == 0 && hasAllBuffers ? onFinish : nil
        lock.unlock()
        finish?(bufferGeneration)
    }

    /// Converts (and resamples) a buffer of the voice's format to the player's format.
    private func convert(_ buffer: AVAudioPCMBuffer, to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        if buffer.format == format { return buffer }
        if converter?.inputFormat != buffer.format || converter?.outputFormat != format {
            converter = AVAudioConverter(from: buffer.format, to: format)
            converter?.primeMethod = .none
        }
        guard let converter else { return nil }
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up))
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var handedOver = false
        var error: NSError?
        // `&error` is an `NSErrorPointer`.
        let status = unsafe converter.convert(to: output, error: &error) { _, inputStatus in
            if handedOver {
                unsafe inputStatus.pointee = .noDataNow
                return nil
            }
            handedOver = true
            unsafe inputStatus.pointee = .haveData
            return buffer
        }
        return status == .error || output.frameLength == 0 ? nil : output
    }
}

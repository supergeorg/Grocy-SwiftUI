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
/// has turned the voice control on in the cooking mode; it's off again when the cooking mode closes. While the app
/// speaks, it doesn't listen, so it never hears itself.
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
    /// An utterance this long without a command is dropped, so the transcript doesn't grow while people talk.
    private static let maximumWordsWithoutCommand = 15

    @ObservationIgnored private var session: CookingSession?
    @ObservationIgnored private var locale = Locale.current
    @ObservationIgnored private var recognizer: SFSpeechRecognizer?
    @ObservationIgnored private let audioEngine = AVAudioEngine()
    @ObservationIgnored private var recognitionTask: SFSpeechRecognitionTask?
    @ObservationIgnored private var bufferSink: SpeechBufferSink?
    @ObservationIgnored private var pendingCommand: Task<Void, Never>?
    @ObservationIgnored private var recognitionGeneration = 0
    @ObservationIgnored private var recentFailures: [Date] = []
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private var speechDelegate: SpeechFinishedDelegate?
    @ObservationIgnored private var audioObservers: [any NSObjectProtocol] = []

    init() {
        let delegate = SpeechFinishedDelegate { [weak self] in
            Task { @MainActor in self?.didFinishSpeaking() }
        }
        speechDelegate = delegate
        synthesizer.delegate = delegate
    }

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
            try startAudio()
        } catch {
            GrocyLogger.error("Starting the audio for the cooking voice control failed. \(error)")
            fail("The microphone couldn't be started.")
            return
        }
        observeAudioInterruptions()
        startRecognition()
        GrocyLogger.info("Cooking voice control started (\(locale.identifier), on device: \(recognizer.supportsOnDeviceRecognition)).")
    }

    private func fail(_ message: LocalizedStringResource) {
        problem = message
        state = .unavailable
    }

    func stop() {
        guard state != .off else { return }
        pendingCommand?.cancel()
        stopRecognition()
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        for observer in audioObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        audioObservers = []
        #if os(iOS)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
        session = nil
        heard = ""
        state = .off
        GrocyLogger.info("Cooking voice control stopped.")
    }

    // MARK: Audio

    private func startAudio() throws {
        #if os(iOS)
            let audioSession = AVAudioSession.sharedInstance()
            // Recording and speaking, out of the loudspeaker (not the earpiece), and other audio gets quieter meanwhile.
            try audioSession.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .duckOthers])
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
        #endif
        // The engine only has the microphone in its graph if `inputNode` is used before it starts; otherwise it has no
        // input or output node and `prepare()` raises an Objective-C exception ("inputNode != nullptr || outputNode != nullptr").
        let format = audioEngine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            // No microphone (a Mac without one, for example): installing a tap would raise an exception too.
            throw CookingVoiceControlError.noMicrophone
        }
        audioEngine.prepare()
        try audioEngine.start()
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
                    self?.resumeAfterInterruption()
                }
            }
        }
    }

    private func resumeAfterInterruption() {
        guard isOn, state != .speaking, !audioEngine.isRunning else { return }
        do {
            try startAudio()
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
        state = .listening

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
        // Results of a task that was already replaced, or that arrive while the app speaks.
        guard generation == recognitionGeneration, state == .listening else { return }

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
        guard state == .listening, let session else { return false }
        guard let command = CookingVoiceCommandParser.command(in: transcript) else {
            if CookingVoiceCommandParser.normalizedWords(transcript).count > Self.maximumWordsWithoutCommand {
                startRecognition()
                return true
            }
            return false
        }
        GrocyLogger.debug("Cooking voice command: \(command)")
        if command == .stopListening {
            stop()
            return true
        }
        stopRecognition()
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
        var resource = resource
        resource.locale = locale
        let utterance = AVSpeechUtterance(string: String(localized: resource))
        utterance.voice =
            AVSpeechSynthesisVoice(language: locale.identifier(.bcp47))
            ?? locale.language.languageCode.flatMap { AVSpeechSynthesisVoice(language: $0.identifier) }
        if isOn {
            state = .speaking
        }
        synthesizer.speak(utterance)
    }

    private func didFinishSpeaking() {
        guard state == .speaking, !synthesizer.isSpeaking else { return }
        state = .listening
        if !audioEngine.isRunning {
            resumeAfterInterruption()
        } else {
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

    private nonisolated static func requestMicrophonePermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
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

/// Tells the voice control when the app finished speaking, so it listens again.
private nonisolated final class SpeechFinishedDelegate: NSObject, AVSpeechSynthesizerDelegate {
    private let onFinish: @Sendable () -> Void

    init(onFinish: @escaping @Sendable () -> Void) {
        self.onFinish = onFinish
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        onFinish()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        onFinish()
    }
}

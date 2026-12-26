import AVFoundation

/// Speaks directions and alerts and plays chimes, turning music down meanwhile.
@MainActor final class VoiceGuide: NSObject {
    private let synthesizer = AVSpeechSynthesizer()
    private var chimes: [Chime: AVAudioPlayer] = [:]
    /// The alert being spoken. A direction waits for it instead of cutting it off.
    private var alert: AVSpeechUtterance?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    private var isSilenced: Bool {
        #if DEBUG
            // Keeps a simulator quiet, tests included. The README says how to set it.
            return UserDefaults.standard.bool(forKey: "BinnacleMute")
        #else
            return false
        #endif
    }

    /// Replaces the previous direction, which is out of date by now.
    func say(_ text: String) {
        guard !isSilenced else { return }
        openAudio()
        if alert == nil { synthesizer.stopSpeaking(at: .word) }
        synthesizer.speak(AVSpeechUtterance(string: text))
    }

    /// Waits for whatever is being said.
    func sayAlert(_ text: String) {
        guard !isSilenced else { return }
        openAudio()
        let utterance = AVSpeechUtterance(string: text)
        alert = utterance
        synthesizer.speak(utterance)
    }

    func play(_ chime: Chime) {
        guard !isSilenced else { return }
        if chimes[chime] == nil {
            chimes[chime] = try? AVAudioPlayer(data: chime.wave)
            chimes[chime]?.delegate = self
        }
        openAudio()
        chimes[chime]?.currentTime = 0
        chimes[chime]?.play()
    }

    func stop() {
        alert = nil
        synthesizer.stopSpeaking(at: .immediate)
    }

    private func openAudio() {
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(
            .playback,
            mode: .voicePrompt,
            options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers]
        )
        try? audio.setActive(true)
    }

    /// Lets the music back up, unless something else is still playing.
    private func closeAudio() {
        guard !synthesizer.isSpeaking, !chimes.values.contains(where: \.isPlaying) else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func ended(_ utterance: ObjectIdentifier) {
        if let alert, ObjectIdentifier(alert) == utterance { self.alert = nil }
        closeAudio()
    }
}

extension VoiceGuide: AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in ended(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in ended(id) }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in closeAudio() }
    }
}

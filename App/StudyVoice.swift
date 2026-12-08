import AVFoundation
import Speech
import UIKit

@MainActor final class StudyVoice: NSObject, AVSpeechSynthesizerDelegate {
    private let engine=AVAudioEngine(), speaker=AVSpeechSynthesizer()
    private var recognition:SFSpeechRecognitionTask?, buffer:SFSpeechAudioBufferRecognitionRequest?
    private var installed=false, generation=UUID()
    private var recording = false
    private(set) var requestingDictationPermission = false
    private var playback: (utterance: AVSpeechUtterance?, id: String)?
    private var detector: AVAudioEngine?
    private var detectorID: UUID?
    private var interruptedID: String?
    var interrupted: ((String) -> Void)?
    var fetchSpeech: ((String, String) async throws -> Data)?
    var playbackError: ((String, String) -> Void)?
    private var remoteContinuation:(text:String,id:String)?
    private var remoteTask: Task<Void,Never>?
    private var outputActive=false
    private var player: AVAudioPlayer?
    var finished: ((String) -> Void)?

    private let renderToBuffer: Bool
    init(renderToBuffer: Bool = false) {
        self.renderToBuffer=renderToBuffer
        super.init()
        speaker.delegate = self
    }

    private let defaults = UserDefaults.standard
    var automatic: Bool { defaults.bool(forKey: "study.voice.automatic") }
    private var selected: String { defaults.string(forKey: "study.voice.choice") ?? "default" }
    private var voices: [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") }
            .sorted { ($0.name, $0.language, $0.identifier) < ($1.name, $1.language, $1.identifier) }
    }
    var settings: [String: Any] {
        let installed = voices
        var choices = [["id":"default", "label":"System voice"], ["id":"gentle", "label":"Gentle · slower and lower"]]
        if fetchSpeech != nil {
            choices += [["id":"openai-coral","label":"Coral · OpenAI AI voice"],["id":"openai-onyx","label":"Onyx · OpenAI AI voice"]]
        }
        choices += installed.map { ["id":$0.identifier, "label":"\($0.name) · \($0.language)"] }
        return ["interruptible":defaults.bool(forKey:"study.voice.interruptible"), "enabled":automatic, "choice":choices.contains { $0["id"] == selected } ? selected : "default", "choices":choices]
    }
    func configure(enabled: Bool, choice: String) {
        defaults.set(enabled, forKey:"study.voice.automatic")
        defaults.set(choice, forKey:"study.voice.choice")
    }
    func setInterruptible(_ enabled: Bool) async throws {
        if enabled {
            guard await AVAudioApplication.requestRecordPermission() else {
                throw StudyError.message("Microphone access is off. You can still tap Stop speaking.")
            }
        }
        defaults.set(enabled, forKey:"study.voice.interruptible")
    }

    // Voice processing detects speech on the muted input. No tap collects microphone samples.
    private func beginOutput() throws {
        let audio=AVAudioSession.sharedInstance()
        guard defaults.bool(forKey:"study.voice.interruptible") else {
            try audio.setCategory(.playback, mode:.spokenAudio, options:[.duckOthers])
            try audio.setActive(true)
            outputActive=true
            return
        }
        let monitor=AVAudioEngine(), token=UUID()
        do {
            try audio.setCategory(.playAndRecord, mode:.voiceChat, options:[.defaultToSpeaker,.allowBluetooth])
            try audio.setActive(true)
            let input=monitor.inputNode
            try input.setVoiceProcessingEnabled(true)
            input.isVoiceProcessingInputMuted=true
            monitor.connect(input,to:monitor.mainMixerNode,format:nil)
            guard input.setMutedSpeechActivityEventListener({ [weak self] event in
                guard event == .started else { return }
                Task { @MainActor in
                    guard let self, self.detectorID==token, let current=self.playback else { return }
                    self.interruptedID=current.id
                    self.interrupted?(current.id)
                    self.stopPlayback()
                }
            }) else { throw StudyError.message("Speech detection is unavailable.") }
            detector=monitor;detectorID=token
            monitor.prepare()
            try monitor.start()
            outputActive=true
        } catch {
            detectorID=nil;detector=nil;monitor.stop()
            try? audio.setActive(false,options:.notifyOthersOnDeactivation)
            throw StudyError.message("Voice interruption is unavailable on this audio route. Turn off Stop when I speak to listen.")
        }
    }

    func speak(_ text: String, id: String, after: String?) throws -> Bool {
        guard !recording, !text.isEmpty, after == nil || after != interruptedID else { return false }
        if after == nil || playback?.id != after { stopPlayback() }
        if let fetchSpeech, ["openai-coral","openai-onyx"].contains(selected) {
            if let after,playback?.id==after {
                remoteContinuation=(text,id)
                return true
            }
            let voice = String(selected.dropFirst("openai-".count))
            // With interruption enabled, hear a learner who starts talking during synthesis.
            if defaults.bool(forKey:"study.voice.interruptible"), !renderToBuffer { try beginOutput() }
            playback = (nil,id)
            remoteTask = Task { [weak self] in
                guard let self else { return }
                do {
                    var remaining = text[...]
                    while !remaining.isEmpty {
                        let prefix = remaining.prefix(1800)
                        let end = prefix.count < remaining.count ? (prefix.lastIndex(where: { $0.isWhitespace }) ?? prefix.endIndex) : prefix.endIndex
                        let boundary = end == remaining.startIndex ? prefix.endIndex : end
                        let chunk = String(remaining[..<boundary])
                        remaining = remaining[boundary...].drop(while: { $0.isWhitespace })
                        let data = try await fetchSpeech(chunk, voice)
                        try Task.checkCancellation()
                        guard self.playback?.id == id else { return }
                        if !self.outputActive && !self.renderToBuffer { try self.beginOutput() }
                        let audio = try AVAudioPlayer(data:data)
                        self.player = audio
                        if self.renderToBuffer {
                            guard audio.duration > 0 else { throw StudyError.message("Invalid test audio.") }
                            continue
                        }
                        guard audio.play() else { throw StudyError.message("Audio output is unavailable.") }
                        while audio.isPlaying { try await Task.sleep(nanoseconds:80_000_000) }
                        try Task.checkCancellation()
                    }
                } catch {
                    guard !Task.isCancelled, self.playback?.id == id else { return }
                    let reportedID=self.remoteContinuation?.id ?? id
                    self.remoteContinuation=nil
                    self.playbackError?(reportedID,"OpenAI voice could not play. Your reply is saved. Choose System voice to listen locally.")
                }
                if self.playback?.id == id {
                    let next=self.remoteContinuation;self.remoteContinuation=nil
                    self.endPlayback()
                    if let next {_ = try? self.speak(next.text,id:next.id,after:nil)}
                }
            }
            return true
        }
        if playback == nil && !renderToBuffer { try beginOutput() }
        let utterance = AVSpeechUtterance(string:text)
        let choice = selected
        if choice == "gentle" {
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.88
            utterance.pitchMultiplier = 0.9
        } else if choice != "default" {
            utterance.voice = AVSpeechSynthesisVoice(identifier:choice)
        }
        playback = (utterance, id)
        if renderToBuffer {
            speaker.write(utterance) { [weak self] buffer in
                if let pcm=buffer as? AVAudioPCMBuffer, pcm.frameLength<=1 { self?.finishOnMain(utterance) }
            }
        } else {
            speaker.speak(utterance)
        }
        return true
    }
    private func endPlayback() {
        guard let current = playback else { return }
        playback = nil
        remoteTask?.cancel();remoteTask=nil;player?.stop();player=nil
        detectorID=nil
        if let detector {
            _ = detector.inputNode.setMutedSpeechActivityEventListener(nil)
            detector.stop();self.detector=nil
        }
        if outputActive { try? AVAudioSession.sharedInstance().setActive(false, options:.notifyOthersOnDeactivation);outputActive=false }
        finished?(current.id)
    }
    func stopPlayback() {
        if let next=remoteContinuation{remoteContinuation=nil;finished?(next.id)}
        guard playback != nil else { return }
        speaker.stopSpeaking(at:.immediate)
        endPlayback()
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        finishOnMain(utterance)
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        finishOnMain(utterance)
    }
    private nonisolated func finishOnMain(_ utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self, self.playback?.utterance === utterance else { return }
            self.endPlayback()
        }
    }
    func start(update:@escaping(String,Bool)->Void,failed:@escaping(String)->Void) async throws {
        stop();let id=generation
        recording=true
        var started=false
        defer { if !started && generation==id { stop() } }
        guard let recognizer=SFSpeechRecognizer(),recognizer.isAvailable,recognizer.supportsOnDeviceRecognition else {
            throw StudyError.message("On-device dictation is unavailable.")
        }
        requestingDictationPermission=true
        let speech=await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning:$0) }
        }
        guard generation==id else {throw CancellationError()}
        guard speech == .authorized else {throw StudyError.message("Speech recognition permission is off.")}
        let allowed=await AVAudioApplication.requestRecordPermission()
        guard generation==id else {throw CancellationError()}
        guard allowed else {throw StudyError.message("Microphone permission is off.")}
        // A first-use permission sheet can briefly make the app inactive.
        for _ in 0..<30 where UIApplication.shared.applicationState == .inactive {
            try await Task.sleep(nanoseconds:50_000_000)
            guard generation==id else { throw CancellationError() }
        }
        guard UIApplication.shared.applicationState == .active else { throw CancellationError() }
        requestingDictationPermission=false
        do {
            let audio=AVAudioSession.sharedInstance()
            try audio.setCategory(.record,mode:.measurement);try audio.setActive(true)
            let request=SFSpeechAudioBufferRecognitionRequest()
            request.requiresOnDeviceRecognition=true;request.shouldReportPartialResults=true
            buffer=request
            let input=engine.inputNode, format=input.outputFormat(forBus:0)
            guard format.channelCount>0 && format.sampleRate>0 else {throw StudyError.message("No microphone is available.")}
            input.installTap(onBus:0,bufferSize:1024,format:format){ pcm,_ in request.append(pcm) }; installed=true
            recognition=recognizer.recognitionTask(with:request){[weak self] result,error in
                Task { @MainActor in
                    guard let self,self.generation==id else{return}
                    if let result {update(result.bestTranscription.formattedString,result.isFinal)}
                    if result?.isFinal==true {self.stop()}
                    else if error != nil {self.stop();failed("Dictation stopped. You can type or try again.")}
                }
            }
            engine.prepare();try engine.start();started=true
        }catch{stop();throw error}
    }
    func stop(){
        generation=UUID();stopPlayback();recording=false;requestingDictationPermission=false
        let hadInput=installed || buffer != nil
        if engine.isRunning {engine.stop()}
        if installed {engine.inputNode.removeTap(onBus:0);installed=false}
        buffer?.endAudio();recognition?.cancel();recognition=nil;buffer=nil
        if hadInput {try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)}
    }
}

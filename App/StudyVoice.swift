import AVFoundation
import Speech

@MainActor final class StudyVoice {
    private let engine=AVAudioEngine(), speaker=AVSpeechSynthesizer()
    private var recognition:SFSpeechRecognitionTask?, buffer:SFSpeechAudioBufferRecognitionRequest?
    private var installed=false, generation=UUID()
    func listen(_ text:String){
        let playing=speaker.isSpeaking;stop()
        if !playing {speaker.speak(AVSpeechUtterance(string:text))}
    }
    func start(update:@escaping(String,Bool)->Void,failed:@escaping(String)->Void) async throws {
        stop();let id=generation
        guard let recognizer=SFSpeechRecognizer(),recognizer.isAvailable,recognizer.supportsOnDeviceRecognition else {
            throw StudyError.message("On-device dictation is unavailable.")
        }
        let speech=await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning:$0) }
        }
        guard generation==id else {throw CancellationError()}
        guard speech == .authorized else {throw StudyError.message("Speech recognition permission is off.")}
        let allowed=await AVAudioApplication.requestRecordPermission()
        guard generation==id else {throw CancellationError()}
        guard allowed else {throw StudyError.message("Microphone permission is off.")}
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
            engine.prepare();try engine.start()
        }catch{stop();throw error}
    }
    func stop(){
        generation=UUID();speaker.stopSpeaking(at:.immediate)
        let hadInput=installed || buffer != nil
        if engine.isRunning {engine.stop()}
        if installed {engine.inputNode.removeTap(onBus:0);installed=false}
        buffer?.endAudio();recognition?.cancel();recognition=nil;buffer=nil
        if hadInput {try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)}
    }
}

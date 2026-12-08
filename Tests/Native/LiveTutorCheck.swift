// Opt-in: uses one real vision/text and one speech request against a paired relay.
import SwiftUI
import UIKit
import CryptoKit
import AVFoundation

@main struct LiveTutorCheck: App {
    var body: some Scene {
        WindowGroup { Text("Checking the paired tutor…").task { await Self.run() } }
    }
    @MainActor private static func run() async {
        var stage="pairing"
        let deadline=Task {
            try await Task.sleep(nanoseconds:115_000_000_000)
            print("Live native transport timed out.")
            exit(1)
        }
        defer { deadline.cancel() }
        do {
            guard let location=ProcessInfo.processInfo.environment["NOESIS_LIVE_INVITE"] else {return}
            let invite=try JSONDecoder().decode(TutorConnection.self,from:Data(contentsOf:URL(fileURLWithPath:location)))
            FileHandle.standardError.write(Data("Live check: verifying the paired service.\n".utf8))
            let relay=try await invite.verified()
            guard relay.supportsRemoteSpeech == true else {throw StudyError.message("Relay did not advertise speech.")}
            let image=UIGraphicsImageRenderer(size:CGSize(width:320,height:96)).image { renderer in
                UIColor.white.setFill();renderer.fill(CGRect(x:0,y:0,width:320,height:96))
                ("Y = 17" as NSString).draw(at:CGPoint(x:16,y:4),withAttributes:[.font:UIFont.systemFont(ofSize:60),.foregroundColor:UIColor.black])
            }
            guard let jpeg=image.jpegData(compressionQuality:0.9) else {throw StudyError.message("Fixture image unavailable.")}
            let hash=SHA256.hash(data:jpeg).map{String(format:"%02x",$0)}.joined()
            let doc=String(repeating:"1",count:64)
            let context:[String:Any]=["documentId":doc,"page":3,"pageImage":"","contentHash":hash,"image":"data:image/jpeg;base64,"+jpeg.base64EncodedString()]
            let body:[String:Any]=["task":"question","action":"steps","question":"Read the number in the picture. Say that number in words.","history":[],"study":["goal":"Identify the visible number"],"context":context]
            stage="image question"
            FileHandle.standardError.write(Data("Live check: submitting synthetic image.\n".utf8))
            let response=try await relay.stream(body){_,_,_ in}
            guard let source=response["source"] as? [String:Any], source["documentId"] as? String==doc,
                  source["contentHash"] as? String==hash, source["page"] as? Int==3,
                  let result=response["result"] as? [String:Any], let words=result["body"] as? String,
                  words.range(of:#"\b(seventeen|17)\b"#,options:[.regularExpression,.caseInsensitive]) != nil else {
                throw StudyError.message("The tutor did not identify the synthetic crop on the requested page.")
            }
            stage="speech"
            FileHandle.standardError.write(Data("Live check: synthesizing the answer.\n".utf8))
            let mp3=try await relay.speech(text:words,voice:"coral")
            let player=try AVAudioPlayer(data:mp3)
            guard player.duration>0 else {throw StudyError.message("Audio did not decode.")}
            print("Live native transport passed: verified pairing, image read, page 3 receipt, and decodable speech. Audio was not played.")
            exit(0)
        } catch {
            // Public logs never include the enrollment path, service hostname, credential or response body.
            print("Live native transport failed during \(stage) (\((error as NSError).domain) \((error as NSError).code)).")
            exit(1)
        }
    }
}

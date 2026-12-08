import SwiftUI
import Security
import UniformTypeIdentifiers

struct TutorConnection:Codable {
    let endpoint:URL
    let token:String
    var supportsRemoteSpeech:Bool?=nil
    private static var item:[String:Any] { [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"app.noesis.learning.tutor",kSecAttrAccount as String:"connection"] }
    static func load() throws -> Self? {
        var query=item
        query[kSecReturnData as String]=true
        var result:CFTypeRef?
        let status=SecItemCopyMatching(query as CFDictionary,&result)
        if status==errSecItemNotFound{return nil}
        guard status==errSecSuccess,let bytes=result as? Data else {throw StudyError.message("Unlock the iPad to read the tutor connection.")}
        return try JSONDecoder().decode(Self.self,from:bytes)
    }
    func save() throws {
        try validate()
        let fields:[String:Any]=[kSecValueData as String:try JSONEncoder().encode(self),kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status=SecItemUpdate(Self.item as CFDictionary,fields as CFDictionary)
        if status==errSecItemNotFound {status=SecItemAdd(Self.item.merging(fields){_,v in v} as CFDictionary,nil)}
        guard status==errSecSuccess else{throw StudyError.message("The tutor connection could not be saved in Keychain.")}
    }
    private func validate() throws {
        guard endpoint.scheme?.lowercased()=="https", let host=endpoint.host, !host.isEmpty,
              endpoint.user==nil,endpoint.password==nil,endpoint.query==nil,endpoint.fragment==nil,
              token.range(of:"^[A-Za-z0-9_-]{32,160}$",options:.regularExpression) != nil else {
            throw StudyError.message("Enter the HTTPS service address and private tester code from your invite.")
        }
    }
    private func request(_ path:String,_ body:[String:Any]) throws -> URLRequest {
        try validate()
        var request=URLRequest(url:endpoint.appendingPathComponent(path))
        request.httpMethod="POST"
        request.timeoutInterval=90
        request.setValue("Bearer "+token,forHTTPHeaderField:"Authorization")
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.httpBody=try JSONSerialization.data(withJSONObject:body)
        return request
    }
    private func session() -> URLSession {
        let config=URLSessionConfiguration.ephemeral
        config.httpCookieStorage=nil
        config.urlCache=nil
        return URLSession(configuration:config,delegate:NoRedirect(),delegateQueue:nil)
    }
    private func check(_ response:URLResponse) throws {
        let status=(response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200: return
        case 401,403: throw StudyError.message("This tester code is no longer accepted. Ask the host for a new invite.")
        case 429: throw StudyError.message("The tutor is busy or the pilot allowance has been reached. Your work is saved.")
        default: throw StudyError.message("The tutor service returned HTTP "+String(status)+". Check the service address or try again.")
        }
    }
    func verified() async throws -> Self {
        let client=session()
        defer {client.invalidateAndCancel()}
        let (bytes,response)=try await client.bytes(for:request("v1/pair",[:]))
        try check(response)
        var data=Data()
        for try await byte in bytes {
            guard data.count<4096 else {throw StudyError.message("Invalid pairing response.")}
            data.append(byte)
        }
        guard let result=try JSONSerialization.jsonObject(with:data) as? [String:Any],result["paired"] as? Bool==true else {
            throw StudyError.message("The service could not confirm this invite.")
        }
        return Self(endpoint:endpoint,token:token,supportsRemoteSpeech:result["speech"] as? Bool ?? false)
    }
    func speech(text:String,voice:String) async throws -> Data {
        let client=session()
        defer {client.invalidateAndCancel()}
        let (bytes,response)=try await client.bytes(for:request("v1/speech",["text":text,"voice":voice]))
        try check(response)
        guard response.mimeType=="audio/mpeg",response.expectedContentLength<=4194304 else {throw StudyError.message("Invalid tutor audio.")}
        var data=Data()
        for try await byte in bytes {
            guard data.count<4194304 else {throw StudyError.message("Tutor audio is too large.")}
            data.append(byte)
        }
        guard !data.isEmpty else {throw StudyError.message("The tutor returned empty audio.")}
        return data
    }
    @MainActor func stream(_ body:[String:Any],partial:(String,Bool,[String:Any]?)->Void) async throws -> [String:Any] {
        let client=session()
        defer {client.invalidateAndCancel()}
        let (bytes,response)=try await client.bytes(for:request("v1/tutor",body))
        try check(response)
        let expected=body["context"] as? [String:Any]
        var text="",last=Date.distantPast,sourceConfirmed=false
        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard let frame=try JSONSerialization.jsonObject(with:Data(line.utf8)) as? [String:Any] else{throw StudyError.message("Invalid tutor response.")}
            if let result=frame["final"] as? [String:Any]{return result}
            if let error=frame["error"] as? String{throw StudyError.message(error)}
            if let part=frame["delta"] as? String{
                if let source=frame["source"] as? [String:Any] {
                    guard let expected, let hash=expected["contentHash"] as? String, let page=expected["page"] as? Int,
                          let id=expected["documentId"] as? String, source["documentId"] as? String==id,
                          source["contentHash"] as? String==hash, source["page"] as? Int==page else {
                        throw StudyError.message("The tutor stream belongs to a different page.")
                    }
                    sourceConfirmed=true
                }
                text+=part
                guard text.utf8.count<100000 else{throw StudyError.message("Tutor response too large.")}
                if Date().timeIntervalSince(last)>0.1 {partial(text,sourceConfirmed,frame["policy"] as? [String:Any]);last=Date()}
            }
        }
        throw StudyError.message("Tutor connection interrupted.")
    }
}
private final class NoRedirect:NSObject,URLSessionTaskDelegate {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void){completionHandler(nil)}
}
struct TutorConnectionView:View {
    @Environment(\.dismiss) var dismiss
    @State private var address=""
    @State private var token=""
    @State private var issue=""
    @State private var importing=false
    @State private var connecting=false
    var body:some View {
        NavigationStack {
            Form {
                Section("Private tutor service") {
                    Button("Open private invite…"){importing=true}
                    TextField("HTTPS service address",text:Binding(get:{address},set:{address=$0;token=""}))
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Tester access code",text:$token)
                }
                Text("The tutor receives the selected handwriting, your question and recent turns on this problem. Quiet observation can send changed selections when you enable it. Notebook files and learning history stay on this iPad.")
                if !issue.isEmpty {Text(issue)}
                Button(connecting ? "Connecting…" : "Connect tutor") {
                    connecting=true
                    issue=""
                    Task { @MainActor in
                        defer {connecting=false}
                        do {
                            guard let url=URL(string:address.trimmingCharacters(in:.whitespacesAndNewlines)) else {throw StudyError.message("Enter the service address.")}
                            let draft=TutorConnection(endpoint:url,token:token.trimmingCharacters(in:.whitespacesAndNewlines))
                            let saved=try await draft.verified()
                            try saved.save()
                            dismiss()
                        } catch {issue=error.localizedDescription}
                    }
                }.disabled(connecting || address.isEmpty || token.isEmpty)
            }.disabled(connecting)
             .navigationTitle("Tutor connection")
             .toolbar {Button("Close"){dismiss()}.disabled(connecting)}
        }.onAppear {
            do {if let saved=try TutorConnection.load(){address=saved.endpoint.absoluteString;token=saved.token}}
            catch {issue=error.localizedDescription}
        }.fileImporter(isPresented:$importing,allowedContentTypes:[.json]) { result in
            do {
                let url=try result.get()
                let scoped=url.startAccessingSecurityScopedResource()
                defer {if scoped {url.stopAccessingSecurityScopedResource()}}
                let file=try FileHandle(forReadingFrom:url)
                defer {try? file.close()}
                guard let bytes=try file.read(upToCount:8193),bytes.count<=8192 else {throw StudyError.message("Select the JSON invite supplied by the tutor host.")}
                let invite=try JSONDecoder().decode(TutorConnection.self,from:bytes)
                address=invite.endpoint.absoluteString
                token=invite.token
                issue="Check the service address, then tap Connect tutor."
            } catch {issue="Select the private JSON invite supplied by the tutor host."}
        }
    }
}

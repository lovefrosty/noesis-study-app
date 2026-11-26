import SwiftUI
import Security

struct TutorConnection:Codable {
    let endpoint:URL
    let token:String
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
        guard endpoint.scheme=="https",endpoint.host != nil,endpoint.user==nil,endpoint.password==nil,endpoint.query==nil,endpoint.fragment==nil,token.count>=32 else {throw StudyError.message("Enter the HTTPS tutor URL and the access code issued for this iPad.")}
        let fields:[String:Any]=[kSecValueData as String:try JSONEncoder().encode(self),kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status=SecItemUpdate(Self.item as CFDictionary,fields as CFDictionary)
        if status==errSecItemNotFound {status=SecItemAdd(Self.item.merging(fields){_,v in v} as CFDictionary,nil)}
        guard status==errSecSuccess else{throw StudyError.message("The tutor connection could not be saved in Keychain.")}
    }
    @MainActor func stream(_ body:[String:Any],partial:(String)->Void) async throws -> [String:Any] {
        var request=URLRequest(url:endpoint.appendingPathComponent("v1/tutor"))
        request.httpMethod="POST";request.timeoutInterval=90
        request.setValue("Bearer "+token,forHTTPHeaderField:"Authorization")
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.httpBody=try JSONSerialization.data(withJSONObject:body)
        let session=URLSession(configuration:.ephemeral,delegate:NoRedirect(),delegateQueue:nil)
        defer{session.invalidateAndCancel()}
        let (bytes,response)=try await session.bytes(for:request)
        guard let http=response as? HTTPURLResponse,http.statusCode==200 else{throw StudyError.message("Tutor connection failed (HTTP "+String((response as? HTTPURLResponse)?.statusCode ?? 0)+"). Check the service address and access code.")}
        var text="",last=Date.distantPast
        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard let frame=try JSONSerialization.jsonObject(with:Data(line.utf8)) as? [String:Any] else{throw StudyError.message("Invalid tutor response.")}
            if let result=frame["final"] as? [String:Any]{return result}
            if let error=frame["error"] as? String{throw StudyError.message(error)}
            if let part=frame["delta"] as? String{
                text+=part
                guard text.utf8.count<100000 else{throw StudyError.message("Tutor response too large.")}
                if Date().timeIntervalSince(last)>0.1 {partial(text);last=Date()}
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
    var body:some View {
        NavigationStack {
            Form{
                Section("Private tutor service"){
                    TextField("https://your-tutor-host",text:$address).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Tester access code",text:$token)
                }
                Text("The tutor receives the current problem, recent turns and selected handwriting. While observation is on, changed ink in a circled region can be sent about every two minutes. Your notebooks and graph stay on this iPad.")
                if !issue.isEmpty{Text(issue)}
                Button("Save connection"){do{
                    guard let url=URL(string:address.trimmingCharacters(in:.whitespacesAndNewlines)) else{throw StudyError.message("Enter the service URL.")}
                    try TutorConnection(endpoint:url,token:token.trimmingCharacters(in:.whitespacesAndNewlines)).save()
                    dismiss()
                }catch{issue=error.localizedDescription}}
            }.navigationTitle("Tutor connection").toolbar{Button("Close"){dismiss()}}
        }.onAppear{do{if let saved=try TutorConnection.load(){address=saved.endpoint.absoluteString;token=saved.token}}catch{issue=error.localizedDescription}}
    }
}

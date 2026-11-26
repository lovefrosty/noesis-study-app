import Foundation
import CryptoKit

struct NativeDraft: Codable {
    var packet: PagePacket
    var drawing: Data
    var geometry: BoardGeometryRecord
    var fingerprint: String
    var pending: Bool
    var originals: [String:PortableStroke]
}
struct BoardGeometryRecord: Codable {
    var originX: Double, originY: Double, width: Double, height: Double
    init(_ g: BoardGeometry) {originX=g.originX;originY=g.originY;width=g.width;height=g.height}
    var geometry: BoardGeometry {var g=BoardGeometry(bounds:BoardRect(x:0,y:0,width:1,height:1));g.originX=originX;g.originY=originY;g.width=width;g.height=height;return g}
}
final class DraftStore {
    private let directory: URL
    private let queue=DispatchQueue(label:"app.noesis.draft-writer",qos:.utility)
    init(directory testDirectory: URL? = nil) throws {
        directory=try testDirectory ?? FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true).appendingPathComponent("Noesis/Drafts",isDirectory:true)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
    }
    func url(_ key: String) -> URL {directory.appendingPathComponent(SHA256.hash(data:Data(key.utf8)).map{String(format:"%02x",$0)}.joined()+".json")}
    func load(_ key: String) throws -> NativeDraft? {
        let file=url(key);guard FileManager.default.fileExists(atPath:file.path) else {return nil}
        return try JSONDecoder().decode(NativeDraft.self,from:Data(contentsOf:file))
    }
    func list() throws -> [NativeDraft] {
        try FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:[.contentModificationDateKey]).filter{$0.pathExtension=="json"}.sorted{a,b in
            ((try? a.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast) > ((try? b.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
        }.compactMap{try? JSONDecoder().decode(NativeDraft.self,from:Data(contentsOf:$0))}
    }
    @discardableResult func save(_ draft: NativeDraft) throws -> URL {try queue.sync{try write(draft)}}
    func saveAsync(_ draft: NativeDraft) async throws -> URL {
        try await withCheckedThrowingContinuation{continuation in queue.async{do{continuation.resume(returning:try self.write(draft))}catch{continuation.resume(throwing:error)}}}
    }
    func checkpoint(_ make:@escaping ()->NativeDraft) async throws -> NativeDraft {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {let draft=make();_ = try self.write(draft);continuation.resume(returning:draft)}
                catch {continuation.resume(throwing:error)}
            }
        }
    }
    private func write(_ draft: NativeDraft) throws -> URL {
        let file=url(draft.packet.key)
        try JSONEncoder().encode(draft).write(to:file,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication]);return file
    }
}

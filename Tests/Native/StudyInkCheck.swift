import Foundation
import UIKit
import PencilKit

// Runs on Mac Catalyst with PencilKit. The marks are programmatically constructed.
@main struct StudyInkCheck {
    @MainActor static func main() async throws {
        let paper=BoardRect(x:0,y:0,width:800,height:1080),geometry=BoardGeometry(bounds:paper)
        let original=PortableStroke(id:"original-tally",tool:"pen",color:"#263348",width:4,
                                    points:[[40,40,1],[40,85,1]])
        let second=PortableStroke(id:"second-tally",tool:"pen",color:"#263348",width:4,
                                  points:[[60,40,1],[60,85,1]])
        let codec=InkCodec(),first=codec.drawing([original],geometry:geometry)
        let world=CGRect(x:20,y:20,width:70,height:90)
        let rect=world.offsetBy(dx:geometry.originX,dy:geometry.originY)
        let frozen:StudyCrop=try await withCheckedThrowingContinuation{ c in
            DispatchQueue.global(qos:.utility).async{
                do {c.resume(returning:try StudyCrop.render(first,rect:rect,world:world,revision:1)!)}
                catch {c.resume(throwing:error)}
            }
        }
        let drawn=codec.drawing([original,second],geometry:geometry)
        let changed=try StudyCrop.render(drawn,rect:rect,world:world,revision:2)!
        precondition(frozen.bytes != changed.bytes)
        let repeated=try StudyCrop.render(first,rect:rect,world:world,revision:1)!
        precondition(frozen.bytes==repeated.bytes)
        let empty=try StudyCrop.render(drawn,rect:rect.offsetBy(dx:500,dy:500),world:world,revision:2)
        precondition(empty==nil)
        let pixel=UIImage(data:frozen.bytes)!.cgImage!
        precondition(max(pixel.width,pixel.height)<=640)
        let packet=PagePacket(version:1,session:UUID().uuidString,fingerprint:String(repeating:"0",count:64),
                              key:"synthetic/r/3",title:"Synthetic",page:3,content:PageContent(notes:"",strokes:[original],bounds:paper),
                              source:SourceSize(width:800,height:1080),image:"data:image/png;base64,")
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:directory)}
        let store=try DraftStore(directory:directory)
        let saved=try await store.checkpoint {
            NativeDraft(packet:packet,drawing:drawn.dataRepresentation(),geometry:BoardGeometryRecord(geometry),
                        fingerprint:packet.fingerprint,pending:true,originals:codec.originals)
        }
        let disk=try DraftStore(directory:directory).load(packet.key)!
        let restored=try PKDrawing(data:disk.drawing)
        precondition(disk.pending && saved.drawing==disk.drawing && restored.strokes.count==2)
        let reopenedCodec=InkCodec();reopenedCodec.originals=disk.originals
        let portable=try reopenedCodec.portable(restored,geometry:disk.geometry.geometry)
        precondition(portable==[original,second])
        print("PencilKit synthetic: two strokes recovered, portable identities retained, immutable crop \(pixel.width)x\(pixel.height), empty region skipped.")
    }
}

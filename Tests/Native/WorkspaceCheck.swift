// Separate executable entry point for Mac Catalyst QA. No learner files or network.
import SwiftUI
import WebKit
import PDFKit
import PencilKit

@main struct WorkspaceCheck: App {
    var body: some Scene {WindowGroup {WorkspaceCheckHost()}}
}
private final class TestPan:UIPanGestureRecognizer {
    var phase:UIGestureRecognizer.State = .began
    var delta=CGPoint.zero
    override var state:UIGestureRecognizer.State {get{phase} set{phase=newValue}}
    override func translation(in view:UIView?)->CGPoint{delta}
}
private struct WorkspaceCheckHost:UIViewControllerRepresentable {
    func updateUIViewController(_ uiViewController:UIViewController,context:Context){}
    func makeUIViewController(context:Context)->UIViewController {
        let id=String(repeating:"d",count:64),key=id+"/l/"+UUID().uuidString
        let packet=PagePacket(version:1,session:UUID().uuidString,fingerprint:String(repeating:"1",count:64),
            key:key,title:"Synthetic notebook",page:3,content:PageContent(notes:"",strokes:[],bounds:BoardRect(x:0,y:0,width:800,height:1080)),
            source:SourceSize(width:800,height:1080),image:"data:image/png;base64,",remotePage:7)
        do {
            let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let board=try PencilBoardController(packet:packet,commit:nil,localPaper:true,draftDirectory:directory.appendingPathComponent("drafts"),close:{})
            let host=try StudyWorkspace(board:board,packet:packet,studyDirectory:directory.appendingPathComponent("study"),send:{body,_ in
                try await Task.sleep(nanoseconds:500_000_000)
                let c=body["context"] as! [String:Any]
                precondition(c["page"] as? Int==7 && c["pageImage"] as? String=="")
                return ["model":"synthetic","source":["page":7,"documentId":id,"contentHash":c["contentHash"]!],
                        "result":["title":"Probe","body":"What did you subtract from each side?","questions":[]]]
            })
            Task{@MainActor in
                do {try await Self.run(host,board,packet,directory);try FileManager.default.removeItem(at:directory);print("Native workspace passed: reference page 2, notebook page 3 (remote 7), two-stroke crop, three strokes after pending reply, PDF destination, draft, and zoom preserved across Learn and tutor resize.");exit(0)}
                catch{print("Native workspace failed: "+error.localizedDescription);exit(1)}
            }
            return host
        }catch{fatalError(error.localizedDescription)}
    }
    @MainActor static func run(_ host:StudyWorkspace,_ board:PencilBoardController,_ packet:PagePacket,_ directory:URL) async throws {
        func all(_ view:UIView)->[UIView]{[view]+view.subviews.flatMap(all)}
        func require(_ ok:Bool,_ message:String)throws{if !ok{throw StudyError.message(message)}}
        try await Task.sleep(nanoseconds:1_000_000_000)
        let views=all(host.view)
        let pdf=views.compactMap{$0 as? PDFView}.first!,tabs=views.compactMap{$0 as? UISegmentedControl}.first!
        let web=views.compactMap{$0 as? WKWebView}.first{$0.accessibilityIdentifier=="study-tutor"}!,canvas=all(board.view).compactMap{$0 as? PKCanvasView}.first!
        let ask=views.compactMap{$0 as? UIButton}.first{$0.accessibilityLabel=="Open tutor"}!
        func js(_ code:String) async throws->Any? {try await web.callAsyncJavaScript(code,arguments:[:],in:nil,contentWorld:.page)}
        func until(_ expression:String) async throws {
            for _ in 0..<100 {if (try? await js("return Boolean("+expression+")")) as? Bool==true{return};try await Task.sleep(nanoseconds:50_000_000)}
            throw StudyError.message("Timed out waiting for "+expression)
        }
        try await until("document.getElementById('problem')?.textContent")
        pdf.go(to:pdf.document!.page(at:1)!)
        let destination=pdf.currentDestination!,zoom=canvas.zoomScale,offset=canvas.contentOffset
        func ink(_ x:Double)->PortableStroke{
            PortableStroke(id:"ink-"+String(x),tool:"pen",color:"#263348",width:4,points:[[x,40,1],[x,85,1]])
        }
        let codec=InkCodec(),geometry=BoardGeometry(bounds:packet.content.bounds)
        canvas.drawing=codec.drawing([ink(40),ink(60)],geometry:geometry)
        ask.sendActions(for:.touchUpInside)
        _ = try await js("document.getElementById('attach').click()")
        for _ in 0..<50 {if all(board.view).contains(where:{$0 is CircleOverlay}){break};try await Task.sleep(nanoseconds:20_000_000)}
        guard let circle=all(board.view).compactMap({$0 as? CircleOverlay}).first else{throw StudyError.message("No selection surface")}
        let rect=CGRect(x:(geometry.originX+20)*zoom-offset.x,y:(geometry.originY+20)*zoom-offset.y,width:75*zoom,height:90*zoom)
        circle.finished?(rect)
        try require(!all(board.view).contains(where:{$0 is CircleOverlay}),"Circle still intercepts contacts")
        try await until("!document.getElementById('preview').hidden")
        let frozen=try await js("return document.getElementById('crop').src") as! String
        _=try await js("const d=document.getElementById('draft');d.value='Why subtract 3?';d.dispatchEvent(new Event('input'));document.getElementById('ask').click()")
        try await until("document.getElementById('ask').disabled")
        canvas.drawing=codec.drawing([ink(40),ink(60),ink(80)],geometry:geometry)
        tabs.selectedSegmentIndex=1;tabs.sendActions(for:.valueChanged)
        _=try await js("const d=document.getElementById('draft');d.value='Next unfinished question';d.dispatchEvent(new Event('input'))")
        try await until("document.getElementById('history').textContent.includes('What did you subtract')")
        tabs.selectedSegmentIndex=0;tabs.sendActions(for:.valueChanged)
        let panel=web.superview!,before=panel.frame
        for (selector,delta) in [("movePanel:",CGPoint(x:-45,y:-32)),("resizePanel:",CGPoint(x:-24,y:-18))]{
            let pan=TestPan();_ = host.perform(NSSelectorFromString(selector),with:pan)
            pan.phase = .changed;pan.delta=delta;_ = host.perform(NSSelectorFromString(selector),with:pan)
        }
        try require(before.origin != panel.frame.origin && before.size != panel.frame.size,"Tutor gesture handlers did not move and resize the panel")
        try require(canvas.zoomScale==zoom && canvas.contentOffset==offset,"Writing coordinates changed")
        try require(canvas.drawing.strokes.count==3,"A queued reply replaced ink")
        try require(try await js("return document.getElementById('crop').src") as? String==frozen,"Attachment mutated")
        try require(try await js("return document.getElementById('draft').value") as? String=="Next unfinished question","Unfinished input lost")
        try require(pdf.currentDestination?.page===destination.page && abs((pdf.currentDestination?.point.y ?? 0)-destination.point.y)<1,"Reference position changed")
        tabs.selectedSegmentIndex=2;tabs.sendActions(for:.valueChanged)
        let demo=views.compactMap{$0 as? WKWebView}.first{$0 !== web}!
        func demoJS(_ code:String) async throws -> Any? {
            try await demo.callAsyncJavaScript(code,arguments:[:],in:nil,contentWorld:.page)
        }
        for _ in 0..<120 {
            if (try? await demoJS("return document.getElementById('title')?.textContent")) as? String == "Find the closest point" { break }
            try await Task.sleep(nanoseconds:50_000_000)
        }
        try require(try await demoJS("return film.hidden && byId('answer').hidden && byId('still').naturalWidth > 0") as? Bool == true,"Demo poster or prediction gate failed")
        _=try await demoJS("await advance(1); film.load()")
        for _ in 0..<100 {
            if (try? await demoJS("return film.videoWidth")) as? Int == 1920 { break }
            try await Task.sleep(nanoseconds:50_000_000)
        }
        try require(try await demoJS("return film.videoWidth === 1920 && Math.abs(film.duration - 23) < .1") as? Bool == true,"Bundled H.264 could not be decoded")
        _=try await demoJS("await advance(2); await advance(3)")
        try require(try await demoJS("return !byId('answer').hidden") as? Bool == true,"Follow-up answer stayed hidden")
        tabs.selectedSegmentIndex=0;tabs.sendActions(for:.valueChanged)
        try require(canvas.drawing.strokes.count == 3 && canvas.zoomScale == zoom,"Switching out of Demos changed Pencil ink")
        let file=directory.appendingPathComponent("source.txt")
        try Data("Synthetic reference for export.".utf8).write(to:file)
        host.documentPicker(UIDocumentPickerViewController(forOpeningContentTypes:[.plainText]),didPickDocumentsAt:[file])
        try require(pdf.document?.string?.contains("Synthetic reference")==true,"Imported text was not rendered")
        _=try await js("await window.studyEvent('topic','Linear equations');")
        let book=LocalBook(id:UUID().uuidString,title:"Synthetic export")
        let root=directory.appendingPathComponent("export-source")
        let folder=root.appendingPathComponent("Study").appendingPathComponent(book.digest)
        try FileManager.default.createDirectory(at:folder.deletingLastPathComponent(),withIntermediateDirectories:true)
        try FileManager.default.copyItem(at:directory.appendingPathComponent("study"),to:folder)
        let store=try DraftStore(directory:root.appendingPathComponent("Drafts"))
        var localPacket=packet;localPacket.key=book.id
        try store.save(NativeDraft(packet:localPacket,drawing:canvas.drawing.dataRepresentation(),geometry:BoardGeometryRecord(geometry),fingerprint:packet.fingerprint,pending:false,originals:[:]))
        let output=try LocalLibrary.export(books:[book],root:root)
        defer{try? FileManager.default.removeItem(at:output.deletingLastPathComponent())}
        let graph=try JSONDecoder().decode(HistoryGraph.self,from:Data(contentsOf:output.appendingPathComponent("learning-graph.json")))
        try require(graph.nodes.contains{$0.label=="Linear equations"} && graph.edges.contains{$0.kind=="studiesTopic"},"Missing exported graph topic")
        let exported=output.appendingPathComponent(book.id)
        let progressFile=exported.appendingPathComponent("study/demo-progress.json")
        let progress=try JSONDecoder().decode([String:Int].self,from:Data(contentsOf:progressFile))
        try require(progress["closest-point.v1"] == 3,"Export lost this page's demo progress")
        print("Native demo passed: poster, prediction, 23-second H.264, transfer, ink and exported page progress.")

        try require(UIImage(contentsOfFile:exported.appendingPathComponent("handwriting.png").path) != nil,"Missing handwriting preview")
        let recovered=try JSONDecoder().decode(NativeDraft.self,from:Data(contentsOf:exported.appendingPathComponent("ink.json")))
        try require(try PKDrawing(data:recovered.drawing).strokes.count==3,"Export lost editable ink")
        try require(try Data(contentsOf:exported.appendingPathComponent("study/References/source.txt"))==Data(contentsOf:file),"Reference export changed original")
        print("Native local export passed: imported text rendered; original bytes, three editable strokes, PNG and learning graph topic recovered.")
        host.shutdown()
    }
}

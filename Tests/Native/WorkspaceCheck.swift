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
// The window server can size a Catalyst window independently of the iPad viewport.
// Embed the real controllers in fixed point sizes for repeatable layout comparisons.
@MainActor private func qaViewport(_ child: UIViewController) -> UIViewController {
    guard let profile = ProcessInfo.processInfo.environment["NOESIS_QA_LAYOUT"] else { return child }
    let wrapper = UIViewController()
    wrapper.loadViewIfNeeded()
    wrapper.addChild(child)
    let size: CGSize
    switch profile {
    case "portrait": size = CGSize(width: 768, height: 1024)
    case "narrow": size = CGSize(width: 375, height: 768)
    default: size = CGSize(width: 1024, height: 768)
    }
    wrapper.setOverrideTraitCollection(UITraitCollection(preferredContentSizeCategory: profile == "large-type" ? .accessibilityExtraLarge : .large), forChild: child)
    child.view.frame = CGRect(origin: .zero, size: size)
    wrapper.view.addSubview(child.view)
    child.view.autoresizingMask = []
    child.didMove(toParent: wrapper)
    return wrapper
}
private struct WorkspaceCheckHost:UIViewControllerRepresentable {
    func updateUIViewController(_ uiViewController:UIViewController,context:Context){}
    func makeUIViewController(context:Context)->UIViewController {
        let id=String(repeating:"d",count:64),key=id+"/l/"+UUID().uuidString
        let packet=PagePacket(version:1,session:UUID().uuidString,fingerprint:String(repeating:"1",count:64),
            key:key,title:"Study notebook",page:3,content:PageContent(notes:"PRIVATE-NOTE-73A1",strokes:[],bounds:BoardRect(x:0,y:0,width:800,height:1080)),
            source:SourceSize(width:800,height:1080),image:"data:image/png;base64,",remotePage:7)
        do {
            let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let board=try PencilBoardController(packet:packet,commit:nil,localPaper:true,draftDirectory:directory.appendingPathComponent("drafts"),close:{})
            let study=directory.appendingPathComponent("study")
            try FileManager.default.createDirectory(at:study,withIntermediateDirectories:true)
            guard StudyWorkspace.examplePDF()?.write(to:study.appendingPathComponent("reference.pdf")) == true else {
                throw StudyError.message("Missing sample reference fixture")
            }
            let host=try StudyWorkspace(board:board,packet:packet,studyDirectory:study,voice:StudyVoice(renderToBuffer:true),send:{body,_ in
                try await Task.sleep(nanoseconds:1_300_000_000)
                let c=body["context"] as! [String:Any]
                precondition(c["page"] as? Int==7 && c["pageImage"] as? String=="")
                return ["model":"synthetic","source":["page":7,"documentId":id,"contentHash":c["contentHash"]!],
                        "result":["title":"Probe","body":"What did you subtract from each side?","questions":[]]]
            })
            Task{@MainActor in
                do {try await Self.run(host,board,packet,directory);try FileManager.default.removeItem(at:directory);print("Native workspace passed: reference page 2, notebook page 3 (remote 7), two-stroke crop, three strokes after pending reply, PDF destination, draft, and zoom preserved across Learn and tutor resize.");exit(0)}
                catch{print("Native workspace failed: "+error.localizedDescription);exit(1)}
            }
            return qaViewport(host)
        }catch{fatalError(error.localizedDescription)}
    }
    @MainActor static func run(_ host:StudyWorkspace,_ board:PencilBoardController,_ packet:PagePacket,_ directory:URL) async throws {
        let captures = ProcessInfo.processInfo.environment["NOESIS_QA_SCREENSHOTS"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        func capture(_ name: String, _ view: UIView) throws {
            guard let captures else { return }
            try FileManager.default.createDirectory(at: captures, withIntermediateDirectories: true)
            view.layoutIfNeeded()
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { _ in
                view.drawHierarchy(in: view.bounds, afterScreenUpdates: true)
            }
            guard let png = image.pngData() else { throw StudyError.message("Missing screenshot: " + name) }
            try png.write(to: captures.appendingPathComponent(name + ".png"))
        }
        func captureScreen<Content:View>(_ name: String, _ content: Content) async throws {
            guard captures != nil, let scene = host.view.window?.windowScene else { return }
            let preview = UIHostingController(rootView:content)
            let window = UIWindow(windowScene: scene)
            window.frame = host.view.window!.frame
            window.rootViewController = qaViewport(preview)
            window.isHidden = false
            defer { window.isHidden = true }
            try await Task.sleep(nanoseconds: 250_000_000)
            try capture(name, preview.view)
        }
        func captureHome(_ name:String, _ overview:LibraryOverview) async throws {
            try await captureScreen(name,NoesisHome(previewBooks:overview.lastBook.map{[$0]} ?? [],previewOverview:overview))
        }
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
        _=try await js("await window.studyEvent('problem', 'Solve 2x + 3 = 11.');")
        try await until("document.getElementById('problem').textContent.includes('2x')")
        let exampleReference=pdf.document!
        let readingPage=exampleReference.page(at:1)!
        // Anchor inside the actual page rather than the empty margin around a fit-to-window spread.
        pdf.autoScales=false
        pdf.scaleFactor=1.6
        pdf.go(to:PDFDestination(page:readingPage,at:CGPoint(x:20,y:535)))
        try require(pdf.visiblePages.contains(readingPage),"Selected reading page is not visible")
        let readingAnchor=CGPoint(x:12,y:12)
        let readingPoint=pdf.convert(readingAnchor,to:readingPage)
        let zoom=canvas.zoomScale,offset=canvas.contentOffset
        func ink(_ x:Double)->PortableStroke{
            let points: [[Double]]
            switch x {
            case 40: points=[[32,49,1],[39,42,1],[47,43,1],[50,49,1],[49,55,1],[31,78,1],[51,78,1]]
            case 60: points=[[58,61,1],[76,80,1],[68,71,1],[76,60,1],[58,80,1]]
            default: points=[[85,66,1],[96,66,1]]
            }
            return PortableStroke(id:"ink-"+String(x),tool:"pen",color:"#263348",width:3,points:points)
        }
        let codec=InkCodec(),geometry=board.testGeometry
        canvas.drawing=codec.drawing([ink(40),ink(60)],geometry:geometry)
        try await captureHome("01-first-launch", LibraryOverview())
        try capture("02-writing",host.view)
        let shared = board.pagePDF()
        if let captures { try shared.write(to:captures.appendingPathComponent("shared-page.pdf")) }
        guard let pagePDF = PDFDocument(data: shared), pagePDF.pageCount == 1, let page = pagePDF.page(at: 0) else {
            throw StudyError.message("Sharing did not produce exactly one readable page")
        }
        try require(page.annotations.isEmpty && !(pagePDF.string ?? "").contains("PRIVATE-NOTE"), "Private material in shared PDF")
        let raster = page.thumbnail(of: CGSize(width:400,height:540), for: .mediaBox)
        try require(StudyCaptureCheck.hasInk(raster), "Shared page lost the visible ink")
        var returning = LibraryOverview()
        returning.lastBook = LocalBook(id:UUID().uuidString,title:"Linear equations")
        returning.lastProblem = "Why subtract 3?"
        returning.thumbnail = canvas.drawing.image(from:canvas.drawing.bounds.insetBy(dx:-8,dy:-8),scale:2)
        try await captureHome("05-returning",returning)
        ask.sendActions(for:.touchUpInside)
        _ = try await js("document.getElementById('attach').click()")
        for _ in 0..<50 {if all(board.view).contains(where:{$0 is CircleOverlay}){break};try await Task.sleep(nanoseconds:20_000_000)}
        guard let circle=all(board.view).compactMap({$0 as? CircleOverlay}).first else{throw StudyError.message("No selection surface")}
        let rect=CGRect(x:(geometry.originX+20)*zoom-offset.x,y:(geometry.originY+20)*zoom-offset.y,width:75*zoom,height:90*zoom)
        circle.finished?(rect)
        try require(!all(board.view).contains(where:{$0 is CircleOverlay}),"Circle still intercepts contacts")
        try await until("!document.getElementById('preview').hidden")
        _=try await js("""
        const speech=document.getElementById('speakReplies');
        if(!speech.checked)speech.click();
        const select=document.getElementById('speechVoice');
        select.value='gentle';select.dispatchEvent(new Event('change'));
        const original=window.studyEvent;
        window.studyEvent=(kind,value)=>{if(kind==='speechEnded')window.finishedSpeech=value;return original(kind,value)};
        """)
        try capture("03-selected-step",host.view)
        let frozen=try await js("return document.getElementById('crop').src") as! String
        _=try await js("const d=document.getElementById('draft');d.value='Why subtract 3?';d.dispatchEvent(new Event('input'));document.getElementById('ask').click()")
        try await until("document.getElementById('status').textContent.includes('Working')")
        canvas.drawing=codec.drawing([ink(40),ink(60),ink(80)],geometry:geometry)
        try capture("04-answer-in-progress",host.view)
        tabs.selectedSegmentIndex=1;tabs.sendActions(for:.valueChanged)
        _=try await js("const d=document.getElementById('draft');d.value='Next unfinished question';d.dispatchEvent(new Event('input'))")
        try await until("document.getElementById('history').textContent.includes('What did you subtract')")
        try await until("typeof window.finishedSpeech==='string'")
        try await until("document.getElementById('listen').textContent==='Listen'")
        tabs.selectedSegmentIndex=0;tabs.sendActions(for:.valueChanged)
        let panel=web.superview!
        let placement=all(panel).compactMap{$0 as? UIButton}.first{$0.accessibilityIdentifier == "tutor-placement"}!
        try require(placement.currentTitle == "Float","Tutor should open docked by default")
        let paperFrame=board.view.convert(board.view.bounds,to:host.view)
        try require(!paperFrame.intersects(panel.frame),"Dock covers writable paper")
        placement.sendActions(for:.touchUpInside)
        try require(placement.currentTitle == "Dock","Floating tutor unavailable")
        let before=panel.frame
        for (selector,delta) in [("movePanel:",CGPoint(x:-45,y:-32)),("resizePanel:",CGPoint(x:-24,y:-18))]{
            let pan=TestPan();_ = host.perform(NSSelectorFromString(selector),with:pan)
            pan.phase = .changed;pan.delta=delta;_ = host.perform(NSSelectorFromString(selector),with:pan)
        }
        try require(before.origin != panel.frame.origin && before.size != panel.frame.size,"Tutor gesture handlers did not move and resize the panel")
        placement.sendActions(for:.touchUpInside)
        try require(placement.currentTitle == "Float" && web.superview === panel,"Dock switch recreated tutor")
        // Reopening during the fade must cancel the pending hide and keep the current draft.
        ask.sendActions(for:.touchUpInside)
        ask.sendActions(for:.touchUpInside)
        try await Task.sleep(nanoseconds:300_000_000)
        try require(!panel.isHidden && panel.isUserInteractionEnabled && panel.alpha == 1,
                    "A stale dismissal hid the reopened tutor")
        try require(canvas.zoomScale==zoom && canvas.contentOffset==offset,"Writing coordinates changed")
        try require(canvas.drawing.strokes.count==3,"A queued reply replaced ink")
        try require(try await js("return document.getElementById('crop').src") as? String==frozen,"Attachment mutated")
        try require(try await js("return document.getElementById('draft').value") as? String=="Next unfinished question","Unfinished input lost")
        let preserved=pdf.convert(readingPoint,from:readingPage)
        try require(pdf.visiblePages.contains(readingPage) && abs(preserved.y-readingAnchor.y)<2,
                    "Reference position changed: expected \(readingAnchor), got \(preserved)")

        let originalDemoPreference = StudyWorkspace.OptionalTool.demos.enabled
        defer { host.setTool(.demos, enabled: originalDemoPreference) }
        host.setTool(.demos, enabled: false)
        try require(tabs.numberOfSegments == 2, "Disabled Demos occupies a tab")
        host.setTool(.demos, enabled: true)
        try require(tabs.numberOfSegments == 2 && !pdf.isHidden, "Animation shortcut displaced the reference")
        try await until("!document.getElementById('demo').hidden")
        _=try await js("document.getElementById('demo').click()")
        let demo=views.compactMap{$0 as? WKWebView}.first{$0.accessibilityIdentifier=="study-demos"}!
        let resize=views.compactMap{$0 as? UIButton}.first{$0.accessibilityIdentifier=="animation-size"}!
        let dismiss=views.compactMap{$0 as? UIButton}.first{$0.accessibilityLabel=="Hide animation"}!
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
        _=try await demoJS("frames=false; display(); window.qaFilm=film; film.pause(); film.currentTime=4; window.scrollTo(0,0)")
        try await Task.sleep(nanoseconds:250_000_000)
        func capturePlayer(_ name:String) async throws {
            guard let captures else {return}
            try capture(name,host.view)
            guard let box=try await demoJS("const b=film.getBoundingClientRect(); return [b.x,b.y,b.width,b.height]") as? [Double], box.count==4 else {throw StudyError.message("Missing film bounds")}
            let filmRect=demo.convert(CGRect(x:box[0],y:box[1],width:box[2],height:box[3]),to:host.view)
            func rect(_ r:CGRect)->[CGFloat] {[r.minX,r.minY,r.width,r.height]}
            let bounds=["film":rect(filmRect),"stage":rect(host.view.bounds),
                        "player":rect(demo.convert(demo.bounds,to:host.view)),
                        "hide":rect(dismiss.convert(dismiss.bounds,to:host.view)),
                        "expand":rect(resize.convert(resize.bounds,to:host.view))]
            try JSONEncoder().encode(bounds).write(to:captures.appendingPathComponent(name+".json"))
        }
        let dockFrame=panel.frame
        try require(!demo.isHidden && demo.superview === panel && !paperFrame.intersects(dockFrame),"Animation should open inside the dock")
        try await until("document.getElementById('demo').hidden")
        try await capturePlayer("06-agent-animation")
        resize.sendActions(for:.touchUpInside)
        try require(panel.frame.contains(dockFrame) && web.isHidden && panel.accessibilityViewIsModal,"Expand did not focus the animation")
        try await Task.sleep(nanoseconds:250_000_000)
        try await capturePlayer("07-expanded-animation")
        resize.sendActions(for:.touchUpInside)
        try require(panel.frame == dockFrame && !panel.accessibilityViewIsModal && !pdf.isHidden,"Collapse displaced the workspace")
        try require(try await demoJS("return film === window.qaFilm && Math.abs(film.currentTime-4)<0.3") as? Bool == true,"Resizing reset playback")
        try require(pdf.visiblePages.contains(readingPage) && abs(pdf.convert(readingPoint,from:readingPage).y-readingAnchor.y)<2,"Resizing moved the reading position")
        _=try await demoJS("await advance(2); await advance(3)")
        try require(try await demoJS("return !byId('answer').hidden") as? Bool == true,"Follow-up answer stayed hidden")
        dismiss.sendActions(for:.touchUpInside)
        host.setTool(.demos, enabled: false)
        try require(tabs.selectedSegmentIndex == 0 && !pdf.isHidden && demo.isHidden, "Hiding Demos must return to the reference")
        try require(try await js("return document.getElementById('draft').value") as? String == "Next unfinished question","Toggling Demos lost the tutor draft")
        try require(canvas.drawing.strokes.count == 3 && canvas.zoomScale == zoom,"Switching out of Demos changed Pencil ink")
        try await until("p().events.some(e=>e.kind==='visualHelp' && e.assistance==='assisted')")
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
        if captures != nil {
            // Presentation fixtures use the same notebook, PDF renderer, PencilKit and
            // lesson as the beta. The test transport remains synthetic.
            _=try await js("await window.studyEvent('geometrySample',true)")
            try await until("p().sampleID==='closest-point.v1' && !document.getElementById('demo').hidden")
            let exampleID=try await js("return p().id") as? String
            _=try await js("await window.studyEvent('geometrySample',true)")
            try require(try await js("return p().id") as? String == exampleID, "Opening the practice example duplicated the problem")
            // An imported single-page copy demonstrates the same handout path a tester uses.
            let handout=PDFDocument()
            handout.insert(exampleReference.page(at:2)!.copy() as! PDFPage,at:0)
            let handoutURL=directory.appendingPathComponent("Projection practice.pdf")
            try require(handout.write(to:handoutURL),"Could not write presentation handout")
            host.documentPicker(UIDocumentPickerViewController(forOpeningContentTypes:[.pdf]),didPickDocumentsAt:[handoutURL])
            let projectionPage=pdf.document!.page(at:0)!
            pdf.autoScales=false
            pdf.scaleFactor=max(0.1,(pdf.bounds.width-12)/projectionPage.bounds(for:.mediaBox).width)
            pdf.go(to:PDFDestination(page:projectionPage,at:CGPoint(x:0,y:620)))
            let paths: [[[Double]]] = [
                [[44,310],[88,309],[182,308],[285,308],[387,307],[453,307],[441,301]],
                [[453,307],[441,314]], [[83,353],[83,286],[84,221],[83,141],[84,76],[77,89]],
                [[84,76],[90,90]], [[80,142],[89,142]], [[305,304],[305,313]],
                [[301,142],[306,137],[311,142],[306,147],[301,142]],
                [[319,144],[320,121],[330,120],[336,124],[334,131],[322,134]],
                [[56,130],[48,143],[61,143]], [[59,132],[58,152]],
                [[297,329],[308,327],[312,332],[303,338],[312,340],[312,346],[300,348]],
                [[305,154],[305,172]], [[305,186],[305,206]], [[305,219],[305,239]],
                [[305,253],[305,273]], [[305,282],[305,300]], [[294,307],[294,296],[305,296]]
            ]
            let strokes=paths.enumerated().map { i, path in
                PortableStroke(id:"projection-" + String(i),tool:"pen",
                               color:i >= 10 ? "#657493" : "#22385E",width:i >= 10 ? 2.4 : 3.2,
                               points:path.map{[$0[0],$0[1],1]})
            }
            canvas.drawing=codec.drawing(strokes,geometry:board.testGeometry)
            let pageScale=min(1.5, max(0.25, (canvas.bounds.width-24)/480))
            canvas.setZoomScale(pageScale,animated:false)
            canvas.setContentOffset(CGPoint(x:board.testGeometry.originX*pageScale-8,y:board.testGeometry.originY*pageScale-15),animated:false)
            _=try await js("const d=document.getElementById('draft');d.value='Why is the perpendicular distance shortest?';d.dispatchEvent(new Event('input'))")
            try await Task.sleep(nanoseconds:250_000_000)
            try capture("08-projection-workspace",host.view)
            _=try await js("document.getElementById('demo').click()")
            try await until("document.getElementById('demo').hidden")
            _=try await demoJS("frames=true; display(); window.scrollTo(0,0)")
            try await Task.sleep(nanoseconds:250_000_000)
            try capture("09-projection-preview",host.view)
            _=try await demoJS("frames=false;display();film.pause();film.currentTime=4;window.scrollTo(0,0)")
            try await Task.sleep(nanoseconds:300_000_000)
            try await capturePlayer("10-projection-animation")
            resize.sendActions(for:.touchUpInside)
            try await Task.sleep(nanoseconds:250_000_000)
            try await capturePlayer("11-projection-expanded")
            resize.sendActions(for:.touchUpInside)
            dismiss.sendActions(for:.touchUpInside)
            let data=try await js("return JSON.stringify(S.learningGraph(state))") as! String
            let evidence=try JSONDecoder().decode(HistoryGraph.self,from:Data(data.utf8))
            guard let node=evidence.nodes.first(where:{$0.id==exampleID}) else{throw StudyError.message("Missing presentation problem")}
            try await captureScreen("12-learning-evidence",NavigationStack{GraphNodeView(graph:evidence,node:node).navigationBarTitleDisplayMode(.inline)})
            try await captureScreen("13-empty-history",NavigationStack{HistoryView(books:[]).navigationBarTitleDisplayMode(.inline)})
        }
        let emptyFolder=directory.appendingPathComponent("empty")
        let emptyBoard=try PencilBoardController(packet:packet,commit:nil,localPaper:true,draftDirectory:emptyFolder.appendingPathComponent("drafts"),close:{})
        let blank=try StudyWorkspace(board:emptyBoard,packet:packet,studyDirectory:emptyFolder.appendingPathComponent("study"))
        blank.loadViewIfNeeded()
        let children=all(blank.view)
        let placeholder=children.compactMap{$0 as? UILabel}.first{$0.text=="Open a handout to read beside your notes."}
        try require(placeholder?.isHidden==false,"Blank notebook lost the import prompt")
        try require(children.compactMap{$0 as? PDFView}.first?.document == nil,"Blank notebook includes an unrelated handout")
        blank.documentPicker(UIDocumentPickerViewController(forOpeningContentTypes:[.plainText]),didPickDocumentsAt:[file])
        try require(placeholder?.isHidden==true,"Placeholder covers an imported reference")
        blank.shutdown()
        if captures?.lastPathComponent == "landscape", let scene=host.view.window?.windowScene {
            var samplePacket=packet
            samplePacket.key=LocalBook.pad.id
            samplePacket.title=LocalBook.pad.title
            let sampleFolder=directory.appendingPathComponent("fresh-sample")
            let sampleBoard=try PencilBoardController(packet:samplePacket,commit:nil,localPaper:true,draftDirectory:sampleFolder.appendingPathComponent("ink"),close:{})
            let sampleHost=try StudyWorkspace(board:sampleBoard,packet:samplePacket,studyDirectory:sampleFolder.appendingPathComponent("study"))
            let sampleWindow=UIWindow(windowScene:scene)
            sampleWindow.frame=host.view.window!.frame
            sampleWindow.rootViewController=qaViewport(sampleHost)
            sampleWindow.isHidden=false
            defer {sampleHost.shutdown();sampleWindow.isHidden=true}
            let sampleViews=all(sampleHost.view)
            let sampleWeb=sampleViews.compactMap{$0 as? WKWebView}.first{$0.accessibilityIdentifier=="study-tutor"}!
            let sampleAsk=sampleViews.compactMap{$0 as? UIButton}.first{$0.accessibilityLabel=="Open tutor"}!
            sampleAsk.sendActions(for:.touchUpInside)
            var ready=false
            for _ in 0..<100 {
                ready=(try? await sampleWeb.callAsyncJavaScript(
                    "return p().sampleID==='closest-point.v1' && !$('connectionNote').hidden && !$('demo').hidden && p().events.length===0",
                    arguments:[:],in:nil,contentWorld:.page)) as? Bool == true
                if ready {break}
                try await Task.sleep(nanoseconds:50_000_000)
            }
            try require(ready,"First sample did not open its matching offline projection lesson")
            let samplePDF=sampleViews.compactMap{$0 as? PDFView}.first!
            try require(samplePDF.visiblePages.contains(samplePDF.document!.page(at:2)!),"First sample reference and tutor problem differ")
            print("First-run sample passed: matching PDF, quiet offline tutor, optional animation and no assistance before use.")
        }
        host.shutdown()
    }
}

private enum StudyCaptureCheck {
    static func hasInk(_ image: UIImage) -> Bool {
        guard let source = image.cgImage else { return false }
        let width = source.width, height = source.height
        var pixels = [UInt8](repeating: 255, count: width * height)
        return pixels.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
            return bytes.filter { $0 < 128 }.count >= 6
        }
    }
}

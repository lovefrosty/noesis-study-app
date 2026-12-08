import UIKit
import PencilKit
import PDFKit

@MainActor final class PencilBoardController: UIViewController, PKCanvasViewDelegate {
    var flushStudyBeforeClose:(() async throws -> Void)?
    private let packet: PagePacket, commit: ((NativeCommit) async throws -> String)?, localPaper: Bool, close: () -> Void
    private let canvas=TraceCanvas(), background=UIView(), pageImage=UIImageView(), status=UILabel()
    private let picker=PKToolPicker(toolItems:[PKToolPickerInkingItem(type:.pen,color:UIColor(hex:"#263348"),width:2.5),PKToolPickerInkingItem(type:.marker,color:.systemYellow,width:16),PKToolPickerEraserItem(type:.vector),PKToolPickerRulerItem()])
    private let codec=InkCodec(), store: DraftStore
    private var geometry: BoardGeometry, fingerprint: String, sequence=0, revision=0, checkpointRevision=0, savedRevision=0
    private(set) var lastEdit: Date?
    private(set) var toolStarts=0, toolEnds=0, recoveredStrokes=0, renders=0
    private var toolTimes:[Double]=[]
    private(set) var usingTool=false, restoring=false, saving=false, finishing=false, initialLayout=false, toolsVisible=true
    private var scheduled: DispatchWorkItem?, recovered: NativeDraft?
    var inkRevision: Int { revision }
    var strokeCount: Int { canvas.drawing.strokes.count }
    private var recoveryIssue:String?
    #if NOESIS_UI_QA
    var testGeometry: BoardGeometry { geometry }
    #endif
    var hasConflict: Bool { recoveryIssue != nil || (recovered?.pending == true && recovered?.fingerprint != packet.fingerprint) }
    private var didOpen=false
    private var circleOverlay: CircleOverlay?
    private let doneButton=UIBarButtonItem(title:"Done",style:.done,target:nil,action:nil)
    init(packet: PagePacket,commit: ((NativeCommit) async throws -> String)?,localPaper: Bool=false,draftDirectory: URL?=nil,close: @escaping ()->Void) throws {
        self.packet=packet;self.commit=commit;self.localPaper=localPaper;self.close=close;geometry=BoardGeometry(bounds:packet.content.bounds);fingerprint=packet.fingerprint;store=try DraftStore(directory:draftDirectory)
        super.init(nibName:nil,bundle:nil)
        recovered=try store.load(packet.key)
    }
    required init?(coder: NSCoder) {fatalError("Use init(packet:commit:close:)")}
    override func viewDidLoad() {
        super.viewDidLoad();title=localPaper ? packet.title:"Page \(packet.page)";view.backgroundColor=StudyAppearance.snow
        navigationItem.leftBarButtonItem=UIBarButtonItem(image:UIImage(systemName:"pencil.tip.crop.circle"),style:.plain,target:self,action:#selector(toggleTools))
        navigationItem.leftBarButtonItem?.accessibilityLabel="Pen tools"
        doneButton.title = localPaper ? "Library" : "Save & close"
        doneButton.target=self;doneButton.action=#selector(done)
        let more=UIBarButtonItem(image:UIImage(systemName:"ellipsis.circle"), menu: UIMenu(children:[
            UIAction(title:"Share this page", image:UIImage(systemName:"square.and.arrow.up")){[weak self] _ in self?.previewPage()},
            UIAction(title:"Ink check counts"){[weak self] _ in self?.showCounts()},
            UIAction(title:"Fit page"){[weak self] _ in self?.fitPage()},
            UIAction(title:"Undo stroke"){[weak self] _ in self?.undoStroke()},
            UIAction(title:"Redo stroke"){[weak self] _ in self?.redoStroke()},
            UIAction(title:"Export recovery copy"){[weak self] _ in self?.exportDraft()}
        ]))
        navigationItem.rightBarButtonItems=[doneButton,more]
        background.isUserInteractionEnabled=false;background.clipsToBounds=true;view.addSubview(background);background.addSubview(pageImage)
        pageImage.backgroundColor=StudyAppearance.paper
        pageImage.layer.borderWidth=0.5
        pageImage.layer.borderColor=StudyAppearance.silver.cgColor
        if let bytes=Data(base64Encoded:String(packet.image.dropFirst("data:image/png;base64,".count))) {pageImage.image=UIImage(data:bytes)}
        canvas.delegate=self;canvas.backgroundColor = .clear;canvas.isOpaque=false;canvas.drawingPolicy = .pencilOnly
        canvas.overrideUserInterfaceStyle = .light
        canvas.minimumZoomScale=0.03;canvas.maximumZoomScale=6;canvas.bounces=true;canvas.bouncesZoom=true;canvas.decelerationRate = .normal
        canvas.panGestureRecognizer.minimumNumberOfTouches=2
        canvas.panGestureRecognizer.allowedTouchTypes=[NSNumber(value:UITouch.TouchType.direct.rawValue)]
        canvas.pinchGestureRecognizer?.allowedTouchTypes=[NSNumber(value:UITouch.TouchType.direct.rawValue)]
        canvas.showsHorizontalScrollIndicator=false;canvas.showsVerticalScrollIndicator=false;canvas.contentInsetAdjustmentBehavior = .never
        view.addSubview(canvas);restoring=true
        canvas.drawing=codec.drawing(packet.content.strokes,geometry:geometry)
        if let draft=recovered,draft.fingerprint==packet.fingerprint {
            do {
                let restored=try PKDrawing(data:draft.drawing)
                geometry=draft.geometry.geometry;canvas.drawing=restored
                codec.originals=draft.originals;recoveredStrokes=restored.strokes.count
                if draft.pending {revision=1;checkpointRevision=1}
            } catch {
                recoveryIssue="The native drawing could not be decoded. Export its recovery copy before returning to the library."
            }
        }
        canvas.contentSize=CGSize(width:geometry.width,height:geometry.height);restoring=false
        picker.showsDrawingPolicyControls=false
        picker.colorUserInterfaceStyle = .light
        if localPaper {picker.stateAutosaveName=nil}
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = StudyAppearance.deep
        appearance.shadowColor = StudyAppearance.raised
        appearance.titleTextAttributes = [.foregroundColor: StudyAppearance.snow]
        navigationItem.standardAppearance = appearance
        navigationItem.scrollEdgeAppearance = appearance
        navigationItem.compactAppearance = appearance
        navigationController?.navigationBar.tintColor = StudyAppearance.silver
        navigationController?.navigationBar.overrideUserInterfaceStyle = .dark
        picker.addObserver(canvas)
        status.font = .preferredFont(forTextStyle:.caption1);status.textColor = .secondaryLabel;status.textAlignment = .center
        status.backgroundColor = .secondarySystemBackground;status.layer.cornerRadius=10;status.clipsToBounds=true;view.addSubview(status)
        status.isHidden=localPaper || revision==0
        status.text=revision>0 ? "Recovered on this iPad":nil
        NotificationCenter.default.addObserver(self,selector:#selector(backgrounded),name:UIApplication.didEnterBackgroundNotification,object:nil)
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated);guard !didOpen else{return};didOpen=true;canvas.becomeFirstResponder();picker.setVisible(toolsVisible,forFirstResponder:canvas)
        if let old=recovered,hasConflict {
            // Never replace a newer cloud page with an older native draft.
            canvas.isUserInteractionEnabled=false;doneButton.isEnabled=false
            let alert=UIAlertController(title:"A recovery copy needs review",message:recoveryIssue ?? "This page changed since the native copy was saved. Export that copy before returning to the library.",preferredStyle:.alert)
            alert.addAction(UIAlertAction(title:"Export recovery copy",style:.default){[weak self] _ in self?.shareOldDraft(old)})
            alert.addAction(UIAlertAction(title:"Return to library",style:.cancel){[weak self] _ in self?.close()})
            present(alert,animated:true)
        }else if revision>0 {scheduleSave()}
        else if !localPaper {Task{do{_ = try await store.saveAsync(draft(pending:false))}catch{showError(error.localizedDescription)}}}
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let frame=view.bounds.inset(by:view.safeAreaInsets);background.frame=frame;canvas.frame=frame
        status.frame=CGRect(x:max(12,(view.bounds.width-310)/2),y:view.bounds.height-view.safeAreaInsets.bottom-42,width:min(310,view.bounds.width-24),height:30)
        if !initialLayout && frame.width>0 {initialLayout=true;fitPage()};placeBackground()
    }
    private func placeBackground() {
        let s=canvas.zoomScale,offset=canvas.contentOffset
        CATransaction.begin();CATransaction.setDisableActions(true)
        pageImage.frame=CGRect(x:CGFloat(geometry.originX)*s-offset.x,y:CGFloat(geometry.originY)*s-offset.y,width:CGFloat(packet.source.width)*s,height:CGFloat(packet.source.height)*s)
        CATransaction.commit()
    }
    func scrollViewDidScroll(_ scrollView: UIScrollView) {placeBackground();growBoardIfNeeded()}
    func scrollViewDidZoom(_ scrollView: UIScrollView) {placeBackground()}
    func scrollViewDidEndZooming(_ scrollView: UIScrollView,with view: UIView?,atScale scale: CGFloat) {growBoardIfNeeded()}
    private func growBoardIfNeeded() {
        guard initialLayout,!restoring,!usingTool,!finishing,!canvas.isZooming,!canvas.isTracking,!canvas.isDragging,!canvas.isDecelerating else {return}
        let s=Double(canvas.zoomScale),x=Double(canvas.contentOffset.x)/s,y=Double(canvas.contentOffset.y)/s
        let left=x<512 ? 2048.0:0,top=y<512 ? 2048.0:0
        let right=x+Double(canvas.bounds.width)/s>geometry.width-512 ? 2048.0:0,bottom=y+Double(canvas.bounds.height)/s>geometry.height-512 ? 2048.0:0
        guard left+top+right+bottom>0,geometry.width+left+right<2_000_000,geometry.height+top+bottom<2_000_000 else {return}
        restoring=true
        geometry.grow(left:left,top:top,right:right,bottom:bottom)
        if left+top>0 {canvas.drawing.transform(using:CGAffineTransform(translationX:left,y:top));canvas.undoManager?.removeAllActions()}
        canvas.contentSize=CGSize(width:geometry.width*Double(canvas.zoomScale),height:geometry.height*Double(canvas.zoomScale))
        canvas.contentOffset=CGPoint(x:(x+left)*s,y:(y+top)*s);restoring=false;placeBackground()
    }
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {growBoardIfNeeded()}
    func scrollViewDidEndDragging(_ scrollView: UIScrollView,willDecelerate decelerate: Bool) {if !decelerate {growBoardIfNeeded()}}
    @objc private func fitPage() {
        let wasRestoring=restoring;restoring=true
        canvas.setZoomScale(min(2,max(0.03,(canvas.bounds.width-96)/CGFloat(packet.source.width))),animated:false)
        canvas.contentOffset=CGPoint(x:CGFloat(geometry.originX)*canvas.zoomScale-48,y:CGFloat(geometry.originY)*canvas.zoomScale-48)
        restoring=wasRestoring;placeBackground()
    }
    @objc private func toggleTools() {toolsVisible.toggle();picker.setVisible(toolsVisible,forFirstResponder:canvas)}
    @objc private func undoStroke() {canvas.undoManager?.undo()}
    @objc private func redoStroke() {canvas.undoManager?.redo()}
    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !restoring,!hasConflict else {return}
        revision += 1; lastEdit=Date();status.isHidden=localPaper
        if status.text != "Saving on iPad…" {status.text="Saving on iPad…"}
        if !usingTool {scheduleSave()}
    }
    func canvasViewDidFinishRendering(_ canvasView: PKCanvasView) {
        renders += 1
    }
    private func showCounts(){
        let timing=toolTimes.suffix(12).map{String(format:"%.0f",$0)}.joined(separator:", ")
        let text="Pencil touch starts delivered to the canvas: "+String(canvas.received)+"\nTool starts / ends: "+String(toolStarts)+" / "+String(toolEnds)+"\nDrawing strokes now: "+String(strokeCount)+"\nRender callbacks: "+String(renders)+"\nRecovered draft strokes: "+String(recoveredStrokes)+"\nRecent tool starts, ms uptime: "+timing
        let dialog=UIAlertController(title:"Ink check counts",message:text,preferredStyle:.alert)
        dialog.addAction(UIAlertAction(title:"Close",style:.default));present(dialog,animated:true)
    }
    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        toolTimes.append(ProcessInfo.processInfo.systemUptime*1000)
        if toolTimes.count>12 {toolTimes.removeFirst()}
        toolStarts += 1;usingTool=true;scheduled?.cancel()}
    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        toolEnds += 1;usingTool=false
        if finishing {scheduled?.cancel();Task {await save()}}
        else {scheduleSave()}
    }
    private func scheduleSave() {scheduled?.cancel();let work=DispatchWorkItem{[weak self] in Task{await self?.save()}};scheduled=work;DispatchQueue.main.asyncAfter(deadline:.now()+0.35,execute:work)}
    private func draft(pending: Bool) -> NativeDraft {NativeDraft(packet:packet,drawing:canvas.drawing.dataRepresentation(),geometry:BoardGeometryRecord(geometry),fingerprint:fingerprint,pending:!localPaper && (pending || (commit == nil && revision>0)),originals:codec.originals)}
    @objc private func backgrounded() {
        guard !hasConflict else {return}
        // An atomic local checkpoint is made before iPadOS suspends the app.
        do {_ = try store.save(draft(pending:revision != savedRevision))}catch{showError(error.localizedDescription)}
    }
    private func save() async {
        guard !saving,!usingTool,!hasConflict else {return}
        if finishing {
            canvas.isUserInteractionEnabled=false
            if revision==savedRevision {await finishClose();return}
        }else if revision==checkpointRevision {return}
        let closing=finishing
        saving=true;let target=revision,drawing=canvas.drawing,coordinates=geometry
        do {
            // Recovery data is durable before any request crosses into the web view.
            let snapshotPacket=packet, snapshotFingerprint=fingerprint, local=localPaper
            let originals=codec.originals
            var checkpoint=try await store.checkpoint {
                NativeDraft(packet:snapshotPacket,drawing:drawing.dataRepresentation(),geometry:BoardGeometryRecord(coordinates),
                            fingerprint:snapshotFingerprint,pending:!local,originals:originals)
            }
            checkpointRevision=target
            if commit == nil {savedRevision=target}
            // Keep portable ink conversion and library traffic out of the writing session.
            guard closing,let commit else {
                if revision==target {status.text="Saved on this iPad"}
                await continueSaving();return
            }
            let strokes=try codec.portable(drawing,geometry:coordinates)
            let bounds=packet.content.bounds.including(strokes.flatMap{$0.points})
            _ = try PageContent(notes:packet.content.notes,strokes:strokes,bounds:bounds).validated()
            fingerprint=try await commit(NativeCommit(session:packet.session,sequence:sequence+1,strokes:strokes,bounds:bounds))
            sequence += 1;savedRevision=target
            checkpoint.fingerprint=fingerprint;checkpoint.pending=false;checkpoint.originals=codec.originals
            _ = try await store.saveAsync(checkpoint)
            await continueSaving()
        }catch{saving=false;finishing=false;canvas.isUserInteractionEnabled=true;doneButton.isEnabled=true;status.text=localPaper ? "Could not save · tap Close to retry":"Recovery copy kept · tap Done to retry";showError(error.localizedDescription)}
    }
    private func finishClose() async {
        do {try await flushStudyBeforeClose?();close()}
        catch {
            finishing=false;canvas.isUserInteractionEnabled=true;doneButton.isEnabled=true
            showError("Your study history could not finish saving. "+error.localizedDescription)
        }
    }
    private func continueSaving() async {
        saving=false
        guard !usingTool else {return}
        if finishing {
            if revision==savedRevision {await finishClose()}else {await save()}
        }else if revision != checkpointRevision {scheduleSave()}
    }
    func beginCircle(completion: @escaping (Result<StudyCrop?, Error>)->Void) {
        guard !hasConflict, circleOverlay == nil else { completion(.failure(NotebookError.invalidPage)); return }
        let overlay=CircleOverlay(frame:canvas.frame)
        overlay.autoresizingMask=[.flexibleWidth,.flexibleHeight]
        circleOverlay=overlay
        view.addSubview(overlay)
        overlay.finished={ [weak self, weak overlay] rect in
            guard let self, let overlay else { return }
            overlay.removeFromSuperview()
            self.circleOverlay=nil
            guard let rect else { completion(.success(nil)); return }
            let scale=self.canvas.zoomScale, offset=self.canvas.contentOffset
            let region=CGRect(x:(rect.minX+offset.x)/scale-self.geometry.originX,
                              y:(rect.minY+offset.y)/scale-self.geometry.originY,
                              width:rect.width/scale,height:rect.height/scale)
            self.capture(region, completion:completion)
        }
    }
    func cancelCircle(){ circleOverlay?.finished?(nil) }
    func capture(_ world: CGRect, completion: @escaping (Result<StudyCrop?,Error>)->Void) {
        guard !hasConflict, world.width >= 4, world.height >= 4, world.width <= 900, world.height <= 600,
              world.width*world.height <= min(240000,packet.source.width*packet.source.height*0.45) else {
            completion(.failure(StudyError.message("Circle just the current step."))); return
        }
        let snapshot=canvas.drawing, rect=world.offsetBy(dx:geometry.originX,dy:geometry.originY), version=revision
        DispatchQueue.global(qos:.utility).async {
            let result=Result { try StudyCrop.render(snapshot, rect:rect, world:world, revision:version) }
            DispatchQueue.main.async { completion(result) }
        }
    }
    @objc private func done() {finishing=true;doneButton.isEnabled=false;scheduled?.cancel();Task{await save()}}
    func pagePDF() -> Data {
        let paper = CGRect(x: geometry.originX, y: geometry.originY, width: packet.source.width, height: packet.source.height)
        let drawing = canvas.drawing
        let area = drawing.strokes.isEmpty ? paper : paper.union(drawing.bounds).integral
        let scale = min(1, 1200 / max(area.width, area.height))
        let page = CGRect(origin: .zero, size: CGSize(width: area.width * scale, height: area.height * scale))
        return UIGraphicsPDFRenderer(bounds: page).pdfData { renderer in
            renderer.beginPage()
            UIColor.white.setFill()
            UIRectFill(page)
            let context = renderer.cgContext
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -area.minX, y: -area.minY)
            pageImage.image?.draw(in: paper)
            if !drawing.strokes.isEmpty {
                UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                    drawing.image(from: area, scale: 2 * scale).draw(in: area)
                }
            }
        }
    }
    private func previewPage() {
        let preview = PageSharePreview(data: pagePDF())
        present(UINavigationController(rootViewController: preview), animated: true)
    }
    @objc private func exportDraft() {
        do {let file=try store.save(draft(pending:revision != savedRevision));share(file)}catch{showError(error.localizedDescription)}
    }
    private func shareOldDraft(_ old: NativeDraft) {do{share(try store.save(old))}catch{showError(error.localizedDescription)}}
    private func share(_ file: URL) {
        let activity=UIActivityViewController(activityItems:[file],applicationActivities:nil)
        activity.popoverPresentationController?.barButtonItem=navigationItem.rightBarButtonItems?.dropFirst().first
        present(activity,animated:true)
    }
    func showError(_ message: String) {
        guard presentedViewController == nil else {return}
        let alert=UIAlertController(title:"Your drawing is kept on this iPad",message:message,preferredStyle:.alert)
        alert.addAction(UIAlertAction(title:"OK",style:.default));present(alert,animated:true)
    }
    deinit {NotificationCenter.default.removeObserver(self)}
}


@MainActor private final class PageSharePreview: UIViewController {
    private let data: Data
    init(data: Data) {
        self.data = data
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func loadView() {
        let pdf = PDFView()
        pdf.document = PDFDocument(data: data)
        pdf.autoScales = true
        view = pdf
        title = "Page preview"
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Share PDF", primaryAction: UIAction { [weak self] _ in
            self?.sharePDF()
        })
    }
    private func sharePDF() {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent("Noesis page.pdf")
            try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
            sheet.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItem
            sheet.completionWithItemsHandler = { _, _, _, _ in try? manager.removeItem(at: folder) }
            present(sheet, animated: true)
        } catch {
            try? manager.removeItem(at: folder)
            let alert = UIAlertController(title: "Couldn’t share this page", message: error.localizedDescription, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
        }
    }
}

private final class TraceCanvas: PKCanvasView {
    private(set) var received=0
    override func touchesBegan(_ touches:Set<UITouch>,with event:UIEvent?){
        super.touchesBegan(touches,with:event)
        received += touches.filter{$0.type == .pencil}.count
    }
}

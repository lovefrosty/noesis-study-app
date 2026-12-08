import UIKit
import AVFoundation
import PDFKit
import WebKit
import Network
import CryptoKit
import UniformTypeIdentifiers

@MainActor final class StudyWorkspace: UIViewController, WKScriptMessageHandlerWithReply, WKNavigationDelegate, UIDocumentPickerDelegate {
    typealias Transport = (_ body:[String:Any], _ tag:[String:Any]) async throws -> [String:Any]
    let board:PencilBoardController
    typealias ReviewSave = ([[String:Any]]) async throws -> Void
    private let localTutor:TutorConnection?
    private var localRequest:Task<[String:Any],Error>?
    private let packet:PagePacket, send:Transport?, saveReview:ReviewSave?, cancelTransport:()->Void
    private let initialReviewProblemID:String?
    private let source:[String:Any]?, folder:URL
    private let tabs=UISegmentedControl(items:["Reference","Learn"]), ask=UIButton(type:.system)
    enum OptionalTool: String, CaseIterable {
        case demos, voice, practice
        var title: String {
            switch self {
            case .demos: return "Animation shortcut"
            case .voice: return "Ask by voice button"
            case .practice: return "Practice buttons"
            }
        }
        var enabled: Bool { UserDefaults.standard.bool(forKey: "study.toolbar." + rawValue) }
    }
    private let toolsButton = UIButton(type: .system)
    private var compactHeader:Bool?
    private var tutorTools: [String: Bool] {
        ["demos": OptionalTool.demos.enabled, "voice": OptionalTool.voice.enabled, "practice": OptionalTool.practice.enabled]
    }
    private var demoView: WKWebView!
    private var demoURL: URL?
    private enum VisualPresentation { case hidden, inline, expanded }
    private var visual: VisualPresentation = .hidden
    private var animateNextPanelLayout = false
    private let visualBar=UIStackView(), expandVisual=UIButton(type:.system)

    private let referencePlaceholder = UILabel()
    private let wordmark = UILabel()
    private let dividerHandle = UIView()
    private let problemLabel=UILabel()
    private let header=UIStackView(), reference=PDFView(), learn=UITextView(), learnActions=UIButton(type:.system)
    private let heading=UILabel(), panel=UIView(), titleBar=UIView(), grip=UIView(), divider=UIView(), hint=UIButton(type:.system)
    private let voice:StudyVoice, network=NWPathMonitor()
    private let nav:UINavigationController
    private var tutor:WKWebView!, online=false, open=false, loaded=false, observationInFlight=false
    private var summary:[[String:Any]]=[], selected=0, activeProblem="", activeSession="", selectedRegion:CGRect?
    private var floating = UserDefaults.standard.bool(forKey:"study.tutor.floating")
    private let placementButton = UIButton(type:.system)
    private var tutorFrame:CGRect?, gestureStart=CGRect.zero, split:CGFloat=0.39
    private var observationClock:Timer?
    private var observingEnabled=false
    private var validRequest=UUID(), studyURL:URL?
    private var newSample=false
    private var showingExampleReference=false
    private var initialPDFPosition=false, sessionOpen=true
    private let disk=DispatchQueue(label:"app.noesis.study-store",qos:.utility)

    init(board:PencilBoardController,packet:PagePacket,studyDirectory:URL?=nil,voice:StudyVoice?=nil,localTutor:TutorConnection?=nil,send:Transport?=nil,saveReview:ReviewSave?=nil,cancel:@escaping()->Void={},initialReviewProblemID:String?=nil) throws {
        self.initialReviewProblemID=initialReviewProblemID
        self.voice=voice ?? StudyVoice()
        self.localTutor=localTutor;self.board=board;self.packet=packet;self.send=send;self.saveReview=saveReview;cancelTransport=cancel
        if let localTutor, localTutor.supportsRemoteSpeech == true {
            self.voice.fetchSpeech = { text, voice in try await localTutor.speech(text:text,voice:voice) }
        }
        nav=UINavigationController(rootViewController:board)
        let parts=packet.key.components(separatedBy:"/")
        if localTutor != nil {
            let id=SHA256.hash(data:Data(packet.key.utf8)).map{String(format:"%02x",$0)}.joined()
            source=["id":id,"sha":id,"page":packet.page,"local":true]
        }else if send != nil,parts.count==3,parts[0].range(of:"^[0-9a-f]{64}$",options:.regularExpression) != nil,
           let page=packet.remotePage ?? (parts[1]=="r" ? Int(parts[2]):nil),page>0 {
            source=["id":parts[0],"sha":parts[0],"page":page]
        }else{source=nil}
        let key=SHA256.hash(data:Data(packet.key.utf8)).map{String(format:"%02x",$0)}.joined()
        folder=try studyDirectory ?? FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
            .appendingPathComponent("Noesis/Study/"+key,isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        super.init(nibName:nil,bundle:nil)
    }
    required init?(coder:NSCoder){fatalError()}
    private func button(_ title:String,_ block:@escaping()->Void)->UIButton {
        let b=UIButton(type:.system);b.setTitle(title,for:.normal);b.addAction(UIAction{_ in block()},for:.touchUpInside);return b
    }
    override func viewDidLoad(){
        super.viewDidLoad()
        view.backgroundColor = StudyAppearance.royal
        header.tintColor = StudyAppearance.snow
        wordmark.text = "Noesis"
        wordmark.font = UIFont(descriptor: UIFont.preferredFont(forTextStyle: .headline).fontDescriptor.withDesign(.serif) ?? UIFont.preferredFont(forTextStyle: .headline).fontDescriptor, size: 0)
        wordmark.textColor = StudyAppearance.snow
        wordmark.setContentHuggingPriority(.required, for: .horizontal)
        tabs.selectedSegmentTintColor = StudyAppearance.silver
        tabs.backgroundColor = StudyAppearance.deep
        tabs.setTitleTextAttributes([.foregroundColor: StudyAppearance.snow], for: .normal)
        tabs.setTitleTextAttributes([.foregroundColor: StudyAppearance.deep], for: .selected)
        ask.configuration = .filled()
        ask.configuration?.baseBackgroundColor = StudyAppearance.silver
        ask.configuration?.baseForegroundColor = StudyAppearance.deep
        ask.configuration?.cornerStyle = .capsule
        ask.configuration?.image = UIImage(systemName: "bubble.left")
        ask.configuration?.imagePadding = 6
        ask.configuration?.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12)
        ask.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        toolsButton.setImage(UIImage(systemName: "slider.horizontal.3"), for: .normal)
        toolsButton.widthAnchor.constraint(equalToConstant: 44).isActive = true
        toolsButton.heightAnchor.constraint(equalToConstant: 44).isActive = true
        hint.tintColor = StudyAppearance.snow
        problemLabel.textColor = StudyAppearance.silver
        voice.interrupted = { [weak self] id in self?.event("learnerSpeaking",id) }
        voice.playbackError = { [weak self] id, message in self?.event("speechError",["id":id,"message":message]) }
        voice.finished = { [weak self] id in self?.event("speechEnded",id) }
        tabs.selectedSegmentIndex=0;tabs.addTarget(self,action:#selector(changeTab),for:.valueChanged)
        ask.setTitle("Ask",for:.normal);ask.addAction(UIAction{[weak self] _ in self?.setOpen(!(self?.open ?? false))},for:.touchUpInside)
        hint.accessibilityLabel="Hint available";hint.isHidden=true
        hint.addAction(UIAction{[weak self] _ in self?.setOpen(true);self?.event("hint",true)},for:.touchUpInside)
        ask.accessibilityLabel="Open tutor";header.spacing=10;header.alignment = .center
        problemLabel.font = .preferredFont(forTextStyle:.subheadline)
        problemLabel.textAlignment = .center;problemLabel.lineBreakMode = .byTruncatingTail
        problemLabel.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        toolsButton.toolTip = "Study tools"
        toolsButton.accessibilityLabel = "Customize study tools"
        toolsButton.showsMenuAsPrimaryAction = true
        refreshTools()
        [wordmark,tabs,problemLabel,UIView(),hint,toolsButton,ask].forEach{header.addArrangedSubview($0)};view.addSubview(header)
        NotificationCenter.default.addObserver(self,selector:#selector(changeTab),name:.PDFViewSelectionChanged,object:reference)
        reference.autoScales=true;reference.displayMode = .singlePageContinuous;reference.displayDirection = .vertical
        view.addSubview(reference)
        referencePlaceholder.text = "Open a handout to read beside your notes."
        referencePlaceholder.numberOfLines = 0
        referencePlaceholder.textAlignment = .center
        referencePlaceholder.textColor = StudyAppearance.silver
        referencePlaceholder.font = .preferredFont(forTextStyle:.body)
        referencePlaceholder.adjustsFontForContentSizeCategory = true
        view.addSubview(referencePlaceholder)
        view.addSubview(learn);learn.isEditable=false;learn.font = .preferredFont(forTextStyle:.body)
        learn.textContainerInset=UIEdgeInsets(top:12,left:10,bottom:12,right:10)
        view.addSubview(learnActions);learnActions.showsMenuAsPrimaryAction=true
        addChild(nav);view.addSubview(nav.view);nav.didMove(toParent:self)
        reference.backgroundColor = StudyAppearance.royal
        learn.backgroundColor = StudyAppearance.paper
        learn.textColor = StudyAppearance.deep
        learnActions.tintColor = StudyAppearance.snow
        learnActions.backgroundColor = StudyAppearance.raised
        divider.backgroundColor = StudyAppearance.deep
        dividerHandle.backgroundColor = StudyAppearance.silver
        dividerHandle.layer.cornerRadius = 1.5
        dividerHandle.isUserInteractionEnabled = false
        divider.addSubview(dividerHandle)
        view.addSubview(divider)
        divider.addGestureRecognizer(UIPanGestureRecognizer(target:self,action:#selector(adjustSplit)))
        panel.backgroundColor = StudyAppearance.royal;panel.tintColor = StudyAppearance.snow;titleBar.backgroundColor = StudyAppearance.deep;panel.layer.cornerRadius=14;panel.clipsToBounds=true
        panel.layer.borderWidth=1;panel.layer.borderColor=StudyAppearance.edge.cgColor;view.addSubview(panel)
        let config=WKWebViewConfiguration();config.websiteDataStore = .nonPersistent()
        config.userContentController.addScriptMessageHandler(self,contentWorld:.page,name:"study")
        tutor=WKWebView(frame:.zero,configuration:config);tutor.navigationDelegate=self;tutor.isOpaque=false
        tutor.overrideUserInterfaceStyle = .dark
        tutor.accessibilityIdentifier = "study-tutor"
        panel.addSubview(tutor);panel.addSubview(titleBar);panel.addSubview(grip)
        heading.textColor=StudyAppearance.snow;heading.text="Tutor";heading.adjustsFontForContentSizeCategory=true;heading.font = .preferredFont(forTextStyle:.headline);heading.frame=CGRect(x:12,y:0,width:85,height:44);titleBar.addSubview(heading)
        let close=button("Close"){[weak self] in self?.setOpen(false)};close.accessibilityLabel="Close tutor";close.setTitle(nil,for:.normal);close.setImage(UIImage(systemName:"xmark"),for:.normal);close.sizeToFit();close.frame=CGRect(x:0,y:0,width:64,height:44);close.autoresizingMask=[.flexibleLeftMargin];titleBar.addSubview(close)
        placementButton.accessibilityIdentifier="tutor-placement"
        placementButton.addAction(UIAction { [weak self] _ in
            guard let self else {return}
            self.setFloating(!self.floating)
        },for:.touchUpInside)
        titleBar.insertSubview(placementButton,belowSubview:close)
        titleBar.addGestureRecognizer(UIPanGestureRecognizer(target:self,action:#selector(movePanel)))
        let size=UILabel();size.textColor=StudyAppearance.silver;size.text="◢";size.textAlignment = .right;size.frame=CGRect(x:0,y:0,width:35,height:28);grip.addSubview(size)
        grip.accessibilityLabel="Resize tutor";grip.addGestureRecognizer(UIPanGestureRecognizer(target:self,action:#selector(resizePanel)))
        panel.isHidden=true
        #if SWIFT_PACKAGE
        let bundle=Bundle.module
        #else
        let bundle=Bundle.main
        #endif
        studyURL=bundle.url(forResource:"index",withExtension:"html",subdirectory:"StudyUI")
        let demoConfig = WKWebViewConfiguration()
        demoConfig.websiteDataStore = .nonPersistent()
        demoConfig.allowsInlineMediaPlayback = true
        demoConfig.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "demoProgress")
        demoView = WKWebView(frame: .zero, configuration: demoConfig)
        demoView.navigationDelegate = self
        demoView.accessibilityIdentifier = "study-demos"
        demoURL = studyURL?.deletingLastPathComponent().appendingPathComponent("Demos/index.html")
        panel.addSubview(demoView)
        panel.addSubview(visualBar)
        let returnToChat=button("Hide"){[weak self] in self?.showVisual(.hidden)}
        returnToChat.accessibilityLabel="Hide animation"
        expandVisual.accessibilityIdentifier="animation-size"
        expandVisual.addAction(UIAction{[weak self] _ in
            guard let self else {return}
            self.showVisual(self.visual == .expanded ? .inline : .expanded)
        },for:.touchUpInside)
        let visualTitle=UILabel()
        visualTitle.text="Animation";visualTitle.textColor=StudyAppearance.silver
        visualTitle.font = .preferredFont(forTextStyle:.subheadline)
        visualTitle.setContentHuggingPriority(.defaultLow, for: .horizontal)
        returnToChat.setContentHuggingPriority(.required, for: .horizontal)
        visualTitle.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        visualBar.spacing=10
        for item in [visualTitle,expandVisual,returnToChat] as [UIView] {visualBar.addArrangedSubview(item)}
        demoView.isHidden=true
        visualBar.isHidden=true
        board.flushStudyBeforeClose = {[weak self] in
            guard let self else{return}
            if self.loaded {
                _ = try await self.tutor.callAsyncJavaScript("return await window.studyEvent('flush',true)",arguments:[:],in:nil,contentWorld:.page)
            }
            self.saveReference()
        }
        if let url=studyURL {tutor.loadFileURL(url,allowingReadAccessTo:url.deletingLastPathComponent())}
        else {board.showError("Study controls are missing from this build.")}
        let stored=folder.appendingPathComponent("reference.pdf")
        let savedDocument = FileManager.default.fileExists(atPath:stored.path) ? PDFDocument(url:stored) : nil
        showingExampleReference=savedDocument == nil && packet.key == LocalBook.pad.id
        newSample = showingExampleReference && !FileManager.default.fileExists(atPath:folder.appendingPathComponent("session.json").path)
        reference.document=savedDocument ?? (showingExampleReference ? Self.examplePDF() : nil)
        changeTab()
        network.pathUpdateHandler={ [weak self] path in Task { @MainActor in self?.online=path.status == .satisfied } }
        observationClock=Timer.scheduledTimer(withTimeInterval:5,repeats:true){[weak self] _ in
            Task { @MainActor in
                guard let self,self.view.window != nil,self.sessionOpen,UIApplication.shared.applicationState == .active else{return}
                self.event("tick",true)
            }
        }
        network.start(queue:DispatchQueue(label:"app.noesis.reachability"))
        NotificationCenter.default.addObserver(self,selector:#selector(audioInterrupted(_:)),name:AVAudioSession.interruptionNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(inactive),name:UIApplication.willResignActiveNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(background),name:UIApplication.didEnterBackgroundNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(activeAgain),name:UIApplication.didBecomeActiveNotification,object:nil)
    }
    static func examplePDF()->PDFDocument? {
        let frame=CGRect(x:0,y:0,width:480,height:620)
        let data=UIGraphicsPDFRenderer(bounds:frame).pdfData{ctx in
            let pages = [
                ("Linear equations", "Balancing an equation", "Apply the same operation to both sides of an equality.", "If two expressions are equal, changing both by the same amount keeps them equal."),
                ("Linear equations", "Algebra practice", "Solve 2x + 3 = 11.", "Which operation would you undo first?"),
                ("Geometry", "Find the closest point", "Sketch P = (3, 4).", "Which point on the horizontal axis is closest to P? Mark your prediction on the writing page.")
            ]
            for (index, page) in pages.enumerated() {
                ctx.beginPage()
                StudyAppearance.paper.setFill()
                UIRectFill(frame)
                let cg = ctx.cgContext
                StudyAppearance.royal.setFill()
                cg.fill(CGRect(x: 0, y: 0, width: frame.width, height: 8))
                func draw(_ text:String, y:CGFloat, font:UIFont, color:UIColor, height:CGFloat) {
                    (text as NSString).draw(in:CGRect(x:32,y:y,width:416,height:height), withAttributes:[.font:font,.foregroundColor:color])
                }
                draw(page.0, y:36, font:.systemFont(ofSize:14, weight:.semibold), color:StudyAppearance.graphite, height:28)
                draw(page.1, y:80, font:UIFont(name:"Georgia",size:32) ?? .systemFont(ofSize:32), color:StudyAppearance.deep, height:60)
                StudyAppearance.silver.setFill()
                cg.fill(CGRect(x:32,y:150,width:416,height:1))
                draw(page.2, y:178, font:.systemFont(ofSize:23,weight:.medium), color:StudyAppearance.deep, height:92)
                draw(page.3, y:274, font:.systemFont(ofSize:19), color:StudyAppearance.graphite, height:160)
                if index == 2 {
                    cg.saveGState()
                    let origin=CGPoint(x:105,y:515), unit:CGFloat=26
                    cg.setStrokeColor(StudyAppearance.silver.cgColor)
                    cg.setLineWidth(1)
                    for column in -2...9 {
                        let x=origin.x+CGFloat(column)*unit
                        cg.move(to:CGPoint(x:x,y:365));cg.addLine(to:CGPoint(x:x,y:535))
                    }
                    for row in 0...6 {
                        let y=origin.y-CGFloat(row)*unit
                        cg.move(to:CGPoint(x:52,y:y));cg.addLine(to:CGPoint(x:365,y:y))
                    }
                    cg.strokePath()
                    cg.setStrokeColor(StudyAppearance.graphite.cgColor);cg.setLineWidth(2)
                    cg.move(to:CGPoint(x:52,y:origin.y));cg.addLine(to:CGPoint(x:365,y:origin.y))
                    cg.move(to:CGPoint(x:origin.x,y:535));cg.addLine(to:CGPoint(x:origin.x,y:356));cg.strokePath()
                    let point=CGPoint(x:origin.x+3*unit,y:origin.y-4*unit)
                    cg.setFillColor(StudyAppearance.royal.cgColor)
                    cg.fillEllipse(in:CGRect(x:point.x-5,y:point.y-5,width:10,height:10))
                    ("P (3, 4)" as NSString).draw(at:CGPoint(x:point.x+9,y:point.y-18),withAttributes:[.font:UIFont.systemFont(ofSize:14,weight:.semibold),.foregroundColor:StudyAppearance.deep])
                    cg.restoreGState()
                }
                draw("Noesis  /  Practice notebook    ·    " + String(index + 1), y:570, font:.systemFont(ofSize:13), color:StudyAppearance.graphite, height:24)
            }
        };return PDFDocument(data:data)
    }
    override func viewDidLayoutSubviews(){
        super.viewDidLayoutSubviews()
        let area=view.bounds.inset(by:view.safeAreaInsets), top=area.minY+48, height=max(1,area.maxY-top)
        let compact = area.width < 540
        if compactHeader != compact {
            compactHeader=compact
            hint.setTitle(compact ? nil : "Hint available",for:.normal)
            hint.setImage(compact ? UIImage(systemName:"lightbulb") : nil,for:.normal)
            updateTutorButton()
        }
        wordmark.isHidden = area.width < 690
        problemLabel.isHidden = area.width < 640
        header.spacing = area.width < 540 ? 4 : 10
        dividerHandle.frame = CGRect(x: 3.5, y: max(0, height * 0.44), width: 3, height: 32)
        header.frame=CGRect(x:area.minX+10,y:area.minY,width:max(1,area.width-20),height:48)
        let content = CGRect(x:area.minX,y:top,width:area.width,height:height)
        var writing = content
        var dock: CGRect?
        if open && !floating {
            if area.width >= 700 {
                let width = min(348,max(246,round(area.width*0.30)))
                (dock,writing) = content.divided(atDistance:width,from:.maxXEdge)
            } else {
                let height = min(content.height * 0.53,340)
                (dock,writing) = content.divided(atDistance:height,from:.maxYEdge)
            }
        }
        let width=floor(writing.width*split),left=CGRect(x:writing.minX,y:top+44,width:width,height:max(1,writing.height-44))
        resizeReference(to:left)
        referencePlaceholder.frame=left.insetBy(dx:min(16,left.width/8),dy:0)
        if !initialPDFPosition && left.width>0 {initialPDFPosition=true;restoreReference()}
        learn.frame=left;learnActions.frame=CGRect(x:area.minX,y:top,width:width,height:44)
        divider.frame=CGRect(x:area.minX+width,y:top,width:10,height:writing.height)
        nav.view.frame=CGRect(x:divider.frame.maxX,y:top,width:max(1,writing.maxX-divider.frame.maxX),height:writing.height)
        let animatePanel = animateNextPanelLayout
        animateNextPanelLayout = false
        guard open else { return }
        if animatePanel && !UIAccessibility.isReduceMotionEnabled {
            // Only the tutor moves. PencilKit and PDFKit already have their final coordinates.
            UIView.animate(withDuration:0.22, delay:0,
                           options:[.beginFromCurrentState, .allowUserInteraction, .curveEaseInOut]) {
                self.layoutPanel(dock:dock)
            }
        } else {
            layoutPanel(dock:dock)
        }
    }

    private func resizeReference(to frame:CGRect) {
        let anchor=CGPoint(x:12,y:12)
        guard initialPDFPosition, reference.bounds.size != frame.size,
              let page=reference.page(for:anchor,nearest:true) else {reference.frame=frame;return}
        let point=reference.convert(anchor,to:page)
        let scale=reference.scaleFactor
        reference.autoScales=false
        reference.frame=frame
        reference.layoutIfNeeded()
        if scale>0 && reference.scaleFactor != scale {reference.scaleFactor=scale}
        // Keep the same point on the PDF at the visible leading edge after reflow.
        var ancestor=reference.documentView?.superview
        while let view=ancestor, !(view is UIScrollView) {ancestor=view.superview}
        if let scroll=ancestor as? UIScrollView {
            let moved=reference.convert(point,from:page)
            let inset=scroll.adjustedContentInset, offset=scroll.contentOffset
            let maxX=max(-inset.left,scroll.contentSize.width-scroll.bounds.width+inset.right)
            let maxY=max(-inset.top,scroll.contentSize.height-scroll.bounds.height+inset.bottom)
            scroll.setContentOffset(CGPoint(x:min(maxX,max(-inset.left,offset.x+moved.x-anchor.x)),
                                            y:min(maxY,max(-inset.top,offset.y+moved.y-anchor.y))),animated:false)
        }
    }

    private func setFloating(_ value:Bool) {
        floating=value
        UserDefaults.standard.set(value,forKey:"study.tutor.floating")
        animateNextPanelLayout = open
        view.setNeedsLayout()
        view.layoutIfNeeded()
    }
    private func layoutPanel(dock:CGRect?=nil){
        let area=view.bounds.inset(by:view.safeAreaInsets).insetBy(dx:6,dy:6)
        let usable=CGRect(x:area.minX,y:area.minY+48,width:area.width,height:max(1,area.height-48))
        var frame=tutorFrame ?? CGRect(x:usable.maxX-min(340,usable.width*0.49),y:usable.maxY-min(430,usable.height*0.64),width:min(340,usable.width*0.49),height:min(430,usable.height*0.64))
        frame.size.width=min(max(210,frame.width),max(1,usable.width*0.64));frame.size.height=min(max(180,frame.height),max(1,usable.height*0.84))
        frame.origin.x=max(usable.minX,min(frame.minX,usable.maxX-frame.width));frame.origin.y=max(usable.minY,min(frame.minY,usable.maxY-frame.height))
        if let dock {frame=dock}
        if visual == .expanded {frame=view.bounds.inset(by:view.safeAreaInsets)}
        panel.accessibilityViewIsModal = visual == .expanded
        placementButton.isHidden = visual == .expanded
        panel.layer.cornerRadius = floating ? 14 : 0
        grip.isHidden = !floating || visual == .expanded
        placementButton.setTitle(floating ? "Dock" : "Float",for:.normal)
        placementButton.accessibilityLabel=floating ? "Dock tutor panel" : "Float tutor panel"
        panel.frame=frame;titleBar.frame=CGRect(x:0,y:0,width:frame.width,height:44)
        heading.frame=CGRect(x:12,y:0,width:max(1,frame.width-132),height:44)
        placementButton.frame=CGRect(x:frame.width-120,y:0,width:56,height:44)
        titleBar.subviews.last?.frame=CGRect(x:frame.width-64,y:0,width:64,height:44)
        let bottom=frame.height-(grip.isHidden ? 0 : 28)
        let showConversation = visual == .hidden || (visual == .inline && bottom >= 440)
        var chatTop: CGFloat=44
        if visual != .hidden {
            visualBar.frame=CGRect(x:12,y:44,width:max(1,frame.width-24),height:44)
            let playerBottom=showConversation ? floor(bottom*0.57) : bottom
            demoView.frame=CGRect(x:0,y:88,width:frame.width,height:max(1,playerBottom-88))
            chatTop=playerBottom
        }
        tutor.isHidden = !showConversation
        tutor.frame=CGRect(x:0,y:chatTop,width:frame.width,height:max(1,bottom-chatTop))
        grip.frame=CGRect(x:frame.width-44,y:frame.height-28,width:44,height:28)
    }
    @objc private func adjustSplit(_ g:UIPanGestureRecognizer){
        let available = nav.view.frame.maxX - reference.frame.minX
        split=max(0.25,min(0.58,(g.location(in:view).x-reference.frame.minX)/max(1,available)))
        view.setNeedsLayout()
    }
    @objc private func movePanel(_ g:UIPanGestureRecognizer){drag(g,resize:false)}
    @objc private func resizePanel(_ g:UIPanGestureRecognizer){drag(g,resize:true)}
    private func drag(_ g:UIPanGestureRecognizer,resize:Bool){
        guard floating && visual != .expanded else {return}
        if g.state == .began {gestureStart=panel.frame}
        let d=g.translation(in:view);var f=gestureStart
        if resize {f.size.width+=d.x;f.size.height+=d.y}else{f.origin.x+=d.x;f.origin.y+=d.y}
        tutorFrame=f;layoutPanel()
    }
    private func updateTutorButton() {
        let observing = observingEnabled && online
        var label = open ? "Tutor" : "Ask"
        if observing && compactHeader != true {label += " · observing"}
        ask.setTitle(label,for:.normal)
        ask.accessibilityLabel = open ? "Close tutor" : "Open tutor"
        ask.accessibilityValue = observing ? "Quiet observation is on" : nil
        ask.configuration?.image = UIImage(systemName: observing ? "waveform.bubble" : (open ? "bubble.left.fill" : "bubble.left"))
    }
    private func setOpen(_ value:Bool){
        guard open != value else{return}
        let wasHidden = panel.isHidden
        open=value;updateTutorButton();panel.isHidden=false
        panel.isUserInteractionEnabled=value
        view.setNeedsLayout();view.layoutIfNeeded()
        if value && wasHidden {
            panel.alpha=0
            if !UIAccessibility.isReduceMotionEnabled {
                let horizontal = view.bounds.width >= 700 || floating
                let entry = CABasicAnimation(keyPath:horizontal ? "position.x" : "position.y")
                entry.isAdditive=true; entry.fromValue=12; entry.toValue=0; entry.duration=0.2
                entry.timingFunction=CAMediaTimingFunction(name:.easeOut)
                panel.layer.add(entry,forKey:"tutorEntry")
            }
        }
        if !value {
            tutor.endEditing(true)
            stopVoice()
            if visual != .hidden { demoView.pauseAllMediaPlayback() }
        }
        UIView.animate(withDuration:UIAccessibility.isReduceMotionEnabled ? 0:0.18,delay:0,options:[.beginFromCurrentState,.allowUserInteraction,.curveEaseOut],animations:{
            self.panel.alpha=value ? 1:0
        },completion:{finished in
            guard finished && !self.open else {return}
            self.panel.isHidden=true
            self.showVisual(.hidden)
            UIAccessibility.post(notification:.layoutChanged,argument:self.ask)
        })
    }
    private func showVisual(_ next:VisualPresentation) {
        guard next != visual else {return}
        let previous=visual
        let wasOpen=open
        visual=next
        let hidden=next == .hidden
        if next == .expanded {tutor.endEditing(true)}
        if hidden != (previous == .hidden) {event("visualPresentation",!hidden)}
        visualBar.isHidden=hidden
        demoView.isHidden=hidden
        expandVisual.setTitle(next == .expanded ? "Collapse" : "Expand",for:.normal)
        expandVisual.accessibilityLabel=next == .expanded ? "Collapse animation" : "Expand animation"
        if hidden {demoView.pauseAllMediaPlayback()}
        else {
            setOpen(true)
            if demoView.url == nil, let url=demoURL {
                demoView.loadFileURL(url,allowingReadAccessTo:url.deletingLastPathComponent())
            } else if previous == .hidden {
                demoView.evaluateJavaScript("if(typeof reportVisualHelp==='function')reportVisualHelp('animation')")
            }
        }
        animateNextPanelLayout = wasOpen && open
        view.setNeedsLayout()
        view.layoutIfNeeded()
        if previous == .hidden && wasOpen && !hidden && !UIAccessibility.isReduceMotionEnabled {
            demoView.alpha = 0
            UIView.animate(withDuration:0.18, delay:0, options:[.beginFromCurrentState,.allowUserInteraction,.curveEaseOut]) {
                self.demoView.alpha = 1
            }
        }
        if open { UIAccessibility.post(notification:.layoutChanged,argument:hidden ? tutor : expandVisual) }
    }
    private func refreshTools() {
        toolsButton.menu = UIMenu(title: "Show in workspace", children: OptionalTool.allCases.map { tool in
            UIAction(title: tool.title, state: tool.enabled ? .on : .off) { [weak self] _ in
                self?.setTool(tool, enabled: !tool.enabled)
            }
        })
    }
    func setTool(_ tool: OptionalTool, enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: "study.toolbar." + tool.rawValue)
        refreshTools()
        changeTab()
        event("tools", tutorTools)
    }
    @objc private func changeTab(){
        let reading = tabs.selectedSegmentIndex == 0
        reference.isHidden = !reading
        referencePlaceholder.isHidden = !reading || reference.document != nil
        learn.isHidden = reading
        let referenceTitle = reference.document == nil ? "Add reference ▾" : "Reference PDF ▾"
        learnActions.setTitle(reading ? referenceTitle : "Current problem ▾",for:.normal)
        if reading{
            var referenceActions: [UIAction] = [
                UIAction(title:"Import reference from Files"){[weak self] _ in self?.choosePDF()},
                UIAction(title:"Study selected PDF text",attributes:reference.currentSelection?.string==nil ? [.disabled]:[]){[weak self] _ in
                    if let self,let text=self.reference.currentSelection?.string {self.event("problem",text);self.setOpen(true)}
                }
            ]
            if showingExampleReference && packet.key == LocalBook.pad.id {
                referenceActions.append(UIAction(title:"Closest-point practice",image:UIImage(systemName:"angle")){[weak self] _ in
                    guard let self, let page=self.reference.document?.page(at:2) else{return}
                    self.reference.go(to:page)
                    self.event("geometrySample",true)
                    self.setOpen(true)
                })
            }
            learnActions.menu=UIMenu(children:referenceActions + savedReferenceActions())
        }else{
            var actions=summary.compactMap{ entry -> UIAction? in
                guard let index=entry["index"] as? Int,let label=entry["prompt"] as? String else{return nil}
                return UIAction(title:label,state:index==selected ? .on:.off){[weak self] _ in self?.event("select",index)}
            }
            for entry in summary where (entry["due"] as? Double ?? 0)>0 && (entry["completed"] as? Bool != true){
                guard let index=entry["index"] as? Int else{continue}
                let due=Date(timeIntervalSince1970:(entry["due"] as? Double ?? 0)/1000)
                let title=due>Date() ? "Review "+due.formatted(date:.abbreviated,time:.shortened) : "Review now"
                actions.append(UIAction(title:title+" · "+(entry["prompt"] as? String ?? ""),attributes:due>Date() ? [.disabled]:[]){[weak self] _ in self?.event("review",index);self?.setOpen(true)})
            }
            actions.insert(UIAction(title:"Set homework problem"){[weak self] _ in
                guard let self else{return}
                let dialog=UIAlertController(title:"Current problem",message:nil,preferredStyle:.alert)
                dialog.addTextField{$0.placeholder="Enter the problem from your homework"}
                dialog.addAction(UIAlertAction(title:"Cancel",style:.cancel))
                dialog.addAction(UIAlertAction(title:"Use problem",style:.default){[weak self,weak dialog] _ in
                    if let prompt=dialog?.textFields?.first?.text,!prompt.isEmpty{self?.event("problem",prompt)}
                });self.present(dialog,animated:true)
            },at:0)
            actions.append(UIAction(title:"Learning graph topic"){[weak self] _ in
                guard let self else{return}
                let dialog=UIAlertController(title:"Learning graph topic",message:"Use the same topic to connect problems across notebooks.",preferredStyle:.alert)
                dialog.addTextField{field in field.placeholder="Example: linear equations";field.text=self.summary.indices.contains(self.selected) ? self.summary[self.selected]["topic"] as? String:nil}
                dialog.addAction(UIAlertAction(title:"Cancel",style:.cancel))
                dialog.addAction(UIAlertAction(title:"Save",style:.default){[weak self,weak dialog] _ in self?.event("topic",dialog?.textFields?.first?.text ?? "")})
                self.present(dialog,animated:true)
            })
            learnActions.menu=UIMenu(children:actions)
        }
    }
    private var referenceFiles:URL {folder.appendingPathComponent("References",isDirectory:true)}
    private func savedReferenceActions()->[UIAction] {
        let files=(try? FileManager.default.contentsOfDirectory(at:referenceFiles,includingPropertiesForKeys:nil)) ?? []
        return files.sorted{$0.lastPathComponent<$1.lastPathComponent}.map { url in
            UIAction(title:url.lastPathComponent){[weak self] _ in
                do {try self?.displayReference(url)} catch {self?.board.showError(error.localizedDescription)}
            }
        }
    }
    private func choosePDF(){
        let picker=UIDocumentPickerViewController(forOpeningContentTypes:[.pdf,.image,.plainText],asCopy:true)
        picker.delegate=self;present(picker,animated:true)
    }
    func documentPicker(_ controller:UIDocumentPickerViewController,didPickDocumentsAt urls:[URL]){
        guard let url=urls.first else{return}
        do {
            try FileManager.default.createDirectory(at:referenceFiles,withIntermediateDirectories:true)
            var target=referenceFiles.appendingPathComponent(url.lastPathComponent)
            if FileManager.default.fileExists(atPath:target.path){
                target=referenceFiles.appendingPathComponent(UUID().uuidString.prefix(8)+"-"+url.lastPathComponent)
            }
            try FileManager.default.copyItem(at:url,to:target)
            do {try displayReference(target)} catch {try? FileManager.default.removeItem(at:target);throw error}
            changeTab()
        }catch{board.showError(error.localizedDescription)}
    }
    private func displayReference(_ url:URL)throws {
        let doc=try LocalLibrary.referenceDocument(from:url)
        guard let data=doc.dataRepresentation() else{throw StudyError.message("Could not read reference.")}
        try data.write(to:folder.appendingPathComponent("reference.pdf"),options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        showingExampleReference=false;reference.document=doc;changeTab()
        if let first=doc.page(at:0){reference.go(to:first)}
        saveReference()
    }
    private func saveReference(){
        guard let d=reference.currentDestination,let page=d.page,let doc=reference.document else{return}
        let data:[String:Double]=["page":Double(doc.index(for:page)),"x":d.point.x,"y":d.point.y,"scale":reference.scaleFactor]
        do{try JSONEncoder().encode(data).write(to:folder.appendingPathComponent("reference-position.json"),options:.atomic)}catch{board.showError(error.localizedDescription)}
    }
    private func restoreReference(){
        if newSample, !FileManager.default.fileExists(atPath:folder.appendingPathComponent("reference-position.json").path),
           let page=reference.document?.page(at:2) {
            reference.go(to:page)
            return
        }
        guard let data=try? Data(contentsOf:folder.appendingPathComponent("reference-position.json")),
              let v=try? JSONDecoder().decode([String:Double].self,from:data),let index=v["page"], let doc=reference.document, index >= 0, index < Double(doc.pageCount), index == index.rounded(.down), let page=doc.page(at:Int(index)) else{return}
        if let scale=v["scale"],scale>0 {reference.scaleFactor=scale}
        reference.go(to:PDFDestination(page:page,at:CGPoint(x:v["x"] ?? 0,y:v["y"] ?? 0)))
    }
    private func stopVoice(){voice.stop();event("voiceStopped",true)}
    @objc private func audioInterrupted(_ note:Notification) {
        if let value=note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
           value==AVAudioSession.InterruptionType.began.rawValue { stopVoice() }
    }
    @objc private func inactive(){
        demoView?.pauseAllMediaPlayback()

        if voice.requestingDictationPermission && sessionOpen {event("permissionSheet",true)}
        else {stopVoice();event("active",false)}
        invalidate();saveReference()
    }
    @objc private func background(){stopVoice();event("active",false)}
    @objc private func activeAgain(){event("active",true);changeTab()}
    private func invalidate(){validRequest=UUID();localRequest?.cancel();cancelTransport();observationInFlight=false}
    override func viewDidDisappear(_ animated:Bool){
        super.viewDidDisappear(animated)
        if isBeingDismissed || presentingViewController==nil && view.window==nil {shutdown()}
    }
    func shutdown(){
        guard sessionOpen else{return};sessionOpen=false;inactive();observationClock?.invalidate();network.cancel();board.cancelCircle()
        tutor.configuration.userContentController.removeScriptMessageHandler(forName:"study",contentWorld:.page)
        demoView?.configuration.userContentController.removeScriptMessageHandler(forName:"demoProgress",contentWorld:.page)
        NotificationCenter.default.removeObserver(self)
    }
    private func event(_ kind:String,_ value:Any){
        guard loaded else{return}
        tutor.callAsyncJavaScript("return await window.studyEvent(kind,value)",arguments:["kind":kind,"value":value],in:nil,in:.page){_ in}
    }
    func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void){
        decisionHandler(action.targetFrame?.isMainFrame==true && action.request.url==(webView === demoView ? demoURL : studyURL) ? .allow:.cancel)
    }
    func webViewWebContentProcessDidTerminate(_ webView:WKWebView){
        if webView === demoView {
            if !demoView.isHidden, let url = demoURL { demoView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent()) }
            return
        }
        stopVoice();invalidate();if let url=studyURL {tutor.loadFileURL(url,allowingReadAccessTo:url.deletingLastPathComponent())}}
    func userContentController(_ controller:WKUserContentController,didReceive message:WKScriptMessage,replyHandler:@escaping(Any?,String?)->Void){
        if message.name == "demoProgress" {
            guard sessionOpen, message.webView === demoView, message.frameInfo.isMainFrame,
                  message.frameInfo.request.url?.standardizedFileURL == demoURL?.standardizedFileURL,
                  let args = message.body as? [String: Any] else { replyHandler(nil, "Invalid demo window."); return }
            do {
                let file = folder.appendingPathComponent("demo-progress.json")
                var saved: [String: Int] = [:]
                if FileManager.default.fileExists(atPath: file.path) {
                    saved = try JSONDecoder().decode([String: Int].self, from: Data(contentsOf: file))
                }
                if args["action"] as? String == "load" { replyHandler(saved, nil); return }
                if args["action"] as? String == "viewed" {
                    guard !demoView.isHidden, let id=args["id"] as? String, id=="closest-point.v1",
                          let mode=args["mode"] as? String, ["animation","simulation"].contains(mode),
                          (saved[id] ?? 0)>0, !activeProblem.isEmpty else {replyHandler(nil,"Invalid lesson context.");return}
                    event("visualHelp",["id":id,"mode":mode,"session":activeSession,"problem":activeProblem])
                    replyHandler(true,nil);return
                }
                guard args["action"] as? String == "save", let id = args["id"] as? String,
                      id.range(of: "^[a-z0-9][a-z0-9.-]{2,100}$", options: .regularExpression) != nil,
                      let phase = args["phase"] as? Int, (1...3).contains(phase),
                      phase <= (saved[id] ?? 0) + 1 else { replyHandler(nil, "Invalid demo progress."); return }
                saved[id] = max(saved[id] ?? 0, phase)
                try JSONEncoder().encode(saved).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                replyHandler(true, nil)
            } catch { replyHandler(nil, error.localizedDescription) }
            return
        }
        guard sessionOpen,message.frameInfo.isMainFrame,message.webView===tutor,message.frameInfo.request.url?.standardizedFileURL==studyURL?.standardizedFileURL,
              let args=message.body as? [String:Any],let action=args["action"] as? String else{replyHandler(nil,"Invalid study window.");return}
        Task{
            do{let reply=try await handle(action,args);replyHandler(reply,nil)}
            catch{replyHandler(nil,error.localizedDescription)}
        }
    }
    private func handle(_ action:String,_ a:[String:Any]) async throws -> Any {
        let stateFile=folder.appendingPathComponent("session.json")
        switch action {
        case "load":
            let state:Any=FileManager.default.fileExists(atPath:stateFile.path) ? try JSONSerialization.jsonObject(with:Data(contentsOf:stateFile)):NSNull()
            let message=send != nil && source==nil ? "This library build has no confirmed tutor page number for this page. For the live tutor, open page 1 of a synced notebook." : "For live replies, open Library actions in the library and choose Tutor connection."
            loaded=true;return ["initialReviewProblemID":initialReviewProblemID as Any? ?? NSNull(),"tools":tutorTools,"speech":voice.settings,"sourceMessage":message,"state":state,"key":packet.key,"sample":showingExampleReference ? "projection" as Any : false as Any,"source":source as Any? ?? NSNull()]
        case "save":
            guard let text=a["snapshot"] as? String else{throw NotebookError.invalidPage}
            try await withCheckedThrowingContinuation { (c:CheckedContinuation<Void,Error>) in disk.async{
                do{try Data(text.utf8).write(to:stateFile,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication]);c.resume()}
                catch{c.resume(throwing:error)}
            }};return true
        case "metrics":
            return ["active":sessionOpen && view.window != nil && UIApplication.shared.applicationState == .active && presentedViewController==nil && !board.hasConflict,
                    "online":online,"writing":board.usingTool,"revision":board.inkRevision,"lastEdit":board.lastEdit.map{$0.timeIntervalSince1970*1000} as Any? ?? NSNull(),"changes":board.toolEnds] as [String:Any]
        case "summary":
            summary=a["entries"] as? [[String:Any]] ?? [];selected=a["index"] as? Int ?? 0
            let next=a["problemID"] as? String ?? ""
            if next != activeProblem {showVisual(.hidden);invalidate();selectedRegion=nil;activeProblem=next}
            activeSession=a["session"] as? String ?? ""
            selectedRegion=Self.rect(a["region"])
            let prompt=a["problem"] as? String ?? ""
            problemLabel.text=prompt
            let entries=summary.indices.contains(selected) ? summary[selected]["events"] as? String ?? "":""
            let note=prompt+"\n\n"+entries
            if learn.text != note { learn.text=note };hint.isHidden=a["hint"] as? Bool != true
            heading.text = a["pending"] as? Bool == true ? "Tutor · thinking…" : "Tutor"
            observingEnabled=a["observing"] as? Bool == true && a["paused"] as? Bool != true
            updateTutorButton();changeTab();return true
        case "readReferenceSelection":
            guard let selection=reference.currentSelection, let text=selection.string?.trimmingCharacters(in:.whitespacesAndNewlines),
                  !text.isEmpty, let document=reference.document, let page=selection.pages.first else {return NSNull()}
            return ["text":String(text.prefix(500)), "locator":"Reference page " + String(document.index(for:page)+1)]
        case "openDemo":
            guard a["id"] as? String == "closest-point.v1" else {return false}
            showVisual(.inline)
            return true
        case "circle","capture","captureForTurn":
            let region=Self.rect(a["rect"])
            if action=="captureForTurn" && (region==nil || region != selectedRegion || !sessionOpen || board.usingTool || board.hasConflict || presentedViewController != nil){return NSNull()}
            if action=="capture" && (region==nil || region != selectedRegion || !observingEnabled || !online || UIApplication.shared.applicationState != .active || board.usingTool){return NSNull()}
            let crop:StudyCrop?=try await withCheckedThrowingContinuation{c in
                if action=="circle"{board.beginCircle{c.resume(with:$0)}}
                else if let region {board.capture(region){c.resume(with:$0)}}
                else {c.resume(returning:nil)}
            };return crop?.object as Any? ?? NSNull()
        case "cancelCircle":board.cancelCircle();return true
        case "resetInput":invalidate();board.cancelCircle();stopVoice();return true
        case "cancelRequest":invalidate();return true
        case "cancelObservation":if observationInFlight{invalidate()};return true
        case "recall":
            guard let saveReview,let records=a["records"] as? [[String:Any]],sessionOpen else{throw StudyError.message("Review saved on this iPad. Reopen the synced page to send it to Recall.")}
            try await saveReview(records);return true
        case "request":
            guard let body=a["body"] as? [String:Any],let t=a["tag"] as? [String:Any],
                  t["problem"] as? String==activeProblem,t["session"] as? String==activeSession,t["page"] as? String==packet.key,
                  let context=body["context"] as? [String:Any],let source,context["documentId"] as? String==source["id"] as? String,
                  context["page"] as? Int==source["page"] as? Int,context["pageImage"] as? String=="",
                  let image=context["image"] as? String,image.utf8.count<270000 else{throw StudyError.message("Choose a synced library page.")}
            let observing=a["observation"] as? Bool == true
            func validObservation()->Bool {
                !observing || (observingEnabled && online && sessionOpen && UIApplication.shared.applicationState == .active && presentedViewController==nil && selectedRegion != nil && Self.rect(context["rect"])==selectedRegion && t["revision"] as? Int==board.inkRevision)
            }
            guard validObservation() else{throw CancellationError()}
            let id=UUID();validRequest=id;observationInFlight=observing
            defer{if validRequest==id{observationInFlight=false}}
            let result:[String:Any]
            if let localTutor {
                let task=Task {try await localTutor.stream(body){[weak self] text,confirmed,policy in
                    guard let self,self.validRequest==id,!observing else{return}
                    self.event("partial",["problem":self.activeProblem,"text":text,"confirmed":confirmed,"policy":policy as Any? ?? NSNull(),"turn":a["turn"] as? String ?? ""])
                }}
                localRequest=task
                result=try await task.value
            }else if let send {result=try await send(body,t)}
            else{throw StudyError.message("Set up Tutor connection on the home screen.")}

            guard sessionOpen,id==validRequest,validObservation() else{throw CancellationError()};return result
        case "interruptible":
            try await voice.setInterruptible(a["enabled"] as? Bool == true);return true
        case "speechOptions":
            guard let enabled=a["enabled"] as? Bool, let choice=a["choice"] as? String else {throw NotebookError.invalidPage}
            voice.configure(enabled:enabled,choice:choice)
            return true
        case "finishDictation":voice.stop();return true
        case "stopPlayback":voice.stopPlayback();return true
        case "listen":
            guard open, sessionOpen, view.window != nil, UIApplication.shared.applicationState == .active,
                  presentedViewController==nil, let tag=a["tag"] as? [String:Any],
                  tag["problem"] as? String==activeProblem, tag["session"] as? String==activeSession,
                  tag["page"] as? String==packet.key, let id=a["id"] as? String, let text=a["text"] as? String,
                  a["automatic"] as? Bool != true || voice.automatic else { return false }
            return try voice.speak(text,id:id,after:a["after"] as? String)
        case "stopVoice":stopVoice();return true
        case "voice":
            let id=a["id"] as? String ?? ""
            try await voice.start(update:{[weak self] text,done in self?.event("dictation",["id":id,"text":text,"done":done])},failed:{[weak self] in self?.event("error",$0)})
            return true
        default:throw NotebookError.invalidPage
        }
    }
    private static func rect(_ value:Any?)->CGRect?{
        guard let v=value as? [String:Double],let x=v["x"],let y=v["y"],let w=v["width"],let h=v["height"] else{return nil}
        return CGRect(x:x,y:y,width:w,height:h)
    }
}

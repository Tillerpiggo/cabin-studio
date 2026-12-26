import AppKit

// The home screen behind the logo: every saved project as a quiet grid of
// stills. The one under the pointer plays silently. Reading and rendering stay
// off the main thread, and the open project is untouched until another loads.
struct SavedProject:Equatable {
    let url:URL,edited:Date
    var name:String {url.deletingPathExtension().lastPathComponent}
}
enum Library {
    static let key="LibraryFiles"
    static var folders:[URL] {
        [FileManager.SearchPathDirectory.documentDirectory,.downloadsDirectory].compactMap{
            FileManager.default.urls(for:$0,in:.userDomainMask).first
        }
    }
    static var remembered:[String] {UserDefaults.standard.stringArray(forKey:key) ?? []}
    // Projects kept outside the two folders appear once they are opened or saved.
    static func remember(_ url:URL){
        guard !CommandLine.arguments.contains("--screens") else{return}
        let path=url.standardizedFileURL.path
        UserDefaults.standard.set(Array(([path]+remembered.filter{$0 != path}).prefix(300)),forKey:key)
    }
    // Newest first. Only the top level of each folder is listed.
    static func files(_ folders:[URL],_ paths:[String])->[SavedProject] {
        let all:[URL]=folders.flatMap{(folder:URL)->[URL] in
            (try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)) ?? []
        }
        let found=all.filter{$0.pathExtension.lowercased()=="cabin"}
        var seen=Set<String>()
        return (found+paths.map{URL(fileURLWithPath:$0)}).compactMap{ url in
            guard seen.insert(url.resolvingSymlinksInPath().path).inserted,
                  let info=try? url.resourceValues(forKeys:[.contentModificationDateKey,.isRegularFileKey]),
                  info.isRegularFile==true else{return nil}
            return SavedProject(url:url,edited:info.contentModificationDate ?? .distantPast)
        }.sorted{$0.edited==$1.edited ? $0.url.path<$1.url.path:$0.edited>$1.edited}
    }
}

// A project prepared for drawing, with the moment that represents it.
struct ProjectPreview {
    let scene:Scene,time:Double,still:CGImage
    init(_ url:URL)throws {
        let q=try Project.read(url)
        try q.validate()
        let p=q.forEditing()
        // Only visuals that follow the recording need it decoded.
        let listens=p.tracks.contains{$0.instrument==8 && $0.bassSource==2}
        let scene=Scene(p,listens ? p.audioURL.flatMap{try? Clip($0)}:nil)
        // Songs can open on an empty stage, so keep the most detailed of a few moments.
        let moments=[0.08,0.24,0.4,0.56,0.72,0.88].map{floor(p.length*$0)+0.27}
        let best=moments.map{($0,ProjectPreview.detail(scene.render($0,size:96)))}.max{$0.1<$1.1}!
        self.scene=scene;time=best.0
        still=scene.render(best.0,size:560)
    }
    // Variance of the green channel.
    static func detail(_ image:CGImage)->Double {
        guard let data=image.dataProvider?.data as Data? else{return 0}
        var sum=0.0,squares=0.0,n=0.0
        for y in 0..<image.height {
            for x in 0..<image.width {
                let v=Double(data[y*image.bytesPerRow+x*4+1])
                sum+=v;squares+=v*v;n+=1
            }
        }
        return squares/n-(sum/n)*(sum/n)
    }
}

final class ProjectCard:NSView {
    static let caption=34.0
    let project:SavedProject,detail:String?
    let picture=CALayer()
    var open:(()->Void)?
    var preview:ProjectPreview? {didSet{picture.contents=preview?.still}}
    private let motion:DispatchQueue
    private var clock:Timer?,started=0.0,busy=false,hovering=false
    init(_ project:SavedProject,detail:String?,motion:DispatchQueue){
        self.project=project;self.detail=detail;self.motion=motion
        super.init(frame:.zero)
        wantsLayer=true
        picture.backgroundColor=rgb(0x0c0d11)
        picture.contentsGravity = .resizeAspectFill
        picture.cornerRadius=8;picture.masksToBounds=true
        picture.borderWidth=1;picture.borderColor=rgb(white,0.07)
        layer?.addSublayer(picture)
        toolTip=(project.url.path as NSString).abbreviatingWithTildeInPath
        setAccessibilityElement(true);setAccessibilityRole(.button)
        setAccessibilityLabel(project.name)
    }
    required init?(coder:NSCoder){fatalError()}
    deinit{clock?.invalidate()}
    override var isFlipped:Bool{true}
    override var acceptsFirstResponder:Bool{true}
    override var focusRingMaskBounds:NSRect {R(x:0,y:0,width:bounds.width,height:bounds.width)}
    override func drawFocusRingMask(){NSBezierPath(roundedRect:focusRingMaskBounds,xRadius:8,yRadius:8).fill()}
    override func layout(){
        super.layout()
        CATransaction.begin();CATransaction.setDisableActions(true)
        picture.frame=R(x:0,y:0,width:bounds.width,height:bounds.width)
        CATransaction.commit()
    }
    override func draw(_ dirty:NSRect){
        let y=bounds.width+20
        text(project.name,1,y,12.5,hovering ? white:soft,.medium,0,false,bounds.width*(detail==nil ? 1:0.62))
        if let detail {text(detail,bounds.width-1,y,11,dim,.regular,1,false,bounds.width*0.34)}
    }
    override func updateTrackingAreas(){
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect:.zero,options:[.activeInKeyWindow,.mouseEnteredAndExited,.inVisibleRect],owner:self))
    }
    override func mouseEntered(with e:NSEvent){hover(true)}
    override func mouseExited(with e:NSEvent){hover(false)}
    func hover(_ on:Bool){
        guard on != hovering else{return}
        hovering=on;needsDisplay=true
        picture.borderColor=rgb(white,on ? 0.28:0.07)
        clock?.invalidate();clock=nil
        if on {
            guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else{return}
            started=ProcessInfo.processInfo.systemUptime
            let timer=Timer(timeInterval:1/60,repeats:true){[weak self] _ in self?.step()}
            RunLoop.main.add(timer,forMode:.common);clock=timer
        }else{picture.contents=preview?.still}
    }
    // One frame at a time. A slow scene drops frames instead of queueing them.
    private func step(){
        // Scrolling or switching windows can move the card without an exit event.
        guard let window,window.isKeyWindow,visibleRect.contains(convert(window.mouseLocationOutsideOfEventStream,from:nil)) else{hover(false);return}
        guard !busy,let preview else{return}
        busy=true
        let p=preview.scene.project
        let beats=(ProcessInfo.processInfo.systemUptime-started)*p.tempo/60
        let time=(preview.time+beats).truncatingRemainder(dividingBy:p.length)
        motion.async{[weak self] in
            let frame=preview.scene.render(time,size:480)
            DispatchQueue.main.async{
                guard let self else{return}
                self.busy=false
                guard self.hovering else{return}
                CATransaction.begin();CATransaction.setDisableActions(true)
                self.picture.contents=frame
                CATransaction.commit()
            }
        }
    }
    override func mouseDown(with e:NSEvent){}
    override func mouseUp(with e:NSEvent){
        if bounds.contains(convert(e.locationInWindow,from:nil)) {open?()}
    }
    override func keyDown(with e:NSEvent){
        if [36,49,76].contains(e.keyCode) {open?()}else{super.keyDown(with:e)}
    }
    override func accessibilityPerformPress()->Bool {open?();return true}
}

// Starts an empty project, as ⌘N does. It stays in place while the grid scrolls.
final class NewProjectButton:NSView {
    static let size=NSSize(width:128,height:34)
    var start:(()->Void)?
    private var hovering=false {didSet{needsDisplay=true}}
    private var held=false {didSet{needsDisplay=true}}
    override init(frame:NSRect){
        super.init(frame:frame)
        toolTip="Start an empty project  ·  ⌘N"
        setAccessibilityElement(true);setAccessibilityRole(.button)
        setAccessibilityLabel("New Project")
    }
    required init?(coder:NSCoder){fatalError()}
    override var isFlipped:Bool{true}
    // Tab reaches it. A click leaves the focus where it was, as on any Mac button.
    override var acceptsFirstResponder:Bool{NSApp.currentEvent?.type != .leftMouseDown}
    override var focusRingMaskBounds:NSRect{bounds}
    override func drawFocusRingMask(){NSBezierPath(roundedRect:bounds,xRadius:7,yRadius:7).fill()}
    override func draw(_ dirty:NSRect){
        box(bounds,held ? mix(violet,ground,0.2):hovering ? mix(violet,0xffffff,0.35):violet,7)
        symbol("plus",22,bounds.midY,12,ground)
        text("New Project",36,bounds.midY,13,ground,.semibold)
    }
    override func updateTrackingAreas(){
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect:.zero,options:[.activeInKeyWindow,.mouseEnteredAndExited,.inVisibleRect],owner:self))
    }
    override func mouseEntered(with e:NSEvent){hovering=true}
    override func mouseExited(with e:NSEvent){hovering=false}
    private func inside(_ e:NSEvent)->Bool {bounds.contains(convert(e.locationInWindow,from:nil))}
    override func mouseDown(with e:NSEvent){held=true}
    override func mouseDragged(with e:NSEvent){held=inside(e)}
    override func mouseUp(with e:NSEvent){held=false;if inside(e) {press()}}
    override func keyDown(with e:NSEvent){
        if [36,49,76].contains(e.keyCode) {press()}else{super.keyDown(with:e)}
    }
    override func accessibilityPerformPress()->Bool {press();return true}
    private func press(){
        start?()
        // The pointer may have moved on while a question about unsaved changes was up.
        if let window {hovering=bounds.contains(convert(window.mouseLocationOutsideOfEventStream,from:nil))}
    }
}

final class HomeView:NSView {
    private final class Grid:NSView {override var isFlipped:Bool{true}}
    // Finished stills survive closing the screen. A newer save replaces its own.
    private static var finished=[URL:(edited:Date,preview:ProjectPreview)]()
    unowned let editor:Editor
    private(set) var cards=[ProjectCard]()
    private(set) var loaded=false
    let create=NewProjectButton()
    private let scroll=NSScrollView(),grid=Grid()
    private let reader=DispatchQueue(label:"studio.cabin.library",qos:.userInitiated,autoreleaseFrequency:.workItem)
    private let motion=DispatchQueue(label:"studio.cabin.library.motion",qos:.userInitiated,autoreleaseFrequency:.workItem)
    private let logoArea=Editor.logoArea
    private var overLogo=false
    init(_ editor:Editor){
        self.editor=editor
        super.init(frame:editor.bounds)
        autoresizingMask=[.width,.height]
        wantsLayer=true
        scroll.drawsBackground=false;scroll.hasVerticalScroller=true
        scroll.scrollerStyle = .overlay;scroll.automaticallyAdjustsContentInsets=false
        scroll.documentView=grid
        create.start={[weak self] in self?.editor.newProject()}
        addSubview(create);addSubview(scroll)
    }
    required init?(coder:NSCoder){fatalError()}
    override var isFlipped:Bool{true}
    override var isOpaque:Bool{true}
    override var acceptsFirstResponder:Bool{true}
    func reload(_ folders:[URL]=Library.folders,_ paths:[String]=Library.remembered){
        reader.async{[weak self] in
            let files=Library.files(folders,paths)
            DispatchQueue.main.async{self?.show(files)}
        }
    }
    private func show(_ files:[SavedProject]){
        cards.forEach{$0.removeFromSuperview()}
        let names=Dictionary(grouping:files,by:\.name)
        cards=files.map{ file in
            // Name the folder only where two projects would look the same.
            let folder=names[file.name]!.count>1 ? file.url.deletingLastPathComponent().lastPathComponent:nil
            let card=ProjectCard(file,detail:folder,motion:motion)
            card.open={[weak self] in self?.editor.openFromHome(file.url)}
            grid.addSubview(card)
            return card
        }
        loaded=true;needsLayout=true;needsDisplay=true
        // Tab goes round the button and the projects, never to the editor below.
        let stops=[create]+cards
        nextKeyView=create
        for (stop,next) in zip(stops,stops.dropFirst()+[create]) {stop.nextKeyView=next}
        for card in cards {
            let file=card.project
            if let done=HomeView.finished[file.url],done.edited==file.edited {card.preview=done.preview;continue}
            // A file that cannot be read keeps an empty frame. Opening it explains why.
            reader.async{[weak card] in
                guard card != nil,let preview=try? ProjectPreview(file.url) else{return}
                DispatchQueue.main.async{
                    HomeView.finished[file.url]=(file.edited,preview)
                    card?.preview=preview
                }
            }
        }
    }
    override func layout(){
        super.layout()
        let top=editor.top,pad=48.0,gap=30.0,margin=38.0
        scroll.frame=R(x:0,y:top,width:bounds.width,height:max(0,bounds.height-top))
        let w=bounds.width,size=NewProjectButton.size
        create.frame=R(x:w-18-size.width,y:14,width:size.width,height:size.height)
        let room:Double=Double(w)-2*pad+gap,columns=max(2,Int(room/(212+gap)))
        let side=floor((w-2*pad-gap*Double(columns-1))/Double(columns))
        let row=side+ProjectCard.caption+18
        for (i,card) in cards.enumerated() {
            card.frame=R(x:pad+Double(i%columns)*(side+gap),y:margin+Double(i/columns)*row,width:side,height:side+ProjectCard.caption)
        }
        let rows=(cards.count+columns-1)/columns
        grid.frame=R(x:0,y:0,width:w,height:max(scroll.frame.height,margin+Double(rows)*row+20))
    }
    override func draw(_ dirty:NSRect){
        box(bounds,ground)
        if overLogo {box(logoArea,white,8,0.06)}
        drawLogo()
        if loaded && cards.isEmpty {
            text("No saved projects yet",bounds.midX,bounds.midY-10,15,soft,.medium,0.5)
            text("Projects you save appear here",bounds.midX,bounds.midY+14,12,dim,.regular,0.5)
        }
    }
    override func updateTrackingAreas(){
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect:logoArea,options:[.activeInKeyWindow,.mouseEnteredAndExited],owner:self))
    }
    override func mouseEntered(with e:NSEvent){overLogo=true;needsDisplay=true}
    override func mouseExited(with e:NSEvent){overLogo=false;needsDisplay=true}
    // Every event stops here. The editor underneath is this view's next responder.
    override func mouseDown(with e:NSEvent){
        if logoArea.contains(convert(e.locationInWindow,from:nil)) {editor.closeHome()}
    }
    override func mouseDragged(with e:NSEvent){}
    override func mouseUp(with e:NSEvent){}
    override func rightMouseDown(with e:NSEvent){}
    override func scrollWheel(with e:NSEvent){}
    override func magnify(with e:NSEvent){}
    override func keyUp(with e:NSEvent){}
    override func keyDown(with e:NSEvent){
        if e.keyCode==53 {editor.closeHome()}
        else if e.keyCode==48 {
            if e.modifierFlags.contains(.shift) {window?.selectPreviousKeyView(nil)}else{window?.selectNextKeyView(nil)}
            if let card=window?.firstResponder as? ProjectCard {card.scrollToVisible(card.bounds.insetBy(dx:0,dy:-16))}
        }
    }
}

func drawLogo(){
    logo(30,31,32);text("Cabin",55,30,21,white,.bold)
    text("STUDIO",120,32,11,violet,.bold,0,true)
}
extension Editor {
    static let logoArea=R(x:8,y:9,width:162,height:44)
    func toggleHome(){if home==nil {showHome()}else{closeHome()}}
    func showHome(){
        guard home==nil,!perform else{return}
        if playing {play()}
        if !held.isEmpty {release()}
        drag=nil;pointer=P(x:-1,y:-1)
        let view=HomeView(self)
        home=view;addSubview(view)
        // The editor adds its own planes to the same layer. Stay above them.
        view.layer?.zPosition=1000
        window?.makeFirstResponder(view)
        window?.invalidateCursorRects(for:self);NSCursor.arrow.set()
        redraw();view.reload()
    }
    func closeHome(){
        guard let view=home else{return}
        home=nil;view.removeFromSuperview();leftHome=true
        window?.makeFirstResponder(self)
        window?.invalidateCursorRects(for:self)
        invalidate()
    }
    func newProject(){replace(Project(name:"Untitled"))}
    // The open project returns as it was left, unsaved edits and undo included.
    func openFromHome(_ url:URL){
        if url.standardizedFileURL==file?.standardizedFileURL {closeHome()}else{load(url)}
    }
}

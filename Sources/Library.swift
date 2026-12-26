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
        let found=folders.flatMap{
            (try? FileManager.default.contentsOfDirectory(at:$0,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)) ?? []
        }.filter{$0.pathExtension.lowercased()=="cabin"}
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
        let columns=max(2,Int((w-2*pad+gap)/(212+gap)))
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

// `--screens --home-ui`: the grid, its stills and every way in and out of it.
func homeUI(_ e:Editor)throws {
    let root=FileManager.default.temporaryDirectory.appendingPathComponent("cabin-home-\(UUID().uuidString)")
    let a=root.appendingPathComponent("Documents"),b=root.appendingPathComponent("Downloads"),c=root.appendingPathComponent("Elsewhere")
    defer{try? FileManager.default.removeItem(at:root)}
    for dir in [a,b,c] {try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)}
    var age=0.0
    func put(_ data:Data,_ dir:URL,_ name:String)throws {
        let url=dir.appendingPathComponent(name)
        try data.write(to:url);age+=60
        try FileManager.default.setAttributes([.modificationDate:Date(timeIntervalSinceNow:-age)],ofItemAtPath:url.path)
    }
    func json(_ p:Project)throws->Data {try JSONEncoder().encode(p)}
    try put(json(.latticeDemo()),a,"Lattice.cabin")
    try put(json(.loomDemo()),b,"Loom.cabin")
    try put(json(.beat(1)),b,"Lattice.cabin")
    try put(json(.helixDemo()),c,"Helix.cabin")
    try put(json(.supernova()),a,"Supernova.cabin")
    try put(json(.beat()),c,"Unlisted.cabin")
    try put(Data("not a project".utf8),a,"Broken.cabin")
    try put(Data("ignored".utf8),a,"Notes.txt")
    // One path is also in a listed folder, one is gone.
    let paths=[c.appendingPathComponent("Helix.cabin").path,a.appendingPathComponent("Lattice.cabin").path,c.appendingPathComponent("Gone.cabin").path]
    precondition(Library.files([a,b],paths).map(\.name)==["Lattice","Loom","Lattice","Helix","Supernova","Broken"])
    func wait(_ what:String,_ done:()->Bool){
        let limit=Date(timeIntervalSinceNow:30)
        while !done() {precondition(Date()<limit,what);RunLoop.main.run(until:Date(timeIntervalSinceNow:0.02))}
    }
    func mouse(_ type:NSEvent.EventType,_ at:P,_ clicks:Int=1)->NSEvent {
        NSEvent.mouseEvent(with:type,location:at,modifierFlags:[],timestamp:e.now,windowNumber:e.window!.windowNumber,context:nil,eventNumber:0,clickCount:clicks,pressure:1)!
    }
    // Send the click wherever the window would, so a covered target fails.
    func click(_ at:P,_ clicks:Int=1){
        let target=e.window!.contentView!.hitTest(e.window!.contentView!.superview!.convert(at,from:nil))!
        target.mouseDown(with:mouse(.leftMouseDown,at,clicks));target.mouseUp(with:mouse(.leftMouseUp,at,clicks))
    }
    func shot(_ name:String)throws {
        let rep=e.bitmapImageRepForCachingDisplay(in:e.bounds)!
        e.cacheDisplay(in:e.bounds,to:rep);try png(rep.cgImage!,"build/\(name).png")
    }
    // Small enough that the last card has to be scrolled to.
    e.window!.setContentSize(NSSize(width:1024,height:704))
    let logo=e.convert(P(x:Editor.logoArea.midX,y:Editor.logoArea.midY),to:nil)
    func open()->HomeView {
        e.displayIfNeeded();try! shot("HomeEditor")
        click(logo)
        let view=e.home!
        view.reload([a,b],paths)
        wait("cards"){view.cards.count==6 && view.cards[0].project.url.path.contains(root.lastPathComponent)}
        wait("stills"){view.cards.filter{$0.preview != nil}.count==5}
        view.layoutSubtreeIfNeeded()
        return view
    }
    e.play();precondition(e.playing)
    let begun=Date()
    var view=open()
    print("Five project stills",Date().timeIntervalSince(begun))
    precondition(!e.playing && e.window!.firstResponder===view)
    precondition(view.cards.map(\.detail)==["Documents",nil,"Downloads",nil,nil,nil] && view.cards[5].preview==nil)
    for card in view.cards.dropLast() {precondition(ProjectPreview.detail(card.preview!.still)>20,card.project.name)}
    for (i,card) in view.cards.enumerated() {
        precondition(card.frame.minX>=0 && card.frame.maxX<=e.width && view.cards.dropFirst(i+1).allSatisfy{!$0.frame.intersects(card.frame)})
    }
    try shot("Home")
    // Editing commands wait. Opening another project does not.
    let menu=NSApp.mainMenu!,host=NSApp.delegate as! Host
    func allowed(_ name:String)->Bool {
        host.validateMenuItem(menu.items.compactMap(\.submenu).flatMap(\.items).first{$0.title==name}!)
    }
    precondition(!allowed("Undo") && !allowed("Play / Pause") && !allowed("Save") && allowed("Open…") && allowed("New Project"))
    // Neither keys nor clicks on empty space reach the editor below.
    let before=e.p
    func key(_ code:UInt16,_ name:String,_ flags:NSEvent.ModifierFlags=[])->NSEvent {
        NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:e.now,windowNumber:e.window!.windowNumber,context:nil,characters:name,charactersIgnoringModifiers:name,isARepeat:false,keyCode:code)!
    }
    view.keyDown(with:key(49," "));click(P(x:12,y:300))
    precondition(!e.playing && e.p==before && e.home===view)
    // The logo and Escape both return to the same project.
    click(logo);precondition(e.home==nil && e.p==before && e.window!.firstResponder===e && allowed("Undo"))
    view=open();view.keyDown(with:key(53,"\u{1b}"));precondition(e.home==nil && e.p==before)
    // A card opens its own file.
    view=open()
    let card=view.cards[1]
    click(card.convert(P(x:card.bounds.midX,y:card.bounds.width/2),to:nil))
    precondition(e.home==nil && e.file==card.project.url && e.p.name==Project.loomDemo().name)
    // Returning to the open project keeps edits that are not saved yet.
    e.edit{$0.tempo=77}
    view=open();view.cards[1].open?()
    precondition(e.home==nil && e.p.tempo==77 && e.dirty)
    e.restore()
    // New Project starts an empty one, by mouse and by keyboard. It keeps clear
    // of the logo and the grid, and Tab goes to it first.
    func fresh()->Bool {e.home==nil && e.file==nil && !e.dirty && e.p.name=="Untitled" && e.p.tracks.allSatisfy{$0.midi?.notes.isEmpty != false}}
    view=open()
    let create=view.create,middle=create.convert(P(x:create.bounds.midX,y:create.bounds.midY),to:nil)
    precondition(view.bounds.contains(create.frame) && create.frame.maxY<e.top && !create.frame.intersects(Editor.logoArea))
    precondition(create.accessibilityLabel()=="New Project" && create.accessibilityRole() == .button)
    func tab(_ flags:NSEvent.ModifierFlags=[])->NSResponder? {
        e.window!.firstResponder!.keyDown(with:key(48,"\t",flags));return e.window!.firstResponder
    }
    func shown(_ card:ProjectCard)->Bool {card.enclosingScrollView!.documentVisibleRect.contains(card.frame)}
    precondition(tab()===create && tab()===view.cards[0] && tab(.shift)===create && !shown(view.cards[5]))
    precondition(tab(.shift)===view.cards[5] && shown(view.cards[5]) && tab()===create && tab()===view.cards[0] && shown(view.cards[0]))
    click(middle);precondition(fresh() && e.window!.firstResponder===e)
    // The second half of a double click does not reach the editor. A new click does.
    e.displayIfNeeded()
    let loop=e.zones.first{$0.help.hasPrefix("Loop arrangement")}!.rect,spot=e.convert(P(x:loop.midX,y:loop.midY),to:nil),loops=e.p.loops
    click(spot,2);precondition(e.p.loops==loops)
    click(spot);precondition(e.p.loops != loops);e.restore()
    e.load(a.appendingPathComponent("Supernova.cabin"));precondition(!fresh())
    view=open();view.create.keyDown(with:key(36,"\r"));precondition(fresh())
    view=open();precondition(view.create.accessibilityPerformPress() && fresh())
    // An empty library says so.
    e.showHome();e.home!.reload([c.appendingPathComponent("None")],[])
    wait("empty"){e.home!.loaded && e.home!.cards.isEmpty}
    try shot("HomeEmpty");e.closeHome()
    print("Projects screen passed")
}

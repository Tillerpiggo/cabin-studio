import AppKit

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

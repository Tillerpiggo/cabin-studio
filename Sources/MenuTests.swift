import AppKit

// A window with the open menu over it, as it would be on screen.
func menuPicture(_ name:String,_ base:CGImage,_ frame:R,_ menu:StudioMenu?)throws {
    let panels=menu?.panels ?? [],scale=Double(base.width)/frame.width
    let all=panels.reduce(frame){$0.union($1.frame.insetBy(dx:-14,dy:-14))}
    let ctx=CGContext(data:nil,width:Int(all.width*scale),height:Int(all.height*scale),bitsPerComponent:8,bytesPerRow:Int(all.width*scale)*4,space:rgbSpace,bitmapInfo:flags)!
    ctx.setFillColor(rgb(0x08090c));ctx.fill(R(x:0,y:0,width:all.width*scale,height:all.height*scale))
    func place(_ r:R)->R {R(x:(r.minX-all.minX)*scale,y:(r.minY-all.minY)*scale,width:r.width*scale,height:r.height*scale)}
    ctx.draw(base,in:place(frame))
    for panel in panels {
        let view=panel.view,rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds,to:rep)
        ctx.saveGState()
        ctx.setShadow(offset:CGSize(width:0,height:-7*scale),blur:26*scale,color:CGColor(gray:0,alpha:0.62))
        ctx.draw(rep.cgImage!,in:place(panel.frame));ctx.restoreGState()
    }
    try png(ctx.makeImage()!,"build/\(name).png")
}
// The studio's menus, the ways to add things, and the library, by real events.
func menuUI(_ e:Editor,_ capture:(String)throws->Void)throws {
    func check(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Menus: "+what)};print("ok  "+what)}
    func paint(_ v:NSView) {let rep=v.bitmapImageRepForCachingDisplay(in:v.bounds)!;v.cacheDisplay(in:v.bounds,to:rep)}
    func event(_ type:NSEvent.EventType,_ pt:P,_ v:NSView,_ clicks:Int=1)->NSEvent {
        NSEvent.mouseEvent(with:type,location:v.convert(pt,to:nil),modifierFlags:[],timestamp:0,windowNumber:v.window!.windowNumber,context:nil,eventNumber:0,clickCount:clicks,pressure:1)!
    }
    func click(_ pt:P,_ v:NSView) {v.mouseDown(with:event(.leftMouseDown,pt,v));v.mouseUp(with:event(.leftMouseUp,pt,v));paint(v)}
    func rightClick(_ pt:P,_ v:NSView) {v.rightMouseDown(with:event(.rightMouseDown,pt,v));paint(v)}
    func find(_ help:String,_ zones:[Zone])throws->P {
        guard let z=zones.last(where:{$0.help.contains(help)}) else{throw Problem("No control: "+help)}
        return P(x:z.rect.midX,y:z.rect.midY)
    }
    func snap(_ name:String)throws {
        try capture(name)
        let file=URL(fileURLWithPath:"build/\(name).png")
        guard let image=NSBitmapImageRep(data:try Data(contentsOf:file))?.cgImage,let w=e.window else{throw Problem("No picture")}
        try menuPicture(name,image,w.convertToScreen(e.convert(e.bounds,to:nil)),e.activeMenu)
    }
    func shot(_ v:Desk,_ name:String)throws {
        v.printing=true;defer{v.printing=false}
        let rep=v.bitmapImageRepForCachingDisplay(in:v.bounds)!;v.cacheDisplay(in:v.bounds,to:rep)
        try menuPicture(name,rep.cgImage!,v.window!.convertToScreen(v.convert(v.bounds,to:nil)),e.activeMenu)
    }
    func fit() {StudioMenu.room=e.window!.convertToScreen(e.convert(e.bounds,to:nil))}
    Galaxy.pressed=false
    e.saved=e.p;e.replace(.fxDemo());e.seek(6.6);paint(e);fit()

    click(try find("Add a track",e.zones),e)
    e.activeMenu?.open(["3D"]);try snap("MenuTrack")
    e.activeMenu?.search("dr");try snap("MenuTrackSearch");e.activeMenu?.close()
    let host=e.p.tracks.firstIndex{$0.instrument==helixID}!
    e.selectLane(host);e.rackTop=9;e.redraw();paint(e)
    click(try find("Insert an effect after",e.zones),e)
    e.activeMenu?.open(["Duplicate","Echo"]);try snap("MenuEffect");e.activeMenu?.close()
    let row=e.strips.firstIndex{$0.track==host && $0.parameter==nil}!
    let y=e.laneStart+(Double(row-e.trackTop)-e.trackFraction+0.5)*e.arrangementRow
    rightClick(P(x:90,y:y),e);e.activeMenu?.open(["Instrument","Shapes"]);try snap("MenuTrackRow")
    e.activeMenu?.open(["More"]);try snap("MenuTrackMore");e.activeMenu?.close()
    rightClick(P(x:e.timelineX+200,y:y),e);e.activeMenu?.open(["Quantize"]);try snap("MenuRegion");e.activeMenu?.close()
    for (w,h,name) in [(1400.0,880.0,"Shelf"),(1024,704,"ShelfSmall")] {
        e.window?.setContentSize(NSSize(width:w,height:h));e.shelves=Shelves();e.redraw();paint(e)
        try snap(name)
        e.showInLibrary(4);paint(e);try snap(name+"Open")
        e.showShelf(1);paint(e);try snap(name+"Effects")
        e.showShelf(0);e.startSearch();e.shelves.field!.stringValue="mirr";e.searchLibrary("mirr");paint(e);try snap(name+"Search")
        e.searchLibrary("");e.endSearch()
        // The pointer over a row and over a closed group.
        e.pointer=P(x:120,y:e.top+150);e.redraw();try snap(name+"Hover");e.pointer=P(x:-1,y:-1)
    }
    // Every line about something fits the narrowest library.
    func long(_ s:String)->Double {(s as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:10.5,weight:.medium)]).width}
    let lines=instruments.indices.map{Catalog.about($0)}+fxKinds.indices.map{Catalog.about(effect:$0)}
    for s in lines where long(s)>141 {print("too long",Int(long(s)),s)}
    e.window?.setContentSize(NSSize(width:1400,height:880));e.redraw();paint(e);fit()
    e.selectLane(host);e.openDock(host);paint(e)
    click(try find("Assign visual effects",e.zones),e);e.activeMenu?.open(["E4"]);try snap("MenuMap");e.activeMenu?.close()
    click(try find("Set BPM",e.zones),e);e.activeMenu?.open(["Metronome"]);try snap("MenuTempo");e.activeMenu?.close()
    click(try find("Choose a pattern",e.zones),e);e.activeMenu?.open(["Instruments"]);try snap("MenuDemos");e.activeMenu?.close()
    let n=e.p.tracks[host].midi!.notes.first{$0.pitch==64}!
    rightClick(P(x:e.keyArea.minX+(n.start+n.duration/2-e.rollStart)*e.rollScale,y:e.keyArea.maxY-(Double(n.pitch)+0.5-e.keyOffset)*e.pitchStep),e)
    e.activeMenu?.open(["Move"]);try snap("MenuNote");e.activeMenu?.close()
    rightClick(P(x:e.timelineX+300,y:e.bottom+50),e);try snap("MenuRuler");e.activeMenu?.close()
    e.openPlugin(host);let view=e.plugins[e.p.tracks[host].midi!.id]!.view;paint(view)
    click(try find("Choose what each MIDI note does",view.zones),view);e.activeMenu?.open(["C4"]);try shot(view,"MenuPluginMap");e.activeMenu?.close()
    click(P(x:try find("Next preset",view.zones).x-100,y:try find("Next preset",view.zones).y),view);try shot(view,"MenuPluginPreset");e.activeMenu?.close()
    e.toggleMixer();let board=e.mixerPanel!.board
    board.window?.setContentSize(NSSize(width:760,height:430));paint(board)
    click(try find("Insert an effect on",board.zones),board);e.activeMenu?.open(["Look","Light"]);try shot(board,"MenuMixer");e.activeMenu?.close()
    e.toggleMixer();for panel in e.plugins.values {panel.close()}
    _=check
}

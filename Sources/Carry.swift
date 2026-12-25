import AppKit

// Dragging out of the library. An instrument always becomes a new track where
// it lands, and an effect joins the track under it. Nothing changes until the
// button is released, and a press without a drag still loads the item.
struct Carry {
    let kind:Int,effect:Bool
    var moved=false
}
// Where a new track goes in the tree, and the line that shows it.
struct DropSpot:Equatable {
    let folder:UUID?,index:Int,line:Double,depth:Int
}
extension Track {
    // The silent instruments that are played with pads.
    static func visual(_ i:Int)->Track {
        Track(name:instruments[i],color:Staging.of(i)?.color ?? (i==helixID || i==riftID || i==masqueID || i==solidsID ? 4:i==loomID ? 6:i==popID ? 3:0),instrument:i,volume:1,midi:Part(sound:-1))
    }
}
extension Editor {
    func source(_ r:R,_ help:String,_ item:Carry){
        zone(r,help){pt,first in
            if first {self.carry=item;return}
            guard self.carry != nil else{return}
            if hypot(pt.x-self.origin.x,pt.y-self.origin.y)>4 {self.carry?.moved=true}
            self.showGhost()
        }
    }
    func finishCarry(_ pt:P){
        guard let c=carry else{return}
        let spot=dropSpot(pt),row=effectTarget(pt)
        dropCarry()
        if !c.moved {
            if c.effect {addEffect(c.kind,on:selected)}else{choose(c.kind)}
        }else if c.effect {
            if let row {addEffect(c.kind,on:row)}else{message("Drop an effect on a track to insert it there")}
        }else if let spot {addTrack(c.kind,at:spot)}
        else{message("Drop an instrument on the tracks to add it")}
    }
    func dropCarry(){carry=nil;drag=nil;display.ghost.isHidden=true;display.ghost.contents=nil;redraw()}

    func addTrack(_ i:Int,at spot:DropSpot){
        // Rift bends everything on stage, so a project has one.
        if i==riftID,let r=p.tracks.firstIndex(where:{$0.instrument==riftID}) {
            openDock(r);message("Rift is already in this project");return
        }
        let r=p.tracks.count
        var fresh=Track.visual(i)
        if !fresh.visualFX {fresh=Track(name:instruments[i],color:r%tones.count,instrument:i,midi:Part())}
        edit{q in q.tracks.append(fresh);q.place(.lane(r),in:spot.folder,at:spot.index)}
        if let id=spot.folder {folded.remove(id);rebuildStrips()}
        all=false;openDock(r)
        message("Added \(fresh.name) · ⌘K for Musical Typing · R to record")
    }

    private func rowTop(_ i:Int)->Double {laneStart+(Double(i-trackTop)-trackFraction)*arrangementRow}
    // The upper edge of a row inserts above it and the rest inserts below. A
    // track keeps its automation and effects, so the line goes under them.
    func dropSpot(_ pt:P)->DropSpot? {
        guard !perform,pt.x>=0,pt.x<width else{return nil}
        let end=p.children(nil).count
        guard arranging else{return pt.y>=bottom && pt.y<height-26 ? DropSpot(folder:nil,index:end,line:0,depth:0):nil}
        guard pt.y>=laneStart,pt.y<dockY else{return nil}
        guard let i=rowAt(pt) else{return DropSpot(folder:nil,index:end,line:rowTop(strips.count),depth:0)}
        var node=strips[i].node
        if let r=strips[i].track,let host=p.hostIndex(r) {node = .lane(host)}
        guard let head=strips.firstIndex(where:{$0.node==node && $0.parameter==nil}),
              let place=p.children(p.parent(node)).firstIndex(of:node) else{return nil}
        let folder=p.parent(node),depth=strips[head].depth
        if i==head && (pt.y-rowTop(i))/arrangementRow<0.25 {
            return DropSpot(folder:folder,index:place,line:rowTop(i),depth:depth)
        }
        if case .stack(let id)=node,!folded.contains(id) {
            return DropSpot(folder:id,index:0,line:rowTop(head+1),depth:depth+1)
        }
        var next=head+1
        while next<strips.count,strips[next].depth>depth {next+=1}
        return DropSpot(folder:folder,index:place+1,line:rowTop(next),depth:depth)
    }
    // Any row of a track accepts an effect. Rift cannot take one.
    func effectTarget(_ pt:P)->Int? {
        guard !perform,pt.x>=0,pt.x<width,let i=rowAt(pt) else{return nil}
        return strips[i].track
    }
    func drawDropSpot(_ base:Double){
        guard let c=carry,c.moved else{return}
        if c.effect {
            guard let r=effectTarget(pointer),let i=strips.firstIndex(where:{$0.track==r && $0.parameter==nil}) else{return}
            let x=nestX(strips[i].depth),top=max(laneStart,rowTop(i))
            outline(R(x:x,y:top,width:width-22-x,height:min(base,rowTop(i)+arrangementRow-3)-top),violet,5,1,2)
        }else if let spot=dropSpot(pointer) {
            let x=nestX(spot.depth),y=clamp(spot.line-2,laneStart,base-3)
            box(R(x:x,y:y-1,width:width-22-x,height:3),violet,1.5)
            box(R(x:x-4,y:y-4,width:9,height:9),violet,4.5)
        }
    }

    // MARK: Overlays
    private var ghostRect:R {
        let size=NSSize(width:168,height:48)
        return R(origin:P(x:clamp(pointer.x+12,4,width-size.width-4),y:clamp(pointer.y+10,4,height-size.height-4)),size:size)
    }
    private func drawGhost(_ c:Carry,_ r:R){
        box(r,button,8);outline(r,violet,8,0.8)
        let art=R(x:r.minX+7,y:r.minY+7,width:34,height:34)
        if c.effect {
            let kind=fxKinds[c.kind],tint=tones[kind.color]
            box(art,tint,6,0.18);symbol(kind.icon,art.midX,art.midY,15,tint)
        }else{thumbnail(c.kind,art,5)}
        text(c.effect ? fxKinds[c.kind].name:instruments[c.kind],art.maxX+10,r.midY,12.5,white,.semibold,0,false,r.maxX-art.maxX-18)
    }
    func showGhost(){
        guard let c=carry,c.moved else{return}
        let g=display.ghost,r=ghostRect
        CATransaction.begin();CATransaction.setDisableActions(true)
        if g.contents==nil {
            g.contents=plate(R(origin:.zero,size:r.size),button){drawGhost(c,R(origin:.zero,size:r.size))}?.image
            g.cornerRadius=8;g.masksToBounds=true
        }
        g.frame=convertToLayer(r);g.isHidden=false
        g.opacity=(c.effect ? effectTarget(pointer) != nil:dropSpot(pointer) != nil) ? 0.96:0.55
        CATransaction.commit()
    }
    // The countdown sits on the stage, or over the tracks when they fill the window.
    private var countArea:R {tracksOnly && !perform ? R(x:0,y:top,width:width,height:height-top-26):stageRect}
    private var countSize:Double {floor(min(countArea.width,countArea.height)*0.5)}
    func showCount(){
        let d=display.count
        guard lead>0,playing else{d.isHidden=true;return}
        let area=countArea,size=countSize
        let font=NSFont.systemFont(ofSize:size,weight:.bold),tall=ceil(font.ascender-font.descender+font.leading)
        d.isHidden=false
        if d.fontSize != size || d.font==nil {d.font=font;d.fontSize=size;d.foregroundColor=rgb(white)}
        d.string=String(Int(ceil(lead)))
        // Center the digit itself. Its line is taller than it looks.
        d.frame=convertToLayer(R(x:area.minX,y:area.midY-font.ascender+font.capHeight/2,width:area.width,height:tall))
        // Bright on the click, softer by the next one.
        d.opacity=Float(0.35+0.65*pow(1-(ceil(lead)-lead),1.5))
    }
    // Saved screenshots do not include layers.
    func printOverlays(){
        if lead>0,playing {text(String(Int(ceil(lead))),countArea.midX,countArea.midY,countSize,white,.bold,0.5)}
        if let c=carry,c.moved {drawGhost(c,ghostRect)}
    }
}

// `--screens --record-ui`: R and its countdown, then dragging from the library.
func recordUI(_ e:Editor,_ capture:(String)throws->Void)throws {
    func check(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Record: "+what)};print("ok  "+what)}
    func key(_ code:UInt16,_ s:String)->NSEvent {
        NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:e.now,windowNumber:e.window!.windowNumber,context:nil,characters:s,charactersIgnoringModifiers:s,isARepeat:false,keyCode:code)!
    }
    func paint(){let rep=e.bitmapImageRepForCachingDisplay(in:e.bounds)!;e.cacheDisplay(in:e.bounds,to:rep)}
    func send(_ type:NSEvent.EventType,_ pt:P){
        let event=NSEvent.mouseEvent(with:type,location:e.convert(pt,to:nil),modifierFlags:[],timestamp:e.now,windowNumber:e.window!.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
        switch type {case .leftMouseDown:e.mouseDown(with:event);case .leftMouseDragged:e.mouseDragged(with:event);default:e.mouseUp(with:event)}
        paint()
    }
    func wait(_ what:String,_ done:()->Bool)throws {
        let limit=Date(timeIntervalSinceNow:6)
        while !done() {
            if Date()>limit {throw Problem("Record: timed out, "+what)}
            RunLoop.main.run(until:Date(timeIntervalSinceNow:0.004));e.tick()
        }
    }
    func item(_ name:String)throws->P {
        // Its group may be closed or out of view.
        let effect=name.hasPrefix("Insert "),title=effect ? String(name.dropFirst(7)):name
        e.showInLibrary(effect ? fxKinds.firstIndex{$0.name==title}!:instruments.firstIndex(of:title)!,effect:effect);paint()
        guard let z=e.zones.last(where:{$0.help.contains(name) && $0.help.contains("Drag")}) else{throw Problem("No library item "+name)}
        return P(x:z.rect.midX,y:z.rect.midY)
    }
    // What the app itself shows on top of the panes.
    func layers(_ name:String)throws {
        let ctx=bitmap(1400);ctx.setFillColor(rgb(0x334455));ctx.fill(R(x:0,y:0,width:1400,height:1400))
        ctx.translateBy(x:0,y:1400);ctx.scaleBy(x:1,y:-1)
        // The position counter is there to compare with.
        for l in [e.display.counter,e.display.count,e.display.ghost] where !l.isHidden {
            ctx.saveGState();ctx.translateBy(x:l.frame.minX,y:l.frame.minY);ctx.setAlpha(CGFloat(l.opacity));l.render(in:ctx);ctx.restoreGState()
        }
        try png(ctx.makeImage()!,"build/\(name).png")
    }
    // MARK: countdown
    var p=Project.beat();p.tempo=240;p.bars=4
    e.saved=e.p;e.replace(p);e.addPart();e.saved=e.p;e.seek(2);paint()
    let r=e.selected
    e.countIn=true
    e.keyDown(with:key(15,"r"))
    try check(e.record && e.playing && e.lead==4 && !e.recording,"R starts the countdown")
    var seen=[Int]()
    try wait("countdown"){
        if e.lead>0 {
            let n=Int(ceil(e.lead))
            if seen.last != n {seen.append(n)}
            if e.pos != 2 {seen.append(-1)}
        }
        return e.lead==0
    }
    try check(seen==[4,3,2,1],"it shows 4 3 2 1 while the song waits, got \(seen)")
    try check(e.record && e.recording && e.pos<2.5 && e.display.count.isHidden,"then recording starts at the playhead and the number leaves")
    e.press(r,64,0.8,"a");try wait("note"){e.pos>2.9};e.release("a")
    e.keyDown(with:key(15,"r"))
    let notes=e.p.tracks[r].midi!.notes
    try check(!e.record && e.playing && notes.count==1 && notes[0].start>=2,"R stops recording and playback goes on")
    e.keyDown(with:key(15,"r"))
    try check(e.record && e.lead==0,"during playback R records at once")
    e.stop();e.seek(2)
    e.keyDown(with:key(15,"r"));try wait("count 3"){e.lead<3.2}
    e.press(r,60,0.8,"b");e.release("b")
    try check(e.p.tracks[r].midi!.notes.count==1,"notes played during the countdown are not kept")
    e.layoutDisplay()
    try check(!e.display.count.isHidden && ["3","4"].contains(e.display.count.string as? String ?? ""),"the number is over the stage")
    try layers("CountdownLayer")
    try capture("Countdown")
    e.keyDown(with:key(15,"r"))
    try check(!e.record && !e.playing && e.lead==0 && e.pos==2 && e.display.count.isHidden,"R again cancels and stays put")
    e.keyDown(with:key(15,"r"));e.keyDown(with:key(49," "))
    try check(!e.record && !e.playing && e.lead==0,"Space cancels too")
    e.countIn=false;e.keyDown(with:key(15,"r"))
    try check(e.recording && e.lead==0,"with the countdown off R records at once");e.stop()
    let menu=NSApp.mainMenu!.items.compactMap(\.submenu).flatMap(\.items).first{$0.title=="Record Notes"}!
    try check(menu.keyEquivalent=="r" && menu.keyEquivalentModifierMask==[] && !NSApp.mainMenu!.performKeyEquivalent(with:key(15,"r")) && !e.record,"the menu shows R but leaves the key to the editor")

    // MARK: library
    e.saved=e.p;e.replace(.stackedDemo());e.shelf=0;paint()
    let start=e.p,count=start.tracks.count
    func row(_ test:(Strip)->Bool,_ fraction:Double)->P {
        let i=e.strips.firstIndex(where:test)!
        return P(x:e.timelineX+90,y:e.laneStart+(Double(i-e.trackTop)-e.trackFraction+fraction)*e.arrangementRow)
    }
    func pull(_ name:String,_ to:P)throws {
        let from=try item(name)
        send(.leftMouseDown,from);send(.leftMouseDragged,P(x:from.x+30,y:from.y+10));send(.leftMouseDragged,to)
    }
    let rhythm=start.groups.first{$0.name=="Rhythm"}!.id
    try pull("Orrery",row({$0.track==1},0.5))
    try check(e.p==start && !e.display.ghost.isHidden,"nothing changes until the drop")
    try layers("LibraryDragLayer")
    try capture("LibraryDrag")
    send(.leftMouseUp,e.pointer)
    try check(e.p.tracks.count==count+1 && e.p.tracks[count].instrument==2 && Array(e.p.tracks.prefix(count)).map(\.instrument)==start.tracks.map(\.instrument),"a drop adds a track and changes no other")
    try check(e.p.children(rhythm)==[.lane(0),.lane(1),.lane(count),.lane(2)] && e.selected==count && e.display.ghost.isHidden,"it lands under the row it was dropped on, selected")
    e.restore();try check(e.p==start,"one undo removes it");paint()
    try pull("Clover",row({$0.track==0},0.1));send(.leftMouseUp,e.pointer)
    try check(e.p.children(rhythm).first==Node.lane(count),"the top edge of a row inserts above");e.restore();paint()
    try pull("Prism",row({$0.group==rhythm},0.1));send(.leftMouseUp,e.pointer)
    try check(e.p.children(nil).first==Node.lane(count),"above a stack stays outside it");e.restore();paint()
    try pull("Prism",P(x:e.timelineX+90,y:e.dockY-8));send(.leftMouseUp,e.pointer)
    try check(e.p.children(nil).last==Node.lane(count),"below the rows goes to the end");e.restore();paint()
    try pull("Helix",row({$0.track==3},0.5));send(.leftMouseUp,e.pointer)
    try check(e.p.tracks[count].instrument==helixID && e.p.tracks[count].midi?.sound == -1,"pad instruments arrive silent");e.restore();paint()
    try pull("Orrery",P(x:e.stage.midX,y:e.stage.midY));send(.leftMouseUp,e.pointer)
    try check(e.p==start,"a drop on the stage does nothing")
    try pull("Orrery",row({$0.track==1},0.5));e.keyDown(with:key(53,"\u{1b}"));send(.leftMouseUp,e.pointer)
    try check(e.p==start && e.carry==nil && e.display.ghost.isHidden,"Escape cancels the drag")
    e.all=false;e.selectLane(4);paint()
    let spot=try item("Orrery");send(.leftMouseDown,spot);send(.leftMouseUp,spot)
    try check(e.p.tracks.count==count && e.p.tracks[4].instrument==2,"a click still loads the instrument");e.restore();paint()
    e.shelf=1;paint()
    try pull("Insert Reverb",row({$0.track==3},0.5));send(.leftMouseUp,e.pointer)
    try check(e.p.tracks.count==count+1 && e.p.tracks[count].isFX && e.p.hostIndex(count)==3,"an effect joins the track it is dropped on")
    for panel in e.plugins.values {panel.close()}
    paint()
    e.shelf=0;paint()
    try pull("Orrery",row({$0.track==count},0.5));send(.leftMouseUp,e.pointer)
    let family=e.p.children(e.p.tracks[3].parent)
    try check(e.p.tracks[count+1].host==nil && family.firstIndex(of:.lane(count+1))==family.firstIndex(of:.lane(3))!+1,"a drop on an effect lane adds the track below its instrument")
    e.restore();e.restore();e.shelf=0
    e.saved=e.p;e.replace(.riftDemo());paint()
    let n=e.p.tracks.count
    try pull("Rift",P(x:e.timelineX+90,y:e.dockY-8));send(.leftMouseUp,e.pointer)
    try check(e.p.tracks.count==n && e.p.tracks[e.selected].instrument==riftID,"a second Rift opens the first")
    e.saved=e.p
    print("Recording and library drag passed")
}

import AppKit

// Dragging out of the library. Between rows an instrument becomes a new track,
// and in the middle of a row it takes the place of the one there. An effect
// joins the track under it. Nothing changes until the button is released, and
// a press without a drag still loads the item. Haul.swift finds the place.
struct Carry {
    let kind:Int,effect:Bool
    var moved=false
}
extension Track {
    // The silent instruments that are played with pads.
    static func visual(_ i:Int)->Track {
        Track(name:instruments[i],color:Staging.of(i)?.color ?? (i==helixID || i==riftID || i==masqueID || i==solidsID ? 4:i==loomID ? 6:i==popID ? 3:0),instrument:i,volume:1,midi:Part(sound:-1))
    }
    // Nobody named it, so it goes by its instrument or by the model it shows.
    var unnamed:Bool {name==instrumentName || (fx==nil && instrument==exhibitID && name==Models.title(modelID))}
}
extension Editor {
    func source(_ r:R,_ help:String,_ item:Carry){
        zone(r,help){pt,first in
            if first {self.carry=item;return}
            guard self.carry != nil else{return}
            if hypot(pt.x-self.origin.x,pt.y-self.origin.y)>4 {self.carry?.moved=true}
            self.showCard()
        }
    }
    func finishCarry(_ pt:P){
        guard let c=carry else{return}
        let spot=landing
        dropCarry()
        if !c.moved {
            if c.effect {addEffect(c.kind,on:selected)}else{choose(c.kind)}
            return
        }
        switch spot {
        case .gap(let folder,let mark,_,_):addTrack(c.kind,in:folder,before:mark)
        case .into(let id):addTrack(c.kind,in:id,before:nil)
        case .swap(let r):swapInstrument(r,c.kind)
        case .insert(let host,let mark,_,_),.slot(let host,let mark,_):
            addEffect(c.kind,on:host,at:mark.flatMap{p.rack(host).firstIndex(of:$0)} ?? Int.max)
        default:
            if c.effect,let r=effectTarget(pointer) {_=takesEffects(p.hostIndex(r) ?? r)}
            else{message(c.effect ? "Drop an effect on a track to insert it there":"Drop an instrument on the tracks to add it")}
        }
    }
    func dropCarry(){carry=nil;drag=nil;hideCard();redraw()}
    // The track whose row is under the pointer.
    func effectTarget(_ pt:P)->Int? {
        guard !perform,pt.x>=0,pt.x<width,let i=rowAt(pt) else{return nil}
        return strips[i].track
    }

    func addTrack(_ i:Int,in folder:UUID?,before mark:Node?){
        // Rift bends everything on stage, so a project has one.
        if i==riftID,let r=p.tracks.firstIndex(where:{$0.instrument==riftID}) {
            openDock(r);message("Rift is already in this project");return
        }
        let r=p.tracks.count
        var fresh=Track.visual(i)
        if !fresh.visualFX {fresh=Track(name:instruments[i],color:r%tones.count,instrument:i,midi:Part())}
        edit{q in q.tracks.append(fresh);q.place([.lane(r)],in:folder,before:mark)}
        if let folder {folded.remove(folder);rebuildStrips()}
        all=false;openDock(r);pickLane(r)
        message("Added \(fresh.name) · ⌘K for Musical Typing · R to record")
    }
    // The track keeps its notes, color, sound, knobs and effects.
    func swapInstrument(_ r:Int,_ i:Int){
        let old=p.tracks[r],over=i==riftID || i==masqueID
        if i==riftID,let other=p.tracks.firstIndex(where:{$0.instrument==riftID}) {
            openDock(other);message("Rift is already in this project");return
        }
        if old.instrument==i {openDock(r);message("\(old.name) already plays \(instruments[i])");return}
        guard !over || p.rack(r).isEmpty else{message("Move or remove the effects on \(old.name) before turning it into \(instruments[i])");return}
        edit{q in
            q.tracks[r].instrument=i
            if old.unnamed {q.tracks[r].name=instruments[i]}
        }
        all=false;openDock(r);pickLane(r)
        message("\(instruments[i]) replaced \(old.instrumentName) on \(p.tracks[r].name) · ⌘Z to undo")
    }

    // MARK: Overlays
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
        printCard()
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
        let limit=Date(timeIntervalSinceNow:20)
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
    try pull("Orrery",row({$0.track==1},0.9))
    try check(e.p==start && !e.display.ghost.isHidden,"nothing changes until the drop")
    try layers("LibraryDragLayer")
    try capture("LibraryDrag")
    send(.leftMouseUp,e.pointer)
    try check(e.p.tracks.count==count+1 && e.p.tracks[count].instrument==2 && Array(e.p.tracks.prefix(count)).map(\.instrument)==start.tracks.map(\.instrument),"a drop adds a track and changes no other")
    try check(e.p.children(rhythm)==[.lane(0),.lane(1),.lane(count),.lane(2)] && e.selected==count && e.display.ghost.isHidden,"it lands under the row whose edge it was dropped on, selected")
    e.restore();try check(e.p==start,"one undo removes it");paint()
    try pull("Clover",row({$0.track==0},0.1));send(.leftMouseUp,e.pointer)
    try check(e.p.children(rhythm).first==Node.lane(count),"the top edge of a row inserts above");e.restore();paint()
    try pull("Prism",row({$0.group==rhythm},0.1));send(.leftMouseUp,e.pointer)
    try check(e.p.children(nil).first==Node.lane(count),"above a stack stays outside it");e.restore();paint()
    try pull("Prism",P(x:e.timelineX+90,y:e.dockY-8));send(.leftMouseUp,e.pointer)
    try check(e.p.children(nil).last==Node.lane(count),"below the rows goes to the end");e.restore();paint()
    try pull("Helix",row({$0.track==3},0.9));send(.leftMouseUp,e.pointer)
    try check(e.p.tracks[count].instrument==helixID && e.p.tracks[count].midi?.sound == -1,"pad instruments arrive silent");e.restore();paint()
    // The middle of a row replaces what plays there, and only that.
    try pull("Clover",row({$0.track==3},0.5))
    try check(e.landing == .swap(3) && e.p==start,"the middle of a track row is its instrument");try capture("LibraryReplace")
    send(.leftMouseUp,e.pointer)
    var swapped=start;swapped.tracks[3].instrument=e.p.tracks[3].instrument
    try check(e.p.tracks[3].instrument != start.tracks[3].instrument && e.p==swapped && e.selected==3,"a drop there replaces the instrument and keeps the rest")
    e.restore();try check(e.p==start,"one undo brings the old one back");paint()
    // A track that nobody named goes by what plays on it, also after a model.
    var sea=start;sea.tracks[3].instrument=exhibitID;sea.tracks[3].name=instruments[exhibitID];sea.tracks[3].show("ray")
    e.saved=e.p;e.replace(sea);paint()
    try pull("Clover",row({$0.track==3},0.5));send(.leftMouseUp,e.pointer)
    try check(sea.tracks[3].name=="Manta Ray" && e.p.tracks[3].name=="Clover","a track called after its model gets the name of its new instrument")
    e.saved=e.p;e.replace(start);paint()
    e.positionTracks(0);paint()
    try pull("Orrery",row({$0.group==rhythm},0.5));send(.leftMouseUp,e.pointer)
    try check(e.p.children(rhythm).last==Node.lane(count),"the middle of a stack puts it inside");e.restore();paint()
    try pull("Orrery",P(x:e.stage.midX,y:e.stage.midY));send(.leftMouseUp,e.pointer)
    try check(e.p==start,"a drop on the stage does nothing")
    try pull("Orrery",row({$0.track==1},0.9));e.keyDown(with:key(53,"\u{1b}"));send(.leftMouseUp,e.pointer)
    try check(e.p==start && e.carry==nil && e.display.ghost.isHidden,"Escape cancels the drag")
    e.all=false;e.selectLane(4);paint()
    let spot=try item("Orrery");send(.leftMouseDown,spot);send(.leftMouseUp,spot)
    try check(e.p.tracks.count==count && e.p.tracks[4].instrument==2,"a click still loads the instrument");e.restore();paint()
    e.shelf=1;paint()
    try pull("Insert Reverb",row({$0.track==3},0.5));send(.leftMouseUp,e.pointer)
    try check(e.p.tracks.count==count+1 && e.p.tracks[count].isFX && e.p.hostIndex(count)==3,"an effect joins the track it is dropped on")
    for panel in e.plugins.values {panel.close()}
    paint()
    try pull("Insert Echo",row({$0.track==3},0.5));send(.leftMouseUp,e.pointer);paint()
    try pull("Insert Distort",row({$0.track==count},0.6));send(.leftMouseUp,e.pointer);paint()
    try check(e.p.rack(3).map{e.p.tracks[$0].fx}==[reverbFX,distortFX,echoFX],"an effect dropped on an effect lands after it")
    try pull("Insert Light",row({$0.track==count},0.1));send(.leftMouseUp,e.pointer);paint()
    try check(e.p.rack(3).map{e.p.tracks[$0].fx}==[lightFX,reverbFX,distortFX,echoFX],"at its upper edge it lands before it")
    for _ in 0..<3 {e.restore()}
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

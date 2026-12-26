import AppKit

extension Project {
    // One host with one effect, which plays its twelve actions in turn, four
    // beats each: held for two and left to ring for two.
    static func fxStudy(_ kind:Int,_ host:Int)->Project {
        var p=host==loomID ? Project.loomDemo():host==helixID ? .helixDemo():host==solidsID ? .solidsDemo():host==popID ? .popDemo():Staging.of(host)?.demo() ?? Project.beat(1)
        p=p.forEditing();p.version=5;p.bars=16
        var r=3
        if p.tracks.count<4 {
            p.tracks[0].instrument=host;p.tracks[0].hits=[:];r=0
            for i in 1..<3 {p.tracks[i].mute=true}
        }
        r=p.tracks.firstIndex{$0.instrument==host} ?? 0
        let lane=p.insertEffect(kind,on:r)
        p.tracks[lane].midi?.notes=(0..<12).map{Pitch(pitch:60+$0,start:Double($0)*4+1,duration:1.6,velocity:1)}
        return p
    }
}
extension Project {
    // An instrument between others: Lattice and Passage are behind or in front of
    // it, Solids and Pop too, and the drums stand on the night sky.
    static func crowd(_ host:Int)->Project {
        var p=(try? benchProjects().first{d in d.tracks.contains{$0.instrument==host && d.enabled(d.tracks.firstIndex(of:$0)!)}}) ?? .beat(1)
        p=p.forEditing();p.version=5
        if !p.uses(host) {p.tracks[0].instrument=host;p.tracks[0].mute=false}
        for (id,from) in [(latticeID,Project.latticeDemo()),(solidsID,.solidsDemo()),(popID,.popDemo())] where !p.uses(id) {
            var t=from.tracks.first{$0.instrument==id}!
            t.host=nil;t.parent=nil;t.laneOrder=nil;t.volume=0.9
            p.tracks.append(t)
        }
        // Rows of drums cross in one space, all that plays on a lake shares its sky,
        // and models of one kind light each other. Drawn apart they are solid as
        // ever, but not the same picture.
        let first=p.tracks.indices.first{p.tracks[$0].instrument==host && p.enabled($0)} ?? 0,joined=[0,6,7,8]
        for r in p.tracks.indices {
            p.tracks[r].solo=false
            let id=p.tracks[r].instrument
            if r != first && (joined.contains(id) && (host==0) == (id==0) || id==host && id != exhibitID && Staging.of(id) != nil) {p.tracks[r].mute=true}
        }
        return p
    }
}
// An effect that does nothing must leave the picture as it is, whatever its
// track stands before or behind. So must one that is silent while another plays.
// This catches solid things that turn into ghosts.
func checkPlace(_ id:Int,_ n:Int)throws {
    let plain=Project.crowd(id),r=plain.tracks.indices.first{plain.tracks[$0].instrument==id && plain.enabled($0)}!
    var nothing=plain,silent=plain
    let a=nothing.insertEffect(symmetryFX,on:r)
    nothing.tracks[a].midi?.notes=[Pitch(pitch:64,start:0,duration:plain.length,velocity:1)];nothing.tracks[a].volume=0
    let other=plain.tracks.indices.first{$0 != r && plain.tracks[$0].instrument==(id==latticeID ? solidsID:latticeID)}!
    let b=silent.insertEffect(symmetryFX,on:other);silent.tracks[b].midi?.notes=nothing.tracks[a].midi!.notes;silent.tracks[b].volume=0
    let c=silent.insertEffect(tunnelFX,on:silent.tracks.firstIndex{$0.midi?.id==plain.tracks[r].midi?.id && $0.host==nil} ?? r);silent.tracks[c].midi?.notes=[]
    let was=Scene(plain)
    for (what,p) in [("does nothing",nothing),("is silent",silent)] {
        let scene=Scene(p),far=[2.4,9.1,plain.length*0.7].map{change(pixels(was.render($0,size:n)),pixels(scene.render($0,size:n)))}.max()!
        // Models share a floor, and there their mirror images mix a little.
        let most=id==exhibitID ? 1.5:0.4
        if far>=most {try contact([2.4,9.1,plain.length*0.7].flatMap{[was.render($0,size:n),scene.render($0,size:n)]},2,"build/fx-differs.png")}
        guard far<most else{throw Problem("FX: an effect that \(what) changes \(instruments[id]) among others by \(far)")}
    }
}
// Contact sheets: twelve columns of actions, rows are moments after the note.
func fxSheets() throws {
    if CommandLine.arguments.contains("demo") {try demoSheet();return}
    let args=CommandLine.arguments,at=args.firstIndex(of:"--fx-sheets")!
    let kinds=args.count>at+1 ? args[at+1].split(separator:",").compactMap{Int($0)}:Array(fxKinds.indices)
    let hosts=args.count>at+2 ? args[at+2].split(separator:",").compactMap{Int($0)}:[helixID]
    for host in hosts {for kind in kinds {
        let scene=Scene(Project.fxStudy(kind,host))
        var out=[CGImage]()
        let begin=ProcessInfo.processInfo.systemUptime
        for moment in [0.15,0.6,1.5,2.0,2.7] {
            for j in 0..<12 {out.append(scene.render(Double(j)*4+1+moment,size:240))}
        }
        print(fxKinds[kind].name,instruments[host],"ms per picture",(ProcessInfo.processInfo.systemUptime-begin)*1000/60)
        try contact(out,12,"build/fx-\(fxKinds[kind].name)-\(instruments[host]).png")
    }}
}

// Thirty-two moments of a demo, for looking at the whole phrase at once.
func demoSheet()throws {
    let p=Project.fxDemo(),scene=Scene(p)
    try contact((0..<32).map{scene.render(Double($0)*p.length/32+0.6,size:300)},8,"build/fx-demo.png")
}
// The rack, plugin windows, mixer and sequencer tools, driven by real events.
func rackUI(_ e:Editor,_ capture:(String)throws->Void)throws {
    func check(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Rack: "+what)};print("ok  "+what)}
    func event(_ type:NSEvent.EventType,_ pt:P,_ v:NSView,_ clicks:Int=1,_ mods:NSEvent.ModifierFlags=[])->NSEvent {
        NSEvent.mouseEvent(with:type,location:v.convert(pt,to:nil),modifierFlags:mods,timestamp:0,windowNumber:v.window!.windowNumber,context:nil,eventNumber:0,clickCount:clicks,pressure:1)!
    }
    func paint(_ v:NSView) {let rep=v.bitmapImageRepForCachingDisplay(in:v.bounds)!;v.cacheDisplay(in:v.bounds,to:rep)}
    func click(_ pt:P,_ v:NSView,_ clicks:Int=1,_ mods:NSEvent.ModifierFlags=[]) {
        v.mouseDown(with:event(.leftMouseDown,pt,v,clicks,mods));v.mouseUp(with:event(.leftMouseUp,pt,v,clicks,mods));paint(v)
    }
    func drag(_ a:P,_ b:P,_ v:NSView,_ mods:NSEvent.ModifierFlags=[]) {
        v.mouseDown(with:event(.leftMouseDown,a,v,1,mods))
        for j in 1...4 {let u=Double(j)/4;v.mouseDragged(with:event(.leftMouseDragged,P(x:a.x+(b.x-a.x)*u,y:a.y+(b.y-a.y)*u),v,1,mods))}
        v.mouseUp(with:event(.leftMouseUp,b,v,1,mods));paint(v)
    }
    func find(_ help:String,_ zones:[Zone])throws->P {
        guard let z=zones.last(where:{$0.help.contains(help)}) else{throw Problem("No control: "+help)}
        return P(x:z.rect.midX,y:z.rect.midY)
    }
    func key(_ code:UInt16,_ s:String,_ mods:NSEvent.ModifierFlags=[]) {
        e.keyDown(with:NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:mods,timestamp:0,windowNumber:e.window!.windowNumber,context:nil,characters:s,charactersIgnoringModifiers:s,isARepeat:false,keyCode:code)!)
    }
    func shot(_ v:Desk,_ name:String)throws {
        v.printing=true;defer{v.printing=false}
        let rep=v.bitmapImageRepForCachingDisplay(in:v.bounds)!;v.cacheDisplay(in:v.bounds,to:rep)
        try png(rep.cgImage!,"build/\(name).png")
    }
    PresetStore.memory=[:]
    e.replace(.fxDemo());e.seek(6.6);paint(e)
    let host=e.p.tracks.firstIndex{$0.instrument==helixID}!
    e.selectLane(host);paint(e)
    try capture("Rack")
    let order=e.strips.compactMap(\.track)
    try check(Array(order[(order.firstIndex(of:host)!)...].prefix(4))==[host]+e.p.rack(host),"effects are nested under their instrument")

    // Insert from the shelf, then undo and redo.
    let before=e.p
    e.showInLibrary(reverbFX,effect:true);paint(e);try capture("RackShelf")
    click(try find("Insert Reverb",e.zones),e)
    try check(e.p.rack(host).count==4 && e.p.tracks[e.selected].fx==reverbFX && e.p.version==5,"shelf inserts an effect")
    e.restore();try check(e.p==before,"undo removes it");e.restore(true);try check(e.p.rack(host).count==4,"redo brings it back")
    e.shelf=0
    let reverb=e.p.tracks.firstIndex{$0.fx==reverbFX}!
    for panel in e.plugins.values {panel.close()}

    // Reorder by dragging a slot, bypass, and open a window with a click.
    e.selectLane(reverb);e.rackTop=0;e.redraw();paint(e)
    func slot(_ lane:Int)->R {(e as Board).slotRects.last{$0.lane==lane}!.rect}
    let rack=e.p.rack(host),a=slot(rack[1]),b=slot(rack[0])
    drag(P(x:a.midX,y:a.midY),P(x:b.midX,y:b.minY+3),e)
    try check(e.p.rack(host).prefix(2)==[rack[1],rack[0]],"dragging a slot reorders the rack")
    let s=slot(rack[0])
    click(P(x:s.minX+10,y:s.midY),e)
    try check(e.p.tracks[rack[0]].mute && e.plugins.isEmpty,"the power button bypasses without opening")
    e.restore();e.restore();paint(e)
    click(P(x:slot(rack[0]).midX,y:slot(rack[0]).midY),e)
    guard let view=e.plugins.values.first?.view else{throw Problem("No plugin window")}
    paint(view)
    try check(view.row==rack[0],"a click opens the effect window")

    // Knobs: drag, fine drag, reset, then presets and A/B.
    let old=e.p.tracks[view.row].height,knob=try find(e.p.tracks[view.row].knobHint(0,view.row),view.zones)
    drag(knob,P(x:knob.x,y:knob.y-30),view)
    let up=e.p.tracks[view.row].height
    try check(up>old,"dragging a knob up raises it")
    drag(knob,P(x:knob.x,y:knob.y+30),view,.shift)
    try check(e.p.tracks[view.row].height>old && e.p.tracks[view.row].height<up,"Shift makes a fine drag")
    click(knob,view,1,.option)
    try check(e.p.tracks[view.row].height==e.p.tracks[view.row].knobDefault(0),"Option-click resets")
    click(try find("Next preset",view.zones),view)
    let one=e.p.tracks[view.row].device
    try check(view.presets.contains{$0.state==one},"the arrows load a preset")
    view.savePreset("Mine");try check(view.presets.last?.name=="Mine","a preset can be saved")
    view.compare();click(knob,view,1,.option);drag(knob,P(x:knob.x,y:knob.y-20),view)
    let two=e.p.tracks[view.row].device
    view.compare();try check(e.p.tracks[view.row].device==one,"A holds the first settings")
    view.compare();try check(e.p.tracks[view.row].device==two,"B holds the second")
    drag(P(x:view.monitor.midX,y:view.monitor.midY),P(x:view.monitor.maxX-10,y:view.monitor.minY+10),view)
    try check(e.p.tracks[view.row].height>1.7 && e.p.tracks[view.row].drive>1.3,"the picture is an XY pad")
    e.restore();e.seek(1.5)
    try shot(view,"PluginEcho")
    // Pads play the lane.
    let pad=try find("Play Trail",view.zones)
    view.mouseDown(with:event(.leftMouseDown,pad,view))
    try check(e.held.first?.event.pitch==62 && e.held.first?.lane==view.id,"a pad plays its action")
    view.mouseUp(with:event(.leftMouseUp,pad,view));try check(e.held.isEmpty,"and lets go")
    for (kind,name) in [(symmetryFX,"PluginSymmetry"),(invertFX,"PluginInvert")] {
        let r=e.p.tracks.firstIndex{$0.fx==kind}!
        e.openPlugin(r);e.seek(kind==symmetryFX ? 6.8:15.4)
        try shot(e.plugins[e.p.tracks[r].midi!.id]!.view,name)
    }
    e.openPlugin(host);try shot(e.plugins[e.p.tracks[host].midi!.id]!.view,"PluginHelix")
    for panel in e.plugins.values {panel.close()}
    try check(e.plugins.isEmpty,"windows close")

    // Mixer.
    e.toggleMixer();let board=e.mixerPanel!.board
    board.window?.setContentSize(NSSize(width:760,height:430));paint(board);try shot(board,"Mixer")
    let pan=try find("Place the sound",board.zones)
    drag(pan,P(x:pan.x,y:pan.y-40),board)
    try check(e.p.tracks.contains{($0.pan ?? 0)>0.1},"the mixer pans")
    e.toggleMixer()

    // Cycle, markers and the clipboard.
    e.saved=e.p;e.replace(.beat(0));e.edit{$0.bars=8};e.seek(0);paint(e)
    let ruler=e.bottom+50,x={(b:Double) in e.timelineX+(b-e.viewStart)*e.beatScale}
    drag(P(x:x(8),y:ruler),P(x:x(16),y:ruler),e)
    try check(e.p.loopArea==LoopArea(start:8,end:16) && e.p.loops,"dragging the ruler sets the loop area")
    click(P(x:x(11),y:ruler),e);try check(!e.p.loops && e.p.looping,"clicking the loop area turns it off")
    click(P(x:x(11),y:ruler),e)
    e.addMarker(4);e.addMarker(12);e.seek(0);e.jumpMarker(1);try check(e.pos==4,"markers can be visited")
    let count=e.p.tracks[0].midi!.notes.count
    e.selectLane(0);e.selectAllNotes();e.copyItems();e.seek(16);e.pasteItems()
    try check(e.p.tracks[0].midi!.notes.count==count*2 && e.selection.count==count,"notes paste at the playhead")
    e.duplicateItems();try check(e.p.tracks[0].midi!.notes.count==count*3,"and duplicate")
    let pitch=e.chosenNotes[0].pitch,start=e.chosenNotes[0].start
    key(126,"\u{F700}");key(124,"\u{F703}")
    try check(e.chosenNotes[0].pitch==pitch+1 && e.chosenNotes[0].start==start+0.25,"arrows transpose and nudge")
    e.edit{for i in $0.tracks[0].midi!.notes.indices {$0.tracks[0].midi!.notes[i].start+=0.07}}
    e.quantize();try check(e.chosenNotes.allSatisfy{($0.start*4).rounded()==$0.start*4},"quantize snaps to the grid")
    e.selection=[];e.noteFocus=false
    let clip=e.regionRows[1][0];e.selectRegion(1,clip);let clips=e.regionRows[1].count
    e.duplicateItems();try check(e.regionRows[1].count==clips+1 && !zip(e.regionRows[1],e.regionRows[1].dropFirst()).contains{$0.end>$1.start+0.001},"regions duplicate without overlap")
    try capture("Daw")
    let instrument=e.p.tracks[e.selected].instrument
    key(20,"3");try check(e.p.tracks[e.selected].instrument==instrument,"number keys no longer change instruments")
    e.renameInline(0);e.nameField!.stringValue="Boom";e.finishRename()
    try check(e.p.tracks[0].name=="Boom","tracks rename in place")
    e.duplicateTrack(0);try check(e.p.tracks.last?.name=="Boom 2","tracks duplicate")
    // Controllers.
    let id=e.p.tracks[1].midi!.id
    e.learn(.track(id,0));e.controller(3,21,0.5);e.applyControllers()
    try check(e.p.links?.count==1 && abs(e.p.tracks[1].height-1)<0.01,"MIDI Learn links a knob")
    e.controller(3,21,1);e.applyControllers();try check(e.p.tracks[1].height==2,"and it follows")
    try e.p.validate()
    let copy=try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(e.p))
    try check(copy==e.p,"everything saves")
    e.saved=e.p
}

private func pixels(_ im:CGImage)->[UInt8] {
    let c=CGContext(data:nil,width:im.width,height:im.height,bitsPerComponent:8,bytesPerRow:im.width*4,space:rgbSpace,bitmapInfo:flags)!
    c.draw(im,in:CGRect(x:0,y:0,width:im.width,height:im.height))
    return Array(UnsafeRawBufferPointer(start:c.data!,count:im.width*4*im.height))
}
// Effects on the picture and the new parts of the mixer, without a window.
func fxChecks()throws {
    func check(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("FX: "+what)};print("ok  "+what);fflush(stdout)}
    // `--only helix,pop,mixer` picks instruments or the rest, which can run side by side.
    let args=CommandLine.arguments,only=args.firstIndex(of:"--only").map{args[$0+1].lowercased().split(separator:",").map(String.init)}
    func on(_ s:String)->Bool {only?.contains(s.lowercased().replacingOccurrences(of:" ",with:"-")) ?? true}
    let n=240
    for host in instruments.indices where !overlays.contains(host) && on(instruments[host]) {
        var plain=(host==textID ? Project.textDemo():host==loomID ? .loomDemo():host==rosetteID ? .rosetteDemo():host==murmurID ? .murmurDemo():host==helixID ? .helixDemo():host==latticeID ? .latticeDemo():host==solidsID ? .solidsDemo():host==popID ? .popDemo():host==passageID ? .passageDemo():Staging.of(host)?.demo() ?? .beat(1)).forEditing()
        if host<helixID {plain.tracks[0].instrument=host}
        let r=plain.tracks.firstIndex{$0.instrument==host}!
        var q=plain;q.version=5
        for k in fxKinds.indices {_=q.insertEffect(k,on:r)}
        try q.validate()
        let a=Scene(plain),b=Scene(q)
        let idle=[0.4,2.3].allSatisfy{pixels(a.render($0,size:n))==pixels(b.render($0,size:n))}
        // Play every effect in turn on this instrument.
        var weak=[String]()
        for k in fxKinds.indices {
            var one=plain;one.version=5
            let lane=one.insertEffect(k,on:r)
            one.tracks[lane].midi?.notes=[Pitch(pitch:k==symmetryFX ? 64:60,start:1,duration:2,velocity:1)]
            let s=Scene(one),x=pixels(s.render(1.9,size:n))
            if change(x,pixels(a.render(1.9,size:n)))<0.15 {weak.append(fxKinds[k].name)}
            if x != pixels(s.render(1.9,size:n)) {throw Problem(fxKinds[k].name+" is not repeatable on "+instruments[host])}
            one.tracks[lane].mute=true
            if pixels(Scene(one).render(1.9,size:n)) != pixels(a.render(1.9,size:n)) {throw Problem(fxKinds[k].name+" bypass changes "+instruments[host])}
        }
        try checkPlace(host,n)
        try check(idle && weak.isEmpty,instruments[host]+": idle effects change nothing, played effects show, bypass is clean"+(weak.isEmpty ? "":" · no change from \(weak) idle \(idle)"))
    }
    // Two copies of a track with different effects draw their instrument once.
    if on("twins") {
        for demo in try benchProjects() {
            guard let r=demo.tracks.indices.first(where:{$0>=3 && demo.tracks[$0].instrument>=helixID && demo.tracks[$0].visualFX}) else{continue}
            let kind=demo.tracks[r].instrument
            if kind==riftID || kind==masqueID {continue}
            var p=demo.forEditing();p.version=5
            // The lowest thing in a picture may bring a sky of its own, and a second
            // model stands on the floor of the first, so those are not the same.
            if Blend.of(kind).solid || kind==murmurID {
                if Staging.of(kind) != nil {continue}
                var under=Project.latticeDemo().tracks.first{$0.instrument==latticeID}!
                under.host=nil;under.parent=nil;under.laneOrder=nil;p.tracks.append(under)
            }
            let first=p.tracks.firstIndex{$0.midi?.id==demo.tracks[r].midi!.id}!
            guard case .lane(let copy)?=p.duplicate([.lane(first)]).first else{throw Problem("No copy of "+instruments[kind])}
            let ids=[first,copy].map{p.tracks[$0].midi!.id}
            func row(_ i:Int)->Int {p.tracks.firstIndex{$0.midi?.id==ids[i]}!}
            for (i,fx) in [placeFX,colorFX].enumerated() {
                let lane=p.insertEffect(fx,on:row(i)),whole=p.length
                p.tracks[lane].midi?.notes=[Pitch(pitch:61+i,start:0,duration:whole,velocity:1)]
            }
            // The same picture from a track that is not quite a copy.
            var other=p;other.tracks[row(1)].curves=(p.tracks[row(1)].curves ?? [:]).merging(["Nothing":[0:1]]){a,_ in a}
            let a=Scene(p),b=Scene(other),name=instruments[kind].lowercased()
            func drawn(_ s:Scene,_ t:Double)->([UInt8],Int) {
                Take.ledger=[:];defer{Take.ledger=nil}
                let picture=pixels(s.render(t,size:n))
                return (picture,Take.ledger!.filter{$0.key.lowercased().hasPrefix(name+" ")}.reduce(0){$0+$1.value.passes})
            }
            let two=a.backstage.filter{ids.contains(p.tracks[$0.host].midi!.id)}.map(\.twin)
            guard two.count==2,two[0]==two[1],Set(b.backstage.map(\.twin)).count==b.backstage.count else{throw Problem("\(name): copies are not known as such")}
            for t in [1.3,p.length*0.6] {
                let x=drawn(a,t),y=drawn(b,t)
                guard x.0==y.0 else{throw Problem("\(name): a shared picture is another one at \(t), by \(change(x.0,y.0))")}
                guard x.1<y.1 || y.1==0 else{throw Problem("\(name): drawn \(x.1) times for two copies, \(y.1) times apart")}
            }
            // Hands on one of them must not show on the other. It is one strike for
            // both, because its number says which word it brings.
            let hand=[ids[1]:[Pitch(id:strikeID(1),pitch:63,start:1,duration:1,velocity:1)]]
            guard pixels(a.render(1.3,size:n,midi:hand))==pixels(b.render(1.3,size:n,midi:hand)) else{throw Problem("\(name): playing one copy changes the other")}
            print("ok  \(instruments[kind]): two copies are drawn once and look the same")
        }
    }
    guard on("mixer") else{print("fx checks passed");return}
    // Structure.
    var p=Project.fxDemo();let host=p.tracks.firstIndex{$0.instrument==helixID}!
    try p.validate()
    try check(p.rack(host).map{p.tracks[$0].fx!}==[echoFX,symmetryFX,invertFX],"rack order")
    p.arrangeRack(host,moving:p.rack(host)[2],to:0)
    try check(p.rack(host).map{p.tracks[$0].fx!}==[invertFX,echoFX,symmetryFX],"rack reorder")
    let back=try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(p));try check(back==p,"save and load")
    var broken=p;broken.tracks[broken.rack(host)[0]].host=UUID()
    try check((try? broken.validate())==nil,"an effect without its instrument is refused")
    p.removeTrack(host);try check(!p.usesFX,"deleting an instrument removes its effects")

    // Mixer: run the audio callback by hand.
    func run(_ beats:Double,_ m:UnsafeMutableRawPointer,_ visit:(Double,[Float],[Float])->Void) {
        var l=[Float](repeating:0,count:480),r=l
        for _ in 0..<Int(beats*24000/480) {audioBlock(m,&l,&r,480);visit(positionOf(m),l,r)}
    }
    func power(_ x:[Float])->Double {x.reduce(0){$0+Double($1*$1)}}
    let m=newMixer()!;defer{freeMixer(m)}
    updateMix(m,nil,0,120,16,true,0,1)
    loopRange(m,4,8);transport(m,4,true)
    var low=99.0,high=0.0
    run(11,m){b,_,_ in low=min(low,b);high=max(high,b)}
    try check(low>=4 && high<8.02 && abs(positionOf(m)-7)<0.05,"the loop area repeats without drift")
    transport(m,10,true);run(1,m){_,_,_ in};try check(positionOf(m)>10.9,"starting after the area plays on")
    loopRange(m,0,0);transport(m,0,true)
    var quiet=0.0;run(4,m){_,l,_ in quiet+=power(l)}
    try check(quiet==0,"no click unless it is on")
    setClick(m,true);transport(m,0,true)
    var hits=0,loud=false;run(4,m){_,l,_ in let on=power(l)>0.2;if on && !loud {hits+=1};loud=on}
    try check(hits==4,"four clicks in a bar, got \(hits)")
    setClick(m,false);transport(m,2,true);leadIn(m,4)
    hits=0;loud=false;var held=true
    run(3.9,m){b,l,_ in held=held && b==2;let on=power(l)>0.2;if on && !loud {hits+=1};loud=on}
    try check(held && hits==4,"count-in waits for four clicks, got \(hits)")
    run(1,m){_,_,_ in};try check(abs(positionOf(m)-2.9)<0.06,"then the song starts")
    var peak:[Float]=[0,0];mixLevels(m,&peak)
    transport(m,0,false);strikePan(m,0,1,0,0.25,-1,0)
    var left=0.0,right=0.0;run(0.5,m){_,l,r in left+=power(l);right+=power(r)}
    try check(left>1 && right==0,"pan moves a drum to one side")
    mixLevels(m,&peak);try check(peak[0]>0.1 && peak[1]==0,"meters follow the output")
    print("fx checks passed")
}

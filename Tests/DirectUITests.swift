import AppKit

// `--screens --direct-ui`: one rule for everything on screen, tried with real
// mouse and key events. Each kind of thing is clicked, deleted, dragged,
// dragged with Option, duplicated with Command-D and brought back by one undo.
func directUI(_ e:Editor,_ capture:(String)throws->Void)throws {
    func check(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Direct: "+what)};print("ok  "+what)}
    func paint(){let rep=e.bitmapImageRepForCachingDisplay(in:e.bounds)!;e.cacheDisplay(in:e.bounds,to:rep)}
    func send(_ type:NSEvent.EventType,_ pt:P,_ flags:NSEvent.ModifierFlags=[],_ clicks:Int=1,_ view:NSView?=nil){
        let v:NSView=view ?? e
        let event=NSEvent.mouseEvent(with:type,location:v.convert(pt,to:nil),modifierFlags:flags,timestamp:e.now,windowNumber:v.window!.windowNumber,context:nil,eventNumber:0,clickCount:clicks,pressure:1)!
        switch type {case .leftMouseDown:v.mouseDown(with:event);case .leftMouseDragged:v.mouseDragged(with:event);default:v.mouseUp(with:event)}
        paint()
    }
    @discardableResult func press(_ menu:NSMenu,_ s:String,_ flags:NSEvent.ModifierFlags)->Bool {
        for item in menu.items {
            if let inner=item.submenu {if press(inner,s,flags) {return true};continue}
            var asks=item.keyEquivalentModifierMask,name=item.keyEquivalent
            if name != name.lowercased() {asks.insert(.shift);name=name.lowercased()}
            guard !name.isEmpty,name==s.lowercased(),asks==flags,let action=item.action else{continue}
            if (item.target as? NSMenuItemValidation)?.validateMenuItem(item) != false {NSApp.sendAction(action,to:item.target,from:item)}
            return true
        }
        return false
    }
    func key(_ code:UInt16,_ s:String,_ flags:NSEvent.ModifierFlags=[]) {
        let event=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:e.now,windowNumber:e.window!.windowNumber,context:nil,characters:s,charactersIgnoringModifiers:s,isARepeat:false,keyCode:code)!
        // Commands go to the item in the menu bar, as they do in the app, but without
        // lighting up its title. For that macOS draws the whole window every time.
        if flags.contains(.command) {press(NSApp.mainMenu!,s,flags)}else{e.keyDown(with:event)}
        paint()
    }
    func option(_ down:Bool,_ view:NSView?=nil) {
        let event=NSEvent.keyEvent(with:.flagsChanged,location:.zero,modifierFlags:down ? .option:[],timestamp:e.now,windowNumber:e.window!.windowNumber,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:58)!
        (view ?? e).flagsChanged(with:event);paint()
    }
    func click(_ pt:P,_ flags:NSEvent.ModifierFlags=[],_ view:NSView?=nil) {send(.leftMouseDown,pt,flags,1,view);send(.leftMouseUp,pt,flags,1,view)}
    func grab(_ a:P,_ b:P,_ flags:NSEvent.ModifierFlags=[],_ view:NSView?=nil) {
        send(.leftMouseDown,a,flags,1,view)
        for j in 1...3 {send(.leftMouseDragged,P(x:a.x+(b.x-a.x)*Double(j)/3,y:a.y+(b.y-a.y)*Double(j)/3),flags,1,view)}
    }
    func drag(_ a:P,_ b:P,_ flags:NSEvent.ModifierFlags=[],_ view:NSView?=nil) {grab(a,b,flags,view);send(.leftMouseUp,b,flags,1,view)}
    func erase() {key(51,"\u{7f}")}
    func escape() {key(53,"\u{1b}")}
    func double() {key(2,"d",.command)}
    func undo() {key(6,"z",.command)}
    func ids(_ p:Project)->[UUID] {p.groups.map(\.id)+p.tracks.flatMap{t in [t.midi!.id]+t.midi!.notes.map(\.id)}}
    // One change: it is there, it is sound, one undo takes it back, and
    // nothing else was left in the history.
    var start=e.p,steps=0
    func fresh(_ p:Project) {e.saved=e.p;e.replace(p);e.saved=e.p;start=e.p;steps=e.history.count;paint()}
    func once(_ what:String,_ test:()->Bool)throws {
        try check(test() && e.p != start,what)
        try e.p.validate()
        let all=ids(e.p)
        try check(Set(all).count==all.count && e.history.count==steps+1,"  in one step, with ids of its own")
        undo();try check(e.p==start && e.history.count==steps,"  and one undo takes it back")
    }
    func same(_ what:String)throws {try check(e.p==start && e.history.count==steps,what)}

    var song=Project.stackedDemo().forEditing();song.version=5
    let rhythm=song.groups.first{$0.name=="Rhythm"}!.id,light=song.groups.first{$0.name=="Light"}!.id
    let echo=song.insertEffect(echoFX,on:3),mute=song.insertEffect(muteFX,on:3),reverb=song.insertEffect(reverbFX,on:4)
    let solids=song.tracks.count
    song.tracks.append(.visual(solidsID));song.tracks[solids].midi?.notes=(0..<8).map{Pitch(pitch:60+$0%5,start:Double($0*4),duration:2,velocity:0.8)}
    song.place(.lane(solids),in:nil)
    song.markers=[Marker(beat:0,name:"Intro"),Marker(beat:16,name:"Verse"),Marker(beat:32,name:"Chorus")]
    song.tracks[3].curves=["Weight":[8:1.5,24:0.5,40:1]]
    song.tracks[3].envelope=[:]
    e.window?.setContentSize(NSSize(width:1400,height:880))
    fresh(song)
    e.expandTracks();paint()
    func head(_ n:Node,_ u:Double=0.5,_ x:Double?=nil)->P {
        let i=e.strips.firstIndex{$0.node==n && $0.parameter==nil}!
        return P(x:x ?? e.nestX(e.nesting)+60,y:e.rowTop(i)+(e.arrangementRow-4)*u)
    }
    func kids(_ id:UUID?)->[Node] {e.p.children(id)}

    // MARK: tracks
    click(head(.lane(4)))
    try check(e.picked == .rows([song.tracks[4].midi!.id]) && e.selected==4,"a click picks the track")
    try same("  and changes nothing")
    erase();try check(e.notice.contains("Deleted Sparks and its effect") && e.notice.contains("⌘Z"),"the message names the track and the way back: "+e.notice)
    try once("Delete removes the track and its effects"){e.p.tracks.count==song.tracks.count-2 && !e.p.tracks.contains{$0.name=="Sparks"} && !e.p.tracks.contains{$0.fx==reverbFX}}
    try check(e.picked == .rows([song.tracks[4].midi!.id]) && e.selected==4,"the track is picked again after the undo")
    key(117,"\u{F728}");try once("forward delete does the same"){e.p.tracks.count==song.tracks.count-2}
    click(head(.lane(4)));erase();erase();try once("a second Delete does not take the next track"){e.p.tracks.count==song.tracks.count-2}
    drag(head(.lane(4)),head(.lane(4)).applying(.init(translationX:2,y:2)));try same("two points are not a drag")
    click(head(.lane(4)));grab(head(.lane(4)),head(.lane(solids),0.9))
    try check(e.haul?.rows==[.lane(4)] && !e.display.ghost.isHidden && e.p==start && e.landing == .gap(nil,nil,line:e.rowTop(e.strips.count),depth:0),"dragging shows a card and the line it would land on")
    try capture("DirectTrackMove")
    send(.leftMouseUp,e.pointer);try once("a plain drag moves the track out of its stack"){kids(nil).last==Node.lane(4) && kids(light)==[.lane(3)] && e.p.tracks.count==song.tracks.count}
    drag(head(.lane(4)),head(.lane(solids),0.9),.option)
    try once("Option-drag leaves the track and adds a copy with its effect"){e.p.tracks.count==song.tracks.count+2 && kids(light)==[.lane(3),.lane(4)] && kids(nil).last==Node.lane(song.tracks.count) && e.p.rack(song.tracks.count).count==1}
    // Option can change its mind in the middle.
    grab(head(.lane(4)),head(.lane(solids),0.9));try check(!e.copying,"a plain drag moves")
    option(true);try check(e.copying && e.haul?.copy==true,"pressing Option turns it into a copy");try capture("DirectTrackCopy")
    option(false);try check(!e.copying,"letting go turns it back");option(true);send(.leftMouseUp,e.pointer,.option)
    try once("and the last state counts"){e.p.tracks.count==song.tracks.count+2}
    grab(head(.lane(4)),head(.lane(solids),0.9));escape()
    try check(e.haul==nil && e.display.ghost.isHidden,"Escape ends the drag");send(.leftMouseUp,head(.lane(0)));try same("  and nothing moves")
    click(head(.lane(4)));double();try once("⌘D puts a copy right after it"){kids(light)==[.lane(3),.lane(4),.lane(song.tracks.count)]}
    drag(head(.lane(solids)),head(.stack(light),0.5));try once("a track goes into a stack"){kids(light)==[.lane(3),.lane(4),.lane(solids)] && kids(nil).count==2}
    drag(head(.lane(4)),head(.lane(3),0.1));try once("above a row"){kids(light)==[.lane(4),.lane(3)]}
    drag(head(.lane(solids)),head(.lane(0),0.5));try once("on a track makes a stack of both"){e.p.groups.count==3 && e.p.parent(.lane(solids))==e.p.parent(.lane(0)) && kids(e.p.parent(.lane(0)))==[.lane(0),.lane(solids)]}

    // MARK: presses that something else ends
    // A menu runs its own event loop and never gives the mouse-up back.
    func swallow(_ change:@escaping ()->Void) {
        let spot=R(x:e.width-60,y:e.height-20,width:20,height:12)
        e.zones.append(Zone(rect:spot,help:"",action:{_,first in
            guard first else{return}
            change()
            let next=NSEvent.otherEvent(with:.applicationDefined,location:.zero,modifierFlags:[],timestamp:e.now,windowNumber:0,context:nil,subtype:0,data1:0,data2:0)!
            NSApp.postEvent(next,atStart:true)
            _=NSApp.nextEvent(matching:.applicationDefined,until:.distantPast,inMode:.default,dequeue:true)
        },resizeAt:nil))
        send(.leftMouseDown,P(x:spot.midX,y:spot.midY))
    }
    swallow{e.edit{$0.looping.toggle()}};escape()
    try once("Escape does not take back what a menu did"){e.p.looping != start.looping}
    e.edit{$0.tracks[4].name="Haze"};paint();grab(head(.lane(4)),head(.lane(solids),0.9));undo()
    try check(e.haul==nil && e.p==start,"an undo in the middle of a drag ends the drag");send(.leftMouseUp,e.pointer);try same("  and letting go does nothing more")
    click(head(.lane(4)));grab(head(.lane(solids)),head(.lane(0),0.1));e.change{$0.remove([.lane(3)])}
    try check(e.haul==nil && e.display.ghost.isHidden,"a drag ends when what is in hand goes away");send(.leftMouseUp,e.pointer);try e.p.validate()
    fresh(song);e.expandTracks();paint()

    // MARK: several at once
    click(head(.lane(3)));click(head(.lane(4)),.shift)
    try check(e.pickedRows.count==2+2 || e.chosenRows==[.lane(3),.lane(4)],"Shift-click picks all rows up to it")
    try capture("DirectSeveral")
    erase();try check(e.notice.contains("2 tracks"),"the message counts them: "+e.notice)
    try once("Delete takes them together"){!e.p.tracks.contains{["Sparks","Aurora"].contains($0.name)} && e.p.group(light)==nil}
    click(head(.lane(0)));click(head(.lane(solids)),.command);try check(e.chosenRows==[.lane(0),.lane(solids)],"⌘-click adds one")
    click(head(.lane(0)),.command);try check(e.chosenRows==[.lane(solids)] && e.selected==solids,"⌘-click takes one out")
    click(head(.lane(0)),.command);drag(head(.lane(solids)),head(.stack(light),0.5))
    try once("dragging one of them moves them all"){kids(light)==[.lane(3),.lane(4),.lane(0),.lane(solids)]}
    click(head(.lane(0)));click(head(.lane(solids)),.command);click(head(.lane(solids)))
    try check(e.chosenRows==[.lane(solids)],"a plain click on one of them picks it alone")

    // MARK: other ways to duplicate
    func leaves(_ items:[MenuItem],_ path:String="")->[(String,MenuItem)] {
        items.flatMap{i in i.children.isEmpty ? i.action==nil ? []:[(path+i.title,i)]:leaves(i.children,path+i.title+" > ")}
    }
    func ways(_ r:Int)->[(String,MenuItem)] {leaves(e.duplicateMenu(r).children)}
    func way(_ r:Int,_ name:String)throws->MenuItem {
        guard let i=ways(r).first(where:{$0.0==name})?.1 else{throw Problem("Direct: no way to duplicate called "+name)}
        return i
    }
    let menu=e.duplicateMenu(3)
    try check(menu.title=="Duplicate Track" && menu.action != nil && menu.children.first?.title=="Copy","the duplicate menu starts with the plain copy")
    try check(menu.shortcut==nil && e.duplicateMenu(solids).shortcut=="⌘D","and names the key only where the key would copy that track")
    try check(menu.children.filter{!$0.title.isEmpty}.map(\.title)==["Copy","Empty Copy","Copy Without Effects","In Time","In Pitch","In Space","In Motion","As an Echo"],"and has every other way")
    var tried=0
    for (name,item) in ways(3)+ways(solids)+ways(echo) where item.enabled {
        item.action!();paint()
        let all=ids(e.p);try e.p.validate()
        guard e.p.tracks.count>song.tracks.count,Set(all).count==all.count,e.history.count==steps+1,e.pickedRows.count==1,e.notice.contains("⌘Z") else{throw Problem("Direct: \(name) left \(e.p.tracks.count) tracks, \(e.history.count-steps) steps, "+e.notice)}
        undo();guard e.p==start,e.history.count==steps else{throw Problem("Direct: \(name) is not undone in one step")}
        tried+=1
    }
    try check(tried>=58,"all \(tried) of them make a sound project, in one step, and undo")
    let last=song.tracks.count
    func music(_ r:Int)->[(Double,Int)] {e.p.tracks[r].midi!.notes.map{($0.start,$0.pitch)}.sorted{$0<$1}}
    func shifted(_ r:Int,_ by:Double)->[(Double,Int)] {music(r).map{(($0.0+by).truncatingRemainder(dividingBy:64),$0.1)}.sorted{$0<$1}}
    try way(3,"In Time > A Bar Later").action!();paint()
    try check(music(last).elementsEqual(shifted(3,4),by:==) && e.notice.contains("Aurora 2, a bar later"),"a canon answers a bar later: "+e.notice);try capture("DirectCanon");undo()
    try way(3,"In Pitch > Octave Up").action!();try check(music(last).elementsEqual(music(3).map{($0.0,$0.1+12)},by:==),"an octave up");undo()
    try way(3,"Empty Copy").action!();try check(music(last).isEmpty && e.p.rack(last).count==2 && e.p.tracks[last].instrument==e.p.tracks[3].instrument,"an empty copy keeps the instrument and its effects");undo()
    try way(3,"Copy Without Effects").action!();try check(e.p.rack(last).isEmpty && e.p.rack(3).count==2 && music(last).count==music(3).count,"a copy without effects");undo()
    try way(3,"In Space > Worlds").action!();paint()
    try check(e.p.rack(last).map{e.p.tracks[$0].fx}==[echoFX,muteFX,clonesFX] && e.p.tracks[e.p.rack(last)[2]].setting("always")==3 && e.p.tracks[last].midi?.sound == -1,"in space adds Clones at the end, with a pad held down");try capture("DirectInSpace");undo()
    try check(!(try way(3,"In Time > Half Time").enabled==false) && ways(solids).contains{$0.0=="On Other Pads > Next Pads"} && !ways(solids).contains{$0.0.contains("Octave")},"pads move to other pads")
    click(head(.lane(3)));click(head(.lane(4)),.command)
    try way(4,"In Time > Reversed").action!();try once("a way applies to every chosen track"){kids(light).count==4 && e.p.tracks.count==last+5}
    e.pickRows([]);paint()

    // MARK: drum tracks
    click(head(.lane(1)));erase()
    try check(e.p.tracks[1].gone==true && !e.strips.contains{$0.track==1} && !e.p.enabled(1) && e.selected != 1,"Delete takes a drum track off the screen and out of the sound")
    let bare=try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(e.p));try check(bare==e.p,"  and it stays away in the saved file")
    e.trigger(1,1);try check(e.notice.contains("Add Drum Tracks"),"its key says how to bring it back")
    try once("  which is a change like any other"){e.p.tracks[1].gone==true}
    click(head(.stack(rhythm)));erase()
    try check((0..<3).allSatisfy{e.p.tracks[$0].gone==true} && e.p.group(rhythm)==nil,"deleting a stack deletes its tracks")
    try capture("DirectNoDrums")
    let add=NSApp.mainMenu!.items.compactMap(\.submenu).flatMap(\.items).first{$0.title=="Add Drum Tracks"}!
    try check((NSApp.delegate as! NSMenuItemValidation).validateMenuItem(add),"Add Drum Tracks is on offer")
    e.addDrums();paint()
    try check(kids(nil).prefix(3)==[.lane(0),.lane(1),.lane(2)] && !e.p.drumsMissing && e.p.tracks[0].midi!.notes.isEmpty && e.p.tracks[0].kitVoice==0,"and brings back three empty drum tracks")
    try check(!(NSApp.delegate as! NSMenuItemValidation).validateMenuItem(add),"  after which it rests")
    undo();undo();try same("two undos are back at the start")

    // MARK: stacks
    click(head(.stack(light)));try check(e.picked == .rows([light]),"a click picks the stack")
    try capture("DirectStack")
    erase();try check(e.notice.contains("Light and its 2 tracks"),"the message counts what went with it: "+e.notice)
    try once("Delete removes a stack with its tracks"){e.p.group(light)==nil && !e.p.tracks.contains{$0.name=="Aurora"}}
    drag(head(.stack(light)),head(.stack(rhythm),0.1));try once("a drag moves the stack"){kids(nil)==[.stack(light),.stack(rhythm),.lane(solids)]}
    drag(head(.stack(light)),head(.lane(solids),0.9),.option)
    try once("Option-drag copies it with all it holds"){e.p.groups.count==3 && kids(nil).count==4 && e.p.tracks.count==song.tracks.count+5}
    click(head(.stack(light)));double();try once("so does ⌘D"){e.p.groups.count==3 && e.p.groups.last!.name=="Light 2"}
    grab(head(.stack(light)),head(.lane(4),0.5));try check(e.landing==nil,"a stack never goes into itself");send(.leftMouseUp,e.pointer);try same("  and stays put")

    // MARK: effects in the track list
    click(head(.lane(echo)));try check(e.picked == .rows([song.tracks[echo].midi!.id]) && e.selected==echo,"a click picks the effect")
    erase();try check(e.notice.contains("Echo from Aurora") && e.selected==3,"its instrument is on show afterwards: "+e.notice)
    try once("Delete removes the effect"){e.p.rack(3).map{e.p.tracks[$0].fx}==[muteFX]}
    drag(head(.lane(echo)),head(.lane(mute),0.9));try once("a drag moves it along the rack"){e.p.rack(3)==[mute,echo]}
    drag(head(.lane(echo)),head(.lane(4),0.4));try once("or to another track"){e.p.rack(3)==[mute] && e.p.rack(4)==[reverb,echo]}
    drag(head(.lane(echo)),head(.lane(reverb),0.1),.option);try once("Option-drag copies it there"){e.p.rack(3)==[echo,mute] && e.p.rack(4)==[song.tracks.count,reverb]}
    click(head(.lane(echo)));double();try once("⌘D puts a copy after it"){e.p.rack(3)==[echo,song.tracks.count,mute]}
    grab(head(.lane(echo)),head(.stack(rhythm),0.5));try check(e.landing==nil,"a stack takes no effects");try capture("DirectEffectNowhere");send(.leftMouseUp,e.pointer);try same("  so nothing moves")

    // MARK: effects in the channel strip
    e.expandTracks();e.closeDock();e.selectLane(3);paint()
    func slot(_ r:Int,_ u:Double=0.5,_ board:Board?=nil)->P {let q=(board ?? e).slotRects.last{$0.lane==r}!.rect;return P(x:q.midX,y:q.minY+q.height*u)}
    click(slot(echo));try check(e.picked == .rows([song.tracks[echo].midi!.id]) && e.plugins[song.tracks[echo].midi!.id] != nil,"a click on a slot picks the effect and opens it")
    erase();try check(e.plugins[song.tracks[echo].midi!.id]==nil,"Delete closes its window");try once("  and removes it"){e.p.rack(3)==[mute-1]}
    e.selectLane(3);paint();grab(slot(echo),slot(mute,0.9));try check({if case .slot=e.landing {return true};return false}(),"a line shows between the slots");try capture("DirectSlot")
    send(.leftMouseUp,e.pointer);try once("a drag reorders the slots"){e.p.rack(3)==[mute,echo]}
    e.selectLane(3);paint();drag(slot(echo),slot(mute,0.9),.option);try once("Option-drag copies a slot"){e.p.rack(3)==[echo,mute,song.tracks.count]}
    e.selectLane(3);paint();drag(slot(echo),head(.lane(solids),0.4));try once("a slot can go to a track in the list"){e.p.rack(solids)==[echo] && e.p.rack(3)==[mute]}
    e.toggleMixer();let mixer=e.mixerPanel!.board;mixer.setFrameSize(NSSize(width:1180,height:430))
    func board() {let rep=mixer.bitmapImageRepForCachingDisplay(in:mixer.bounds)!;mixer.cacheDisplay(in:mixer.bounds,to:rep)}
    board();grab(slot(echo,0.5,mixer),slot(reverb,0.9,mixer),[],mixer);board()
    let picture=mixer.bitmapImageRepForCachingDisplay(in:mixer.bounds)!;mixer.cacheDisplay(in:mixer.bounds,to:picture);try png(picture.cgImage!,"build/DirectMixer.png")
    try check(e.haul != nil && e.landing != nil,"the mixer uses the same gesture");option(true,mixer);try check(e.copying,"  with the same Option")
    send(.leftMouseUp,mixer.pointer,.option,1,mixer);try once("  and drops a copy on another strip"){e.p.rack(3)==[echo,mute] && e.p.rack(4)==[reverb,song.tracks.count]}
    e.toggleMixer();for panel in e.plugins.values {panel.close()}
    paint()

    // MARK: markers
    func flag(_ beat:Double)->P {let r=e.markerRect(Marker(beat:beat,name:"Verse"));return P(x:r.minX+8,y:r.midY)}
    let verse=Marker(beat:16,name:"Verse"),by=e.beatScale
    click(flag(16));try check(e.picked == .marker(verse) && e.pos==16,"a click goes to the marker and picks it");try same("  and changes nothing")
    try capture("DirectMarker")
    erase();try check(e.notice.contains("Verse"),e.notice);try once("Delete removes it"){e.p.markers?.map(\.name)==["Intro","Chorus"]}
    drag(flag(16),flag(16).applying(.init(translationX:by*8,y:0)));try once("a drag moves it"){e.p.markers==[Marker(beat:0,name:"Intro"),Marker(beat:24,name:"Verse"),Marker(beat:32,name:"Chorus")]}
    drag(flag(16),flag(16).applying(.init(translationX:by*8,y:0)),.option);try once("Option-drag copies it"){e.p.markers?.map(\.beat)==[0,16,24,32]}
    grab(flag(16),flag(16).applying(.init(translationX:by*8,y:0)));option(true);try check(e.p.markers?.count==4,"Option in the middle leaves the original");option(false);try check(e.p.markers?.map(\.beat)==[0,24,32],"  or takes it along")
    escape();try same("Escape puts it back");send(.leftMouseUp,e.pointer);try same("  for good")
    drag(flag(16),flag(16).applying(.init(translationX:by*16,y:0)));try same("two markers never share a beat")
    click(flag(16));double();try once("⌘D repeats it in the next free bar"){e.p.markers?.map(\.beat)==[0,16,20,32]}

    // MARK: automation points
    e.expandTracks();e.openControls=[3];e.rebuildStrips();paint()
    func point(_ k:Int,_ v:Double)->P {
        let i=e.strips.firstIndex{$0.track==3 && $0.parameter=="Weight"}!
        return Plot(x:e.timelineX-e.viewStart*e.beatScale,step:e.beatScale/4,top:e.rowTop(i)+4,height:e.arrangementRow-12).spot(k,v)
    }
    let part=song.tracks[3].midi!.id
    func curve()->[Int:Double] {e.p.tracks[3].points("Weight")}
    click(point(24,0.5));try check(e.picked == .points(part,"Weight",[24]),"a click picks a point");try same("  and draws nothing")
    erase();try once("Delete removes it"){curve()==[8:1.5,40:1]}
    drag(point(24,0.5),point(28,0.5));try once("a drag moves it"){curve().keys.sorted()==[8,28,40] && abs(curve()[28]!-0.5)<0.02}
    drag(point(24,0.5),point(28,0.5),.option);try once("Option-drag copies it"){curve().keys.sorted()==[8,24,28,40]}
    grab(point(24,0.5),point(28,1));try capture("DirectPoint");escape();try same("Escape puts it back");send(.leftMouseUp,e.pointer);try same("  for good")
    click(point(8,1.5));click(point(24,0.5),.command);try check(e.picked == .points(part,"Weight",[8,24]),"⌘-click picks several")
    drag(point(8,1.5),point(12,1.5));try once("  which move together"){curve().keys.sorted()==[12,28,40]}
    click(point(8,1.5));click(point(24,0.5),.command);double();try once("  and ⌘D repeats them"){curve().keys.sorted()==[8,24,40,56] && curve()[56]==0.5}
    drag(point(0,1),point(30,1),.command);try check(e.picked == .points(part,"Weight",[8,24]),"⌘-drag picks the points it passes")
    click(point(60,1.2));try once("a click on empty space draws a point"){curve().count==4 && abs(curve()[60]!-1.2)<0.03}
    click(point(60,1.2));erase();try check(curve()==song.tracks[3].curves!["Weight"]!,"  which Delete takes away again");undo();undo();try same("  in two steps")
    drag(point(20,0.5),point(30,0.5),.shift);try once("Shift-drag still erases"){curve().keys.sorted()==[8,40]}
    let row=e.strips.firstIndex{$0.track==3 && $0.parameter=="Weight"}!
    click(P(x:e.nestX(e.nesting)+60,y:e.rowTop(row)+e.arrangementRow*0.4));try check(e.picked == .points(part,"Weight",[8,24,40]),"a click on the name of a curve picks all of it")
    e.openControls=[];e.rebuildStrips();e.expandTracks();paint()

    // MARK: clicks that leave the playhead alone, and ⌘T
    var cuts=song;cuts.tracks[3].midi?.regions=[MIDIRegion(start:0,cycle:16,length:16)];cuts.tracks[4].midi?.regions=[MIDIRegion(start:4,cycle:12,length:12)];cuts.loopArea=nil;fresh(cuts);e.expandTracks();e.closeDock();paint()
    func spot(_ lane:Int,_ beat:Double)->P {P(x:e.timelineX+(beat-e.viewStart)*e.beatScale,y:e.rowTop(e.strips.firstIndex{$0.track==lane && $0.parameter==nil}!)+e.arrangementRow*0.6)}
    e.seek(10);paint()
    for (lane,beat) in [(3,6.0),(3,26),(4,1),(4,8)] {click(spot(lane,beat));try check(e.pos==10,"a click on track \(lane) at beat \(beat) leaves the playhead")}
    send(.leftMouseDown,spot(3,6),[],2);send(.leftMouseUp,spot(3,6),[],2);try check(e.pos==10,"  and so does a double click")
    func parts(_ r:Int)->[Double] {e.regionRows[r].map(\.start).filter{$0<16}}
    let sound=e.scene.project.tracks[3].midi!.notes.map(\.start).sorted()
    e.selectRegion(3,e.regionRows[3][0]);e.regionKeys=[RegionKey(3,e.regionRows[3][0]),RegionKey(4,e.regionRows[4][0])]
    let depth=e.history.count
    let entries=NSApp.mainMenu!.items.compactMap(\.submenu).flatMap(\.items),cutter=entries.filter{$0.keyEquivalent=="t" && $0.keyEquivalentModifierMask == .command}
    try check(cutter.map(\.title)==["Split at Playhead"],"⌘T belongs to the split alone")
    (NSApp.delegate as! Host).execute(cutter[0])
    try check(parts(3)==[0,10] && parts(4)==[4,10] && e.history.count==depth+1,"⌘T cuts every selected region in one step")
    try check(e.regionKeys.count==2 && e.regionKeys.allSatisfy{$0.clip.start==10} && e.scene.project.tracks[3].midi!.notes.map(\.start).sorted()==sound,"  keeps every note and selects the ends")
    try capture("DirectSplit")
    erase();try check(parts(3)==[0] && parts(4)==[4],"  which Delete trims off");undo();undo();try check(parts(3)==[0] && e.regionRows[3][0].end==16,"  and undo brings back")
    e.seek(10);e.regionKeys=[];e.selectLane(4);e.splitAtHead();try check(parts(4)==[4,10] && parts(3)==[0],"without a selection it cuts the selected track")
    e.seek(2);let calm=e.p;e.regionKeys=[];e.splitAtHead();try check(e.p==calm && e.notice.contains("inside a region"),"and outside a region it only says so")
    e.seek(0);e.expandTracks()

    // MARK: the loop area
    var looped=song;looped.loopArea=LoopArea(start:8,end:16);fresh(looped)
    let was=e.pos
    click(P(x:e.timelineX+(24-e.viewStart)*e.beatScale,y:e.bottom+50));try check(e.pos==was && e.p.loopArea==LoopArea(start:8,end:16),"a click on the bar numbers beside the area moves nothing")
    for y in [68.0,84] {click(P(x:e.timelineX+(24-e.viewStart)*e.beatScale,y:e.bottom+y));try check(abs(e.pos-24)<0.1,"a click on the times below them places the playhead")
        click(P(x:e.timelineX+(10-e.viewStart)*e.beatScale,y:e.bottom+y));try check(abs(e.pos-10)<0.1 && e.p.loopArea==LoopArea(start:8,end:16),"  under the loop area too")}
    e.seek(0)
    func low(_ beat:Double,_ y:Double)->P {P(x:e.timelineX+(beat-e.rollStart)*e.rollScale,y:e.dockY+y)}
    if !e.docked {e.openDock(3)};e.fitPart();paint()
    drag(low(4,44),low(12,44));try check(e.pos==0,"a drag along the bar numbers of Piano leaves the playhead alone");try once("  and loops that part"){e.p.loopArea==LoopArea(start:4,end:12)}
    click(low(6,58));try check(abs(e.pos-6)<0.1,"  and the times there place the playhead");e.seek(0)
    func strip(_ beat:Double)->P {P(x:e.timelineX+(beat-e.viewStart)*e.beatScale,y:e.bottom+50)}
    click(strip(12));try check(e.picked == .loop && e.p.loopArea?.on==false,"a click picks the loop area and switches it, as before");undo();try same("  one step")
    try capture("DirectLoop")
    click(strip(12));undo();e.choose(.loop);erase();try once("Delete removes the area"){e.p.loopArea==nil}
    drag(strip(12),strip(20));try once("a drag moves it"){e.p.loopArea==LoopArea(start:16,end:24) && e.p.tracks==start.tracks}
    func inside(_ p:Project,_ a:Double)->[Double] {p.tracks[4].midi!.notes.filter{$0.start>=a && $0.start<a+8}.map{$0.start-a}.sorted()}
    grab(strip(12),strip(44),.option);try capture("DirectLoopCopy")
    send(.leftMouseUp,e.pointer,.option);try once("Option-drag copies the music in it"){e.p.loopArea==LoopArea(start:40,end:48) && inside(e.p,40)==inside(start,8) && inside(e.p,8)==inside(start,8)}
    e.choose(.loop);double();try once("⌘D repeats it right after itself"){e.p.loopArea==LoopArea(start:16,end:24) && inside(e.p,16)==inside(start,8)}
    grab(strip(12),strip(20));escape();try same("Escape puts it back");send(.leftMouseUp,e.pointer);try same("  for good")

    // MARK: regions
    var clip=song;clip.tracks[solids].midi?.regions=[MIDIRegion(start:0,cycle:8,length:8),MIDIRegion(start:16,cycle:16,length:16)]
    clip.tracks[solids].midi?.notes.removeAll{(8..<16).contains($0.start)};fresh(clip)
    e.expandTracks();paint()
    func block(_ beat:Double)->P {P(x:e.timelineX+(beat-e.viewStart)*e.beatScale,y:head(.lane(solids),0.7).y)}
    func blocks()->[Double] {e.p.tracks[solids].midi!.regions!.map(\.start)}
    click(block(2));try check(e.regionKeys.count==1 && e.picked==Pick.none,"a click picks the region and lets go of the rest")
    erase();try once("Delete removes it"){blocks()==[16]}
    drag(block(2),block(10));try once("a drag moves it"){blocks()==[8,16]}
    drag(block(2),block(34),.option);try once("Option-drag copies it"){blocks()==[0,16,32] && e.p.tracks[solids].midi!.notes.count==8}
    grab(block(2),block(34));option(true);try check(e.copying,"Option in the middle copies");option(false);try check(!e.copying,"  or moves");escape();send(.leftMouseUp,e.pointer);try same("Escape leaves it")
    click(block(2));double();try once("⌘D repeats it"){blocks()==[0,8,16]}
    e.expandTracks()

    // MARK: notes
    e.openDock(solids);e.fitPart();paint()
    func dot(_ n:Pitch,_ beats:Double=0)->P {P(x:e.timelineX+(n.start+beats+0.4-e.rollStart)*e.rollScale,y:e.keyArea.maxY-(Double(n.pitch)+0.5-e.keyOffset)*e.pitchStep)}
    let list=e.p.tracks[solids].midi!.notes,one=list[1]
    func starts()->[Double] {e.p.tracks[solids].midi!.notes.map(\.start).sorted()}
    click(dot(one));try check(e.selection==[one.id] && e.picked==Pick.none,"a click picks the note");try same("  and changes nothing")
    erase();try once("Delete removes it"){starts().count==5}
    drag(dot(one),dot(one,2));try once("a drag moves it"){starts().count==6 && starts().contains(one.start+2) && !starts().contains(one.start)}
    drag(dot(one),dot(one,2),.option);try once("Option-drag copies it"){starts().count==7 && starts().contains(one.start+2) && starts().contains(one.start)}
    grab(dot(one),dot(one,2));option(true);try check(starts().count==7 && e.copying,"Option in the middle leaves the original");option(false);try check(starts().count==6 && !e.copying && e.selection==[one.id],"  or takes it along")
    escape();try same("Escape puts it back");send(.leftMouseUp,e.pointer);try same("  for good")
    grab(dot(one),dot(one,2));option(true);send(.leftMouseUp,e.pointer);try once("a mouse-up without the key keeps the copy"){starts().count==7}
    click(dot(one));double();try once("⌘D repeats it"){starts().count==7 && starts().contains{$0>one.start && $0<=one.start+4}}

    // MARK: drum hits
    e.showDetail(0);paint()
    func cell(_ k:Int)->P {let z=e.zones.first{$0.help.contains("paint steps")}!.rect;return P(x:z.minX+z.width*(Double(k)+0.5)/16,y:z.midY)}
    func hits()->[Int] {Set(e.p.tracks[0].midi!.notes.filter{$0.start<4}.map{Int($0.start*4)}).sorted()}
    let kick=hits(),first=kick[1],free=(0..<16).last{!kick.contains($0)}!
    click(cell(first));try check(!e.selection.isEmpty && e.picked==Pick.none,"a click picks the hit");try same("  and leaves it there")
    try capture("DirectHit")
    erase();try once("Delete removes it"){hits()==kick.filter{$0 != first}}
    drag(cell(first),cell(free));try once("a drag moves it"){hits()==(kick.filter{$0 != first}+[free]).sorted()}
    drag(cell(first),cell(free),.option);try once("Option-drag copies it"){hits()==(kick+[free]).sorted()}
    grab(cell(first),cell(free));option(true);try check(hits().count==kick.count+1,"Option in the middle leaves the original");escape();try same("Escape puts it back");send(.leftMouseUp,e.pointer);try same("  for good")
    click(cell(free));try check(hits()==(kick+[free]).sorted(),"an empty step is painted");erase();try check(hits()==kick,"  and Delete takes it away again")
    undo();undo();try same("  in two steps")
    click(cell(first));double();try once("⌘D repeats it"){e.p.tracks[0].midi!.notes.count==start.tracks[0].midi!.notes.count+1}
    e.openDock(3)

    // MARK: the backing audio
    var backed=song;backed.music="@bed";fresh(backed);e.expandTracks();paint()
    let row0=P(x:e.audioRow.minX+60,y:e.audioRow.midY)
    click(row0);try check(e.audio.clip != nil && e.picked == .audio,"a click on its row picks the audio");try same("  and changes nothing");try capture("DirectAudio")
    double();try same("⌘D has nothing to repeat");erase()
    try check(e.audio.clip==nil && e.notice.contains("The file stays"),"the message says that the file stays: "+e.notice)
    try once("Delete takes it out of the song"){e.p.music.isEmpty && e.p.tracks==start.tracks}
    try check(e.audio.clip != nil && e.picked == .audio,"the audio is back and picked again after the undo")
    e.selectLane(0);e.toggleDock();e.choose(.none);paint()

    // MARK: the levels of a Clones effect
    var hall=song;let clones=hall.insertEffect(clonesFX,on:4),chain=[CloneLevel(4,[6]),CloneLevel(2,[2,2,2]),CloneLevel(0,[3])]
    hall.tracks[clones].setChain(-1,chain);fresh(hall);e.expandTracks();paint()
    click(head(.lane(clones)));e.openPlugin(clones)
    let rack=hall.tracks[clones].midi!.id,deck=e.plugins[rack]!.view
    func redraw() {let rep=deck.bitmapImageRepForCachingDisplay(in:deck.bounds)!;deck.cacheDisplay(in:deck.bounds,to:rep)}
    func shot(_ name:String)throws {
        deck.printing=true;defer{deck.printing=false}
        let rep=deck.bitmapImageRepForCachingDisplay(in:deck.bounds)!;deck.cacheDisplay(in:deck.bounds,to:rep);try png(rep.cgImage!,"build/\(name).png")
    }
    func level(_ k:Int)->P {
        redraw()
        let n=Double(e.p.tracks[clones].clonePads.chain(-1).count),each=min(128,(deck.bounds.width-28-138)/n)
        return P(x:20+each*(Double(k)+0.5),y:PluginView.rigTop+50)
    }
    func order()->[String] {e.p.tracks[clones].clonePads.base.map(\.title)}
    try check(order()==["Ring 6","Cube 2","Line 3"] && e.picked == .rows([rack]),"a Clones effect with three levels under its pads")
    deck.chain = -1
    click(level(1),[],deck);redraw();try check(e.picked == .level(rack,-1,1) && deck.level==1,"a click picks a level");try same("  and changes nothing")
    try shot("DirectLevel")
    erase();try check(e.notice.contains("Cube 2"),e.notice);try once("Delete takes out the level and not the effect"){order()==["Ring 6","Line 3"]}
    try check(e.picked == .level(rack,-1,1),"the level is picked again after the undo")
    erase();erase();try once("a second Delete does not take the next level"){order()==["Ring 6","Line 3"]}
    drag(level(0),level(2),[],deck);redraw();try check(deck.level==2,"the level stays in hand");try once("a drag moves it inwards"){order()==["Cube 2","Line 3","Ring 6"]}
    drag(level(2),level(0),[],deck);try once("or outwards"){order()==["Line 3","Ring 6","Cube 2"]}
    drag(level(0),level(2),.option,deck);try once("Option-drag copies it"){order()==["Ring 6","Cube 2","Line 3","Ring 6"]}
    drag(level(2),level(0),.option,deck);try once("  in either direction"){order()==["Line 3","Ring 6","Cube 2","Line 3"]}
    drag(level(1),level(1).applying(.init(translationX:9,y:0)),.option,deck);try once("  or right beside itself"){order()==["Ring 6","Cube 2","Cube 2","Line 3"]}
    click(level(2),[],deck);grab(level(0),level(1),[],deck);option(true,deck);try check(e.copying && order()==["Ring 6","Cube 2","Ring 6","Line 3"],"Option in the middle leaves the original")
    redraw();try shot("DirectLevelCopy")
    option(false,deck);try check(!e.copying && order()==["Cube 2","Ring 6","Line 3"],"  or takes it along")
    escape();redraw();try check(e.picked == .level(rack,-1,2) && deck.level==2,"Escape puts it back, and what was picked before");send(.leftMouseDragged,level(2),[],1,deck);send(.leftMouseUp,level(2),[],1,deck);try same("  for good")
    click(level(0),[],deck);double();try check(e.picked == .level(rack,-1,1),"⌘D picks the copy");try once("  which is right after the original"){order()==["Ring 6","Ring 6","Cube 2","Line 3"]}
    // The lit level is what Delete means, whatever else was pressed beside it.
    click(head(.lane(clones)));redraw();click(P(x:200,y:PluginView.rigTop+159),[],deck);try check(e.picked == .level(rack,-1,0),"a press in the rig picks the level it changes");undo()
    e.edit{$0.tracks[clones].setChain(-1,(0..<8).map{CloneLevel(0,[$0+2])})};start=e.p;steps=e.history.count
    drag(level(0),level(3),.option,deck);try same("a full chain takes no copy");click(level(7),[],deck);double();try check(e.notice.contains("8 levels"),e.notice);try same("  in any way")
    drag(level(7),level(0),[],deck);try once("but its levels still move"){order().first=="Line 9" && order().count==8}
    // An undo shows the pad it brought something back to.
    click(level(2),[],deck);erase();deck.chain=4;deck.holdLevel();try check(e.picked == .level(rack,4,0),"another pad has levels of its own")
    undo();try check(deck.chain == -1 && deck.level==2 && e.picked == .level(rack,-1,2),"an undo goes back to the pad it changed")
    erase();deck.window?.close();try check(e.picked==Pick.none,"a closed window leaves nothing picked");undo();try check(e.picked==Pick.none,"  also after an undo");paint()

    // MARK: half and double speed
    fresh(song);e.expandTracks();paint()
    let bar=NSApp.mainMenu!.items.compactMap(\.submenu)
    func entry(_ name:String)throws->NSMenuItem {
        guard let i=bar.flatMap(\.items).first(where:{$0.title==name}) else{throw Problem("Direct: no menu entry called "+name)}
        return i
    }
    func command(_ name:String)throws {let i=try entry(name);i.menu!.performActionForItem(at:i.menu!.index(of:i));paint()}
    func when(_ r:Int,_ p:Project)->[Double] {p.tracks[r].midi!.notes.map(\.start)}
    click(head(.lane(solids)));try command("Half Speed")
    try check(e.notice=="Solids at half speed · ⌘Z to undo","Half Speed says what it did: "+e.notice)
    try once("a track plays at half speed"){when(solids,e.p)==when(solids,song).map{$0*2} && e.p.bars==16 && when(3,e.p)==when(3,song)}
    click(head(.lane(3)));click(head(.lane(4)),.command);try command("Half Speed")
    // Their music ends after bar 15.
    try check(e.notice.contains("2 tracks at half speed · The song is now 30 bars"),"the song grows when it has to: "+e.notice)
    try once("chosen tracks stay together"){when(4,e.p)[0]==when(4,start)[0]*2 && when(3,e.p)[5]==when(3,start)[5]*2}
    click(head(.lane(solids)));try command("Double Speed");try once("a track plays at double speed"){when(solids,e.p)==when(solids,song).map{$0/2}}
    click(head(.lane(echo)));try command("Half Speed");try same("an effect without notes stays as it is")
    e.openDock(solids);e.fitPart();paint()
    let some=e.p.tracks[solids].midi!.notes
    click(dot(some[2]));click(dot(some[3]),.shift);try command("Half Speed")
    try once("chosen notes stretch from the first of them"){when(solids,e.p).sorted()==[0,4,8,16,16,20,24,28] && e.p.tracks[solids].midi!.notes.first{$0.id==some[3].id}!.duration==4}
    try check(e.selection==Set(some[2...3].map(\.id)),"  and are chosen again after the undo")
    fresh(clip);e.expandTracks();paint()
    click(block(2));try command("Half Speed")
    try once("a region stretches with its notes and loops"){e.p.tracks[solids].midi!.regions![0]==MIDIRegion(start:0,cycle:16,length:16) && e.regionKeys.first?.clip.length==16}
    click(block(18));try command("Half Speed");try check(e.p.bars==16 && blocks()==[0,16] && e.p.tracks[solids].midi!.regions![1].length==32,"another one fills the rest of the song")
    click(block(2));try command("Half Speed");click(block(2));let full=e.p,count=e.history.count;try command("Half Speed")
    try check(e.p==full && e.history.count==count && e.notice.hasPrefix("No room for half speed"),"a region never grows over the next: "+e.notice)

    // MARK: preview speed
    fresh(song);e.audio.wait();e.countIn=false
    func chip()throws->P {
        guard let z=e.zones.first(where:{$0.help.hasPrefix("Preview speed")}) else{throw Problem("Direct: no speed chip")}
        return P(x:z.rect.midX,y:z.rect.midY)
    }
    func marks()throws->[Int] {try speedNames.enumerated().compactMap{k,name in let i=try entry("Play at \(name) Speed");i.menu!.update();return i.state == .on ? k:nil}}
    func wait(_ what:String,_ done:()->Bool)throws {
        let limit=Date(timeIntervalSinceNow:20)
        while !done() {
            if Date()>limit {throw Problem("Direct: timed out, "+what)}
            RunLoop.main.run(until:Date(timeIntervalSinceNow:0.004));e.tick()
        }
    }
    // Beats that go by in a second, by the clock on the wall. A Mac that is too
    // busy for sound loses some and never gains any, so this is only an upper
    // limit. The exact beats are in `directChecks`.
    func pace()throws->Double {
        let from=e.pos;try wait("the song to start"){e.pos>from+0.1}
        let t=e.now,b=positionOf(e.audio.mixer);try wait("a while"){e.now>t+0.8}
        return (positionOf(e.audio.mixer)-b)/(e.now-t)
    }
    try check(marks()==[0],"the menu marks normal speed")
    click(try chip());try check(e.speed==0.5 && e.notice.hasPrefix("Half speed · Everything plays an octave lower") && marks()==[1],"the chip slows the song: "+e.notice);try capture("DirectSpeed")
    click(try chip());try check(e.speed==0.25 && marks()==[2],"and slows it again");try capture("DirectSpeedQuarter")
    click(try chip());try check(e.speed==1 && marks()==[0],"and goes back")
    e.play();let normal=try pace();try command("Play at Half Speed");let slow=try pace()
    try check(normal<2.12 && slow<1.08 && e.speed==0.5 && marks()==[1],String(format:"the menu slows it while it plays: %.2f and %.2f beats a second at 120 BPM",normal,slow))
    // A held pad is as old as the beats that went by, at any speed.
    e.press(solids,60,0.8,"x");let t=e.now;try wait("a held pad"){e.now>t+0.5}
    let id=e.p.tracks[solids].midi!.id,passed=e.now-t,age=e.pos-e.liveParts()[id]![0].start;e.setSpeed(0.25);let later=e.pos-e.liveParts()[id]![0].start
    try check(abs(age-passed)<0.05 && abs(later-age)<0.02,String(format:"a pad held for %.2f seconds is %.2f beats old, and %.2f right after the speed changes",passed,age,later))
    e.release("x");e.stop();try same("none of it changes the project")
    try check(!e.dirty && e.speed==0.25,"or needs saving")
    // Recording lands on the beats that were heard.
    e.setSpeed(0.5);e.selectLane(solids);key(15,"r");try check(e.recording,"R records at half speed")
    try wait("beat 1"){e.pos>1};let down=positionOf(e.audio.mixer);e.press(solids,71,0.8,"y")
    let hold=e.now;try wait("half a second"){e.now>hold+0.5};let up=positionOf(e.audio.mixer),lasted=e.now-hold;e.release("y");key(15,"r");e.stop()
    guard let taken=e.p.tracks[solids].midi!.notes.first(where:{$0.pitch==71}) else{throw Problem("Direct: nothing was recorded")}
    try check(abs(taken.start-down)<0.03 && abs(taken.duration-(up-down))<0.03 && taken.duration<lasted+0.08,String(format:"a pad pressed on beat %.2f for %.2f seconds is recorded on beat %.2f, %.2f beats long",down,lasted,taken.start,taken.duration))
    undo();fresh(song);try check(e.speed==1,"another project opens at normal speed")

    // MARK: menus
    // A right-click picks what is under it, so the menu and the keys always
    // mean the same thing.
    fresh(looped);e.expandTracks();paint()
    func right(_ pt:P,_ view:NSView?=nil) {
        let v:NSView=view ?? e
        v.rightMouseDown(with:NSEvent.mouseEvent(with:.rightMouseDown,location:v.convert(pt,to:nil),modifierFlags:[],timestamp:e.now,windowNumber:v.window!.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!);paint()
    }
    func menuRow(_ path:String...)->MenuItem? {e.activeMenu?.find(path)}
    func take(_ path:String...)throws {
        guard let i=e.activeMenu?.find(path),i.usable,let action=i.action else{throw Problem("Direct: no row \(path.joined(separator:" > ")) in \(e.activeMenu?.items.map(\.title) ?? [])")}
        e.activeMenu?.close();action();paint()
    }
    func room() {StudioMenu.room=e.window!.convertToScreen(e.convert(e.bounds,to:nil))}
    func snap(_ name:String,_ path:String...)throws {
        guard let m=e.activeMenu,m.open(path) else{throw Problem("Direct: no menu for "+name)}
        try capture(name)
        let image=NSBitmapImageRep(data:try Data(contentsOf:URL(fileURLWithPath:"build/\(name).png")))!.cgImage!
        try menuPicture(name,image,e.window!.convertToScreen(e.convert(e.bounds,to:nil)),m)
    }
    room()
    right(head(.lane(4)));try check(e.chosenRows==[.lane(4)] && menuRow("Duplicate Track")?.shortcut=="⌘D" && menuRow("Delete Track")?.shortcut=="⌫","a right-click picks the track and its menu shows the keys")
    try snap("DirectMenuTime","Duplicate Track","In Time");try take("Duplicate Track","In Time","A Bar Later");try once("the menu makes a canon"){e.p.tracks.count==last+2}
    right(head(.lane(4)));try take("Duplicate Track");try once("a click on the row itself makes a plain copy"){e.p.tracks.count==last+2}
    right(head(.lane(1)));try take("Delete Track");try once("the menu deletes a drum track"){e.p.tracks[1].gone==true}
    click(head(.lane(3)));click(head(.lane(4)),.shift);right(head(.lane(4)))
    try check(e.chosenRows==[.lane(3),.lane(4)] && menuRow("Delete 2 Tracks") != nil && menuRow("Duplicate 2 Tracks") != nil,"on one of several tracks the menu is about all of them");try snap("DirectMenuSeveral","Duplicate 2 Tracks","In Space")
    try take("Color","Gold");try once("they change color together"){e.p.tracks[3].color==5 && e.p.tracks[4].color==5 && e.p.tracks[solids].color==song.tracks[solids].color}
    right(head(.lane(4)));try take("Delete 2 Tracks");try once("and go together"){e.p.group(light)==nil}
    right(head(.lane(solids)));try check(e.chosenRows==[.lane(solids)] && menuRow("Delete Track") != nil,"on another track it is about that one");e.activeMenu?.close()
    right(head(.stack(light)));try check(e.picked == .rows([light]) && menuRow("Delete Stack")?.detail=="With its tracks","a stack has the same rows");try snap("DirectMenuStack","Duplicate Stack")
    try take("Duplicate Stack");try once("it is copied with all it holds"){e.p.groups.count==3}
    right(head(.stack(light)));try take("Delete Stack");try once("or deleted"){e.p.group(light)==nil}
    right(head(.lane(echo)));try check(menuRow("Delete Effect")?.shortcut=="⌫" && e.selected==echo,"so does an effect");try take("Delete Effect");try once("which leaves its track"){e.p.rack(3).count==1}
    right(flag(16));try check(e.picked == .marker(verse) && menuRow("Delete Marker")?.shortcut=="⌫","and a marker");try take("Duplicate Marker");try once("which gets a copy"){e.p.markers?.count==4}
    right(flag(16));try take("Delete Marker");try once("or goes"){e.p.markers?.count==2}
    right(strip(12));try take("Copy Its Music After It");try once("the loop area copies its music from the ruler"){e.p.loopArea==LoopArea(start:16,end:24)}
    // The nested menu of a track means the track, whatever else is chosen.
    fresh(clip);e.expandTracks();paint()
    right(block(2));try check(e.regionKeys.count==1 && menuRow("Track","Delete Track") != nil && menuRow("Track","Delete Track")?.shortcut==nil,"in the menu of a region Delete is the key of the region");try snap("DirectMenuRegion","Speed")
    try take("Speed","Half Speed");try once("a region at half speed"){blocks()==[0,16] && e.p.tracks[solids].midi!.regions![0].length==16}
    right(block(2));try take("Track","More","Half Speed");try once("the whole track at half speed"){blocks()==[0,32]}
    // The audio, and a level in its own window.
    fresh(backed);e.expandTracks();paint();right(row0);try check(e.picked == .audio && menuRow("Tempo","Half Tempo") != nil && menuRow("Remove Audio")?.shortcut=="⌫","the audio has a menu")
    try snap("DirectMenuAudio","Tempo");try take("Remove Audio");try once("  which can remove it"){e.p.music.isEmpty}
    fresh(hall);e.expandTracks();e.openPlugin(clones);let again=e.plugins[rack]!.view;again.chain = -1
    let print2=again.bitmapImageRepForCachingDisplay(in:again.bounds)!;again.cacheDisplay(in:again.bounds,to:print2)
    right(P(x:20+128*1.5,y:PluginView.rigTop+50),again);try check(e.picked == .level(rack,-1,1) && menuRow("Delete Level")?.shortcut=="⌫","so does a level");try take("Move Inwards");try once("  which can move it"){order()==["Ring 6","Line 3","Cube 2"]}
    again.window?.close();paint()
    // Points, notes and the space below the tracks.
    fresh(song);e.expandTracks();e.openControls=[3];e.rebuildStrips();paint()
    click(point(24,0.5));right(point(24,0.5));try take("Delete 1 Point");try once("a chosen point goes from the menu"){curve()==[8:1.5,40:1]}
    e.openControls=[];e.rebuildStrips();e.openDock(solids);e.fitPart();paint()
    let first2=e.p.tracks[solids].midi!.notes[2];click(dot(first2));right(dot(first2));try take("Speed","Double Speed");try once("a note at double speed"){e.p.tracks[solids].midi!.notes.first{$0.id==first2.id}!.duration==1}
    // Rows fill the list until they are made lower by hand.
    e.closeDock();e.expandTracks();e.edit{$0.remove([.stack(rhythm)])};e.manualRow=23;e.positionTracks(0);paint()
    let under=P(x:e.timelineX+200,y:e.rowTop(e.strips.count)+e.arrangementRow*0.6)
    right(under);try check(menuRow("Drum Tracks")?.detail==drumNames.prefix(3).joined(separator:", "),"below the tracks there is a menu to add some");try snap("DirectMenuBlank")
    try take("Drum Tracks");try check(!e.p.drumsMissing,"  the drums among them");undo();undo();try same("  in one step");e.manualRow=nil
    // The channel strip and the mixer.
    e.closeDock();e.selectLane(3);paint();right(slot(echo));try check(e.chosenRows==[.lane(echo)] && menuRow("Delete Effect")?.shortcut=="⌫","a slot is picked by a right-click too")
    try check(menuRow("Duplicate Effect","In Time")?.enabled==false,"an effect without notes has nothing to play later")
    try take("Duplicate Effect","Copy");try once("its menu copies it"){e.p.rack(3)==[echo,song.tracks.count,mute]}
    e.toggleMixer();let desk=e.mixerPanel!.board;desk.setFrameSize(NSSize(width:1180,height:430))
    let rep=desk.bitmapImageRepForCachingDisplay(in:desk.bounds)!;desk.cacheDisplay(in:desk.bounds,to:rep)
    right(slot(reverb,0.5,desk),desk);try check(e.chosenRows==[.lane(reverb)] && menuRow("Delete Effect") != nil,"and in the mixer");e.activeMenu?.close();e.toggleMixer()

    // MARK: small windows
    fresh(looped);e.window?.setContentSize(NSSize(width:1024,height:704));e.expandTracks();e.openControls=[3];e.rebuildStrips();e.setSpeed(0.5);paint()
    click(head(.lane(3)));click(head(.lane(4)),.shift);grab(head(.lane(3)),head(.lane(solids),0.9),.option);try capture("DirectSmall");escape();send(.leftMouseUp,e.pointer)
    click(point(24,0.5));try capture("DirectSmallPoint");e.setSpeed(1)
    e.openControls=[];e.rebuildStrips();e.expandTracks();paint();room();right(head(.lane(3)));try snap("DirectSmallMenu","Duplicate Track","In Time");e.activeMenu?.close()
    e.saved=e.p
    print("Direct manipulation passed")
}

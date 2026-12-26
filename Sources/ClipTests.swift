import AppKit
import QuartzCore

// A picture as a few coarse numbers, to compare two of different sizes.
func coarse(_ i:CGImage,_ w:Int=12,_ h:Int=8)->[Double] {
    var out=[UInt8](repeating:0,count:w*h*4)
    let c=CGContext(data:&out,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:rgbSpace,bitmapInfo:flags)!
    c.interpolationQuality = .high;c.draw(i,in:R(x:0,y:0,width:w,height:h))
    return out.enumerated().filter{$0.offset%4<3}.map{Double($0.element)}
}
func apart(_ a:[Double],_ b:[Double])->Double {zip(a,b).reduce(0){$0+abs($1.0-$1.1)}/Double(a.count)}
// `--clip-sheets [instrument or effect names]`: every pad of each instrument, one
// row a key, one column a moment, large and at the size of a key.
func clipSheets()throws {
    let args=CommandLine.arguments,at=args.firstIndex(of:"--clip-sheets")!,only=args[(at+1)...].filter{!$0.hasPrefix("-")}
    var looks=[(String,KeyLook,[Int])]()
    for i in instruments.indices {
        var p=Project.beat().forEditing();p.tracks.append(.visual(i))
        let tr=p.tracks[3],keys=tr.visualFX ? (0..<12).map{tr.padKey($0)}:i==8 ? Array(stride(from:24,to:48,by:2)):Array(stride(from:48,to:84,by:3))
        looks.append((instruments[i],p.keyLook(3),keys))
    }
    for k in fxKinds.indices {
        for host in [helixID,2,rosetteID,gladeID] {
            var p=Project.beat().forEditing();p.tracks.append(.visual(host));p.version=5
            let r=p.insertEffect(k,on:3)
            looks.append((fxKinds[k].name+" on "+instruments[host],p.keyLook(r),(0..<12).map{p.tracks[r].padKey($0)}))
        }
    }
    for (name,look,keys) in looks where only.isEmpty || only.contains(where:{name.lowercased().hasPrefix($0.lowercased())}) {
        let columns=KeySheet.count/2,aspect=KeyFrame(look,look.lane.action(keys[0])!).aspect,sizes=[72,48,33]
        let wide=sizes.reduce(0){$0+columns*(Int(Double($1)*aspect)+3)+16}
        let c=CGContext(data:nil,width:wide,height:keys.count*75,bitsPerComponent:8,bytesPerRow:0,space:rgbSpace,bitmapInfo:flags)!
        c.setFillColor(rgb(0x30343c));c.fill(R(x:0,y:0,width:c.width,height:c.height))
        c.interpolationQuality = .high
        var cost=0.0,worst=0.0
        for (y,key) in keys.enumerated() {
            guard let action=look.lane.action(key) else{continue}
            let begin=ProcessInfo.processInfo.systemUptime
            guard let painter=KeyPainter(KeyScene(look,action)) else{throw Problem("No clip for \(name)")}
            while !painter.finished {if painter.paint(KeySheet.count)==0 {throw Problem("The graphics processor dropped a clip of \(name)")}}
            let sheet=painter.sheet.image!
            let took=(ProcessInfo.processInfo.systemUptime-begin)*1000;cost+=took;worst=max(worst,took)
            for x in 0..<columns {
                let im=sheet.cropping(to:painter.sheet.place(x*2).insetBy(dx:2,dy:2))!
                var left=0
                for n in sizes {
                    let across=Int(Double(n)*aspect)
                    c.draw(im,in:R(x:left+x*(across+3),y:(keys.count-1-y)*75+(72-n)/2,width:across,height:n));left+=columns*(across+3)+16
                }
            }
        }
        try png(c.makeImage()!,"build/clips-"+name.replacingOccurrences(of:" ",with:"-")+".png")
        let past=Archive.shared.tally()
        print(name,String(format:"%.1f ms a clip, worst %.1f",cost/Double(keys.count),worst),past.drawn>0 ? "· \(past.drawn) echo pictures, \(past.megabytes) MB":"");fflush(stdout)
    }
}

// `--screens --clips-ui`: the screens above the keys of Musical Typing, the card
// over them, playing with the mouse, and the marks of the selected notes.
func clipsUI(_ e:Editor,_ capture:(String)throws->Void)throws {
    let t=ClipTest(e)
    defer{if let folder=e.deck.store.folder {try? FileManager.default.removeItem(at:folder)}}
    try t.everyPad()
    try t.strip()
    try t.card()
    try t.changes()
    try t.mouse()
    try t.marks(capture)
    try t.folder()
    print("Clips: every instrument and effect, the strip, card, knobs, mouse, marks and folder passed")
}
private struct ClipTest {
    let e:Editor
    init(_ e:Editor) {self.e=e}
    var deck:KeyDeck {e.deck}
    var places:[KeyScreens.Place] {deck.screens.places}
    func need(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Clips: "+what)}}
    func run(_ seconds:Double) {RunLoop.main.run(until:Date(timeIntervalSinceNow:seconds))}
    // Draws the panes as the screen gets them, not as a screenshot.
    func refresh(_ view:NSView?=nil) {let v=view ?? e;let rep=v.bitmapImageRepForCachingDisplay(in:v.bounds)!;v.cacheDisplay(in:v.bounds,to:rep)}
    func settle(_ what:String)throws {
        refresh();if let t=e.typing {refresh(t)}
        let patience=e.now+40
        run(0.06);while !deck.store.settled && e.now<patience {run(0.02)}
        try need(deck.store.settled,"never finished: "+what)
    }
    func open(_ p:Project,_ beat:Double=0,_ lane:Int?=nil)throws {
        e.saved=e.p;e.replace(p);e.until=0;if let lane {e.selectLane(lane)};e.seek(beat);try settle(p.name)
    }
    func size(_ w:Double,_ h:Double) {e.window?.setContentSize(NSSize(width:w,height:h))}
    func send(_ kind:NSEvent.EventType,_ at:P,_ mods:NSEvent.ModifierFlags=[]) {
        let event=NSEvent.mouseEvent(with:kind,location:e.convert(at,to:nil),modifierFlags:mods,timestamp:e.now,windowNumber:e.window!.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
        switch kind {
        case .leftMouseDown:e.mouseDown(with:event)
        case .leftMouseDragged:e.mouseDragged(with:event)
        case .mouseMoved:e.mouseMoved(with:event)
        default:e.mouseUp(with:event)
        }
    }
    // Musical Typing, which opens for it.
    func keyboard()throws->TypingKeys {
        if e.typing==nil {e.toggleTyping()}
        guard let keys=e.typing else{throw Problem("Clips: no Musical Typing")}
        return keys
    }
    // A key of the piano roll.
    func key(_ pitch:Int)->P {P(x:e.keyArea.minX-40,y:e.keyArea.maxY-(Double(pitch)+0.5-e.keyOffset)*e.pitchStep)}

    // Whatever has pads must show what each does, without a word about it here.
    // New instruments and effects are in these lists by themselves.
    func everyPad()throws {
        var looks=[(String,KeyLook,[Int])]()
        for i in instruments.indices {
            // A set that nobody has put a model on yet has nothing to show.
            if let s=Staging.of(i) {
                let demo=Scene(s.demo())
                if demo.diorama(s,s.still,demo.playing([10,10,10],[:]))?.sets.isEmpty != false {print("\(s.name) has no models yet. Its clips were not compared");continue}
            }
            var p=Project.beat().forEditing();p.tracks.append(.visual(i));let tr=p.tracks[3]
            looks.append((instruments[i],p.keyLook(3),tr.visualFX ? (0..<12).map{tr.padKey($0)}:i==8 ? [28,34,40]:[52,62,72]))
        }
        // An effect on something that finds its own frame.
        for k in [echoFX,muteFX] {
            var p=Project.beat().forEditing();p.tracks.append(.visual(gladeID));p.version=5
            let r=p.insertEffect(k,on:3)
            looks.append((fxKinds[k].name+" on Glade",p.keyLook(r),(0..<12).map{p.tracks[r].padKey($0)}))
        }
        for k in fxKinds.indices {
            var p=Project.beat().forEditing();p.tracks.append(.visual(helixID));p.version=5
            let r=p.insertEffect(k,on:3)
            looks.append((fxKinds[k].name,p.keyLook(r),(0..<12).map{p.tracks[r].padKey($0)}))
        }
        var weak=[(Double,String)]()
        for (name,look,keys) in looks {
            var seen=[(Int,[Double])]()
            for key in keys {
                guard let action=look.lane.action(key) else{throw Problem("Clips: \(name) does nothing on \(pitchName(key))")}
                guard let painter=KeyPainter(KeyScene(look,action)) else{throw Problem("Clips: no clip for \(name)")}
                while !painter.framed {try need(painter.paint(3)==2,"\(name) looks for its frame too greedily")}
                let clip=painter.scene,f=clip.frame,shots=try moments(clip,[0.07,0.3,0.5,0.8,1.05])
                try need(R(x:0,y:0,width:1,height:1).insetBy(dx:-1e-9,dy:-1e-9).contains(f.crop) && (!f.open || f.crop.width>0.3 && abs(f.aspect-1)<1e-9) && painter.sheet.crop==f.crop,"\(name), \(pitchName(key)): \(f.crop) is no frame")
                let moved=shots.dropFirst().map{apart($0,shots[0])}.max()!*clip.frame.light
                weak.append((moved,"\(name) \(pitchName(key)) against nothing"))
                try need(moved>1,"\(name), \(pitchName(key)) shows nothing: \(moved)")
                seen.append((key,shots.dropFirst().flatMap{$0}.map{$0*clip.frame.light}))
            }
            for (i,a) in seen.enumerated() {
                for b in seen[(i+1)...] {
                    let d=apart(a.1,b.1);weak.append((d,"\(name) \(pitchName(a.0)) against \(pitchName(b.0))"))
                    try need(d>0.5,"\(name) shows the same on \(pitchName(a.0)) and \(pitchName(b.0)): \(d)")
                }
            }
        }
        print("The clips that differ least, of 255:")
        for (d,what) in weak.sorted(by:{$0.0<$1.0}).prefix(8) {print(String(format:"  %.1f ",d),what)}
    }
    // Some moments of a clip as it is framed on a key, drawn in one go.
    func moments(_ clip:KeyScene,_ times:[Double])throws->[[Double]] {
        guard let gpu=Gpu.shared else{throw Problem("Clips: no graphics processor")}
        let n=240,c=clip.frame.crop,part=R(x:c.minX*240,y:c.minY*240,width:c.width*240,height:c.height*240)
        return try autoreleasepool {
            let take=Take(gpu),shots=times.map{ t in let out=take.picture(n,.shared);clip.picture(take,t,out);return out}
            var out=[[Double]]()
            guard take.finish({out=shots.map{coarse($0.photo!.cropping(to:part)!,24,24)}}) else{throw Problem("Clips: the graphics processor dropped a picture")}
            return out
        }
    }

    // The picture of a view as a screenshot.
    func shoot(_ view:NSView,_ name:String)throws {
        e.printingFrame=true;defer{e.printingFrame=false}
        let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!;view.cacheDisplay(in:view.bounds,to:rep)
        try png(rep.cgImage!,"build/\(name).png")
    }
    // Every key that does something shows its own clip above it, all in one strip,
    // and nothing else has a layer.
    func check(_ what:String)throws {
        let keys=try keyboard(),seen=(TypingKeys.whites+TypingKeys.blacks).map{keys.base+$0}.filter{$0<=127 && e.keyAction($0) != nil}
        try need(places.map(\.pitch)==seen,"\(what): clips on \(places.map(\.pitch)) instead of \(seen)")
        try need(Set(deck.screens.films.keys)==Set(seen),"\(what): layers for keys that cannot be seen")
        var edge=0.0
        for p in places.sorted(by:{$0.pitch<$1.pitch}) {
            let f=deck.screens.films[p.pitch]!,key=keys.keyRect(p.pitch-keys.base),name=pitchName(p.pitch)
            try need(p.action==e.keyAction(p.pitch) && f.sheet != nil && f.sheet===deck.store.sheet(deck.cast!.name(p.action)) && !f.layer.isHidden && f.layer.animation(forKey:"film") != nil,"\(what): \(name) does not play its clip")
            try need(p.rect.size==places[0].rect.size && p.rect.minY==places[0].rect.minY && p.rect.width==p.rect.height && p.rect.width>=20,"\(what): \(name) has a screen unlike the others, \(p.rect)")
            try need(abs(p.rect.midX-key.midX)<=0.5 && p.rect.maxY<key.minY && p.rect.minX>=edge+2,"\(what): the screen of \(name) is not above it alone, \(p.rect)")
            edge=p.rect.maxX
        }
    }
    func strip()throws {
        size(1400,880);let keys=try keyboard()
        try need(keys.bounds.size==NSSize(width:816,height:300),"Musical Typing opens with \(keys.bounds.size)")
        for i in instruments.indices {
            var p=Project.beat().forEditing();p.tracks.append(.visual(i));p.bars=4
            try open(p,2.4,3);try check(instruments[i]);try shoot(keys,"Clips"+instruments[i])
        }
        for k in fxKinds.indices {
            var p=Project.beat().forEditing();p.tracks.append(.visual(k%2==0 ? helixID:rosetteID));p.version=5
            let pad=p.tracks[3].padKey(0);p.tracks[3].midi?.notes=[Pitch(pitch:pad,start:0,duration:4,velocity:1)]
            let r=p.insertEffect(k,on:3)
            try open(p,1,r);try check(fxKinds[k].name);try shoot(keys,"ClipsOn"+fxKinds[k].name)
        }
        // At every size. A low panel leaves all its room to the keys.
        try open(.helixDemo(),8.7);e.press(e.selected,keys.base+4,0.8,"test:a");e.press(e.selected,keys.base+8,0.8,"test:b")
        for (w,h) in [(650.0,226.0),(650,250),(816,248),(816,340),(1600,300),(1600,520)] {
            keys.window?.setContentSize(NSSize(width:w,height:h));try settle("\(w) by \(h)")
            let white=keys.keyRect(0)
            if keys.glass>0 {try check("\(w) by \(h)")}else{try need(places.isEmpty && deck.screens.films.isEmpty && white.minY==keys.housing.minY,"\(w) by \(h): room for screens that are not there")}
            try need((keys.glass>0)==(h>=247) && white.height>=120 && white.maxY==keys.housing.maxY,"\(w) by \(h): screens of \(keys.glass), keys \(white.height) high")
            try shoot(keys,"ClipsKeys\(Int(w))x\(Int(h))")
        }
        e.release();keys.window?.setContentSize(NSSize(width:816,height:300));try settle("the usual size")
        // Another octave, up to where the keys end.
        func strike(_ c:String,_ code:UInt16) {_=keys.handle(NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:e.now,windowNumber:0,context:nil,characters:c,charactersIgnoringModifiers:c,isARepeat:false,keyCode:code)!)}
        strike("x",7);try settle("an octave up");try need(places.map(\.pitch).min()==72,"the clips must follow the octave");try check("an octave up")
        for _ in 0..<5 {strike("x",7)};try settle("the last octave")
        try need(keys.base==120 && places.map(\.pitch).max()!<=127,"no screen plays for a key that is not there");try check("the last octave")
        for _ in 0..<5 {strike("z",6)};try need(keys.base==60,"back to the first octave")
        // The piano roll has none of this.
        try need(e.layer!.sublayers!.allSatisfy{$0 !== deck.screens.glass} && deck.screens.glass.superlayer===keys.layer,"the clips belong to Musical Typing alone")
        try need(e.keyLetter(keys.base)=="A","the piano must show the letters of Musical Typing")
        // Nothing is left on the home screen or of a closed keyboard, which asks for
        // its clips by itself when it opens. Those that are still looked for in the
        // folder count. Closed again, the missing ones are not drawn for nobody.
        try settle("the first octave");try check("Helix")
        let live=deck.screens.glass
        func gone(_ what:String)throws {run(0.1);try need(live.isHidden && deck.screens.films.isEmpty,what+" keeps its clips")}
        e.showHome();try gone("the home screen");e.closeHome();try settle("closing the home screen");try check("back in the song")
        let patience=e.now+20,drawn=deck.store.drawn
        e.toggleTyping();try gone("a closed keyboard");deck.store.forget();e.toggleTyping();refresh(keys)
        while deck.store.settled && e.now<patience {run(0.01)}
        try need(!deck.store.settled,"an open keyboard must ask for its clips")
        e.toggleTyping();while !deck.store.settled && e.now<patience {run(0.01)}
        try need(deck.store.settled && deck.store.drawn<drawn+12,"a closed keyboard still has clips drawn")
        e.toggleTyping();try settle("opening the keyboard");try check("opened again")
        // A change made while it was closed shows at once.
        e.toggleTyping();run(0.1);e.edit{$0.tracks[3].height=1.9};run(0.1);e.toggleTyping();try settle("a change in between")
        try need(deck.cast!.look==e.p.keyLook(3),"the keyboard opens with clips from before");try check("after a change in between");e.restore()
        // It floats above the picture of performance mode, so its clips go on there.
        try settle("undo");e.showPerformance(true);e.layoutDisplay();try settle("performing");try check("performing")
        e.showPerformance(false);e.layoutDisplay();try settle("leaving performance mode")
        // Reduce Motion gets a still.
        KeyDeck.still=true;run(0.7)
        try need(deck.screens.films.values.allSatisfy{$0.layer.animation(forKey:"film")==nil && !$0.layer.isHidden && $0.layer.contentsRect.width<0.2},"Reduce Motion must show one moment")
        KeyDeck.still=false;run(0.7);try check("moving again")
    }
    func card()throws {
        try open(.helixDemo(),8.7);let keys=try keyboard();try settle("Helix")
        func hover(_ at:P?,_ seconds:Double=0.4) {keys.point(at ?? P(x:-5,y:-5));run(seconds)}
        func low(_ i:Int)->P {let r=keys.keyRect(i);return P(x:r.midX,y:r.maxY-10)}
        func screen(_ i:Int)->P {let r=keys.screenRect(i)!;return P(x:r.midX,y:r.midY)}
        var pitch:Int? {deck.card?.spot?.pitch}
        hover(low(3),0.1);try need(pitch==nil,"the card must wait until the pointer rests")
        run(0.4);try need(pitch==63 && deck.card?.face.title=="Twin" && deck.card?.face.detail==pitchName(63),"no card over the key")
        // It stands above the strip, in the middle of its key.
        let host=keys.window!,top=host.convertToScreen(keys.convert(keys.screenRect(3)!,to:nil)),at=deck.card!.spot!.at
        try need(at.y>=top.maxY && abs(at.x-top.midX)<1,"the card covers the screens: \(at), \(top)")
        try settle("the large clip")
        try need(deck.card!.face.far.sheet != nil && deck.card!.face.far.sheet!.tall==272,"the card must get the whole picture")
        hover(low(4),0.06);try need(pitch==64,"the next card must follow at once")
        hover(screen(5),0.06);try need(pitch==65,"a screen belongs to its key")
        hover(screen(6),0.06);try need(pitch==66,"and so does that of a black key")
        // Where two white keys meet without a black one, the strip is empty.
        hover(P(x:keys.keyRect(4).maxX+1,y:screen(4).y),0.1);try need(pitch==nil,"nothing is between E and F")
        hover(low(7));try need(pitch==67,"another key must bring it back")
        hover(nil,0.1);try need(pitch==nil,"the card must go with the pointer")
        // Pitches have one, too. The piano roll has none, on no key and no name.
        try open(.glassGarden(),5.3,4);hover(low(2));try settle("a pitch")
        try need(pitch==keys.base+2 && deck.card?.face.title==pitchName(keys.base+2) && deck.card?.face.far.sheet != nil,"a pitch must have a card")
        hover(nil,0.1);try open(.helixDemo(),8.7)
        for x in [key(63).x,40] {
            send(.mouseMoved,P(x:x,y:key(63).y));run(0.6)
            try need(e.pianoKey(e.pointer)==63 && deck.card?.spot==nil,"the piano roll must show no card")
        }
        e.pointer=P(x:-1,y:-1)
    }
    func changes()throws {
        _=try keyboard();try open(.helixDemo(),8.7);run(0.4)
        let cast=deck.cast!,drawn=deck.store.drawn
        // Notes, names, mutes and the level of a track do not change what a key does.
        e.edit{$0.tracks[3].name="Mine";$0.tracks[3].volume=0.5;$0.tracks[3].midi!.notes.removeLast()};run(0.4)
        try need(deck.cast===cast && deck.store.drawn==drawn,"clips must not be drawn again for a name or a note")
        // A knob does, once it is let go.
        let shown=deck.screens.films[62]!.sheet!
        e.drag=e.zones.last;e.edit{$0.tracks[3].height=0.3};run(0.5)
        try need(deck.cast===cast && deck.store.drawn==drawn,"nothing is drawn while a knob turns")
        e.drag=nil
        for _ in 0..<30 {run(0.01);try need(deck.screens.films.values.allSatisfy{$0.sheet != nil},"the old clips must stay until the new ones are there")}
        try settle("a knob")
        try need(deck.cast !== cast && deck.screens.films[62]!.sheet !== shown && deck.store.drawn>=drawn+12,"a knob must change the clips")
        try check("after a knob")
        let more=deck.store.drawn;e.restore();run(0.4);try settle("undo")
        try need(deck.store.drawn==more,"undo must find the clips from before")
        // Another effect on a key, and none.
        e.edit{$0.tracks[3].shapeMap=[60:5,61:12]};try settle("another effect on a key")
        try need(places.first{$0.pitch==60}?.action==places.first{$0.pitch==65}?.action && !places.contains{$0.pitch==61} && deck.store.drawn==more,"a key must show the effect that is on it")
        // Nothing is drawn while the panes move.
        e.navigationUntil=e.now+0.6;e.edit{$0.tracks[3].height=1.7};let still=deck.store.drawn;run(0.5)
        try need(deck.store.drawn==still,"clips must wait while the panes move");try settle("after moving")
        // The clips of an effect depend on what it is on.
        var p=Project.beat().forEditing();p.tracks.append(.visual(helixID));p.version=5
        let r=p.insertEffect(lightFX,on:3)
        try open(p,1,r);let one=deck.cast!.name(60)
        e.edit{$0.tracks[3].color=2;$0.tracks[3].height=1.7};run(0.4);try settle("the host")
        try need(deck.cast!.name(60) != one,"the clips of an effect must follow its instrument")
        try need(p.keyLook(3).usual.isEmpty && p.keyLook(r).host?.instrument==helixID,"an effect must know its host")
        let giant=Project.giant(),begin=CACurrentMediaTime()
        for r in giant.tracks.indices {_=KeyCast(giant.keyLook(r)).name(60)}
        print(String(format:"Names for the clips of a lane take %.2f ms in a project of %d lanes",(CACurrentMediaTime()-begin)*1000/Double(giant.tracks.count),giant.tracks.count))
    }
    func mouse()throws {
        // The keys of Musical Typing and their screens.
        let keys=try keyboard();try open(.helixDemo(),8.7)
        func click(_ kind:NSEvent.EventType,_ r:R) {
            let m=NSEvent.mouseEvent(with:kind,location:keys.convert(P(x:r.midX,y:r.midY),to:nil),modifierFlags:[],timestamp:e.now,windowNumber:keys.window!.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
            switch kind {case .leftMouseDown:keys.mouseDown(with:m);case .leftMouseDragged:keys.mouseDragged(with:m);default:keys.mouseUp(with:m)}
        }
        var sounding:[Int] {e.held.filter{$0.released==nil}.map(\.event.pitch)}
        for i in TypingKeys.letters.indices {
            click(.leftMouseDown,keys.screenRect(i)!);try need(sounding==[keys.base+i],"a click on a screen must play its key, not \(sounding)")
            click(.leftMouseUp,keys.screenRect(i)!)
        }
        click(.leftMouseDown,keys.screenRect(2)!);click(.leftMouseDragged,keys.keyRect(3));try need(sounding==[keys.base+3],"sliding from a screen to the next key")
        click(.leftMouseUp,keys.keyRect(3));try need(sounding.isEmpty,"a screen must let go")
        e.toggleTyping();run(0.6)
        // The keys of the piano roll.
        try open(.helixDemo(),8.7)
        send(.leftMouseDown,key(62));try need(e.held.map(\.event.pitch)==[62],"the mouse must play a key")
        run(0.5);try need(e.held.map(\.event.pitch)==[62],"a key must sound for as long as it is held")
        send(.leftMouseDragged,key(63));send(.leftMouseDragged,key(63))
        try need(e.held.filter{$0.released==nil}.map(\.event.pitch)==[63],"sliding must play the next key alone, not \(e.held.map(\.event.pitch))")
        send(.leftMouseUp,key(63));run(0.5);try need(e.held.isEmpty,"a key must stop with the mouse")
        // A short click is still long enough to see.
        send(.leftMouseDown,key(64));send(.leftMouseUp,key(64));run(0.05);try need(e.held.map(\.event.pitch)==[64],"a click must be seen")
        run(0.5);try need(e.held.isEmpty,"a click must end")
        // Quick hands leave nothing behind.
        let begin=e.now;for k in 60..<72 {send(.leftMouseDown,key(k));send(.leftMouseUp,key(k))};run(0.6)
        try need(e.held.isEmpty && e.now-begin<3,"twelve clicks got stuck")
        e.seek(8.7)
    }
    // The rows of the selected notes, on the grid and on the keys.
    func marks(_ capture:(String)throws->Void)throws {
        func spot(_ n:Pitch)->P {P(x:e.timelineX+(n.start+min(0.05,n.duration*0.3)-e.rollStart)*e.rollScale,y:e.keyArea.maxY-(Double(n.pitch)+0.5-e.keyOffset)*e.pitchStep)}
        func photo()throws->NSBitmapImageRep {let rep=e.bitmapImageRepForCachingDisplay(in:e.bounds)!;e.cacheDisplay(in:e.bounds,to:rep);return rep}
        // The color of a row in an empty place of the grid, from 0 to 1.
        func shade(_ rep:NSBitmapImageRep,_ pitch:Int,_ x:Double)->[Double] {
            let s=Double(rep.pixelsWide)/e.width,c=rep.colorAt(x:Int(x*s),y:Int(key(pitch).y*s))!
            return [c.redComponent,c.greenComponent,c.blueComponent]
        }
        try open(.helixDemo(),0);e.seek(3.9);refresh()
        let notes=e.p.tracks[3].midi!.notes,n=notes.first{$0.pitch==64}!,other=notes.first{$0.pitch==69}!
        try need(e.pickedPitches.isEmpty,"nothing is selected yet")
        let grip=e.keyArea.minX+1.2,plain=try photo()
        e.selection=[n.id,other.id];refresh()
        try need(e.pickedPitches==[64,69],"the rows of the selection");let lit=try photo()
        for k in 60..<72 {
            let change=zip(shade(plain,k,grip),shade(lit,k,grip)).map{abs($0-$1)}.max()!
            try need((change>0.15)==[64,69].contains(k),"\(pitchName(k)) is marked wrongly: \(change)")
        }
        try capture("ClipsMarks")
        // They follow a note while it is dragged, and stay with it.
        let at=spot(n),up=P(x:at.x,y:at.y-2*e.pitchStep)
        e.selection=[];refresh();send(.leftMouseDown,at);try need(e.pickedPitches==[64],"a click selects")
        send(.leftMouseDragged,up);refresh();try need(e.pickedPitches==[66],"the marks must follow the note, not \(e.pickedPitches)")
        send(.leftMouseUp,up);refresh();try need(e.pickedPitches==[66],"and stay with it")
        e.restore();refresh();try need(e.pickedPitches.isEmpty || e.pickedPitches==[64],"undo")
        // A copy is what is selected after Option-drag.
        refresh();e.selection=[];send(.leftMouseDown,at,[.option]);send(.leftMouseDragged,up,[.option]);try need(e.pickedPitches==[66],"the marks must follow the copy")
        send(.leftMouseUp,up);e.restore()
        // The same in the view of a single bar.
        e.showDetail(3);refresh();if let m=e.p.tracks[3].midi?.notes.first(where:{$0.start<4}) {e.selection=[m.id]};try settle("a single bar");try capture("ClipsBar")
        e.showTracks();e.openDock(3)
        // Thousands of notes: counted once for each change, not with every picture.
        var p=Project.beat().forEditing();p.bars=160;p.tracks.append(Track(name:"Many",color:2,instrument:2,midi:Part(notes:(0..<20000).map{Pitch(pitch:30+$0*11%70,start:Double($0)*0.03,duration:0.2,velocity:0.8)})))
        try open(p,0,3)
        func cost(_ n:Int,_ body:()->Void)->Double {let t=CACurrentMediaTime();for _ in 0..<n {body()};return (CACurrentMediaTime()-t)*1000/Double(n)}
        let bare=cost(6){refresh()};e.selection=Set(p.tracks[3].midi!.notes.map(\.id))
        let count=cost(1){_=e.pickedPitches},again=cost(1000){_=e.pickedPitches},full=cost(6){refresh()}
        print(String(format:"With 20000 notes selected: %.1f ms to find their rows once, %.4f ms after that. The window draws in %.1f ms, %.1f ms without the selection",count,again,full,bare))
        try need(e.pickedPitches.count==70 && again<0.02 && count<40,"marks of many notes are slow")
        // The same rows as a plain search finds, after every kind of change.
        func plainly(_ what:String)throws {
            let all=e.scene.project.tracks[e.selected].midi?.notes ?? []
            try need(e.pickedPitches==Set(all.filter{e.selection.contains($0.id)}.map(\.pitch)),"the marked rows are wrong after \(what)")
        }
        let few=Set(p.tracks[3].midi!.notes[9000..<9040].map(\.id))
        e.selection=few;try plainly("selecting some")
        var steps=[Double]()
        for up in 1...8 {
            e.edit{q in for i in 9000..<9040 {q.tracks[3].midi!.notes[i].pitch=40+(i+up)%9}}
            refresh();e.deck.forgetRows();steps.append(cost(1){_=e.pickedPitches})
            try plainly("moving them")
        }
        print(String(format:"40 of 20000 notes that move: %.3f ms to find their rows",steps.sorted()[4]))
        try need(e.selection==few && steps.sorted()[4]<0.5,"moving a few of many notes is slow")
        e.restore();try plainly("undo")
        e.selection=few;e.edit{$0.tracks[3].midi!.notes.removeSubrange(8990..<9010)};try plainly("deleting some")
        e.edit{$0.tracks[3].midi!.notes.reverse()};try plainly("another order")
        e.selection=[];try plainly("letting go")
        // A region that repeats has the same note several times.
        var again4=Project.beat().forEditing();again4.bars=8;again4.version=4
        let one=Pitch(pitch:61,start:0,duration:0.5,velocity:1),two=Pitch(pitch:66,start:1,duration:0.5,velocity:1)
        again4.tracks.append(Track(name:"Again",color:2,instrument:2,midi:Part(notes:[one,two],regions:[MIDIRegion(start:0,cycle:4,length:16)])))
        try open(again4,0,3);e.selection=[two.id]
        try need(e.scene.project.tracks[3].midi!.notes.count==8 && e.pickedPitches==[66],"a note that repeats marks its row");try plainly("repeating")
        e.selection=[]
    }
    // What was drawn once is found again, in a folder that never grows past its limit.
    func folder()throws {
        _=try keyboard();defer{e.toggleTyping()}
        try open(.helixDemo(),8.7);let store=deck.store,cast=deck.cast!
        store.flush();guard let folder=store.folder else{throw Problem("Clips: no folder")}
        try need(folder.path.hasPrefix(FileManager.default.temporaryDirectory.path),"tests must stay out of the real folder")
        func size(_ u:URL)->Int {((try? FileManager.default.contentsOfDirectory(at:u,includingPropertiesForKeys:[.fileSizeKey])) ?? []).reduce(0){$0+((try? $1.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0)}}
        let orders=Set(places.map(\.action)).sorted().map{cast.order($0)},second=KeyStore(folder)
        func finish(_ s:KeyStore)throws {
            let patience=e.now+20
            while !s.settled && e.now<patience {if s.waiting {s.paint(28)};run(0.01)}
            try need(s.settled,"a store never finished")
        }
        second.want(orders);try finish(second)
        try need(second.read==12 && second.drawn==0,"the next start must read all clips, not \(second.read)")
        for o in orders {
            let a=coarse(store.sheet(o.name)!.image!,56,32),b=coarse(second.sheet(o.name)!.image!,56,32)
            try need(apart(a,b)<4,"a clip from the folder looks different: \(apart(a,b))")
            let was=store.sheet(o.name)!.crop,now=second.sheet(o.name)!.crop
            try need(was.width<1 && abs(was.minX-now.minX)+abs(was.minY-now.minY)+abs(was.width-now.width)+abs(was.height-now.height)<1e-6,"a clip from the folder forgot its place: \(now)")
        }
        let each=size(folder)/((try? FileManager.default.contentsOfDirectory(atPath:folder.path).count) ?? 1)
        let place=folder.deletingLastPathComponent().appendingPathComponent(folder.lastPathComponent+"-small");defer{try? FileManager.default.removeItem(at:place)}
        let third=KeyStore(place);third.room=each*5;third.limit=orders.isEmpty ? 0:store.sheet(orders[0].name)!.bytes*4
        for o in orders {third.want([o]);try finish(third)}
        third.flush()
        try need(third.drawn==12 && size(place)<=third.room && size(place)>0,"the folder holds \(size(place)) bytes, more than \(third.room)")
        try need(orders.filter{third.sheet($0.name) != nil}.count<=4,"memory must stay within its limit")
        // What memory let go of comes back from the folder.
        third.limit=0;third.room=1<<30
        for o in [orders[0],orders[1],orders[0]] {third.want([o]);try finish(third);third.flush()}
        try need(third.drawn==14 && third.read==1,"a clip was drawn although its file was there: \(third.drawn) drawn, \(third.read) read")
        print(String(format:"A clip takes %d KB in memory and %d KB on disk",store.sheet(orders[0].name)!.bytes>>10,each>>10))
    }
}

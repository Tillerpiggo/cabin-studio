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
        for host in [helixID,2,rosetteID] {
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
            guard let painter=KeyPainter(KeyScene(look,action)),painter.paint(KeySheet.count),let sheet=painter.sheet.image else{throw Problem("No clip for \(name)")}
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
        print(name,String(format:"%.1f ms a clip, worst %.1f",cost/Double(keys.count),worst));fflush(stdout)
    }
}

// `--screens --clips-ui`: the clips on the keys, the card beside a key, playing
// with the mouse, and the marks of the selected notes.
func clipsUI(_ e:Editor,_ capture:(String)throws->Void)throws {
    let t=ClipTest(e)
    defer{if let folder=e.deck.store.folder {try? FileManager.default.removeItem(at:folder)}}
    try t.everyPad()
    print("Clips: every instrument and effect, rows, card, knobs, mouse, Musical Typing, marks and folder passed")
}
private struct ClipTest {
    let e:Editor
    init(_ e:Editor) {self.e=e}
    var deck:KeyDeck {e.deck}
    var places:[KeyScreens.Place] {deck.roll.places}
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
    func key(_ pitch:Int)->P {P(x:e.keyArea.minX-40,y:e.keyArea.maxY-(Double(pitch)+0.5-e.keyOffset)*e.pitchStep)}

    // Whatever has pads must show what each does, without a word about it here.
    // New instruments and effects are in these lists by themselves.
    func everyPad()throws {
        var looks=[(String,KeyLook,[Int])]()
        for i in instruments.indices {
            var p=Project.beat().forEditing();p.tracks.append(.visual(i));let tr=p.tracks[3]
            looks.append((instruments[i],p.keyLook(3),tr.visualFX ? (0..<12).map{tr.padKey($0)}:i==8 ? [28,34,40]:[52,62,72]))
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
                let clip=KeyScene(look,action),shots=try moments(clip,[0.07,0.3,0.5,0.8,1.05])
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
}

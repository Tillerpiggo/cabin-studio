import AppKit
import IOSurface

// `--paint-check`: what the painter puts on the screen against Core Graphics
// drawing the same thing straight away. First random shapes under random clips,
// then every pane that a long list of gestures repaints.
//
// Core Graphics has a flaw that the painter does not copy. When one clip with
// edges between pixels follows another, the old edge is multiplied in again, so
// that the pixels along it depend on what was drawn before. Shapes are therefore
// drawn in a context each, and in panes those pixels are counted by themselves.
// Under a clip it also fills a row or a column that a rounded shape only just
// touches, by less than 1/200 of a pixel, so a few pixels may be far apart.
private struct Apart {
    var pixels=0,levels=[Int](repeating:0,count:256),worst=0,rim=0
    // Compares two pictures. Rows may be padded. `skip` marks the edges of clips.
    mutating func add(_ a:UnsafePointer<UInt8>,_ sa:Int,_ b:UnsafePointer<UInt8>,_ sb:Int,_ w:Int,_ h:Int,_ skip:[Bool]=[])->(x:Int,y:Int,by:Int) {
        var most=(x:0,y:0,by:0)
        pixels+=w*h
        for y in 0..<h {
            let p=a+y*sa,q=b+y*sb
            if memcmp(p,q,w*4)==0 {continue}
            for x in 0..<w {
                let d=(0..<4).reduce(0){max($0,abs(Int(p[x*4+$1])-Int(q[x*4+$1])))}
                if d>1,!skip.isEmpty,skip[y*w+x] {rim+=1;continue}
                if d>0 {levels[d]+=1;if d>most.by {most=(x,y,d)}}
            }
        }
        worst=max(worst,most.by)
        return most
    }
    // Pixels per million that are more than `least` levels apart.
    func far(_ least:Int)->Double {Double(levels[(least+1)...].reduce(0,+))*1e6/Double(max(1,pixels))}
    var summary:String {
        let off=levels.enumerated().filter{$0.element>0}
        return (off.isEmpty ? "identical":off.prefix(8).map{"\($0.element) by \($0.offset)"}.joined(separator:", "))+(rim>0 ? ", \(rim) along clips":"")
    }
}
private func shapes(_ d:inout Dice,_ rounds:Int,_ kinds:[Int])->Apart {
    let w=420,h=300,plain=UnsafeMutableRawPointer.allocate(byteCount:w*h*4,alignment:64),own=UnsafeMutableRawPointer.allocate(byteCount:w*h*4,alignment:64)
    defer{plain.deallocate();own.deallocate()}
    var apart=Apart(),reported=0
    for round in 0..<rounds {
        let seed=d.roll(1<<30),scale=d.chance(80) ? 2.0:1,rect=R(x:Double(d.roll(3))*50,y:Double(d.roll(600))/2,width:Double(w)/scale,height:Double(h)/scale)
        let kind=kinds[round%kinds.count]
        // One of the shapes, or all of them.
        func draw(_ only:Int?=nil) {
            var d=Dice(seed)
            if only==nil || only==0 {box(rect,d.roll(0x1000000))}
            for i in 0..<6 {
                d=Dice(seed+i*77)
                if let only,only != i {continue}
                let ctx=NSGraphicsContext.current!.cgContext
                ctx.saveGState()
                func spot(_ big:Double)->R {
                    let x=rect.minX+d.part()*rect.width*0.8,y=rect.minY+d.part()*rect.height*0.8,wide=1+d.part()*big,high=1+d.part()*big*0.6
                    return R(x:x-10,y:y-10,width:wide,height:high)
                }
                if d.chance(50) {ctx.translateBy(x:d.part()*8,y:d.part()*8)}
                if d.chance(60) {ctx.clip(to:d.chance(50) ? spot(200):spot(200).integral)}
                let r=d.chance(30) ? spot(120).integral:spot(d.chance(50) ? 24:160),c=d.roll(0x1000000),a=d.chance(50) ? 1:d.part()
                switch kind {
                case 0:box(r,c,0,a)
                case 1:box(r,c,d.part()*9,a)
                case 2:outline(r,c,d.chance(20) ? 0:d.part()*9,a,[1,0.75,1.5,2][d.roll(4)])
                case 3:Slab(r:r,topLeft:d.part()*6,right:(d.part()*6,d.part()*6),bottomLeft:d.part()*6).draw(c,a,line:d.chance(40) ? 1:nil)
                case 4:arc(P(x:r.midX,y:r.midY),4+d.part()*18,d.part(),d.part(),c,1+d.part()*4,a)
                case 5:
                    let p=CGMutablePath();p.move(to:P(x:r.minX,y:r.midY))
                    for i in 1...6 {p.addLine(to:P(x:r.minX+r.width*Double(i)/6,y:r.minY+r.height*d.part()))}
                    trace(p,c,a,line:0.5+d.part()*3,flat:0.6)
                case 6:text(["Lead ♯1","−12 st  ·  Q 1/16","0.50 b · Ågj","fx3 ⌄ 😀 emoji"][d.roll(4)],r.minX,r.midY,9+Double(d.roll(8)),c,[.medium,.semibold,.bold][d.roll(3)],[0,0.5,1][d.roll(3)],d.chance(40),d.chance(40) ? 40:1000)
                case 9:
                    // A lane of notes as one step, and note by note.
                    let from=Double(d.roll(9)),scale=[1.7,6,23,71][d.roll(4)]+d.part(),unit=0.7+d.part()*5,corner=[0.7,1][d.roll(2)]
                    let notes=(0..<d.roll(400)).map{_ in Pitch(pitch:50+d.roll(12),start:d.part()*24,duration:0.05+d.part()*d.part()*4,velocity:d.part())}
                    let table=NoteTable(notes),chosen=Set(notes.indices.filter{_ in d.chance(10)})
                    let look=NoteLook(from:from,to:from+9,start:from,scale:scale,dx:rect.minX+1.2,gap:1.45,least:max(1.8,min(7,scale*0.21)),middle:r.midY,unit:unit,high:min(4,max(2,unit*0.8)),corner:corner)
                    if let sketch=Sketch.live,sketch.takes(ctx) {sketch.notes(table,look,table.dyes(c),NoteMarks(notes.count,Array(chosen),dye(white)))}
                    else{for (i,n) in notes.enumerated() where n.start<look.to && n.end>from {
                        let y=look.middle+Double(table.high+table.low-2*n.pitch)*unit/2
                        let spot=R(x:(n.start-from)*scale+look.dx,y:y-look.high/2,width:max(look.least,n.duration*scale-look.gap),height:look.high)
                        box(spot,chosen.contains(i) ? white:c,corner,chosen.contains(i) ? 1:0.68+0.32*n.velocity)
                    }}
                case 7:symbol(["plus","folder","waveform","metronome"][d.roll(4)],r.midX,r.midY,9+Double(d.roll(8)),c)
                default:art(R(x:r.minX,y:r.minY,width:30,height:30),[c]) {ctx,r in
                    let g=CGGradient(colorsSpace:rgbSpace,colors:[rgb(c),rgb(0x23262f)] as CFArray,locations:[0,1])!
                    ctx.addEllipse(in:r);ctx.clip();ctx.drawLinearGradient(g,start:P(x:r.midX,y:r.minY),end:P(x:r.midX,y:r.maxY),options:[])
                }
                }
                ctx.restoreGState()
            }
        }
        memset(plain,0,w*h*4);memset(own,0,w*h*4)
        for i in 0..<6 {Sketch.direct(Stamp.colors(plain,w,h)!,rect,scale,h){draw(i)}}
        Sketch.shared.record(rect,scale,w,h){draw()}
        Sketch.shared.paint(own,w*4,[],rect,scale){draw()}
        var rims=[Bool](repeating:false,count:w*h)
        Sketch.shared.rims{c in for y in Int(c.y0)..<Int(c.y1) {for x in Int(c.x0)..<Int(c.x1) {rims[y*w+x]=true}}}
        let most=apart.add(plain.assumingMemoryBound(to:UInt8.self),w*4,own.assumingMemoryBound(to:UInt8.self),w*4,w,h,rims)
        if most.by>30,reported<3 {
            reported+=1
            print("  round \(round) at scale \(scale): \(most.by) levels at \(most.x),\(most.y)")
            try? png(Stamp.colors(plain,w,h)!.makeImage()!,"build/paint-\(kind)-\(round)-plain.png")
            try? png(Stamp.colors(own,w,h)!.makeImage()!,"build/paint-\(kind)-\(round)-own.png")
        }
    }
    return apart
}
// `--paint-check --pictures` writes the painted window, the mixer and a device
// window to build/Painted-*.png, to look at.
private func paintPictures()throws {
    _=NSApplication.shared
    for size in [NSSize(width:1400,height:880),NSSize(width:1024,height:704)] {
        let window=NSWindow(contentRect:R(origin:.zero,size:size),styleMask:[.titled],backing:.buffered,defer:false)
        window.colorSpace = .sRGB
        let e=Editor(frame:R(origin:.zero,size:size))
        window.contentView=e;e.wantsLayer=true;e.setup(false)
        e.replace(.giant(tracks:14,bars:24,notes:160,effects:5))
        func shot(_ name:String,_ area:R,_ paint:()->Void)throws {
            let all=Stamp.colors(nil,Int(area.width*2),Int(area.height*2))!
            PaneSurfaces.check={s,rect,scale,_ in
                IOSurfaceLock(s,.readOnly,nil);defer{IOSurfaceUnlock(s,.readOnly,nil)}
                let image=Stamp.colors(IOSurfaceGetBaseAddress(s),IOSurfaceGetWidth(s),IOSurfaceGetHeight(s),IOSurfaceGetBytesPerRow(s))!.makeImage()!
                all.draw(image,in:R(x:rect.minX*2,y:(area.height-rect.maxY)*2,width:rect.width*2,height:rect.height*2))
            }
            defer{PaneSurfaces.check=nil}
            paint();try png(all.makeImage()!,"build/Painted-\(name)-\(Int(size.width)).png")
        }
        let r=e.p.tracks.indices.first{$0>=3 && !e.p.tracks[$0].isFX}!
        func whole(){e.display.panels=4;e.updateLayer()}
        try shot("tracks",e.bounds,whole)
        e.openDock(r);e.rollLength=16;e.constrainWindow();e.redraw()
        e.selection=Set(e.p.tracks[r].midi!.notes.prefix(9).map(\.id));e.noteFocus=true
        // Once whole and then pane by pane, over what the surfaces show.
        whole()
        try shot("piano",e.bounds){e.display.panels=Pane.top.bits|Pane.dividers.bits|Pane.footer.bits;e.updateLayer()}
        let mixer=MixerPanel(e),device=PluginPanel(e,e.p.tracks[r].midi!.id)
        try shot("mixer",mixer.board.bounds){mixer.board.updateLayer()}
        try shot("device",device.view.bounds){device.view.updateLayer()}
    }
    print("Wrote build/Painted-*.png")
}
func paintChecks()throws {
    if CommandLine.arguments.contains("--pictures") {return try paintPictures()}
    var d=Dice(31),failed=[String]()
    let names=["boxes","rounded boxes","outlines","header panels","arcs","curves","text","symbols","gradients","notes"]
    for (k,name) in names.enumerated() {
        let apart=shapes(&d,k<2 ? 1200:500,[k])
        print("\(name): \(apart.pixels) pixels, \(apart.summary)")
        // Hundreds of see-through notes on top of each other add up their rounding.
        if apart.far(k>=8 ? 4:2)>(k==0 || k==9 ? 0:4) {failed.append(name)}
    }
    fflush(stdout)
    // Every pane that is painted while the bench plays through its gestures.
    _=NSApplication.shared
    let window=NSWindow(contentRect:R(x:0,y:0,width:1440,height:950),styleMask:[.titled],backing:.buffered,defer:false)
    window.colorSpace = .sRGB
    var apart=Apart(),panes=0,shown=0,event=""
    PaneSurfaces.check={s,rect,scale,body in
        let w=IOSurfaceGetWidth(s),h=IOSurfaceGetHeight(s),plain=UnsafeMutableRawPointer.allocate(byteCount:w*h*4,alignment:64)
        defer{plain.deallocate()}
        memset(plain,0,w*h*4)
        Sketch.direct(Stamp.colors(plain,w,h)!,rect,scale,h,body)
        IOSurfaceLock(s,.readOnly,nil);defer{IOSurfaceUnlock(s,.readOnly,nil)}
        var rims=[Bool](repeating:false,count:w*h)
        Sketch.shared.rims{c in for y in Int(c.y0)..<Int(c.y1) {for x in Int(c.x0)..<Int(c.x1) {rims[y*w+x]=true}}}
        let before=apart.worst,most=apart.add(plain.assumingMemoryBound(to:UInt8.self),w*4,IOSurfaceGetBaseAddress(s).assumingMemoryBound(to:UInt8.self),IOSurfaceGetBytesPerRow(s),w,h,rims)
        panes+=1
        if most.by>max(7,before),shown<6 {
            shown+=1
            // Is it what the surface kept, what the book kept, or the brush?
            func again()->Int {
                let own=UnsafeMutableRawPointer.allocate(byteCount:w*h*4,alignment:64);defer{own.deallocate()}
                Sketch.shared.record(rect,scale,w,h,body);Sketch.shared.paint(own,w*4,[],rect,scale,body)
                var one=Apart();return one.add(plain.assumingMemoryBound(to:UInt8.self),w*4,own.assumingMemoryBound(to:UInt8.self),w*4,w,h).by
            }
            let whole=again();Sketch.shared.forget();let bare=again()
            print("  painted whole \(whole), without kept stamps \(bare)")
            print("  pane \(panes) (\(Int(rect.width)) x \(Int(rect.height)) at \(Int(rect.minY))) during \(event): \(most.by) levels at \(most.x),\(most.y)")
            try? png(Stamp.colors(plain,w,h)!.makeImage()!,"build/pane-\(panes)-plain.png")
            try? png(CGContext(data:IOSurfaceGetBaseAddress(s),width:w,height:h,bitsPerComponent:8,bytesPerRow:IOSurfaceGetBytesPerRow(s),space:rgbSpace,bitmapInfo:flags)!.makeImage()!,"build/pane-\(panes)-own.png")
        }
    }
    defer{PaneSurfaces.check=nil}
    for p in [Project.giant(tracks:14,bars:24,notes:160,effects:5),Project.giant(tracks:40,bars:60,notes:90,effects:6)] {
        let e=Editor(frame:R(x:0,y:0,width:1440,height:950)),watch=Stopwatch()
        window.contentView=e;e.wantsLayer=true;e.setup(false)
        watch.begin={event=$0}
        try e.studio(p,watch)
        print("\(p.tracks.count) tracks: \(panes) panes painted, \(apart.pixels) pixels, \(apart.summary)");fflush(stdout)
    }
    if apart.far(7)>0 || apart.far(4)>1 {failed.append("panes")}
    if !failed.isEmpty {throw Problem("The painter differs from Core Graphics in "+failed.joined(separator:", "))}
    print("The painter matches Core Graphics")
}

import AppKit
import Metal

// Masque is a layer of effects that dance. It has no picture of its own: each
// pad lays a moving pattern over the finished stage and restyles whatever is
// under it. The note chooses the pattern and the octave chooses the ink.
//
// Patterns move in steps on the song's grid. A step leaves on the beat,
// overshoots and settles before the next, so notes choose what dances and the
// grid keeps it in time. Everything is a pure function of the notes.
let masqueID=15
let masqueNames=["Cut","Pinwheel","Vega","Current","Moiré","Starburst","Gallery","Maze","Barcode","Circle limit","Cubes","Quasi","Off"]
let masqueInks=["Invert","Palette","Print","Engrave","Prism"]
let masquePalettes=["Riso","Acid","Dusk","Bauhaus","Silver"]
let masqueDoors=["Cut","Iris","Wipe","Blinds","Clock"]
let masqueSteps:[(String,Double)]=[("1/4",1),("1/8",2),("1/16",4),("1/2",0.5),("Bar",0.25)]
extension Track {
    // Below C4 inverts, C4 is palette, then print, engrave and prism.
    func masqueInk(_ key:Int)->Int {clamp(key/12-4,0,4)}
    func masqueChoice(_ name:String,_ count:Int)->Int {clamp(Int(extra?[name] ?? (name=="door" ? 1:0)),0,count-1)}
    var masqueRate:Double {masqueSteps[masqueChoice("step",masqueSteps.count)].1}
}

struct MasqueLayer {
    // See Layer in Masque.metal.
    var what=SIMD4<Float>(),move=SIMD4<Float>(),door=SIMD4<Float>(),more=SIMD4<Float>()
}
struct MasqueFrame {
    var layers=[MasqueLayer]()
    var bare=false            // nothing else on stage
    var paper=false           // the stage is a light sheet
}
private func ease(_ x:Double)->Double {let u=clamp(x,0,1);return u*u*(3-2*u)}
let masqueLimit=6

extension Scene {
    // The masks at beat t, or nil when no Masque lane is on.
    func masqueFrame(_ t:Double,_ midi:[UUID:[Pitch]],_ pads:[Int:[Pitch]])->MasqueFrame? {
        var found=false,out=[(start:Double,layer:MasqueLayer)]()
        for (r,source) in project.tracks.enumerated() where source.instrument==masqueID && project.enabled(r) {
            found=true
            let lane=source.animated(t)
            guard lane.volume>0.001 else{continue}
            let played=(lane.midi.flatMap{midi[$0.id]} ?? [])+(pads[r] ?? [])
            let door=lane.masqueChoice("door",masqueDoors.count),palette=lane.masqueChoice("palette",masquePalettes.count)
            let rate=lane.masqueRate,force=lane.height*lane.value(t),swap=0.25

            // `clock` is where the note is on the grid, `start` where it began.
            func add(_ n:Pitch,_ clock:Double,_ start:Double,_ serial:Int) {
                let kind=lane.effect(n.pitch),age=clock-start
                guard kind<12,age>=0 else{return}
                let tail=age-max(n.duration,0.25)
                let shut=door==0 ? (tail<0 ? 0:1):tail<=0 ? 0:ease(tail/swap+0.25)
                guard shut<1 else{return}
                let open=door==0 ? 1:ease(age/swap+0.25)
                // A whole frame flips at most twice a beat.
                let pace=kind==0 ? min(rate,2):rate
                var step=floor(clock*pace+1e-6),from=step/pace,to=(step+1)/pace
                if from<start {
                    // Struck between two steps: move at once and be home in
                    // time for the next. Just before a step, wait for it.
                    from=start
                    if to-start<0.3/pace {to+=1/pace;step+=1}
                }else if step>0,from>start,from-start<0.3/pace {from=start}
                let x=clamp((clock-from)/(to-from),0,1)
                let beat=Int(floor(clock+1e-6)),count=Int(step)+serial
                // Cuts go home on the one, unless they were only just struck.
                let fresh=Int(floor(start+1e-6))==beat
                let ink=lane.masqueInk(n.pitch)
                let on=kind != 0 || fresh || (ink==1 ? (beat+serial)%4 != 0:(count-Int(floor(start*pace+1e-6)))%2==0)
                var l=MasqueLayer()
                func f(_ a:Double,_ b:Double,_ c:Double,_ d:Double)->SIMD4<Float> {SIMD4(Float(a),Float(b),Float(c),Float(d))}
                l.what=f(Double(kind),Double(ink),lane.volume*min(1,0.35+0.7*n.velocity),Double(count%240))
                l.move=f(x,force*(0.5+0.5*n.velocity),lane.width,lane.gap)
                l.door=f(age*lane.drive,open,shut,Double(door))
                l.more=f(Double(palette*4+(beat+serial+(kind==0 ? 0:kind))%4),on ? 1:0,Double((Int((start*2).rounded())+serial)%64),0)
                out.append((clock-age,l))
            }
            // While stopped, hands on the pads replace what is written.
            if !(audition && !played.isEmpty) {
                for n in lane.midi?.notes ?? (r<3 ? lane.drumNotes(r):[]) where n.start<project.length && !played.contains(where:{$0.id==n.id}) {
                    for lap in project.looping ? [0.0,1]:[0] {
                        let clock=t+lap*project.length
                        if clock>=n.start && clock<n.end+1 {add(n,clock,n.start,0)}
                    }
                }
            }
            for n in played {
                let age=max(0,t-n.start)
                // The playhead stands still while stopped, so a strike starts
                // its own count, one step on from the strike before it.
                if audition {let b=n.id.uuid;add(n,age,0,Int(b.14)*256+Int(b.15))}
                else{add(n,max(0,t),max(0,t-age),0)}
            }
        }
        guard found else{return nil}
        var frame=MasqueFrame()
        // The newest masks win. Ties keep their order on the keyboard.
        let order=out.enumerated().sorted{($0.element.start,$0.offset)<($1.element.start,$1.offset)}
        frame.layers=order.suffix(masqueLimit).map(\.element.layer)
        frame.bare = !project.tracks.indices.contains{i in
            let tr=project.tracks[i]
            return tr.instrument != masqueID && tr.instrument != riftID && instruments.indices.contains(tr.instrument) && project.enabled(i) && tr.volume>0
        }
        frame.paper=project.tracks.indices.contains{i in
            let tr=project.tracks[i]
            return (tr.instrument==rosetteID || tr.instrument==loomID) && (tr.helixMode ?? 0)==0 && project.enabled(i) && tr.volume>0
        }
        return frame
    }
}
extension Project {
    var usesMasque:Bool {tracks.indices.contains{tracks[$0].instrument==masqueID && enabled($0)}}
}

extension Project {
    // Lattice under a drum kit. One pattern at a time for two bars each, then
    // pairs that cancel each other, then everything at double speed.
    static func masqueDemo()->Project {
        var p=Project.latticeDemo().forEditing()
        p.name="Masquerade";p.bars=16;p.kit=0.95
        let host=p.tracks.firstIndex{$0.instrument==latticeID}!
        let phrase=p.tracks[host].midi!.notes
        p.tracks[host].midi?.notes=phrase+phrase.map{$0.shifted(32)}
        var chords=[Pitch]()
        for bar in 0..<16 {
            let root=[45,41,48,43][bar/2%4]
            for (i,step) in [0,7,12,16].enumerated() {
                chords.append(Pitch(pitch:root+step+12,start:Double(bar*4)+Double(i)*0.5,duration:3.6-Double(i)*0.5,velocity:0.7))
            }
            for r in 0..<3 {
                p.tracks[r].mute=false
                for k in [[0,6,10],[4,12],Array(stride(from:0,to:16,by:2))][r] {
                    let hit=p.tracks[r].hitNote(r,Double(bar*4)+Double(k)/4,Hit(v:k%4==0 ? 0.95:0.6))
                    p.tracks[r].midi?.notes.append(hit)
                }
            }
        }
        // Heard, not seen: the picture belongs to Lattice and the masks.
        for r in 0..<3 {p.tracks[r].midi?.regions=nil;p.tracks[r].width=0}
        p.tracks.append(Track(name:"Chords",color:3,instrument:0,volume:0.5,width:0,midi:Part(notes:chords,sound:2)))
        var notes=[Pitch]()
        func mask(_ j:Int,_ ink:Int,_ bar:Double,_ bars:Double,_ v:Double=1) {
            notes.append(Pitch(pitch:48+12*ink+j,start:bar*4,duration:bars*4-0.001,velocity:v))
        }
        mask(0,1,0,1);mask(2,1,1,1);mask(5,1,2,1);mask(6,1,3,1)
        mask(1,2,4,1);mask(10,1,5,1);mask(7,1,6,1);mask(9,1,7,1)
        mask(3,1,8,1);mask(4,1,8.5,0.5);mask(6,4,9,1);mask(11,1,10,1);mask(8,3,11,0.5);mask(8,1,11.5,0.5)
        mask(9,1,12,1);mask(1,1,12.5,0.5);mask(2,2,13,1);mask(5,0,13.5,0.5)
        mask(10,1,14,1);mask(4,0,14.5,0.5);mask(0,0,15,0.5);mask(6,1,15.5,0.5);mask(1,0,15.75,0.25)
        p.tracks.append(Track(name:"Masque",color:4,instrument:masqueID,volume:1,midi:Part(notes:notes.sorted{$0.start<$1.start},sound:-1)))
        p.place(.lane(p.tracks.count-1),in:nil,at:0)
        return p
    }
}

final class Masque {
    static let engine:Masque? = {
        do{return try Masque()}catch{print("Masque shader error",error);return nil}
    }()
    let device:MTLDevice,queue:MTLCommandQueue
    private let dress:MTLComputePipelineState,card:MTLComputePipelineState
    private let lock=NSLock()
    private var store=[Int:[(MTLTexture,MTLTexture)]]()
    init() throws {
        guard let gpu=MTLCreateSystemDefaultDevice(),let q=gpu.makeCommandQueue(),
              let url=Bundle.main.url(forResource:"Masque",withExtension:"metal") else{throw Problem("Missing Masque Metal support")}
        device=gpu;queue=q
        let lib=try gpu.makeLibrary(source:String(contentsOf:url,encoding:.utf8),options:nil)
        dress=try gpu.makeComputePipelineState(function:lib.makeFunction(name:"masquePicture")!)
        card=try gpu.makeComputePipelineState(function:lib.makeFunction(name:"masqueCard")!)
    }
    private func targets(_ n:Int)->(MTLTexture,MTLTexture) {
        if let existing=store[n]?.popLast() {return existing}
        // Resizing the stage leaves odd sizes behind.
        if store.count>6 {store.removeAll()}
        func texture(_ mips:Bool)->MTLTexture {
            let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:n,height:n,mipmapped:mips)
            d.storageMode = .shared;d.usage=[.shaderRead,.shaderWrite]
            return device.makeTexture(descriptor:d)!
        }
        return (texture(true),texture(false))
    }
    // Restyles `ctx` in place.
    func draw(_ frame:MasqueFrame,_ ctx:CGContext)->Bool {
        autoreleasepool {
            let n=ctx.width,t=lock.withLock{targets(n)},area=MTLRegionMake2D(0,0,n,n)
            defer{lock.withLock{store[n,default:[]].append(t)}}
            let cmd=queue.makeCommandBuffer()!
            var rows=[SIMD4<Float>(Float(n),Float(frame.layers.count),frame.paper ? 1:0,0)]
            for l in frame.layers {rows+=[l.what,l.move,l.door,l.more]}
            func compute(_ state:MTLComputePipelineState,_ images:[MTLTexture]) {
                let pass=cmd.makeComputeCommandEncoder()!
                pass.setComputePipelineState(state)
                for (i,image) in images.enumerated() {pass.setTexture(image,index:i)}
                rows.withUnsafeBytes{pass.setBytes($0.baseAddress!,length:$0.count,index:0)}
                pass.dispatchThreads(MTLSize(width:n,height:n,depth:1),threadsPerThreadgroup:MTLSize(width:16,height:8,depth:1))
                pass.endEncoding()
            }
            if frame.bare {compute(card,[t.0])}else{
                ctx.flush()
                t.0.replace(region:area,mipmapLevel:0,withBytes:ctx.data!,bytesPerRow:ctx.bytesPerRow)
            }
            let blit=cmd.makeBlitCommandEncoder()!
            blit.generateMipmaps(for:t.0);blit.endEncoding()
            compute(dress,[t.1,t.0])
            cmd.commit();cmd.waitUntilCompleted()
            if let error=cmd.error {print("Masque",error);return false}
            t.1.getBytes(ctx.data!,bytesPerRow:ctx.bytesPerRow,from:area,mipmapLevel:0)
            return true
        }
    }
}

// Contact sheets for judging the look: every pattern through one step, every
// ink, and every pattern over the other instruments.
private func sheet(_ images:[CGImage],_ columns:Int,_ path:String)throws {
    let n=images[0].width,rows=(images.count+columns-1)/columns
    let c=CGContext(data:nil,width:n*columns,height:n*rows,bitsPerComponent:8,bytesPerRow:0,space:rgbSpace,bitmapInfo:flags)!
    for (i,im) in images.enumerated() {c.draw(im,in:CGRect(x:(i%columns)*n,y:(rows-1-i/columns)*n,width:n-3,height:n-3))}
    try png(c.makeImage()!,path)
}
func masqueSheets()throws {
    func stage(_ base:Project,_ notes:[Pitch],_ change:(inout Track)->Void={_ in})->Scene {
        var p=base.forEditing()
        var t=Track(name:"Masque",color:4,instrument:masqueID,volume:1,midi:Part(notes:notes,sound:-1))
        change(&t);p.tracks.append(t)
        return Scene(p)
    }
    func note(_ j:Int,_ ink:Int=1,_ start:Double=0,_ d:Double=32)->Pitch {Pitch(pitch:48+12*ink+j,start:start,duration:d,velocity:1)}
    var images=[CGImage]()
    for j in 0..<12 {
        let s=stage(.helixDemo(),[note(j)])
        for x in [0.02,0.12,0.25,0.5,0.95,1.1] {images.append(s.render(9+x,size:300))}
    }
    try sheet(images,12,"build/masque-motion.png")
    images=[]
    for ink in 0..<5 {for j in [2,6,7,9,10,11] {images.append(stage(.latticeDemo(),[note(j,ink)]).render(9.6,size:400))}}
    try sheet(images,6,"build/masque-inks.png")
    // Pairs of the same ink cancel, pairs of different inks stack.
    images=[]
    for (a,b) in [(2,5),(4,3),(1,6),(10,7),(9,4),(11,2)] {
        images.append(stage(.latticeDemo(),[note(a),note(b)]).render(9.6,size:400))
        images.append(stage(.latticeDemo(),[note(a),note(b,3)]).render(9.6,size:400))
    }
    try sheet(images,6,"build/masque-pairs.png")
    let demo=Scene(.masqueDemo())
    for (i,t) in [13.6,29.6,53.6].enumerated() {try png(demo.render(t,size:1080),"build/masque-still\(i).png")}
    try sheet((0..<32).map{demo.render(Double($0)*2+0.6,size:300)},8,"build/masque-demo.png")
    images=[]
    for (i,base) in [Project.latticeDemo(),.helixDemo(),.rosetteDemo(),.loomDemo(),.eventide(),.supernova(),.riftDemo()].enumerated() {
        for (k,j) in [1,3,4,5,8,9].enumerated() {
            images.append(stage(base,[note(j)]){$0.extra=["palette":Double((i+k)%5)]}.render(17.5+Double(k),size:400))
        }
    }
    try sheet(images,6,"build/masque-stages.png")
}

func checkMasque() throws {
    guard Masque.engine != nil else{throw Problem("Masque shader not ready")}
    func check(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Masque: "+what)};print("ok  "+what);fflush(stdout)}
    // `--only pads,time,speed` picks parts, which can run side by side.
    let args=CommandLine.arguments,only=args.firstIndex(of:"--only").map{args[$0+1].split(separator:",").map(String.init)}
    func on(_ s:String)->Bool {only?.contains(s) ?? true}
    func pixels(_ s:Scene,_ t:Double,_ midi:[UUID:[Pitch]]=[:],size:Int=300)->[UInt8] {
        Array(s.render(t,size:size,midi:midi).dataProvider!.data! as Data)
    }
    func change(_ a:[UInt8],_ b:[UInt8])->Double {Double(zip(a,b).reduce(0){$0+abs(Int($1.0)-Int($1.1))})/Double(a.count)}
    let demo=Project.masqueDemo(),r=demo.tracks.firstIndex{$0.instrument==masqueID}!,lane=demo.tracks[r].midi!.id
    try demo.validate()
    var without=demo;without.tracks[r].mute=true
    var quiet=demo;quiet.tracks[r].midi?.notes=[]
    let scene=Scene(demo),plain=Scene(without),idle=Scene(quiet)
    if on("pads") {
        try check(JSONDecoder().decode(Project.self,from:JSONEncoder().encode(demo))==demo,"save and load")
        try check(!scene.notes.isEmpty && scene.notes.count==plain.notes.count && scene.synthNotes([]).count==plain.synthNotes([]).count,"silent, and the rest keeps its sound")
        try check([0.3,9.7].allSatisfy{pixels(idle,$0)==pixels(plain,$0)},"an idle lane leaves the stage untouched")
        let once=pixels(scene,33.4);_=pixels(scene,2)
        try check(once==pixels(scene,33.4),"a moment always draws the same")
        // Every pattern in every ink answers a live pad within one 60 Hz frame,
        // moves while it is held and leaves nothing behind, with or without
        // another picture under it.
        let frame=demo.tempo/3600
        for alone in [false,true] {
            var q=quiet
            if alone {for i in q.tracks.indices where i != r {q.tracks[i].mute=true}}
            var s=Scene(q);s.audition=true
            let empty=pixels(s,1.2)
            for ink in 0..<5 {for j in 0..<12 {
                func hit(_ age:Double,_ length:Double)->[UUID:[Pitch]] {[lane:[Pitch(id:strikeID(5),pitch:48+12*ink+j,start:1.2-age,duration:length,velocity:1)]]}
                let first=change(empty,pixels(s,1.2,hit(frame,frame))),a=pixels(s,1.2,hit(1.9,1.9)),b=pixels(s,1.2,hit(2.2,2.2))
                let gone=change(empty,pixels(s,1.2,hit(1.6,1)))
                guard first>0.05,change(empty,a)>0.6,change(a,b)>0.2,gone==0 else{
                    throw Problem("\(masqueNames[j]) in \(masqueInks[ink]) \(alone ? "alone":"") first \(first) held \(change(empty,a)) moves \(change(a,b)) gone \(gone)")
                }
            }}
        }
        print("ok  all 60 pads answer in one frame, dance and let go")
        // The three drum lanes can play it too.
        var kit=quiet;kit.tracks[0].instrument=masqueID
        try check(change(pixels(Scene(kit),0.1),pixels(plain,0.1))>0.5 && Scene(kit).notes.allSatisfy{$0.row != 0},"a drum lane plays it")
    }
    if on("time") {
        func layers(_ p:Project,_ t:Double)->[MasqueLayer] {Scene(p).masqueFrame(t,[:],[:])!.layers}
        var one=quiet
        func write(_ notes:[(Double,Double)],_ key:Int=62) {one.tracks[r].midi?.notes=notes.map{Pitch(pitch:key,start:$0.0,duration:$0.1,velocity:1)}}
        // A step starts exactly on its beat and is finished by the next one.
        for (choice,(name,rate)) in masqueSteps.enumerated() {
            write([(0,32)]);one.tracks[r].extra=choice==0 ? nil:["step":Double(choice)]
            let beat=8.0,a=layers(one,beat-1e-4)[0],b=layers(one,beat+1e-4)[0]
            try check(b.what.w==Float(beat*rate) && a.what.w==b.what.w-1 && a.move.x>0.99 && b.move.x<0.01,"steps of \(name) land on the grid")
        }
        one.tracks[r].extra=nil
        // Repeated notes carry the dance on, and hand over without a gap.
        write([(4,1),(5,1)])
        let over=layers(one,5.1)
        try check(over.count==2 && over[1].what.w==5 && over[0].door.z==over[1].door.y,"a repeated note takes over where the last one leaves")
        // A note between two beats moves at once.
        write([(4.5,2)]);let late=layers(one,4.51)[0]
        try check(late.move.x<0.05 && layers(one,4.99)[0].move.x>0.97,"an offbeat note moves at once and is home by the beat")
        // The bar line is home: a held palette cut shows the stage's own colors.
        write([(0,16)],60)
        let cuts=(0..<8).map{layers(one,Double($0)+0.5)[0].more.y}
        try check(cuts==[1,1,1,1,0,1,1,1],"palette cuts go home on the one")
        // A mask that rings over the end of the loop is still there at the start.
        write([(63,1)]);try check(layers(one,0.05).count==1 && layers(one,2).isEmpty,"the loop point keeps its masks")
        // A full keyboard keeps the newest masks.
        one.tracks[r].midi?.notes=(0..<12).map{Pitch(pitch:60+$0,start:Double($0)*0.25,duration:8,velocity:1)}
        try check(layers(one,3.5).count==masqueLimit && layers(one,3.5).last!.what.x==11,"the newest \(masqueLimit) masks win")
        // The same ink twice cancels to the untouched picture.
        one.tracks[r].midi?.notes=[Pitch(pitch:62,start:4,duration:4,velocity:1),Pitch(pitch:62,start:4,duration:4,velocity:1)]
        try check(pixels(Scene(one),6.4)==pixels(plain,6.4),"a mask over itself cancels")
        // Rift breaks the masked picture, and works with Masque alone.
        var both=demo;both.tracks.append(Track(name:"Rift",color:4,instrument:riftID,volume:1,midi:Part(notes:[Pitch(pitch:36,start:9,duration:1,velocity:1)],sound:-1)))
        try both.validate()
        try check(change(pixels(Scene(both),9.4),pixels(scene,9.4))>1 && pixels(Scene(both),30)==pixels(scene,30),"Rift bends the masks")
    }
    if on("speed") {
        for (name,s) in [("Demo without Masque",plain),("Demo with Masque",scene)] {
            let start=ProcessInfo.processInfo.systemUptime
            for i in 0..<160 {autoreleasepool{_ = s.render(Double(i)/160*64,size:1080)}}
            print(name,"fps at 1080 including readback",Int(160/(ProcessInfo.processInfo.systemUptime-start)))
        }
    }
    if args.contains("--movie") {try Movie().write(scene,nil,to:URL(fileURLWithPath:"build/Masque.mp4")){_ in}}
    print("Masque checks passed:",only?.joined(separator:", ") ?? "pads, time, speed")
}

func masqueUI(_ e:Editor,_ capture:(String)throws->Void)throws {
    e.saved=e.p;e.replace(.masqueDemo());e.until=0
    let demo=e.p,r=demo.tracks.firstIndex{$0.instrument==masqueID}!
    e.window?.setContentSize(NSSize(width:1440,height:950))
    e.selectLane(r);e.seek(14.6);try capture("MasqueStudio")
    let keys=try e.struck();precondition(keys==Array(60...71))
    e.openPlugin(r)
    guard let view=e.plugins[demo.tracks[r].midi!.id]?.view else{throw Problem("No Masque window")}
    func paint(){let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!;view.cacheDisplay(in:view.bounds,to:rep)}
    for help in ["From C5: halftone","How often the patterns"] {
        paint()
        guard let z=view.zones.last(where:{$0.help.hasPrefix(help)}) else{throw Problem("No control: "+help)}
        z.action(z.rect.origin,true)
    }
    precondition(e.p.tracks[r].octave==2 && e.p.tracks[r].masqueRate==0.25 && e.p.tracks[r].padKey(0)==72)
    try e.p.validate()
    view.printing=true;let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!;view.cacheDisplay(in:view.bounds,to:rep);view.printing=false
    try png(rep.cgImage!,"build/MasquePlugin.png")
    for preset in e.p.tracks[r].factory {e.p.tracks[r].device=preset.state;try e.p.validate();precondition(e.p.tracks[r].octave==2)}
    for panel in e.plugins.values {panel.close()}
    // With All tracks chosen, the library adds Masque on top and keeps the rest.
    e.saved=e.p;e.replace(.beat());e.all=true
    let before=e.p
    e.choose(masqueID)
    precondition(e.p.tracks.count==4 && e.p.tracks[3].instrument==masqueID && e.p.tracks.prefix(3)==before.tracks.prefix(3) && e.selected==3)
    e.all=true;e.choose(masqueID);precondition(e.p.tracks.count==4)
    e.addEffect(echoFX,on:3);precondition(e.p.tracks.count==4)
    e.arm();e.press(3,62,1,"a");e.release("a");e.press(3,90,0.8,"b");e.release("b");e.stop()
    precondition(e.p.tracks[3].midi!.notes.map(\.pitch)==[62,90] && e.scene.synthNotes([]).isEmpty)
    try e.p.validate()
    e.saved=e.p;e.replace(demo)
    print("Masque UI, pads, options, presets, library and recording passed")
}

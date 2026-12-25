import AppKit

private func strip(_ images:[CGImage],_ columns:Int,_ file:String)throws {
    let n=images[0].width,rows=(images.count+columns-1)/columns,c=CGContext(data:nil,width:columns*n,height:rows*n,bitsPerComponent:8,bytesPerRow:columns*n*4,space:rgbSpace,bitmapInfo:flags)!
    for (i,im) in images.enumerated() {c.draw(im,in:CGRect(x:i%columns*n,y:(rows-1-i/columns)*n,width:n,height:n))}
    try png(c.makeImage()!,file)
}
private func held(_ id:Int,_ keys:[Int],_ color:Int=4,_ look:Int=0,start:Double=1,long:Double=8,_ change:(inout Track)->Void={_ in})->Scene {
    var p=(id==solidsID ? Project.solidsDemo():Project.popDemo()).forEditing()
    let r=p.tracks.firstIndex{$0.instrument==id}!
    p.tracks[r].midi?.regions=nil
    p.tracks[r].midi?.notes=keys.map{Pitch(pitch:60+$0,start:start,duration:long,velocity:1)}
    p.tracks[r].color=color;p.tracks[r].helixMode=look==0 ? nil:look;change(&p.tracks[r])
    return Scene(p)
}
// Every shape in every look, how it moves, and how chords share the stage.
func solidsSheets()throws {
    let args=CommandLine.arguments,at=args.firstIndex(of:"--solids-sheets")!+1,only=at<args.count ? args[at]:nil
    for (id,name) in [(solidsID,"solids"),(popID,"pop")] where only==nil || only==name {
        var images=[CGImage]()
        for look in 0..<3 {for j in 0..<12 {images.append(held(id,[j],[4,0,5][look],look).render(3.4,size:480))}}
        try strip(images,6,"build/\(name)-looks.png")
        images=[]
        for j in 0..<12 {let s=held(id,[j],long:2);for t in [0.06,0.2,0.5,1.25,2.0,2.3,2.8] {images.append(s.render(1+t,size:200))}}
        try strip(images,14,"build/\(name)-motion.png")
        images=[]
        for (keys,change) in [([0,3],{_ in}),([2,5,8],{_ in}),([1,4,9,11],{_ in}),(Array(0..<12),{_ in}),([2,3],{$0.gap=2}),([10],{$0.width=1.8}),([0],{$0.height=2}),([5],{$0.width=0.5})] as [([Int],(inout Track)->Void)] {
            images.append(held(id,keys,0,0,change).render(3.4,size:480))
        }
        try strip(images,4,"build/\(name)-chords.png")
        let demo=Scene(id==solidsID ? Project.solidsDemo():.popDemo())
        try strip((0..<32).map{demo.render(Double($0)+0.6,size:240)},8,"build/\(name)-demo.png")
    }
    if only==nil || only=="stills" {
        for (k,j) in [1,7,10,3].enumerated() {try png(held(solidsID,[j],[4,0,3,1][k],[0,0,1,2][k]).render(3.7,size:1080),"build/solids-still\(k).png")}
        try png(Scene(.hyperspace()).render(20.6,size:1080),"build/hyperspace-still.png")
    }
    if only==nil || only=="hyperspace" {
        let demo=Scene(.hyperspace())
        try strip((0..<64).map{demo.render(Double($0)+0.6,size:240)},8,"build/hyperspace-demo.png")
    }
}

func checkSolids()throws {
    setvbuf(stdout,nil,_IOLBF,0)
    let args=CommandLine.arguments,only=args.firstIndex(of:"--only").map{args[$0+1].split(separator:",").map(String.init)}
    func on(_ s:String)->Bool {only?.contains(s) ?? true}
    func check(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Solids: "+what)};print("ok  "+what)}
    func pixels(_ s:Scene,_ t:Double,_ midi:[UUID:[Pitch]]=[:],size:Int=240)->[UInt8] {Array(s.render(t,size:size,midi:midi).dataProvider!.data! as Data)}
    func change(_ a:[UInt8],_ b:[UInt8])->Double {Double(zip(a,b).reduce(0){$0+abs(Int($1.0)-Int($1.1))})/Double(a.count)}
    guard Solids.engine != nil else{throw Problem("Solids shaders not ready")}
    if on("logic") {
        // The pipe visits all cells once and every step is to a neighbor.
        let path=hilbertPath();var at=0
        for n in [4,8] {
            let part=path[at..<(at+n*n*n)];at+=n*n*n
            try check(Set(part.map{$0>>9}).count==n*n*n && part.filter{($0&63).nonzeroBitCount==1}.count==2 && part.allSatisfy{(1...2).contains(($0&63).nonzeroBitCount)},"Hilbert's curve fills \(n)×\(n)×\(n) cells in one line")
        }
        for (id,names) in [(solidsID,solidsNames),(popID,popNames)] {
            let demo=(id==solidsID ? Project.solidsDemo():.popDemo()).forEditing(),r=demo.tracks.firstIndex{$0.instrument==id}!,name=instruments[id]
            try demo.validate()
            let scene=Scene(demo),lane=demo.tracks[r].midi!.id
            try check(names.count==13 && demo.tracks[r].effectNames==names && scene.visualOnly && scene.notes.isEmpty && scene.synthNotes([]).isEmpty && demo.only(id),name+" is silent and names its twelve notes")
            try check(try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(demo))==demo,name+" saves and loads")
            var empty=demo;empty.tracks[r].midi?.notes=[];empty.tracks[r].midi?.regions=nil
            let quiet=Scene(empty),black=pixels(quiet,3)
            // Alpha is the only byte that may be set.
            try check(black.enumerated().allSatisfy{$0.offset%4==3 || $0.element==0},name+" is dark when nothing sounds")
            // Each note draws its own picture, the same whether written or played.
            var seen=[[UInt8]]()
            for j in 0..<12 {
                let n=Pitch(pitch:60+j,start:1,duration:3,velocity:0.9)
                var written=empty;written.tracks[r].midi?.notes=[n]
                let a=pixels(Scene(written),2.6),b=pixels(quiet,2.6,[lane:[n]])
                guard a==b,a==pixels(Scene(written),2.6) else{throw Problem("\(name) \(names[j]) depends on how it is played")}
                guard change(a,black)>4,seen.allSatisfy({change(a,$0)>2}) else{throw Problem("\(name) \(names[j]) is empty or a copy")}
                guard pixels(Scene(written),4+1.1+0.01)==black else{throw Problem("\(name) \(names[j]) stays after its note")}
                seen.append(a)
            }
            print("ok  "+name+": twelve different shapes, repeatable, live equals written, gone after the note")
            var other=demo;other.tracks[r].helixMode=2;try check(change(pixels(Scene(other),1.5),pixels(scene,1.5))>2,name+" looks differ")
            // Remapped rows, a muted lane and a lane under other instruments.
            var mapped=empty;mapped.tracks[r].shapeMap=[32:4];mapped.tracks[r].midi?.notes=[Pitch(pitch:32,start:1,duration:3,velocity:0.9)]
            try check(pixels(Scene(mapped),2.6)==seen[4],name+" follows remapped rows")
            var muted=demo;muted.tracks[r].mute=true;try check(!Scene(muted).project.uses(id),name+" mutes")
            var stacked=Project.helixDemo().forEditing();let plain=pixels(Scene(stacked),17)
            var lay=demo.tracks[r];lay.parent=nil;stacked.version=5;stacked.tracks.append(lay);stacked.tracks[stacked.tracks.count-1].midi?.notes=[]
            stacked.tracks[stacked.tracks.count-1].midi?.regions=nil
            let idle=change(pixels(Scene(stacked),17),plain)
            stacked.tracks[stacked.tracks.count-1].midi?.notes=[Pitch(pitch:60,start:16,duration:3,velocity:1)]
            let over=change(pixels(Scene(stacked),17),plain)
            try check(idle<0.01 && over>3,name+" draws over Helix and leaves it alone when idle")
            // The loop joins: a note over the end is still leaving at the start.
            var loop=empty;loop.looping=true;let end=loop.length;loop.tracks[r].midi?.notes=[Pitch(pitch:63,start:end-1,duration:1,velocity:1)]
            let first=pixels(Scene(loop),0)
            try check(change(first,black)>2,name+" carries its last note round the loop")
        }
        for p in [Project.hyperspace()] {
            try p.validate()
            let host=p.tracks.firstIndex{$0.instrument==solidsID}!
            try check(p.rack(host).map{p.tracks[$0].fx!}==[textureFX,lightFX,motionFX,tunnelFX],"Hyperspace runs the four new effects")
        }
    }
    if on("smooth") {
        // Away from hits nothing may jump, also while a chord makes room.
        for id in [solidsID,popID] {
            var p=(id==solidsID ? Project.solidsDemo():.popDemo()).forEditing();let r=p.tracks.firstIndex{$0.instrument==id}!
            // Pop steps on the beat by design, so slow it to a stop and watch the layout.
            if id==popID {p.tracks[r].drive=0}
            let s=Scene(p),hits=p.tracks[r].midi!.notes.map(\.start)
            var before=pixels(s,0,size:120),last=0.0,worst=0.0,at=0.0
            for i in 1...960 {
                let t=Double(i)/30,now=pixels(s,t,size:120),d=change(before,now)
                if !hits.contains(where:{t-$0>=0 && t-$0<0.2}),last>0,d/(last+0.8)>worst {worst=d/(last+0.8);at=t}
                last=d;before=now
            }
            print(instruments[id],"largest sudden step away from a hit",worst,"at beat",at)
            guard worst<2.6 else{throw Problem("\(instruments[id]) jumps at beat \(at)")}
        }
    }
    if on("speed") {
        for id in [solidsID,popID] {for n in [720,1080] {
            var slow=(0.0,"")
            for j in 0..<13 {
                // The last row is the worst case: all twelve at once.
                let s=held(id,j<12 ? [j]:Array(0..<12)),label=j<12 ? (id==solidsID ? solidsNames:popNames)[j]:"all twelve";_=s.render(2,size:n)
                let start=ProcessInfo.processInfo.systemUptime
                for i in 0..<20 {autoreleasepool{_=s.render(2+Double(i)*0.2,size:n)}}
                let ms=(ProcessInfo.processInfo.systemUptime-start)*50
                print(String(format:"%@ %d %@ %.1f ms",instruments[id],n,label,ms))
                if ms>slow.0 {slow=(ms,label)}
            }
            print("slowest",instruments[id],n,slow)
        }}
    }
    if args.contains("--movie") {
        for p in [Project.solidsDemo(),.popDemo(),.hyperspace()] {try Movie().write(Scene(p),nil,to:URL(fileURLWithPath:"build/"+p.name+".mp4")){_ in}}
    }
    print("Solids checks passed")
}

func solidsUI(_ e:Editor,_ capture:(String)throws->Void)throws {
    e.window?.setContentSize(NSSize(width:1440,height:950))
    for (id,name,at) in [(solidsID,"Solids",9.4),(popID,"Pop",9.4)] {
        e.saved=e.p;e.replace(id==solidsID ? .solidsDemo():.popDemo());e.until=0
        let demo=e.p
        precondition(e.selected==3 && e.scene.visualOnly && e.p.only(id))
        e.seek(at);try capture(name+"Studio")
        // Hold two pads, then let go.
        for letter in ["Z","C"] {
            guard let pad=e.zones.first(where:{$0.help.hasPrefix("Hold \(letter) ·")}) else{throw Problem("No \(name) pad "+letter)}
            pad.action(pad.rect.origin,true)
        }
        precondition(e.held.count==1 || e.held.count==2)
        e.release("helixPad");e.release()
        // Every look can be picked, and undone.
        e.openPlugin(3)
        guard let view=e.plugins[demo.tracks[3].midi!.id]?.view else{throw Problem("No \(name) window")}
        let hints=id==solidsID ? ["Black glass","Matt clay"]:["Neon on midnight","Black and white"]
        for help in hints {
            view.printing=true;let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!;view.cacheDisplay(in:view.bounds,to:rep);view.printing=false
            guard let z=view.zones.first(where:{$0.help.hasPrefix(help)}) else{throw Problem("No control: "+help)}
            z.action(z.rect.origin,true)
        }
        precondition(e.p.tracks[3].helixMode==2);try e.p.validate()
        try capture(name+"Look")
        for panel in e.plugins.values {panel.close()}
        for _ in hints {e.restore()}
        precondition(e.p==demo)
        // Live playback writes to the screen surface. It must match export.
        let plane=CAMetalLayer(),scene=e.scene,done=DispatchSemaphore(value:0),gpu=Solids.engine!
        plane.device=gpu.device;plane.pixelFormat = .bgra8Unorm;plane.framebufferOnly=false;plane.drawableSize=CGSize(width:480,height:480)
        var shown=[UInt8](repeating:0,count:480*480*4)
        DispatchQueue.global().async {
            if let d=scene.renderDirect(plane,at,480,[10,10,10],[:],[:]) {
                let b=gpu.device.makeBuffer(length:shown.count,options:.storageModeShared)!,cmd=gpu.queue.makeCommandBuffer()!,copy=cmd.makeBlitCommandEncoder()!
                copy.copy(from:d.texture,sourceSlice:0,sourceLevel:0,sourceOrigin:MTLOrigin(),sourceSize:MTLSize(width:480,height:480,depth:1),
                          to:b,destinationOffset:0,destinationBytesPerRow:480*4,destinationBytesPerImage:shown.count)
                copy.endEncoding();cmd.commit();cmd.waitUntilCompleted();memcpy(&shown,b.contents(),shown.count)
            }
            done.signal()
        }
        done.wait()
        let still=scene.render(at,size:480).dataProvider!.data! as Data
        precondition(shown.contains{$0 != 0} && zip(shown,still).allSatisfy{abs(Int($0)-Int($1))<=1})
        e.saved=e.p;e.replace(Project(name:"Untitled"));e.addHelix(id)
        e.arm();e.press(3,60,1,"a");e.release("a");e.press(3,64,0.8,"b");e.release("b");e.stop()
        precondition(e.p.tracks[3].midi!.notes.map(\.pitch)==[60,64] && e.scene.synthNotes([]).isEmpty)
    }
    // The four new effects from the shelf, on a rack with their own options.
    e.saved=e.p;e.replace(.hyperspace());e.until=0;e.seek(20.6);try capture("Hyperspace")
    let host=e.p.tracks.firstIndex{$0.instrument==solidsID}!,rack=e.p.rack(host)
    precondition(rack.count==4 && rack.allSatisfy{(5...8).contains(e.p.tracks[$0].fx!)})
    for r in rack {
        e.openPlugin(r)
        guard let view=e.plugins[e.p.tracks[r].midi!.id]?.view else{throw Problem("No effect window")}
        view.printing=true;let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!;view.cacheDisplay(in:view.bounds,to:rep);view.printing=false
        try png(rep.cgImage!,"build/Plugin-\(fxKinds[e.p.tracks[r].fx!].name).png")
        if e.p.tracks[r].fx==motionFX {
            guard let z=view.zones.first(where:{$0.help.hasPrefix("The copies share out")}) else{throw Problem("No Tint row")}
            z.action(z.rect.origin,true);precondition(e.p.tracks[r].setting("tint")==2);e.restore()
        }
    }
    for panel in e.plugins.values {panel.close()}
    e.saved=e.p
}

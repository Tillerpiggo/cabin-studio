import AppKit
import Metal

func checkRift() throws {
    guard Rift.engine != nil else{throw Problem("Rift shader not ready")}
    let demo=Project.riftDemo().forEditing(),r=4
    try demo.validate()
    // `--only pads,time,stills,speed` picks parts, which can run side by side.
    let args=CommandLine.arguments,only=args.firstIndex(of:"--only").map{args[$0+1].split(separator:",").map(String.init)}
    func on(_ s:String)->Bool {only?.contains(s) ?? true}
    let scene=Scene(demo),lane=demo.tracks[r].midi!.id
    // Silent itself, and the rest of the project keeps its sound.
    var without=demo;without.tracks[r].mute=true
    precondition(demo.tracks[r].instrument==riftID && riftNames.count==13)
    precondition(!scene.notes.isEmpty && scene.notes.count==Scene(without).notes.count && scene.synthNotes([]).count==Scene(without).synthNotes([]).count)
    for (i,key) in rosetteKeys.enumerated() {precondition(demo.tracks[r].effect(key)==i)}
    func pixels(_ s:Scene,_ t:Double,_ midi:[UUID:[Pitch]]=[:],size:Int=360)->[UInt8] {
        Array(s.render(t,size:size,midi:midi).dataProvider!.data! as Data)
    }
    let once=pixels(scene,16.4);_=pixels(scene,2)
    precondition(once==pixels(scene,16.4))

    // With nothing struck, the stage passes through untouched.
    var quiet=demo;quiet.tracks[r].midi?.notes=[]
    let blank=Scene(quiet),plain=Scene(without)
    for t in [0.3,1.0,9.7] {precondition(pixels(blank,t)==pixels(plain,t))}

    if on("pads") {
    // Every pad answers within one 60 Hz frame and leaves nothing behind.
    let frame=demo.tempo/3600
    for alone in [false,true] {
        var q=quiet
        if alone {for i in 0..<r {q.tracks[i].mute=true}}
        var s=Scene(q);s.audition=true
        let empty=pixels(s,1.2)
        precondition(empty.contains{$0>40 && $0<255})
        for (i,key) in rosetteKeys.enumerated() {
            func hit(_ age:Double,_ length:Double)->[UUID:[Pitch]] {[lane:[Pitch(id:strikeID(5),pitch:key,start:1.2-age,duration:length,velocity:1)]]}
            let d=change(empty,pixels(s,1.2,hit(frame,frame))),later=change(empty,pixels(s,1.2,hit(0.2,0.2))),held=change(empty,pixels(s,1.2,hit(3,3)))
            let gone=change(empty,pixels(s,1.2,hit(6.01,0.01)))
            print(String(format:"%-6@ %-9@ %@ first frame %.2f   0.2 beats %.2f   held 3 beats %.2f   forgotten %.4f",rosetteDrums[i] as NSString,riftNames[i] as NSString,alone ? "alone  ":"on demo",d,later,held,gone))
            guard d>0.05,later>0.4,gone==0 else{throw Problem("\(riftNames[i]) does not answer or does not let go")}
            for (name,age) in [("a",0.08),("b",0.3),("c",0.7)] {
                try png(s.render(1.2,size:480,midi:hit(age,min(age,0.3))),"build/Rift\(alone ? "Card":"Hit")\(i)\(name).png")
            }
        }
    }

    }
    if on("time") {
    // The ride plays the last quarter beat again. Broken glass keeps the moment
    // of the crash while the stage behind it moves on.
    var one=quiet
    one.tracks[r].midi?.notes=[Pitch(pitch:51,start:8,duration:1,velocity:1),Pitch(pitch:49,start:12,duration:0.2,velocity:1)]
    let timed=Scene(one)
    func at(_ t:Double)->RiftFrame {timed.riftFrame(t,[:],[:])!}
    for (t,clock) in [(7.9,7.9),(8.1,7.85),(8.35,7.85),(8.9,7.9),(9,7.75),(9.1,9.1)] {precondition(abs(at(t).clock-clock)<1e-9,"stutter at \(t)")}
    precondition(at(12.5).clock==12.5 && abs(at(12.5).broken!.clock-12)<0.001 && at(16).broken==nil)
    // The panes cover the stage exactly, wherever it is struck.
    for beat in 0..<24 {
        one.tracks[r].midi?.notes=[Pitch(pitch:49,start:Double(beat)+0.25,duration:0.2,velocity:1)]
        let corners=Scene(one).riftFrame(Double(beat)+0.251,[:],[:])!.broken!.corners
        var area=0.0
        for i in stride(from:0,to:corners.count,by:3) {
            let a=corners[i].face,b=corners[i+1].face,c=corners[i+2].face
            area+=Double(abs((b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x)))/2
        }
        guard abs(area-4)<0.002 else{throw Problem("Panes cover \(area) of 4")}
    }

    // Build up: damage outlasts the hits, a crash clears it, and a loop meets itself.
    func level(_ p:Project,_ t:Double)->[SIMD4<Float>] {Scene(p).riftFrame(t,[:],[:])!.uniforms}
    var pile=quiet
    pile.tracks[r].midi?.notes=[36,38,43,42,46,37,50].enumerated().map{Pitch(pitch:$1,start:Double($0)*0.5,duration:0.1,velocity:1)}
    precondition(!Scene(pile).riftFrame(12,[:],[:])!.busy)
    pile.tracks[r].riftBuild=true
    precondition(Scene(pile).riftFrame(12,[:],[:])!.busy)
    let first=level(pile,3.9)[1].x,twice:Float={var q=pile;q.looping=false;q.tracks[r].midi?.notes+=[Pitch(pitch:36,start:5,duration:0.1,velocity:1)];return level(q,14)[1].x}()
    precondition(first>0.1 && twice>0.2)
    pile.tracks[r].midi?.notes.append(Pitch(pitch:49,start:16,duration:0.1,velocity:1))
    let cleared=Scene(pile).riftFrame(20,[:],[:])!
    precondition(!cleared.busy && change(pixels(Scene(pile),20),pixels(plain,20))==0)
    for crash in [false,true] {
        var q=pile;q.tracks[r].midi?.notes.removeAll{$0.pitch==49 && !crash || $0.start==0}
        let a=level(q,31.99999),b=level(q,0)
        let jump=zip(a.dropFirst(),b.dropFirst()).reduce(Float(0)){most,pair in let d=pair.0-pair.1;return max(most,d.max(),-d.min())}
        print("Damage across the loop",crash ? "with":"without","a crash",jump)
        guard jump<0.002 else{throw Problem("The loop point jumps by \(jump)")}
    }

    // The three original lanes can play it, and each look and mode renders.
    var kit=quiet;kit.tracks[2].instrument=riftID
    precondition(change(pixels(Scene(kit),0.05),pixels(plain,0.05))>0.5 && Scene(kit).notes.allSatisfy{$0.row != 2})
    let serial=try JSONEncoder().encode(demo)
    try serial.write(to:URL(fileURLWithPath:"build/Rift.cabin"))
    let loaded=try JSONDecoder().decode(Project.self,from:serial)
    precondition(loaded==demo)
    }
    if on("stills") {
    for (j,t) in [0.12,1.1,1.5,5.95,9.7,13.75,14.8,15.6,16.5,17.9,22.3,25.1,30.3,31.1,31.8].enumerated() {
        try png(scene.render(t,size:1080),"build/Rift\(j).png")
    }
    for look in 0...2 {
        var q=demo;q.tracks[r].helixMode=look
        try png(Scene(q).render(2.62,size:720),"build/RiftLook\(look).png")
        q.tracks[r].riftBuild=true
        try png(Scene(q).render(14.9,size:720),"build/RiftBuild\(look).png")
    }
    // On top of everything else in the library.
    for (name,base) in [("Lattice",Project.latticeDemo()),("Rosette",.rosetteDemo()),("Loom",.loomDemo()),("Eventide",.eventide()),("Supernova",.supernova())] {
        var q=base.forEditing()
        q.tracks.append(demo.tracks[r])
        let s=Scene(q)
        for t in [0.14,16.6] {try png(s.render(t,size:720),"build/RiftOn\(name)\(Int(t)).png")}
    }
    }
    if on("speed") {
    for (name,s) in [("Demo without Rift",plain),("Demo with Rift",scene)] {
        let start=ProcessInfo.processInfo.systemUptime
        for i in 0..<180 {autoreleasepool{_ = s.render(Double(i)/180*32,size:1080)}}
        print(name,"fps at 1080 including readback",180/(ProcessInfo.processInfo.systemUptime-start))
    }
    }
    if args.contains("--movie") {
        try Movie().write(scene,nil,to:URL(fileURLWithPath:"build/Rift.mp4")){_ in}
    }
    print("Rift checks passed:",only?.joined(separator:", ") ?? "pads, release, untouched stage, stutter, glass, build up, loop seam, drum lanes, saved project")
}

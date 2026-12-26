import AppKit
import Metal

// Contact sheets for judging the look: every pattern through one step, every
// ink, and every pattern over the other instruments.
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
    try contact(images,12,"build/masque-motion.png")
    images=[]
    for ink in 0..<5 {for j in [2,6,7,9,10,11] {images.append(stage(.latticeDemo(),[note(j,ink)]).render(9.6,size:400))}}
    try contact(images,6,"build/masque-inks.png")
    // Pairs of the same ink cancel, pairs of different inks stack.
    images=[]
    for (a,b) in [(2,5),(4,3),(1,6),(10,7),(9,4),(11,2)] {
        images.append(stage(.latticeDemo(),[note(a),note(b)]).render(9.6,size:400))
        images.append(stage(.latticeDemo(),[note(a),note(b,3)]).render(9.6,size:400))
    }
    try contact(images,6,"build/masque-pairs.png")
    let demo=Scene(.masqueDemo())
    for (i,t) in [13.6,29.6,53.6].enumerated() {try png(demo.render(t,size:1080),"build/masque-still\(i).png")}
    try contact((0..<32).map{demo.render(Double($0)*2+0.6,size:300)},8,"build/masque-demo.png")
    images=[]
    for (i,base) in [Project.latticeDemo(),.helixDemo(),.rosetteDemo(),.loomDemo(),.eventide(),.supernova(),.riftDemo()].enumerated() {
        for (k,j) in [1,3,4,5,8,9].enumerated() {
            images.append(stage(base,[note(j)]){$0.extra=["palette":Double((i+k)%5)]}.render(17.5+Double(k),size:400))
        }
    }
    try contact(images,6,"build/masque-stages.png")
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

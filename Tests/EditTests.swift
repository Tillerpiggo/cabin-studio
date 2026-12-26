import AppKit

// `--edit-check`: everything the editor keeps between edits against the same
// thing worked out from nothing, on random projects and random edits.
struct Dice:RandomNumberGenerator {
    var state:UInt64
    mutating func next()->UInt64 {UInt64(roll(1<<31))<<33 ^ UInt64(roll(1<<31))}
    init(_ seed:Int){state=UInt64(seed)&*0x9e3779b97f4a7c15|1}
    mutating func roll(_ n:Int)->Int {
        state=state&*6364136223846793005&+1442695040888963407
        return Int(state>>33)%n
    }
    mutating func chance(_ percent:Int)->Bool {roll(100)<percent}
    mutating func part()->Double {Double(roll(1_000_000))/1_000_000}
}
private func must(_ ok:Bool,_ what:@autoclosure()->String)throws {if !ok {throw Problem(what())}}

// The definitions `heard`, `members` and `rack` have to agree with.
private func plainlyEnabled(_ p:Project,_ r:Int)->Bool {
    if p.tracks[r].mute || p.tracks[r].gone==true {return false}
    if p.tracks[r].isFX {return p.tracks.firstIndex{$0.midi?.id==p.tracks[r].host}.map{plainlyEnabled(p,$0)} ?? false}
    var solo=p.tracks[r].solo
    for id in p.lineage(.lane(r)) {
        if let g=p.group(id) {
            if g.mute {return false}
            if g.solo {solo=true}
        }
    }
    return solo || !(p.tracks.contains{$0.solo && $0.gone != true} || p.groups.contains{$0.solo})
}
private func checkLookups(_ d:inout Dice)throws {
    for _ in 0..<60 {
        var p=Project.giant(tracks:6+d.roll(20),bars:8,notes:4,effects:d.roll(6))
        for _ in 0..<d.roll(4) {
            // A few stacks inside stacks.
            let all=p.groups.map{Node.stack($0.id)}
            if all.count>1 {p.makeStack(Array(all.prefix(2)),name:"Nested")}
        }
        for i in p.tracks.indices {
            if d.chance(15) {p.tracks[i].mute=true}
            if d.chance(5) {p.tracks[i].solo=true}
            if i<3 && d.chance(20) {p.tracks[i].gone=true}
        }
        for i in p.groups.indices {
            if d.chance(12) {p.stacks?[i].mute=true}
            if d.chance(8) {p.stacks?[i].solo=true}
        }
        let plain=p.tracks.indices.map{plainlyEnabled(p,$0)}
        try must(p.heard()==plain && p.tracks.indices.map(p.enabled)==plain,"heard differs from enabled")
        for g in p.groups {try must(p.members(g.id)==p.tracks.indices.filter{p.lineage(.lane($0)).contains(g.id)},"members of a stack")}
        for r in p.tracks.indices {
            let id=p.tracks[r].midi?.id
            try must(p.rack(r)==p.tracks.indices.filter{id != nil && p.tracks[$0].host==id}.sorted{p.order(.lane($0))<p.order(.lane($1))},"rack")
        }
    }
    print("Lane look-ups passed")
}
// One change of the kinds the editor makes, straight on the project.
private func change(_ p:inout Project,_ d:inout Dice) {
    let r=d.roll(p.tracks.count),n=p.tracks[r].midi?.notes.count ?? 0,limit=p.length
    let at=Double(d.roll(Int(limit*8)))/8,x=d.part()
    switch d.roll(30) {
    case 0...4:if n>0 {p.tracks[r].midi!.notes[d.roll(n)].start=at}
    case 5:if n>0 {p.tracks[r].midi!.notes.remove(at:d.roll(n))}
    case 6,7:p.tracks[r].midi?.notes.append(Pitch(pitch:36+d.roll(50),start:at,duration:0.1+6*x,velocity:x))
    case 8:if n>1 {p.tracks[r].midi!.notes.swapAt(d.roll(n),d.roll(n))}
    case 9,10,11:
        // Write the regions down and let one of them repeat.
        guard var rows=p.tracks[r].midi?.phrases(limit),!rows.isEmpty else{return}
        let i=d.roll(rows.count),room=(i+1<rows.count ? rows[i+1].start:limit)-rows[i].start
        rows[i].cycle=min(rows[i].length,d.chance(50) ? 4:2);rows[i].length=max(rows[i].cycle,room-(d.chance(50) ? 1:0))
        if d.chance(30) {rows.remove(at:d.roll(rows.count))}
        p.tracks[r].midi!.regions=rows
    case 12:p.tracks[r].midi?.regions=nil
    case 13:p.tracks[r].midi?.quantize=d.chance(50) ? nil:Quantize(NoteGrid(division:8,triplet:d.chance(50)))
    case 14:p.tracks[r].volume=x
    case 15:p.tracks[r].pan=x*2-1
    case 16:p.tracks[r].curves=d.chance(30) ? nil:["Level":Dictionary(uniqueKeysWithValues:(0..<d.roll(9)).map{($0*7,x*Double($0)/4)})]
    case 17:p.tracks[r].mute.toggle()
    case 18:if r<3 && d.chance(50) {p.tracks[r].gone=d.chance(60) ? true:nil}else{p.tracks[r].solo=d.chance(20)}
    case 19:if !p.groups.isEmpty {let g=d.roll(p.groups.count);if d.chance(50) {p.stacks?[g].mute.toggle()}else{p.stacks?[g].solo=d.chance(20)}}
    case 20:if r>=3 {let gone=p.tracks[r].midi?.id;p.tracks.remove(at:r);p.tracks.removeAll{$0.host != nil && $0.host==gone};p.prune()}
    case 21:var t=p.tracks[r];if !t.isFX {t.midi?.id=UUID();p.tracks.insert(t,at:max(3,r))}
    case 22:let t=p.tracks[r];if r>=3 {p.tracks.remove(at:r);p.tracks.insert(t,at:3+d.roll(p.tracks.count-2))}
    case 23:p.bars=max(2,p.bars+d.roll(5)-2)
    case 24:p.tempo=60+x*120
    case 25:p.looping.toggle()
    case 26:p.loopArea=d.chance(40) ? nil:LoopArea(start:Double(d.roll(4)),end:Double(4+d.roll(Int(limit)-4)),on:d.chance(80))
    case 27:p.tracks[r].midi?.sound=[nil,-1,1,2,3][d.roll(5)]
    case 28:
        if !p.tracks[r].isFX && p.tracks[r].midi != nil {
            let k=p.insertEffect(muteFX,on:r)
            p.tracks[k].extra=["sound":1]
            p.tracks[k].midi?.notes=(0..<4).map{Pitch(pitch:60+d.roll(12),start:Double($0*2),duration:1.5*d.part()+0.1,velocity:0.9)}
        }
    default:p.tracks[r].name+="x"
    }
}
private func bytes<T>(_ a:[T],_ b:[T])->Bool {
    a.count==b.count && a.withUnsafeBytes{x in b.withUnsafeBytes{y in x.isEmpty || memcmp(x.baseAddress!,y.baseAddress!,x.count)==0}}
}
private func checkKept(_ d:inout Dice)throws {
    var loudest:Float=0,skips=0
    for round in 0..<10 {
        let e=Editor(frame:R(x:0,y:0,width:1400,height:880)),plain=newMixer()!
        defer{freeMixer(plain)}
        e.setup(false)
        e.p=Project.giant(tracks:4+d.roll(8),bars:8+4*d.roll(3),notes:40,effects:d.roll(3));e.sync()
        for step in 0..<60 {
            if d.chance(30),let q=e.history.randomElement(using:&d) {e.p=q.project}else{
                e.checkpoint()
                for _ in 0...d.roll(2) {change(&e.p,&d)}
            }
            if d.chance(20) {e.selected=d.roll(e.p.tracks.count);e.selection=Set((e.p.tracks[e.selected].midi?.notes ?? []).filter{_ in d.chance(40)}.map(\.id))}
            if d.chance(20) {e.folded=Set(e.p.groups.filter{_ in d.chance(40)}.map(\.id))}
            if d.chance(20) {e.openControls=Set((0..<e.p.tracks.count).filter{_ in d.chance(30)})}
            // A key held down is left out of the notes the mixer gets.
            e.held=[]
            if d.chance(25),let part=e.p.tracks[d.roll(e.p.tracks.count)].midi,let n=part.notes.first {e.held=[Held(lane:part.id,key:"z",event:n,started:0,recorded:true)]}
            let chosen=e.selection,strips=e.strips.count
            e.sync()
            let p=e.p,at="round \(round) step \(step)"
            try must(e.regionRows==p.tracks.map{$0.midi?.phrases(p.length) ?? []},"regions, "+at)
            for r in p.tracks.indices {
                for c in p.tracks[r].midi?.regions ?? [] where c.repeats {
                    try must(!p.tracks[r].midi!.notes.contains{$0.start>=c.sourceEnd && $0.start<c.end},"a note inside a repeat, "+at)
                }
            }
            let rows=p.rows(e.folded,e.openControls)
            try must(e.strips.count==rows.count && zip(e.strips,rows).allSatisfy{$0.node==$1.node && $0.depth==$1.depth && $0.parameter==$1.parameter},"strips, "+at)
            try must(e.nesting==p.tracks.indices.map{p.lineage(.lane($0)).count}.max() ?? 0,"nesting, "+at)
            if strips==rows.count {skips+=1}
            if e.selection.isEmpty || !chosen.isEmpty {
                let ids=Set((p.tracks[e.selected].midi?.notes ?? []).map(\.id))
                try must(e.selection.isSubset(of:ids) && (e.selection.isEmpty || e.selection==chosen.intersection(ids)),"selection, "+at)
            }
            // The scene, and the sound of it.
            let full=Scene(p)
            try must(e.scene.project==full.project,"the scene's project, "+at)
            try must(bytes(e.scene.notes,full.notes) && zip(e.scene.events,full.events).allSatisfy{bytes($0,$1)},"drums, "+at)
            full.configure(plain,Set(e.held.map{$0.event.id}))
            var beat=d.part()*p.length
            if d.chance(30) {beat=max(0,(p.cycle?.end ?? p.length)-0.03)}
            transport(e.audio.mixer,beat,true);transport(plain,beat,true)
            var a=[Float](repeating:0,count:1024),b=a,c=a,q=a
            for _ in 0..<4 {
                audioBlock(e.audio.mixer,&a,&b,1024);audioBlock(plain,&c,&q,1024)
                for i in 0..<1024 {
                    loudest=max(loudest,abs(a[i]))
                    try must(abs(a[i]-c[i])<2e-5 && abs(b[i]-q[i])<2e-5,"sound at beat \(beat), "+at)
                }
            }
            // Columns against the notes themselves.
            for r in p.tracks.indices {
                guard let notes=e.scene.project.tracks[r].midi?.notes else{continue}
                let table=e.index.table(r,notes),from=d.part()*p.length,to=from+d.part()*8
                var seen=[Int]()
                table.each(from:from,to:to){seen.append($0)}
                try must(seen==notes.indices.filter{notes[$0].start<to && notes[$0].end>from},"notes in a range, "+at)
                try must(table.count==notes.count && (notes.isEmpty || table.low==notes.map(\.pitch).min() && table.high==notes.map(\.pitch).max()),"pitches, "+at)
            }
        }
        transport(e.audio.mixer,0,false)
    }
    try must(loudest>0.1,"the test song is silent")
    print("Kept regions, rows, scenes and sound match after \(600) random edits, loudest sample \(loudest), rows kept \(skips) times")
}
private func checkCurves(_ d:inout Dice)throws {
    for _ in 0..<300 {
        var t=Track(name:"",color:0)
        t.envelope=Dictionary((0..<d.roll(12)).map{_ in (d.roll(200),d.part()*2)}){a,_ in a}
        let ramp=Ramp(t.envelope)
        for _ in 0..<40 {
            let x=d.chance(50) ? Double(d.roll(220))/4:d.part()*55
            try must(ramp.at(x)==t.value(x),"a curve at beat \(x)")
        }
    }
    for key in -3..<140 {try must(tuned(key)==Float(hertz(key)),"the pitch of key \(key)")}
    print("Curves and pitches passed")
}
func editChecks()throws {
    var d=Dice(11)
    // The editor refuses to open a project that is not valid.
    for p in [Project.giant(),.giant(tracks:128,notes:1563),.giant(tracks:4,notes:50000,effects:2)] {try p.validate()}
    try projectFileChecks()
    try checkLookups(&d)
    try checkCurves(&d)
    try checkKept(&d)
}

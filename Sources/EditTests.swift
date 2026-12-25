import AppKit

// `--edit-check`: everything the editor keeps between edits against the same
// thing worked out from nothing, on random projects and random edits.
struct Dice {
    var state:UInt64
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
    if p.tracks[r].mute {return false}
    if p.tracks[r].isFX {return p.tracks.firstIndex{$0.midi?.id==p.tracks[r].host}.map{plainlyEnabled(p,$0)} ?? false}
    var solo=p.tracks[r].solo
    for id in p.lineage(.lane(r)) {
        if let g=p.group(id) {
            if g.mute {return false}
            if g.solo {solo=true}
        }
    }
    return solo || !(p.tracks.contains{$0.solo} || p.groups.contains{$0.solo})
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
func editChecks()throws {
    var d=Dice(11)
    try checkLookups(&d)
}

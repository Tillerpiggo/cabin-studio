import AppKit

// Looking things up in a project with hundreds of lanes. These read single
// fields in plain loops, because handing a whole track to a closure copies it.
extension Project {
    // Any solo, on a track or on a stack, silences everything outside it.
    var soloed:Bool {
        for i in tracks.indices where tracks[i].solo {return true}
        for g in groups where g.solo {return true}
        return false
    }
    // `enabled` for every lane, in one pass over the project.
    func heard()->[Bool] {
        let soloed=soloed
        var stacks=[UUID:(mute:Bool,solo:Bool)]()
        for g in groups where stacks[g.id]==nil {
            var mute=g.mute,solo=g.solo
            for id in lineage(.stack(g.id)) {
                if let outer=group(id) {mute=mute || outer.mute;solo=solo || outer.solo}
            }
            stacks[g.id]=(mute,solo)
        }
        var out=[Bool](repeating:false,count:tracks.count),places=[UUID:Int](),effects=false
        for i in tracks.indices {
            if let id=tracks[i].midi?.id,places[id]==nil {places[id]=i}
            if tracks[i].isFX {effects=true;continue}
            if tracks[i].mute {continue}
            var solo=tracks[i].solo
            if let id=tracks[i].parent,let s=stacks[id] {
                if s.mute {continue}
                solo=solo || s.solo
            }
            out[i]=solo || !soloed
        }
        // An effect lane follows its host.
        if effects {
            for i in tracks.indices where tracks[i].isFX && !tracks[i].mute {
                if let id=tracks[i].host,let h=places[id] {out[i]=out[h]}
            }
        }
        return out
    }
    func place(of lane:UUID)->Int? {
        for i in tracks.indices where tracks[i].midi?.id==lane {return i}
        return nil
    }
}

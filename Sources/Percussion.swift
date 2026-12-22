import Foundation

// MIDI pitch changes tune the drum on this lane, never reroute a note to
// a different instrument. The middle row is the original kit tuning.
let drumRoots=[36,38,42]
let drumNames=["Kick","Snare","Hi-hat"]
extension Track {
    var kitVoice:Int? {
        guard instrument != 8,!visualFX,let m=midi,m.sound==nil else{return nil}
        return m.drum
    }
    var sounding:Bool {patch>=0 || kitVoice != nil}
    func root(_ row:Int)->Int {instrument==8 ? bassKeys[row]:drumRoots[row]}
    func hitNote(_ row:Int,_ start:Double,_ hit:Hit)->Pitch {
        Pitch(pitch:root(row),start:start,duration:instrument==8 ? 0.42:0.25,
              velocity:hit.v,calibration:hit.originalD>0 ? hit:nil)
    }
    func drumNotes(_ row:Int)->[Pitch] {
        var out=midi?.notes ?? []
        for (k,h) in hits {out.append(hitNote(row,Double(k)/4,h))}
        return out.sorted{$0.start<$1.start}
    }
    mutating func loadDrums(_ r:Int,_ pattern:[Int:Hit],_ length:Double){
        var m=midi ?? Part(drum:r)
        m.regions=nil
        m.notes=pattern.keys.sorted().compactMap{k in
            let t=Double(k)/4
            return t<length ? hitNote(r,t,pattern[k]!):nil
        }
        midi=m
        // The last Rush arcs target off-screen crossings beyond the movie.
        hits=pattern.filter{Double($0.key)/4>=length}
    }
    mutating func paintStep(_ r:Int,_ step:Int,_ velocity:Double?,adjust:Bool=false){
        guard var m=midi else{return}
        let t=m.sourceTime(Double(step)/4)
        let step=Int(t*4)
        if let v=velocity {
            let indices=m.notes.indices.filter{Int(m.notes[$0].start*4)==step}
            if !indices.isEmpty && adjust {
                for i in indices {m.notes[i].velocity=v}
            }else if let i=indices.first(where:{m.notes[$0].pitch==root(r) && m.notes[$0].start==t}) {
                m.notes[i].velocity=v
            }else{m.notes.append(hitNote(r,t,Hit(v:v)))}
        }else{m.notes.removeAll{Int($0.start*4)==step}}
        midi=m
    }
}
extension Project {
    // Migrate in memory on open. No file changes until the user saves.
    func forEditing()->Project {
        guard version<3 else{return self}
        var q=self
        for r in 0..<3 {q.tracks[r].loadDrums(r,tracks[r].hits,length)}
        q.version=3
        return q
    }
}

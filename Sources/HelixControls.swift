import AppKit

extension Editor {
    func addHelix(_ instrument:Int=helixID) {
        let index=p.tracks.count
        var fresh=Track.visual(instrument)
        fresh.greet(pos,p.length)
        edit{q in
            q.tracks.append(fresh)
        }
        openDock(index);all=false
        message(instruments[instrument]+" · ⌘K for Musical Typing · Click a row name to reassign it")
        if let c=fresh.midi?.regions?.first {_=editWords(index,c)}
    }
    func setEffect(_ pitch:Int,_ effect:Int) {
        let r=selected
        guard p.tracks[r].visualFX,(0...127).contains(pitch),helixNames.indices.contains(effect) else{return}
        edit{q in
            var map=q.tracks[r].shapeMap ?? [:]
            map[pitch]=effect==q.tracks[r].defaultEffect(pitch) ? nil:effect
            q.tracks[r].shapeMap=map.isEmpty ? nil:map
        }
        message(pitchName(pitch)+"   →   "+p.tracks[selected].effectNames[effect])
    }
    func setLoom(_ option:Int,_ value:Int) {
        let r=selected
        guard p.tracks[r].instrument==loomID else{return}
        edit{q in
            if option==0 {q.tracks[r].loomPlay=value}else if option==1 {q.tracks[r].loomInner=value}else{q.tracks[r].loomTurn=value}
        }
    }
}

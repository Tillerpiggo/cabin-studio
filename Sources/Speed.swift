import AppKit

// Preview speed. The whole song goes by slower, and lower like a tape, to hear,
// watch or record a fast part. It lasts for the session: it is never saved, and
// neither the project's tempo nor an export knows about it.
let speeds=[1,0.5,0.25],speedLabels=["1×","½×","¼×"],speedNames=["Normal","Half","Quarter"]
let slowTint=0xffc56b

extension Editor {
    // Beats that go by in a second now.
    var beatRate:Double {p.tempo/60*(playing ? speed:1)}
    func setSpeed(_ s:Double) {
        guard s != speed,let i=speeds.firstIndex(of:s) else{return}
        retime{speed=s}
        mixSpeed(audio.mixer,s)
        message("\(speedNames[i]) speed"+(i==0 ? "":" · Everything plays \(i==1 ? "an octave":"two octaves") lower · The tempo and exports stay as they are"))
        invalidate()
    }
    func nextSpeed() {setSpeed(speeds[((speeds.firstIndex(of:speed) ?? 0)+1)%speeds.count])}
    // Live notes remember when they were played and are drawn by their age in
    // beats. When beats change their pace, the notes keep their age.
    func retime(_ change:()->Void) {
        let old=beatRate
        change()
        let k=old/beatRate,clock=now
        guard k != 1 else{return}
        func moved(_ t:Double)->Double {clock-(clock-t)*k}
        live=live.map(moved)
        for i in held.indices {held[i].started=moved(held[i].started)}
        for i in tails.indices {tails[i].started=moved(tails[i].started);tails[i].released=tails[i].released.map(moved)}
        for i in padFlashes.indices {padFlashes[i].start=moved(padFlashes[i].start)}
        for i in grips.indices {grips[i].started=moved(grips[i].started);grips[i].freed=grips[i].freed.map(moved)}
    }
    // Between the tempo and the undo arrow, as wide as the window allows.
    func speedChip(_ x:Double) {
        let i=speeds.firstIndex(of:speed) ?? 0,gap=width-268-x,w=min(36,gap-6)
        pill(R(x:x+min(8,(gap-w)/2),y:19,width:w,height:24),speedLabels[i],"Preview speed  ·  Click for ½ and ¼  ·  The tempo and exports stay as they are",i>0,slowTint){self.nextSpeed()}
    }
}

// Half and double speed for the music itself.
extension Editor {
    // The chosen notes or regions, else the chosen tracks, else the one on show.
    // The menu of a track names its rows. What comes first stays where it is.
    func stretchPicked(_ slower:Bool,_ only:[Node]?=nil) {
        let how=slower ? "half speed":"double speed",bars=p.bars,notes=only==nil ? Set(chosenNotes.map(\.id)):[]
        var q=p,keys=only==nil ? regionKeys:[],what=""
        if !notes.isEmpty {
            what=counted(notes.count,"note")
            guard q.stretch(notes:notes,on:selected,slower:slower) else{message("No room for \(how) · A song has at most 512 bars");return}
        }else if !keys.isEmpty {
            what=counted(keys.count,"region")
            guard let moved=q.stretch(regions:keys,regionRows,slower:slower) else{
                message(!slower && keys.contains{$0.clip.cycle<0.5} ? "A region cannot get shorter than a sixteenth":"No room for \(how) · Another region or the end of the song is in the way")
                return
            }
            keys=moved
        }else{
            switch picked {
            case .loop,.audio,.marker,.points,.level:if only==nil {message("Choose notes, regions or a track first");return}
            default:break
            }
            let rows=only ?? (chosenRows.isEmpty ? [.lane(selected)]:chosenRows),lanes=Array(p.under(rows).lanes)
            what=rowTitle(rows)
            guard p.span(lanes) != nil else{message(what+" has no notes yet");return}
            guard q.stretch(lanes,slower:slower) else{message("No room for \(how) · A song has at most 512 bars");return}
        }
        change{$0=q}
        if notes.isEmpty && !keys.isEmpty {regionKeys=keys}
        message("\(what) at \(how)\(p.bars>bars ? " · The song is now \(p.bars) bars":"") · ⌘Z to undo")
    }
    // For the menus of notes, regions and tracks.
    func stretchItems(_ rows:[Node]?=nil)->[MenuItem] {
        [MenuItem("Half Speed",art:.symbol("tortoise")){self.stretchPicked(true,rows)},MenuItem("Double Speed",art:.symbol("hare")){self.stretchPicked(false,rows)}]
    }
    func speedMenu(_ rows:[Node]?=nil)->MenuItem {MenuItem("Speed",art:.symbol("speedometer"),children:stretchItems(rows))}
}

import AppKit

// Dragging out of the library. Between rows an instrument becomes a new track,
// and in the middle of a row it takes the place of the one there. An effect
// joins the track under it. Nothing changes until the button is released, and
// a press without a drag still loads the item. Haul.swift finds the place.
struct Carry {
    let kind:Int,effect:Bool
    var moved=false
}
extension Track {
    // The silent instruments that are played with pads.
    static func visual(_ i:Int)->Track {
        Track(name:instruments[i],color:Staging.of(i)?.color ?? (i==helixID || overlays.contains(i) || i==solidsID ? 4:i==loomID || i==textID ? 6:i==popID ? 3:0),instrument:i,volume:1,midi:Part(sound:-1))
    }
    // Nobody named it, so it goes by its instrument or by the model it shows.
    var unnamed:Bool {name==instrumentName || (fx==nil && instrument==exhibitID && name==Models.title(modelID))}
}
extension Editor {
    func source(_ r:R,_ help:String,_ item:Carry){
        zone(r,help){pt,first in
            if first {self.carry=item;return}
            guard self.carry != nil else{return}
            if hypot(pt.x-self.origin.x,pt.y-self.origin.y)>4 {self.carry?.moved=true}
            self.showCard()
        }
    }
    func finishCarry(_ pt:P){
        guard let c=carry else{return}
        let spot=landing
        dropCarry()
        if !c.moved {
            if c.effect {addEffect(c.kind,on:selected)}else{choose(c.kind)}
            return
        }
        switch spot {
        case .gap(let folder,let mark,_,_):addTrack(c.kind,in:folder,before:mark)
        case .into(let id):addTrack(c.kind,in:id,before:nil)
        case .swap(let r):swapInstrument(r,c.kind)
        case .insert(let host,let mark,_,_),.slot(let host,let mark,_):
            addEffect(c.kind,on:host,at:mark.flatMap{p.rack(host).firstIndex(of:$0)} ?? Int.max)
        default:
            if c.effect,let r=effectTarget(pointer) {_=takesEffects(p.hostIndex(r) ?? r)}
            else{message(c.effect ? "Drop an effect on a track to insert it there":"Drop an instrument on the tracks to add it")}
        }
    }
    func dropCarry(){carry=nil;drag=nil;hideCard();redraw()}
    // The track whose row is under the pointer.
    func effectTarget(_ pt:P)->Int? {
        guard !perform,pt.x>=0,pt.x<width,let i=rowAt(pt) else{return nil}
        return strips[i].track
    }

    func addTrack(_ i:Int,in folder:UUID?,before mark:Node?){
        // Rift bends everything on stage, so a project has one.
        if i==riftID,let r=p.tracks.firstIndex(where:{$0.instrument==riftID}) {
            openDock(r);message("Rift is already in this project");return
        }
        let r=p.tracks.count
        var fresh=Track.visual(i)
        if !fresh.visualFX {fresh=Track(name:instruments[i],color:r%tones.count,instrument:i,midi:Part())}
        fresh.greet(pos,p.length)
        edit{q in q.tracks.append(fresh);q.place([.lane(r)],in:folder,before:mark)}
        if let folder {folded.remove(folder);rebuildStrips()}
        all=false;openDock(r);pickLane(r)
        message("Added \(fresh.name) · ⌘K for Musical Typing · R to record")
        if let c=fresh.midi?.regions?.first {_=editWords(r,c)}
    }
    // The track keeps its notes, color, sound, knobs and effects.
    func swapInstrument(_ r:Int,_ i:Int){
        let old=p.tracks[r],over=overlays.contains(i)
        if i==riftID,let other=p.tracks.firstIndex(where:{$0.instrument==riftID}) {
            openDock(other);message("Rift is already in this project");return
        }
        if old.instrument==i {openDock(r);message("\(old.name) already plays \(instruments[i])");return}
        guard !over || p.rack(r).isEmpty else{message("Move or remove the effects on \(old.name) before turning it into \(instruments[i])");return}
        edit{q in
            q.tracks[r].instrument=i
            if old.unnamed {q.tracks[r].name=instruments[i]}
        }
        all=false;openDock(r);pickLane(r)
        message("\(instruments[i]) replaced \(old.instrumentName) on \(p.tracks[r].name) · ⌘Z to undo")
    }

    // MARK: Overlays
    // The countdown sits on the stage, or over the tracks when they fill the window.
    private var countArea:R {tracksOnly && !perform ? R(x:0,y:top,width:width,height:height-top-26):stageRect}
    private var countSize:Double {floor(min(countArea.width,countArea.height)*0.5)}
    func showCount(){
        let d=display.count
        guard lead>0,playing else{d.isHidden=true;return}
        let area=countArea,size=countSize
        let font=NSFont.systemFont(ofSize:size,weight:.bold),tall=ceil(font.ascender-font.descender+font.leading)
        d.isHidden=false
        if d.fontSize != size || d.font==nil {d.font=font;d.fontSize=size;d.foregroundColor=rgb(white)}
        d.string=String(Int(ceil(lead)))
        // Center the digit itself. Its line is taller than it looks.
        d.frame=convertToLayer(R(x:area.minX,y:area.midY-font.ascender+font.capHeight/2,width:area.width,height:tall))
        // Bright on the click, softer by the next one.
        d.opacity=Float(0.35+0.65*pow(1-(ceil(lead)-lead),1.5))
    }
    // Saved screenshots do not include layers.
    func printOverlays(){
        if lead>0,playing {text(String(Int(ceil(lead))),countArea.midX,countArea.midY,countSize,white,.bold,0.5)}
        printCard()
    }
}

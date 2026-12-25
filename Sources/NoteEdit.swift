import AppKit
import AudioToolbox
import UniformTypeIdentifiers

// Interpolate velocity rather than binning notes at arbitrary thresholds.
func velocityColor(_ value:Double)->Int {
    let stops=[0x776df8,0x469dff,0x2adbd6,0x52e687,0xa7e84c,0xf6df48,0xff942c,0xff4840]
    let t=clamp(value,0,1)*Double(stops.count-1)
    let i=min(Int(t),stops.count-2)
    func channel(_ shift:Int)->Int {
        let a=(stops[i]>>shift)&255,b=(stops[i+1]>>shift)&255
        return Int((Double(a)+Double(b-a)*(t-Double(i))).rounded())<<shift
    }
    return channel(16)|channel(8)|channel(0)
}
let sounds=["Bass","Keys","Glass","Pad"]
extension Track {
    var patch:Int {
        if visualFX {return -1}
        if instrument==8 {return audibleBass ? 0:-1}
        guard let m=midi,kitVoice==nil else{return -1}
        return clamp(m.sound ?? 1,-1,3)
    }
    var soundTitle:String {
        if visualFX {return "Visual only"}
        if instrument==8 && bassSource==2 {return "Audio in"}
        if let drum=kitVoice {return drumNames[drum]}
        return patch<0 ? "Visual only":sounds[patch]
    }
}

extension Editor {
    func chooseSound(_ index:Int){
        let r=selected
        edit{q in
            if q.tracks[r].instrument==8 {
                q.tracks[r].bassMode=index<0 ? 1:0
            }else{q.tracks[r].midi?.sound=index == -2 ? nil:index}
        }
    }
    func soundMenu(_ point:P,_ view:NSView?=nil){
        if p.tracks[selected].visualFX {mapMenu(point,view);return}
        let menu=NSMenu()
        let track=p.tracks[selected]
        if selected<3 && track.instrument != 8 {
            let item=menu.addItem(withTitle:drumNames[selected]+" · Kit",action:#selector(pickSound(_:)),keyEquivalent:"")
            item.target=self;item.tag = -2
            if track.kitVoice != nil {item.state = .on}
            menu.addItem(.separator())
        }
        for i in -1...(track.instrument==8 ? 0:3) {
            let item=menu.addItem(withTitle:i<0 ? "Visual only":sounds[i],action:#selector(pickSound(_:)),keyEquivalent:"")
            item.target=self;item.tag=i
            if track.kitVoice==nil && i==track.patch {item.state = .on}
        }
        menu.popUp(positioning:nil,at:view.map{$0.convert(point,from:nil)} ?? point,in:view ?? self)
    }
    @objc func pickSound(_ item:NSMenuItem){chooseSound(item.tag)}
    func listen(_ note:Pitch){
        let tr=p.tracks[selected]
        guard !playing,p.enabled(selected) else{return}
        show(note)
        guard tr.sounding else{return}
        if let drum=tr.kitVoice {
            strikePan(audio.mixer,Int32(drum),Float(note.velocity*tr.volume),Int32(note.pitch-drumRoots[drum]),Float(note.duration),Float(tr.pan ?? 0),Int32(selected))
            return
        }
        let token=bassToken(note.id)
        keyBass(audio.mixer,token,0,0,-1,0)
        keyBass(audio.mixer,token,Float(hertz(note.pitch)),Float(tr.volume*note.velocity),Float(clamp(note.duration*60/p.tempo,0.08,0.5)),Int32(tr.patch))
        panBass(audio.mixer,token,Float(tr.pan ?? 0),Int32(selected))
    }
    func selectAllNotes(){
        noteFocus=true
        guard let m=p.tracks[selected].midi else{return}
        if !showingNotes {openDock(selected)}
        selection=Set(m.notes.map{$0.id})
        message("Selected \(selection.count) notes in \(p.tracks[selected].name)")
    }
    func deleteNotes(){
        if !noteFocus && !regionKeys.isEmpty && selection.isEmpty {removeRegions();return}
        guard !selection.isEmpty,let part=p.tracks[selected].midi else{return}
        let ids=Set(part.notes.filter{selection.contains($0.id)}.map{$0.id})
        guard !ids.isEmpty else{return}
        for id in ids {keyBass(audio.mixer,bassToken(id),0,0,-1,0)}
        held.removeAll{ids.contains($0.event.id)}
        tails.removeAll{ids.contains($0.event.id) || $0.source.map(ids.contains)==true}
        let r=selected
        let clips=regionRows[r]
        edit{q in
            // Emptying a region from Piano leaves its boundaries available for writing.
            q.tracks[r].midi?.regions=clips
            q.tracks[r].midi?.notes.removeAll{ids.contains($0.id)}
        }
        selection=[];noteDrag=nil;drag=nil
        message("Deleted \(ids.count) note\(ids.count==1 ? "":"s") · ⌘Z to undo")
    }
    func toggleNote(_ id:UUID){
        if selection.contains(id) {selection.remove(id)}else{selection.insert(id)}
    }
    // Both piano views operate on UUIDs in the document, never on the drawing cache.
    func noteCanvas(_ grid:R,_ start:Double,_ length:Double,_ rows:Int,_ snap:NoteGrid){
        let steps=snap.step
        let r=selected, c=accentColor
        guard let m=p.tracks[r].midi else{return}
        let full=docked,offset=full ? keyOffset:Double(low)
        let extent=full ? pitchExtent:Double(rows)
        let dy=full ? pitchStep:grid.height/extent,px=grid.width/length
        let enabled=p.enabled(r)
        let ctx=NSGraphicsContext.current!.cgContext
        ctx.saveGState();ctx.clip(to:grid)
        var rects=[(Pitch,R)]()
        var edges=[(Pitch,R)]()
        for note in scene.project.tracks[r].midi?.notes ?? [] where note.start<start+length && note.end>start && Double(note.pitch+1)>offset && Double(note.pitch)<offset+extent {
            let x=grid.minX+(note.start-start)*px
            let h=max(1.7,dy-(dy>=7 ? 0.85:0.15))
            let y=grid.maxY-(Double(note.pitch)+0.5-offset)*dy
            // Crop vertical overflow in the graphics context. Re-laying out
            // a partial note would move its label and velocity line.
            let clip=full ? R(x:grid.minX,y:y-h/2,width:grid.width,height:h):grid
            let rect=R(x:x,y:y-h/2,width:max(min(5,px*0.2),2,note.duration*px-0.8),height:h).intersection(clip)
            if !rect.intersects(grid) {continue}
            let on=selection.contains(note.id)
            rects.append((note,rect))
            let tail=x+max(min(5,px*0.2),2,note.duration*px-0.8)
            if tail<=grid.maxX+0.5 {
                let grab=min(10,rect.width*0.36)
                edges.append((note,R(x:tail-grab,y:rect.minY,width:grab+4.5,height:rect.height)))
                _=hot(edges.last!.1)
            }
            let hover=hot(rect)
            let lane=p.tracks[r]
            let color=lane.visualFX ? helixColors[lane.effect(note.pitch)]:velocityColors ? velocityColor(note.velocity):c
            box(rect,on ? 0xfffced:color,min(2,rect.height*0.22),on ? 1:enabled ? 1:0.35)
            if rect.height>=5 && rect.width>=5 {
                box(R(x:rect.minX+1,y:rect.minY+0.3,width:rect.width-2,height:0.75),white,0,0.38)
                let lineY=rect.height>15 ? rect.maxY-3:rect.midY
                if rect.width>=8 {
                    box(R(x:rect.minX+2,y:lineY-0.6,width:max(1,(rect.width-4)*note.velocity),height:1.3),ground,0.5,0.64)
                }
                if rect.width>34 && rect.height>15 {
                    let label=lane.visualFX ? lane.effectNames[lane.effect(note.pitch)]:pitchName(note.pitch)
                    text(label,rect.minX+4,rect.midY-1.8,10,ground,.bold,0,false,rect.width-9)
                }
                if rect.width>16 && (on || hover) {
                    box(R(x:rect.maxX-4,y:rect.minY+2,width:2,height:rect.height-4),ground,1,0.55)
                }
            }
            if on {outline(rect.insetBy(dx:-0.5,dy:-0.5),color,2,1,1.5)}
            else if hover {outline(rect,white,2)}
        }
        if let (note,edge)=edges.last(where:{$0.1.contains(pointer)}),
           rects.last(where:{$0.1.contains(pointer)})?.0.id ?? note.id == note.id {
            let grip=R(x:edge.maxX-7,y:edge.midY-max(4,edge.height*0.5),width:5,height:max(8,edge.height))
            box(grip,ground,2);outline(grip,white,2)
        }
        if let marquee {box(marquee,c,2,0.16);outline(marquee,c,2)}
        ctx.restoreGState()
        let tip=selectTool ? "Drag to select · ⌘-click to add · ⌘-drag to stretch":"Draw and stretch · Shift-drag empty space to select"
        let boundaries=full ? regionRows[r].map{grid.minX+($0.end-start)*px}:[]
        zone(grid,tip+" · ⌥ drag to copy · Drag right edge to resize · Delete to erase",resizeAt:{pt in
            let hit=rects.last{$0.1.contains(pt)}?.0
            if edges.contains(where:{$0.1.contains(pt) && (hit==nil || $0.0.id==hit?.id)}) {return true}
            return hit==nil && boundaries.contains{abs($0-pt.x)<4.5}
        }){pt,first in
            guard self.selected==r,self.p.tracks.indices.contains(r),self.p.tracks[r].midi?.id==m.id else{return}
            let rawPitch=offset+clamp((grid.maxY-pt.y)/dy,0,extent-0.00001)
            if first && rawPitch<0 {self.drag=nil;return}
            let pitch=clamp(Int(floor(rawPitch)),0,127)
            let pan=full ? self.rollStart-start:0
            let limit=full ? self.editLimit:self.p.length
            let raw=start+pan+(pt.x-grid.minX)/px
            if first && raw>=limit && (!self.selectTool || self.commandHeld) {self.drag=nil;return}
            let beat=clamp(raw,0,limit-0.00001)
            let snapped=snap.below(beat)
            if first {
                self.noteDrag=nil;self.marquee=nil;self.dragChanged=false
                self.noteCopies.removeAll();self.copyNotes=false
                let hit=rects.last{$0.1.contains(pt)}?.0
                let tail=edges.last{$0.1.contains(pt) && (hit==nil || hit?.id==$0.0.id)}?.0
                if let e=hit ?? (self.commandHeld ? nil:tail) {
                    self.noteFocus=true
                    if self.commandHeld {self.toggleNote(e.id);self.drag=nil;return}
                    if self.shift {self.selection.insert(e.id)}
                    else if !self.selection.contains(e.id) {self.selection=[e.id]}
                    self.initialSelection=self.selection
                    self.noteOriginOffset=0;self.noteDrag=e
                    self.copyNotes=self.option
                    self.resizeNote=tail != nil && !self.option
                    self.listen(e)
                }else if full && !self.commandHeld && !self.shift && !self.option,
                         let clip=self.regionRows[r].last(where:{abs(($0.end-start)*px+grid.minX-pt.x)<4.5}) {
                    self.startRegion(r,clip,pt,false,resize:true,piano:true)
                    return
                }else if self.shift || (self.selectTool && !self.commandHeld) {
                    self.noteFocus=true;self.initialSelection=self.selection
                    if !self.shift {self.selection=[]}
                    self.marquee=R(origin:pt,size:.zero)
                }else if !self.option {
                    var n=Pitch(pitch:pitch,start:m.sourceTime(snapped),duration:min(snap.above(beat),limit)-snapped,velocity:0.9)
                    n.settle()
                    self.noteOriginOffset=snapped-n.start;self.checkpoint();self.noteFocus=true;self.dragChanged=true;self.selection=[n.id];self.initialSelection=[n.id];self.noteDrag=n;self.resizeNote=true
                    if full {self.extendThrough(n.end)}
                    self.p.tracks[r].midi?.notes.append(n)
                    self.listen(n);self.sync()
                }
                return
            }
            if self.marquee != nil {
                // Anchor the box to time and pitch, even as the viewport moves.
                let scrollY=full ? self.keyOffset-offset:0
                let x=self.origin.x-pan*px,y=self.origin.y+scrollY*dy
                let endX=clamp(pt.x,grid.minX,grid.maxX),endY=clamp(pt.y,grid.minY,grid.maxY)
                let area=R(x:min(endX,x),y:min(endY,y),width:max(1,abs(endX-x)),height:max(1,abs(endY-y)))
                self.marquee=area.intersection(grid)
                var selected=self.shift ? self.initialSelection:[]
                if pan==0 && scrollY==0 {
                    for (note,frame) in rects where frame.intersects(area) {selected.insert(note.id)}
                }else{
                    let h=max(1.7,dy-(dy>=7 ? 0.85:0.15))
                    for n in self.scene.project.tracks[r].midi?.notes ?? [] {
                        let nx=grid.minX+(n.start-start-pan)*px
                        let ny=grid.maxY-(Double(n.pitch)+0.5-offset-scrollY)*dy
                        let w=max(min(5,px*0.2),2,n.duration*px-0.8)
                        if nx<area.maxX && nx+w>area.minX && ny-h/2<area.maxY && ny+h/2>area.minY {
                            selected.insert(n.id)
                        }
                    }
                }
                self.selection=selected
                return
            }
            guard let current=self.noteDrag else{return}
            let delta=((Double(pt.x-self.origin.x)/px+pan)/steps).rounded()*steps
            let existing=m.notes.contains{$0.id==current.id}
            let originals=existing ? m.notes.filter{self.initialSelection.contains($0.id)}:[current]
            guard !originals.isEmpty else{return}
            let copy=self.copyNotes && existing
            let velocity=self.shift && !copy
            let resize=self.resizeNote && !copy
            var move=delta,transpose=pitch-current.pitch
            if !velocity && !resize {
                for n in originals {
                    move=clamp(move,-n.start,max(0,limit-n.end))
                    transpose=clamp(transpose,-n.pitch,127-n.pitch)
                }
                if copy && move==0 && transpose==0 {
                    if self.dragChanged && self.selection != self.initialSelection {
                        let ids=Set(self.noteCopies.values)
                        self.p.tracks[r].midi?.notes.removeAll{ids.contains($0.id)}
                        self.selection=self.initialSelection;self.sync()
                    }
                    return
                }
            }
            if !self.dragChanged {
                if hypot(pt.x-self.origin.x,pt.y-self.origin.y)<2 {return}
                if !velocity && (resize ? delta==0:move==0 && transpose==0) {return}
                self.checkpoint();self.dragChanged=true
                if copy {
                    self.noteCopies=Dictionary(uniqueKeysWithValues:originals.map{($0.id,UUID())})
                    self.selection=Set(self.noteCopies.values)
                }
            }
            var changes=[UUID:Pitch]()
            for original in originals {
                var e=original
                if velocity {
                    e.velocity=clamp(original.velocity+Double(self.origin.y-pt.y)/100,0.01,1)
                }else if resize {
                    let stretch=existing ? delta:snap.above(beat)-(current.start+self.noteOriginOffset)-current.duration
                    e.duration=clamp(original.duration+stretch,0.03125,max(0.03125,limit-original.start))
                    e.settle()
                }else{
                    e.start=original.start+move
                    e.settle()
                    e.pitch=original.pitch+transpose
                    if let id=self.noteCopies[original.id] {e.id=id}
                }
                changes[e.id]=e
            }
            let focus=self.noteCopies[current.id] ?? current.id
            guard let e=changes[focus],var notes=self.p.tracks[r].midi?.notes else{return}
            let end=changes.values.map(\.end).max() ?? 0
            for i in notes.indices {
                if let update=changes.removeValue(forKey:notes[i].id) {
                    if update.id==focus {
                        if update.pitch != notes[i].pitch {self.listen(update)}
                        else if update.start != notes[i].start {self.show(update)}
                    }
                    notes[i]=update
                }
            }
            if copy && !changes.isEmpty {
                self.selection=Set(self.noteCopies.values)
                for n in originals {
                    if let id=self.noteCopies[n.id],let clone=changes[id] {
                        notes.append(clone)
                        if id==focus {if clone.pitch != n.pitch {self.listen(clone)}else{self.show(clone)}}
                    }
                }
            }
            if self.p.tracks[r].midi?.notes==notes {return}
            if full && !velocity {self.extendThrough(end)}
            self.p.tracks[r].midi?.notes=notes
            let hint=copy ? "Copy \(originals.count) · ":resize ? "Length · ":""
            self.message(hint+"\(pitchName(e.pitch)) · Velocity \(Int((e.velocity*127).rounded())) · "+String(format:"%.2f beats",e.duration))
            self.sync()
        }
    }
    func exportNotes(){
        let panel=NSSavePanel()
        panel.allowedContentTypes=[UTType(filenameExtension:"mid") ?? .data]
        panel.nameFieldStringValue=p.name+".mid"
        guard panel.runModal() == .OK,let url=panel.url else{return}
        do {try p.writeMIDI(url);message("Exported MIDI tracks")}catch{errorPanel(error)}
    }
}
extension Project {
    func writeMIDI(_ url:URL)throws {
        var seq:MusicSequence?
        NewMusicSequence(&seq)
        guard let s=seq else{throw Problem("MIDI unavailable")}
        defer{DisposeMusicSequence(s)}
        var tempoTrack:MusicTrack?
        MusicSequenceGetTempoTrack(s,&tempoTrack)
        if let tempoTrack {MusicTrackNewExtendedTempoEvent(tempoTrack,0,tempo)}
        for (i,lane) in tracks.enumerated(){
            guard let m=lane.midi else{continue}
            var track:MusicTrack?
            MusicSequenceNewTrack(s,&track)
            guard let track else{throw Problem("Could not create MIDI track")}
            let channel=i<3 ? 10:(m.sourceChannel ?? (m.input>0 ? m.input:(i-3)%16+1))
            for e in m.performedNotes() where e.velocity>0 {
                var n=MIDINoteMessage(channel:UInt8(clamp(channel-1,0,15)),note:UInt8(e.pitch),velocity:UInt8(max(1,round(e.velocity*127))),releaseVelocity:0,duration:Float(e.duration))
                guard MusicTrackNewMIDINoteEvent(track,e.start,&n)==noErr else{throw Problem("Could not encode MIDI note")}
            }
        }
        var file:Unmanaged<CFData>?
        guard MusicSequenceFileCreateData(s,.midiType,[],960,&file)==noErr,let data=file?.takeRetainedValue() else{throw Problem("Could not export MIDI")}
        try (data as Data).write(to:url,options:.atomic)
    }
}

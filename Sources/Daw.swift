import AppKit

// Everyday sequencer tools: loop area, markers, metronome, clipboard,
// quantize, MIDI controllers and inline renaming.
struct Marker:Codable,Hashable {var beat:Double,name:String}
struct Link:Codable,Equatable {
    var channel:Int,controller:Int,knob:Knob
    var title:String {"CC \(controller) · Ch \(channel)"}
}
enum Clipping {
    case notes([Pitch])
    // Regions keep their distance in rows from the first copied row.
    case regions([(row:Int,clip:MIDIRegion,notes:[Pitch])])
}
func mix(_ a:Int,_ b:Int,_ t:Double)->Int {
    [16,8,0].reduce(0){sum,shift in
        let x=Double((a>>shift)&255),y=Double((b>>shift)&255)
        return sum|Int((x+(y-x)*t).rounded())<<shift
    }
}
extension Project {
    func freshName(_ name:String)->String {
        var base=name
        if let space=base.lastIndex(of:" "),Int(base[base.index(after:space)...]) != nil {base=String(base[..<space])}
        var i=2
        while tracks.contains(where:{$0.name=="\(base) \(i)"}) {i+=1}
        return "\(base) \(i)"
    }
}
extension Editor {
    // Everything here follows the grid of the piano roll.
    var snap:Double {noteGrid.step}

    // MARK: Loop area and markers
    // The strip along the top of the ruler edits the same loop area as a
    // Control-drag anywhere on it.
    func cycleZone(_ r:R) {
        let step=beatScale>18 ? 1.0:4
        func beat(_ pt:P)->Double {viewStart+(pt.x-timelineX)/beatScale}
        zone(r,"Drag to loop an area · Click it to turn it on or off · Right-click for markers"){pt,first in
            let b=beat(pt)
            if first {
                self.checkpoint()
                self.cycleMoved=false;self.cycleFrom=b;self.cycleBase=nil
                if let a=self.p.loopArea {
                    let edge=6/self.beatScale
                    if abs(b-a.start)<edge {self.cycleFrom=a.end}
                    else if abs(b-a.end)<edge {self.cycleFrom=a.start}
                    else if a.contains(b) {self.cycleBase=a}
                }
                return
            }
            guard let from=self.cycleFrom,self.cycleMoved || abs(pt.x-self.origin.x)>=4 else{return}
            self.cycleMoved=true
            var area:LoopArea
            if let base=self.cycleBase {
                let d=clamp(((b-from)/step).rounded()*step,-base.start,self.p.length-base.end)
                area=LoopArea(start:base.start+d,end:base.end+d)
            }else{
                let a=clamp((from/step).rounded()*step,0,self.p.length),z=clamp((b/step).rounded()*step,0,self.p.length)
                area=LoopArea(start:min(a,z),end:max(a,z))
            }
            guard area.length>=0.25 else{return}
            self.p.loopArea=area
            self.message("Loop · "+self.p.rangeLabel(area.start,area.end))
        }
    }
    func finishCycle() {
        guard cycleFrom != nil else{return}
        let inside=cycleBase != nil
        cycleFrom=nil;cycleBase=nil
        if cycleMoved {sync();joinLoop();return}
        if inside {toggleLoop();message(p.loops ? "Loop on":"Loop off")}
        else {seek(viewStart+(origin.x-timelineX)/beatScale)}
    }
    func barLabel(_ beat:Double)->String {
        let b=beat+0.0001
        return "\(Int(b/4)+1).\(Int(b)%4+1)"
    }
    func markerRect(_ m:Marker)->R {
        R(x:timelineX+(m.beat-viewStart)*beatScale,y:bottom+62,width:min(110,Double(m.name.count)*6.6+14),height:15)
    }
    func drawMarkers(_ grid:R) {
        for m in p.markers ?? [] {
            let r=markerRect(m)
            guard r.minX>=grid.minX-1,r.minX<grid.maxX-8 else{continue}
            box(R(x:r.minX,y:r.minY,width:1.5,height:max(0,dockY-21-r.minY)),violet,0,0.38)
            let tag=r.intersection(grid)
            box(tag,hot(tag) ? white:violet,3);text(m.name,r.minX+6,r.midY,10,ground,.bold,0,false,tag.width-9)
            zone(tag,"Marker · Click to go there · Drag to move · Double-click to rename"){pt,first in
                if first {
                    if self.clicks==2 {self.drag=nil;self.renameMarker(m);return}
                    self.seek(m.beat);self.markerDrag=m;self.checkpoint();return
                }
                guard let old=self.markerDrag,let i=self.p.markers?.firstIndex(of:old) else{return}
                let step=self.beatScale>18 ? 1.0:4
                let b=clamp(((self.viewStart+(pt.x-self.timelineX)/self.beatScale)/step).rounded()*step,0,self.p.length-step)
                if b==old.beat {return}
                self.p.markers?[i].beat=b;self.markerDrag=self.p.markers?[i];self.sync()
            }
        }
    }
    func addMarker(_ beat:Double) {
        let b=max(0,beat.rounded())
        guard p.markers?.contains(where:{$0.beat==b}) != true else{message("There is a marker here already");return}
        edit{$0.markers=(($0.markers ?? [])+[Marker(beat:b,name:"Section \(($0.markers?.count ?? 0)+1)")]).sorted{$0.beat<$1.beat}}
        message("Marker at \(barLabel(b)) · Double-click it to rename")
    }
    func renameMarker(_ m:Marker) {
        ask("Rename marker",m.name){name in self.edit{q in if let i=q.markers?.firstIndex(of:m) {q.markers?[i].name=name}}}
    }
    func ask(_ title:String,_ value:String,_ done:(String)->Void) {
        let a=NSAlert(),field=NSTextField(frame:R(x:0,y:0,width:240,height:25))
        a.messageText=title;field.stringValue=value;a.accessoryView=field;a.window.initialFirstResponder=field
        a.addButton(withTitle:"OK");a.addButton(withTitle:"Cancel")
        if a.runModal() == .alertFirstButtonReturn && !field.stringValue.isEmpty {done(field.stringValue)}
    }
    func jumpMarker(_ by:Int) {
        let list=(p.markers ?? []).map(\.beat).sorted()
        if let b=by>0 ? list.first(where:{$0>pos+0.01}):list.last(where:{$0<pos-0.26}) {seek(b)}
        else {seek(by>0 ? pos:0)}
    }
    func rulerMenu(_ event:NSEvent,_ pt:P)->Bool {
        guard arranging,pt.x>=timelineX,pt.y>=bottom+44,pt.y<laneStart else{return false}
        let beat=viewStart+(pt.x-timelineX)/beatScale
        if let m=p.markers?.last(where:{markerRect($0).contains(pt)}) {
            popUp([("Rename Marker…",false,{self.renameMarker(m)}),("Delete Marker",false,{self.edit{q in q.markers?.removeAll{$0==m};if q.markers?.isEmpty==true {q.markers=nil}}})],event,self,.zero)
            return true
        }
        var list:[(String,Bool,Action?)]=[("Add Marker Here",false,beat<p.length ? {self.addMarker(beat)}:nil),
                                          ("Loop Selected Regions",false,regionKeys.isEmpty ? nil:{self.cycleSelection()})]
        if let a=p.loopArea {
            list.append((a.on ? "Turn Loop Off":"Turn Loop On",false,{self.toggleLoop()}))
            list.append(("Remove Loop Area",false,{self.clearLoopArea()}))
        }
        popUp(list,event,self,.zero)
        return true
    }
    func cycleSelection() {
        guard let a=regionKeys.map(\.clip.start).min(),let b=regionKeys.map(\.clip.end).max() else{message("Select a region first");return}
        let area=LoopArea(start:a,end:min(b,p.length))
        guard area.length>=0.25 else{message("These regions start after the end of the song");return}
        edit{$0.loopArea=area}
        joinLoop()
        message("Looping "+p.rangeLabel(area.start,area.end))
    }

    // MARK: Metronome and tempo
    func toggleClick() {
        clickOn.toggle();setClick(audio.mixer,clickOn)
        if !CommandLine.arguments.contains("--screens") {UserDefaults.standard.set(clickOn,forKey:"Metronome")}
        message(clickOn ? "Metronome on":"Metronome off")
    }
    func toggleCountIn() {
        countIn.toggle()
        if !CommandLine.arguments.contains("--screens") {UserDefaults.standard.set(countIn,forKey:"CountIn")}
        message(countIn ? "One bar of count-in before recording":"Recording starts at once")
    }
    // During the count-in only the last sixteenth is kept, so an early first
    // hit lands on the downbeat.
    var recording:Bool {record && playing && leadOf(audio.mixer)<0.25}
    func tapTempo() {
        let t=now
        taps=taps.filter{t-$0<8}
        if let last=taps.last,t-last>2 {taps=[]}
        taps.append(t)
        guard taps.count>=3 else{message("Tap tempo · Keep tapping T");return}
        let bpm=(Double(taps.count-1)*60/(t-taps[0])).rounded()
        guard (40...240).contains(bpm) else{message("Tap between 40 and 240 BPM");return}
        if taps.count==3 {checkpoint()}
        p.tempo=bpm;p.manual=true;sync()
        message("Tap tempo · \(bpmText(bpm)) BPM")
    }
    func panic() {
        release();tails=[];padFlashes=[]
        keyBass(audio.mixer,0,0,0,0,0)
        transport(audio.mixer,pos,playing);invalidate()
        message("All notes off")
    }

    // MARK: Clipboard
    var chosenNotes:[Pitch] {
        guard let m=p.tracks[selected].midi,noteFocus || regionKeys.isEmpty else{return []}
        return m.notes.filter{selection.contains($0.id)}.sorted{$0.start<$1.start}
    }
    var laneOrder:[Int] {strips.compactMap{$0.parameter==nil ? $0.track:nil}}
    func grab()->Clipping? {
        let notes=chosenNotes
        if !notes.isEmpty {return .notes(notes)}
        let order=laneOrder
        let rows=regionKeys.compactMap{k in order.firstIndex(of:k.lane).map{($0,k)}}
        guard let first=rows.map(\.0).min() else{return nil}
        return .regions(rows.map{row,k in (row-first,k.clip,(p.tracks[k.lane].midi?.notes ?? []).filter{k.clip.contains($0.start)})})
    }
    func copyItems() {
        guard let items=grab() else{message("Select notes or regions first · Copy Bar is in the Edit menu");return}
        clip=items
        switch items {
        case .notes(let n):message("Copied \(n.count) note\(n.count==1 ? "":"s")")
        case .regions(let r):message("Copied \(r.count) region\(r.count==1 ? "":"s")")
        }
    }
    func cutItems() {
        guard grab() != nil else{message("Select notes or regions first");return}
        copyItems();deleteNotes()
    }
    func pasteItems() {
        guard let clip else{message("Copy notes or regions first");return}
        drop(clip,at:((playing ? positionOf(audio.mixer):pos)*noteGrid.perBeat).rounded()/noteGrid.perBeat,on:selected,advance:true)
    }
    // A repeat of the selection, straight after itself.
    func duplicateItems() {
        guard let items=grab() else{message("Select notes or regions to duplicate · Duplicate Bar is in the Edit menu");return}
        switch items {
        case .notes(let n):
            let a=n[0].start,b=n.map(\.end).max()!,step=snap
            drop(items,at:a+max(step,((b-a)/step-0.001).rounded(.up)*step),on:selected,advance:false)
        case .regions(let r):
            let order=laneOrder
            guard let row=regionKeys.compactMap({order.firstIndex(of:$0.lane)}).min() else{return}
            drop(items,at:r.map(\.clip.end).max()!,on:order[row],advance:false)
        }
    }
    func drop(_ items:Clipping,at beat:Double,on lane:Int,advance:Bool) {
        var end=beat
        switch items {
        case .notes(let list):
            guard let first=list.first?.start,p.tracks[lane].midi != nil else{return}
            let fresh=list.map{n -> Pitch in var c=n;c.id=UUID();c.start=beat+n.start-first;return c}
            end=fresh.map(\.end).max()!
            guard end<=editLimit else{message("There is no room at the end of the song");return}
            edit{q in
                if !q.score {q.bars=max(q.bars,min(512,Int(ceil((end-0.0001)/4))))}
                q.tracks[lane].midi?.notes+=fresh
            }
            if !docked {openDock(lane)}
            noteFocus=true;regionKeys=[];selection=Set(fresh.map(\.id))
            message("Pasted \(fresh.count) note\(fresh.count==1 ? "":"s") at \(barLabel(beat))")
        case .regions(let list):
            let order=laneOrder
            guard let row=order.firstIndex(of:lane),let first=list.map(\.clip.start).min() else{return}
            guard list.allSatisfy({order.indices.contains(row+$0.row)}) else{message("There are not enough tracks below this one");return}
            // Slide right past anything in the way. Music is never overwritten.
            var shift=beat-first,moved=true
            while moved {
                moved=false
                for item in list {
                    let a=item.clip.start+shift,b=item.clip.end+shift
                    if let hit=regionRows[order[row+item.row]].first(where:{$0.start<b-0.0001 && $0.end>a+0.0001}) {shift+=hit.end-a;moved=true}
                }
            }
            end=list.map(\.clip.end).max()!+shift
            guard end<=editLimit else{message("There is no room at the end of the song");return}
            let rows=regionRows
            var keys=Set<RegionKey>()
            edit{q in
                if !q.score {q.bars=max(q.bars,min(512,Int(ceil((end-0.0001)/4))))}
                var next=[Int:[MIDIRegion]]()
                for item in list {
                    let r=order[row+item.row]
                    var c=item.clip;c.start+=shift
                    next[r,default:rows[r]].append(c);keys.insert(RegionKey(r,c))
                    q.tracks[r].midi?.notes+=item.notes.map{n in var e=n;e.id=UUID();e.start+=shift;return e}
                }
                for (r,list) in next {q.tracks[r].midi?.regions=list.sorted{$0.start<$1.start}}
            }
            noteFocus=false;selection=[];regionKeys=keys
            message("Placed \(list.count) region\(list.count==1 ? "":"s") at \(barLabel(first+shift))")
        }
        // The playhead moves on, so paste can be repeated.
        if advance && !playing {seek(min(end,p.length-0.0001))}
        redraw()
    }
    // Move the attacks of the selected notes, or the whole track, to the grid.
    func quantize() {
        let r=selected,step=snap
        guard let m=p.tracks[r].midi,!m.notes.isEmpty else{message("There are no notes on this track");return}
        var ids=Set(chosenNotes.map(\.id))
        if ids.isEmpty {
            let clips=regionKeys.filter{$0.lane==r}.map(\.clip)
            ids=Set(m.notes.filter{n in clips.isEmpty || clips.contains{$0.contains(n.start)}}.map(\.id))
        }
        let last=max(0,p.length-0.03125)
        edit{q in
            for i in m.notes.indices where ids.contains(m.notes[i].id) {
                q.tracks[r].midi?.notes[i].start=min((m.notes[i].start/step).rounded()*step,last)
                q.tracks[r].midi?.notes[i].settle()
            }
        }
        message("Quantized \(ids.count) note\(ids.count==1 ? "":"s") to \(noteGrid.title)")
    }
    // Arrows move selected notes. Without notes they move the playhead and
    // walk through the tracks.
    func arrow(_ code:UInt16,_ mods:NSEvent.ModifierFlags)->Bool {
        let notes=chosenNotes,vertical=code==125 || code==126
        let up=code==126 || code==124
        if notes.isEmpty || !docked {
            if vertical {
                let order=laneOrder
                if let i=order.firstIndex(of:selected),order.indices.contains(i+(up ? -1:1)) {selectLane(order[i+(up ? -1:1)])}
            }else{seek(pos+(up ? 1:-1)*(mods.contains(.shift) ? 4:snap))}
            return true
        }
        let r=selected
        var steps=0,shift=0.0
        if vertical {
            steps=(up ? 1:-1)*(mods.contains(.shift) ? 12:1)
            if notes.contains(where:{!(0...127).contains($0.pitch+steps)}) {return true}
        }else{
            shift=(up ? 1:-1)*(mods.contains(.shift) ? 4:snap)
            shift=max(shift,-notes[0].start)
            if notes.contains(where:{$0.end+shift>editLimit}) {return true}
        }
        let ids=Set(notes.map(\.id)),end=notes.map(\.end).max()!+shift
        edit{q in
            if !q.score {q.bars=max(q.bars,min(512,Int(ceil((end-0.0001)/4))))}
            for i in q.tracks[r].midi!.notes.indices where ids.contains(q.tracks[r].midi!.notes[i].id) {
                q.tracks[r].midi!.notes[i].pitch+=steps;q.tracks[r].midi!.notes[i].start+=shift
                q.tracks[r].midi!.notes[i].settle()
            }
        }
        if vertical,let n=p.tracks[r].midi?.notes.first(where:{$0.id==notes[0].id}) {listen(n);message("Transposed to "+pitchName(n.pitch))}
        return true
    }

    // MARK: MIDI controllers
    func learn(_ k:Knob?) {
        learning=k
        message(k==nil ? "MIDI Learn cancelled":"MIDI Learn · Move a knob or fader on your controller")
        for panel in plugins.values {panel.view.needsDisplay=true}
        mixerPanel?.board.needsDisplay=true
    }
    func controller(_ channel:Int,_ number:Int,_ value:Double) {
        if let k=learning {
            learning=nil
            let link=Link(channel:channel,controller:number,knob:k)
            edit{q in q.links=(q.links ?? []).filter{$0.knob != k}+[link]}
            message("Linked "+link.title)
        }
        for l in p.links ?? [] where l.channel==channel && l.controller==number {turned[l.knob]=value}
    }
    // Controllers can send hundreds of messages a second. Apply the latest once
    // a frame, with one undo step for each gesture.
    func applyControllers() {
        guard !turned.isEmpty else{return}
        if now-lastTurn>1 {checkpoint()}
        lastTurn=now
        for (k,v) in turned {
            let r=range(k)
            setAmount(k,r.lowerBound+(r.upperBound-r.lowerBound)*v)
        }
        turned=[:];syncKnob()
    }

    // MARK: Meters
    func tickMeters() {
        var peak:[Float]=[0,0]
        mixLevels(audio.mixer,&peak)
        audioLevels=peak.map(Double.init)
        let visible = !perform && !tracksOnly
        let list=visible ? meterSpots.map{(rect:$0.rect,level:level($0.track))}:[]
        levels.update(layer,list){self.convertToLayer($0)}
        tickPanels()
    }

    // MARK: Renaming in place
    func renameInline(_ r:Int,_ rect:R?=nil) {
        guard p.tracks.indices.contains(r),let id=p.tracks[r].midi?.id else{return}
        finishRename()
        var area=rect
        if area==nil,arranging,let i=strips.firstIndex(where:{$0.track==r && $0.parameter==nil}) {
            ensureRow(r)
            let y=laneStart+(Double(i-trackTop)-trackFraction)*arrangementRow
            let left=nestX(nesting)+43
            area=R(x:left,y:y+(arrangementRow-26)/2,width:max(60,side-left-94),height:22)
        }
        guard let area else{settings();return}
        let field=NSTextField(frame:area)
        field.stringValue=p.tracks[r].name;field.font = .systemFont(ofSize:12,weight:.semibold)
        field.isBordered=false;field.focusRingType = .none
        field.backgroundColor=ink(ground);field.textColor=ink(white);field.drawsBackground=true
        field.delegate=self
        addSubview(field);field.wantsLayer=true;field.layer?.zPosition=50
        nameField=field;naming=id
        window?.makeFirstResponder(field)
        redraw()
    }
    func finishRename(_ keep:Bool=true) {
        guard let field=nameField,let id=naming else{return}
        nameField=nil;naming=nil
        let name=field.stringValue.trimmingCharacters(in:.whitespaces)
        field.delegate=nil;field.removeFromSuperview()
        if keep,!name.isEmpty,let r=lane(id),p.tracks[r].name != name {edit{$0.tracks[r].name=name}}
        window?.makeFirstResponder(self);redraw()
    }

    // MARK: Velocity lane
    var velocityHeight:Double {velocityLane && dockHeight>=280 ? 50:0}
    func drawVelocities(_ grid:R) {
        let h=velocityHeight
        guard h>0,let m=p.tracks[selected].midi else{return}
        let r=selected,c=accentColor,lane=R(x:grid.minX,y:grid.maxY+4,width:grid.width,height:h-6)
        box(lane,ground,3)
        box(R(x:12,y:lane.minY,width:grid.minX-18,height:lane.height),0x1c1e25,3)
        text("Velocity",22,lane.midY,11,soft,.semibold)
        box(R(x:lane.minX,y:lane.midY,width:lane.width,height:1),white,0,0.07)
        let ctx=NSGraphicsContext.current!.cgContext
        ctx.saveGState();ctx.clip(to:lane)
        for n in m.notes where n.start<rollStart+rollVisible && n.start>=rollStart-0.1 {
            let x=grid.minX+(n.start-rollStart)*rollScale,y=lane.maxY-3-(lane.height-8)*n.velocity
            let on=selection.contains(n.id),tint=on ? white:velocityColors ? velocityColor(n.velocity):c
            box(R(x:x,y:y,width:2,height:lane.maxY-y),tint,0,0.8)
            box(R(x:x-2,y:y-2.5,width:6,height:6),tint,3)
        }
        ctx.restoreGState()
        zone(lane,"Drag across notes to draw velocity · Selected notes move together"){pt,first in
            guard self.selected==r else{return}
            let beat=self.rollStart+(pt.x-grid.minX)/self.rollScale
            let v=clamp((lane.maxY-3-pt.y)/(lane.height-8),0.01,1)
            guard var notes=self.p.tracks[r].midi?.notes else{return}
            if first {
                self.checkpoint();self.velocityFrom=beat;self.velocityBase=[:]
                let near=7/self.rollScale
                if let hit=notes.filter({abs($0.start-beat)<near}).min(by:{abs($0.start-beat)<abs($1.start-beat)}),self.selection.contains(hit.id),self.selection.count>1 {
                    for n in notes where self.selection.contains(n.id) {self.velocityBase[n.id]=n.velocity-hit.velocity}
                }
            }
            if !self.velocityBase.isEmpty {
                for i in notes.indices {if let d=self.velocityBase[notes[i].id] {notes[i].velocity=clamp(v+d,0.01,1)}}
            }else{
                let pad=5/self.rollScale,a=min(self.velocityFrom,beat)-pad,b=max(self.velocityFrom,beat)+pad
                let some=notes.contains{$0.start>=a && $0.start<=b && self.selection.contains($0.id)}
                for i in notes.indices where notes[i].start>=a && notes[i].start<=b && (!some || self.selection.contains(notes[i].id)) {notes[i].velocity=v}
            }
            self.velocityFrom=beat
            if self.p.tracks[r].midi?.notes != notes {
                self.p.tracks[r].midi?.notes=notes;self.sync()
                self.message("Velocity \(Int((v*127).rounded()))")
            }
        }
    }
}
extension Editor:NSTextFieldDelegate {
    func controlTextDidEndEditing(_ note:Notification) {finishRename()}
    func control(_ control:NSControl,textView:NSTextView,doCommandBy selector:Selector)->Bool {
        if selector==#selector(NSResponder.cancelOperation(_:)) {finishRename(false);return true}
        return false
    }
}

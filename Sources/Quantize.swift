import AppKit

// Region quantize, as in Logic: a setting that can be changed or switched off
// at any time. A quantized note stands on its new beat and remembers how far
// the player was from it, so every reader, move and copy works on plain notes.
struct Quantize:Codable,Hashable {
    var division=16,triplet=false
    // How far notes travel to the line, and where the off-beat falls in a pair.
    var strength=1.0,swing=0.5
    static let swings=0.5...0.75
    init(_ grid:NoteGrid=NoteGrid()){division=grid.division;triplet=grid.triplet}
    var grid:NoteGrid {NoteGrid(division:division,triplet:triplet)}
    var swings:Bool {!triplet && swing>0.5}
    var title:String {
        grid.title+(swings ? " · "+String(Int((swing*100).rounded()))+"%":"")
    }
    var valid:Bool {NoteGrid.divisions.contains(division) && (0...1).contains(strength) && Self.swings.contains(swing)}
    func line(_ t:Double)->Double {
        guard swings else{return (t*grid.perBeat).rounded()/grid.perBeat}
        let pair=2*grid.step,base=floor(t/pair)*pair
        return [base,base+pair*swing,base+pair].min{abs($0-t)<abs($1-t)}!
    }
    func place(_ t:Double)->Double {t+(line(t)-t)*strength}
}
extension Pitch {
    // Where it was played, before any quantize.
    var played:Double {start+(feel ?? 0)}
    mutating func moveAttack(_ t:Double){
        let origin=played
        start=t;settle()
        feel=abs(origin-start)<1e-9 ? nil:origin-start
    }
    // A note belongs to the region of its attack, so it never leaves it. One
    // that would land outside, such as an early downbeat, stays as played.
    mutating func quantize(_ q:Quantize?,in c:MIDIRegion){
        let range=c.start..<c.sourceEnd,origin=played
        guard range.contains(origin) else{return}
        let next=q?.place(origin) ?? origin
        moveAttack(range.contains(next) ? next:origin)
    }
}
extension Part {
    // Without `starts` this covers the whole track and what is recorded next.
    mutating func setQuantize(_ q:Quantize?,_ starts:Set<Double>?,_ limit:Double){
        var rows=phrases(limit)
        for i in rows.indices where starts?.contains(rows[i].start) ?? true {
            rows[i].quantize=q
            for j in notes.indices where rows[i].contains(notes[j].start) {notes[j].quantize(q,in:rows[i])}
        }
        regions=rows
        if starts==nil {quantize=q}
    }
}

extension Editor {
    enum QuantizeTarget:Equatable {case regions(Set<RegionKey>),track(Int)}
    // Selected regions, else the regions of the selected notes, else the track.
    var quantizeTarget:QuantizeTarget {
        if !regionKeys.isEmpty {return .regions(regionKeys)}
        let keys=chosenNotes.compactMap{n in regionAt(selected,n.start).map{RegionKey(selected,$0)}}
        return keys.isEmpty ? .track(selected):.regions(Set(keys))
    }
    var quantizeSettings:[Quantize?] {
        switch quantizeTarget {
        case .regions(let keys):return Array(Set(keys.map(\.clip.quantize)))
        case .track(let r):return Array(Set(regionRows[r].map(\.quantize)+[p.tracks[r].midi?.quantize]))
        }
    }
    var quantizeName:String {
        switch quantizeTarget {
        case .regions(let keys):
            guard keys.count==1,let k=keys.first else{return "\(keys.count) regions"}
            return p.tracks[k.lane].name+" · "+p.rangeLabel(k.clip.start,k.clip.end)
        case .track(let r):return p.tracks[r].name+" · All regions and new recordings"
        }
    }
    var quantizeLabel:String {
        let all=quantizeSettings
        return all.count>1 ? "Mixed":all[0]?.title ?? "Off"
    }
    // The caller keeps the undo step, so a slider drag is one edit.
    func setQuantize(_ q:Quantize?){
        let limit=p.length
        switch quantizeTarget {
        case .regions(let keys):
            for (r,list) in Dictionary(grouping:keys,by:\.lane) {p.tracks[r].midi?.setQuantize(q,Set(list.map(\.clip.start)),limit)}
        case .track(let r):p.tracks[r].midi?.setQuantize(q,nil,limit)
        }
        sync()
        message(q.map{"Quantize "+$0.title+($0.strength<1 ? " · Strength \(Int(($0.strength*100).rounded()))%":"")} ?? "Quantize off · Notes are back where they were played")
    }
    // Command-U: selected notes move once. Regions switch between the grid and off.
    func quantize(){
        let r=selected,ids=Set(chosenNotes.map(\.id))
        guard ids.isEmpty else{
            let last=max(0,p.length-0.03125),step=snap
            edit{q in
                for i in q.tracks[r].midi!.notes.indices where ids.contains(q.tracks[r].midi!.notes[i].id) {
                    let t=q.tracks[r].midi!.notes[i].start
                    q.tracks[r].midi!.notes[i].moveAttack(min((t/step).rounded()*step,last))
                }
            }
            message("Quantized \(ids.count) note\(ids.count==1 ? "":"s") to \(noteGrid.title)");return
        }
        let wanted=Quantize(noteGrid)
        checkpoint();setQuantize(quantizeSettings==[wanted] ? nil:wanted)
    }

    // MARK: Recording
    // A take is quantized once the playhead is well past it. Any earlier and a
    // note moved ahead of the playhead would sound twice.
    func settleTakes(_ all:Bool=false){
        guard !pendingTakes.isEmpty else{return}
        let t=playing ? positionOf(audio.mixer):pos,down=Set(held.map{$0.event.id})
        var q=p,ready=Set<UUID>(),changed=false
        for r in q.tracks.indices {
            guard let part=q.tracks[r].midi else{continue}
            var rows:[MIDIRegion]?
            for i in part.notes.indices {
                let n=part.notes[i]
                guard pendingTakes.contains(n.id),!down.contains(n.id),all || t<n.start || t>n.start+1.5 else{continue}
                ready.insert(n.id)
                rows=rows ?? part.phrases(p.length)
                guard n.feel==nil,let c=rows!.first(where:{$0.contains(n.start)}),let setting=c.quantize else{continue}
                // A region made by recording still grows, so an early downbeat
                // may land in the next bar. Regions with set ends keep it.
                var room=c
                if part.regions?.contains(c) != true {room.length=max(c.length,p.length-c.start);room.cycle=room.length}
                q.tracks[r].midi!.notes[i].quantize(setting,in:room)
                changed=changed || q.tracks[r].midi!.notes[i] != n
            }
        }
        if all {pendingTakes=pendingTakes.intersection(down)}else{pendingTakes.subtract(ready)}
        if changed {p=q;sync()}
    }

    // MARK: Settings
    func quantizeControl(_ x:Double,_ w:Double){
        let r=R(x:x,y:dockY+9,width:w,height:24),label=quantizeLabel
        quantizeRect=r
        pill(r,(w>90 ? "Quantize  "+label:"Q  "+label.components(separatedBy:" ")[0])+"  ⌄","Quantize the selected regions, or the whole track · Original timing is kept · ⌘U",label != "Off",tones[2]){self.showQuantize()}
    }
    func showQuantize(_ at:R?=nil){
        guard p.tracks[selected].midi != nil else{return}
        let pop=NSPopover()
        pop.behavior = .transient;pop.appearance=NSAppearance(named:.darkAqua)
        pop.contentViewController=QuantizePanel(self)
        pop.show(relativeTo:at ?? (docked ? quantizeRect:R(x:timelineX+timelineWidth/2,y:laneStart,width:1,height:1)),of:self,preferredEdge:.minY)
    }
}

final class QuantizePanel:NSViewController {
    // Keys that no control uses still play and stop the song.
    private final class Pad:NSView {
        weak var editor:Editor?
        override var isFlipped:Bool {true}
        override var acceptsFirstResponder:Bool {true}
        override func keyDown(with e:NSEvent){if e.keyCode==53 {window?.close()}else{editor?.keyDown(with:e)}}
        override func keyUp(with e:NSEvent){editor?.keyUp(with:e)}
    }
    unowned let editor:Editor
    let grid=NSPopUpButton(),strength=NSSlider(),swing=NSSlider()
    private let strengthText=NSTextField(labelWithString:""),swingText=NSTextField(labelWithString:"")
    private var sliding=false,setting=Quantize()
    init(_ e:Editor){editor=e;super.init(nibName:nil,bundle:nil)}
    required init?(coder:NSCoder){fatalError()}
    override func loadView(){
        let pad=Pad(frame:R(x:0,y:0,width:304,height:164));pad.editor=editor;view=pad
        func label(_ s:String,_ y:Double,_ color:NSColor = .labelColor){
            let t=NSTextField(labelWithString:s);t.font = .systemFont(ofSize:12);t.textColor=color
            t.lineBreakMode = .byTruncatingTail
            t.frame=R(x:16,y:y,width:color == .labelColor ? 70:272,height:18);pad.addSubview(t)
        }
        label(editor.quantizeName,12,.secondaryLabelColor)
        label("Grid",44);label("Strength",82);label("Swing",116)
        let titles=["Off"]+NoteGrid.choices.map{$0.title+($0.triplet ? "  Triplet":"")}
        for (i,title) in titles.enumerated() {
            if i==1+NoteGrid.divisions.count {grid.menu?.addItem(.separator())}
            grid.menu?.addItem(withTitle:title,action:nil,keyEquivalent:"").tag=i-1
        }
        grid.frame=R(x:86,y:40,width:202,height:26);grid.target=self;grid.action=#selector(pick)
        grid.setAccessibilityLabel("Quantize grid");pad.addSubview(grid)
        for (slider,value,y,range,name) in [(strength,strengthText,80.0,0.0...1,"Quantize strength"),(swing,swingText,114.0,Quantize.swings,"Quantize swing")] {
            slider.minValue=range.lowerBound;slider.maxValue=range.upperBound;slider.isContinuous=true
            slider.frame=R(x:86,y:y,width:156,height:22);slider.target=self;slider.action=#selector(slide)
            slider.setAccessibilityLabel(name);pad.addSubview(slider)
            value.font = .monospacedDigitSystemFont(ofSize:12,weight:.medium);value.alignment = .right
            value.frame=R(x:246,y:y+2,width:42,height:18);pad.addSubview(value)
        }
        let tip=NSTextField(labelWithString:"Played timing is kept. Choose Off to get it back.")
        tip.font = .systemFont(ofSize:10.5);tip.textColor = .tertiaryLabelColor;tip.frame=R(x:16,y:142,width:280,height:15);pad.addSubview(tip)
        show(editor.quantizeSettings.compactMap{$0}.first)
        if editor.quantizeSettings.count>1 {grid.select(nil)}
    }
    override func viewDidAppear(){super.viewDidAppear();view.window?.makeFirstResponder(view)}
    private func show(_ q:Quantize?){
        if let q {setting=q}
        grid.selectItem(withTag:q.flatMap{q in NoteGrid.choices.firstIndex(of:q.grid)} ?? -1)
        strength.isEnabled=q != nil;swing.isEnabled=q != nil && !setting.triplet
        strength.doubleValue=setting.strength;swing.doubleValue=setting.swing
        strengthText.stringValue="\(Int((setting.strength*100).rounded()))%"
        swingText.stringValue=setting.triplet ? "–":"\(Int((setting.swing*100).rounded()))%"
    }
    @objc func pick(){
        editor.checkpoint()
        guard NoteGrid.choices.indices.contains(grid.selectedTag()) else{editor.setQuantize(nil);show(nil);return}
        let next=NoteGrid.choices[grid.selectedTag()]
        setting.division=next.division;setting.triplet=next.triplet
        editor.setQuantize(setting);show(setting)
    }
    @objc func slide(){
        if !sliding {editor.checkpoint();sliding=true}
        setting.strength=(strength.doubleValue*100).rounded()/100
        setting.swing=(swing.doubleValue*100).rounded()/100
        editor.setQuantize(setting);show(setting)
        // A drag ends with the mouse button. Keys and clicks are one step each.
        if ![.leftMouseDown,.leftMouseDragged].contains(NSApp.currentEvent?.type) {sliding=false}
    }
}

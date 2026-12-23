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
    func quantizeEntries(_ entry:(String,@escaping Action)->Void,_ at:P){
        let on=quantizeSettings != [nil]
        if quantizeSettings != [Quantize(noteGrid)] {entry("Quantize to \(noteGrid.title)"){self.checkpoint();self.setQuantize(Quantize(self.noteGrid))}}
        if on {entry("Turn Quantize Off"){self.checkpoint();self.setQuantize(nil)}}
        entry("Quantize Settings…"){self.showQuantize(R(x:at.x,y:at.y,width:1,height:1))}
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

// `--screens --quantize-ui`: settings on regions, tracks and new recordings.
func quantizeUI(_ e:Editor,_ capture:(String)throws->Void)throws {
    func check(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Quantize: "+what)};print("ok  "+what)}
    func same(_ a:[Double],_ b:[Double])->Bool {a.count==b.count && zip(a,b).allSatisfy{abs($0-$1)<1e-9}}
    // Lines, swing and strength.
    var q=Quantize();q.division=8
    try check(q.line(1.2)==1 && q.line(1.3)==1.5,"straight eighths")
    q.swing=0.66;try check(abs(q.line(1.55)-1.66)<1e-9 && q.line(1.1)==1 && q.line(1.9)==2,"swing moves only the off-beat")
    q.swing=0.5;q.strength=0.5;try check(abs(q.place(1.2)-1.1)<1e-9,"half strength goes half way")
    q=Quantize();q.triplet=true;q.division=8;try check(abs(q.line(0.3)-1.0/3)<1e-9,"triplets")

    let played=[0.06,1.19,2.31,3.93,4.08,5.52,6.7]
    func project()->Project {
        var p=Project.beat();p.bars=4;p.tempo=240
        p.tracks.append(Track(name:"Keys",color:3,instrument:2,midi:Part(notes:played.map{Pitch(pitch:60,start:$0,duration:0.2,velocity:0.8)})))
        return p.forEditing()
    }
    func starts(_ r:Int=3)->[Double] {e.p.tracks[r].midi!.notes.map(\.start)}
    e.saved=e.p;e.replace(project());e.openDock(3)
    let first=e.regionRows[3][0]
    try check(e.regionRows[3].count==1 && first.length==8,"one region of two bars")
    e.splitRegion(3,first,4)
    let split=e.p,left=e.regionRows[3][0]
    e.selectRegion(3,left);e.quantize()
    try check(same(starts(),[0,1.25,2.25,3.93,4.08,5.52,6.7]),"⌘U sets the selected region only and an early downbeat stays, got \(starts())")
    try check(e.regionRows[3].map(\.quantize)==[Quantize(),nil] && e.quantizeLabel=="1/16","the region shows its setting")
    try capture("Quantize")
    e.quantize();try check(same(starts(),played) && e.p.tracks[3].midi!.notes.allSatisfy{$0.feel==nil},"⌘U again restores what was played")
    e.restore();e.restore();try check(e.p==split,"each change is one undo step")

    // The panel, with one undo step for a whole slider drag.
    e.selectRegion(3,e.regionRows[3][1])
    let panel=QuantizePanel(e);_=panel.view
    try check(panel.grid.selectedItem?.title=="Off" && !panel.strength.isEnabled,"the panel opens at Off")
    panel.grid.selectItem(withTag:1);panel.pick()
    try check(same(Array(starts().suffix(3)),[4,5.5,6.5]) && panel.strength.isEnabled,"choosing 1/8, got \(starts())")
    panel.strength.doubleValue=0.5;panel.slide()
    try check(same(Array(starts().suffix(3)),[4.04,5.51,6.6]),"strength works from the played timing")
    panel.strength.doubleValue=1;panel.swing.doubleValue=0.7;panel.slide()
    try check(same(Array(starts().suffix(3)),[4,5.7,6.7]) && e.quantizeLabel=="1/8 · 70%","swing")
    let frame=NSWindow(contentViewController:panel);frame.isReleasedWhenClosed=false;frame.appearance=NSAppearance(named:.darkAqua)
    let image=panel.view.bitmapImageRepForCachingDisplay(in:panel.view.bounds)!,area=panel.view.bounds
    panel.view.cacheDisplay(in:area,to:image)
    let shot=bitmap(608);shot.setFillColor(rgb(panelFill));shot.fill(R(x:0,y:0,width:608,height:608))
    shot.draw(image.cgImage!,in:R(x:0,y:0,width:608,height:608*area.height/area.width));try png(shot.makeImage()!,"build/QuantizePanel.png")

    // Everything that moves a region carries both the setting and the timing.
    let clip=e.regionRows[3][1];e.selectRegion(3,clip);e.copyItems();e.seek(8);e.pasteItems()
    let copy=e.regionRows[3].last!
    try check(copy.start==8 && copy.quantize==clip.quantize,"a copy keeps its setting")
    e.quantize();e.quantize()
    try check(same(Array(starts().suffix(3)),[8.08,9.52,10.7]),"and its own played timing, got \(starts())")
    let file=try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(e.p));try file.validate()
    try check(file==e.p,"it saves and opens")
    var bad=e.p;bad.tracks[3].midi!.regions![0].quantize=Quantize();bad.tracks[3].midi!.regions![0].quantize!.division=7
    try check((try? bad.validate())==nil,"a damaged setting is refused")
    let old=try JSONDecoder().decode(Pitch.self,from:Data("{\"id\":\"\(UUID().uuidString)\",\"pitch\":60,\"start\":1,\"duration\":1,\"velocity\":1}".utf8))
    try check(old.feel==nil,"older projects open")

    // Selected notes move alone and still remember.
    e.saved=e.p;e.replace(project());e.openDock(3);e.noteFocus=true
    e.selection=[e.p.tracks[3].midi!.notes[1].id];e.quantize()
    try check(same(starts(),[0.06,1.25,2.31,3.93,4.08,5.52,6.7]) && e.p.tracks[3].midi!.notes[1].played==1.19,"⌘U on a note moves that note")

    // Nothing selected: the track, and the next recording.
    var p=project();p.tracks[3].midi!.notes=[];e.saved=e.p;e.replace(p);e.openDock(3);e.quantize()
    try check(e.p.tracks[3].midi!.quantize==Quantize(),"with nothing selected the setting is for new recordings")
    e.seek(0.4);e.arm()
    func wait(_ beat:Double)throws {
        let limit=Date(timeIntervalSinceNow:6)
        while e.pos<beat {if Date()>limit {throw Problem("Quantize: transport stalled")};RunLoop.main.run(until:Date(timeIntervalSinceNow:0.003));e.tick()}
    }
    try wait(1.08);let before=positionOf(e.audio.mixer);e.press(3,60,0.8,"a");let after=positionOf(e.audio.mixer)
    try wait(after+0.2);e.release("a")
    let raw=starts()[0]
    try check(raw>=before && raw<=after && e.p.tracks[3].midi!.notes[0].feel==nil,"a note stays as played under the playhead")
    try wait(raw+1.7)
    try check((starts()[0]*4).rounded()==starts()[0]*4 && abs(e.p.tracks[3].midi!.notes[0].played-raw)<1e-9,"and is quantized once it has passed")
    e.press(3,62,0.8,"b");try wait(e.pos+0.1);e.release("b");e.stop()
    try check(starts().count==2 && starts().allSatisfy{($0*4).rounded()==$0*4},"stopping quantizes the rest")
    e.restore();try check(starts().count==1 && (starts()[0]*4).rounded()==starts()[0]*4,"undo removes the last note and leaves the others in time")
    p=project();p.tracks[3].midi!.notes=[];e.saved=e.p;e.replace(p);e.openDock(3);e.quantize()
    let early=Pitch(pitch:60,start:3.93,duration:0.04,velocity:1),late=Pitch(pitch:60,start:15.95,duration:0.04,velocity:1)
    e.p.tracks[3].midi!.notes=[early,late];e.sync();e.pendingTakes=[early.id,late.id];e.settleTakes(true)
    try check(same(starts(),[4,15.95]) && e.regionRows[3].allSatisfy{$0.quantize==Quantize()},"an early downbeat reaches the next bar but not past the song, got \(starts())")
    e.saved=e.p
    print("Quantize passed")
}

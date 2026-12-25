import AppKit

// What the studio's menus say. A menu is built when it opens, so no row is ever
// out of date, and anything long sits one level down.
private let toneNames=["Blue","Orange","Mint","Pink","Violet","Gold","White"]
extension Editor {
    // MARK: Tracks
    // The same rows wherever a track or an effect appears: its name in Tracks,
    // the inspector, a slot of the rack and the mixer.
    func laneItems(_ r:Int)->[MenuItem] {
        let t=p.tracks[r],bends=t.instrument==riftID || t.instrument==masqueID
        // Several chosen tracks are copied, colored and deleted together.
        let rows=rows(at:r)
        let preset=MenuItem("Preset",t.factory.first{$0.state==t.device}?.name,art:.symbol("slider.horizontal.3"),children:presetItems(r))
        var list=t.isFX ? [
            preset,MenuItem("Replace With",art:.symbol("arrow.triangle.2.circlepath"),children:effectItems(t.fx){self.swapEffect(r,$0,$1)})]:[
            MenuItem("Instrument",t.instrumentName,art:.instrument(t.instrument),children:instrumentItems(t.instrument){self.load($0,on:r)}),
            bends ? MenuItem("Add Effect","Not on \(t.instrumentName)",art:.symbol("plus.circle"),enabled:false){}:
                MenuItem("Add Effect",art:.symbol("plus.circle"),children:effectItems{self.addEffect($0,on:r,preset:$1)}),preset]
        list+=[MenuItem("Automation",art:.symbol("chart.xyaxis.line"),children:automationItems(r)),.line,
               MenuItem("Open \(t.instrumentName) Window",art:.symbol("macwindow"),shortcut:"⇧⌘E"){self.openPlugin(r)},
               MenuItem("Open in Piano Roll",art:.symbol("pianokeys")){self.openDock(r)}]
        if t.isFX {list.append(MenuItem(t.mute ? "Turn On":"Bypass",art:.symbol("power")){self.edit{$0.tracks[r].mute.toggle()}})}
        var more=[MenuItem("MIDI Input…"){self.selectLane(r);self.settings()},
                  MenuItem("Reset Controls"){self.edit{$0.tracks[r].resetControls()}},.line]+stretchItems(rows)
        if !t.isFX {
            more+=[.line,MenuItem("Group Selected Tracks",shortcut:"⌘G"){if !self.marked.contains(r) {self.selectLane(r)};self.newStack()}]
            if p.parent(.lane(r)) != nil {more.append(MenuItem("Move Out of Stack"){self.moveOut(rows)})}
        }
        list+=[.line,MenuItem("Rename…",art:.symbol("pencil")){self.selectLane(r);self.renameInline(r)},
               MenuItem("Color",toneNames[t.color%toneNames.count],art:.color(t.color),children:toneNames.enumerated().map{j,name in
                   MenuItem(name,art:.color(j),on:t.color==j){self.edit{q in for case .lane(let i) in rows {q.tracks[i].color=j}}}
               }),
               MenuItem("More",art:.symbol("ellipsis.circle"),children:more),.line,duplicateMenu(r),
               MenuItem("Delete "+menuTitle(rows,t.isFX ? "Effect":"Track"),art:.symbol("trash"),shortcut:isPicked(.lane(r)) ? "⌫":nil){self.deleteRows(rows)}]
        return list
    }
    // Changes one track, whatever the library is set to.
    func load(_ i:Int,on r:Int) {
        selectLane(r)
        let was=all;all=false;choose(i);all=was
    }
    func moveOut(_ rows:[Node]) {
        edit{q in for n in rows {let outer=q.parent(n).flatMap{q.group($0)?.parent};q.place(n,in:outer)}}
    }
    func trackMenu(_ r:Int,_ event:NSEvent?,_ view:NSView,_ at:P) {aim(.lane(r));showMenu(laneItems(r),event,view,at)}
    func slotMenu(_ r:Int,_ event:NSEvent,_ view:NSView) {trackMenu(r,event,view,.zero)}

    // The presets that come with a device, then the saved ones.
    func presetItems(_ r:Int)->[MenuItem] {
        let t=p.tracks[r],mine=PresetStore.all[t.instrumentName] ?? []
        func row(_ d:DevicePreset)->MenuItem {
            MenuItem(d.name,on:d.state==t.device){self.edit{q in
                q.tracks[r].device=d.state
                if q.tracks[r].extra != nil {q.version=max(q.version,5)}
            }}
        }
        return t.factory.map(row)+(mine.isEmpty ? []:[.line,MenuItem("Saved")]+mine.map(row))
    }
    func automationItems(_ r:Int)->[MenuItem] {
        let t=p.tracks[r],used=parameters.filter{!t.points($0).isEmpty}
        var list=parameters.map{key in MenuItem("Show \(t.parameterTitle(key))",on:used.contains(key)){self.showAutomation(r,key)}}+[.line]
        list+=used.map{key in MenuItem("Clear \(t.parameterTitle(key))"){self.edit{$0.tracks[r].clearPoints(key)}}}
        return list
    }
    func knobMenu(_ k:Knob,_ event:NSEvent,_ view:NSView) {
        var list=[MenuItem("Reset to \(Int((standard(k)*100).rounded()))%",art:.symbol("arrow.counterclockwise")){self.checkpoint();self.setAmount(k,self.standard(k));self.sync()},
                  MenuItem("Type a Value…",art:.symbol("number")){self.typeAmount(k)},.line]
        if case .track(let id,let j)=k,let r=lane(id) {
            list.append(MenuItem("Show \(p.tracks[r].knobTitle(j,r)) Automation",art:.symbol("chart.xyaxis.line")){self.showAutomation(r,parameters[j])})
            if !p.tracks[r].points(parameters[j]).isEmpty {
                list.append(MenuItem("Clear Automation",art:.symbol("eraser")){self.edit{$0.tracks[r].clearPoints(parameters[j])}})
            }
        }
        list+=[.line,MenuItem(learning==k ? "Stop MIDI Learn":"MIDI Learn",art:.symbol("dial.medium"),on:learning==k){self.learn(self.learning==k ? nil:k)}]
        for l in (p.links ?? []).filter({$0.knob==k}) {
            list.append(MenuItem("Forget "+l.title,art:.symbol("xmark")){self.edit{$0.links?.removeAll{$0==l}}})
        }
        showMenu(list,event,view)
    }

    // MARK: Regions and the ruler
    // The row under the pointer: a region, blank space, a track name, an
    // automation row or a stack. Below the last row there is only room to add.
    func rowMenu(_ event:NSEvent,_ pt:P) {
        if audio.clip != nil,audioRow.contains(pt) {audioMenu(event);return}
        guard let index=rowAt(pt) else{
            if arranging,pt.y>=laneStart,pt.y<dockY-21 {trackAdder(pt,event)}
            return
        }
        let strip=strips[index]
        guard let r=strip.track else{
            if let id=strip.group {aim(.stack(id));showMenu(stackItems(id),event,self)}
            return
        }
        let chosen=regionKeys,t=viewStart+(pt.x-timelineX)/beatScale
        if strip.parameter==nil,pt.x<timelineX || t>=editLimit {aim(.lane(r))}else{selectLane(r)}
        if let key=strip.parameter {
            let title=p.tracks[r].parameterTitle(key)
            var points=[MenuItem]()
            if case .points(let id,key,let keys)=picked,id==p.tracks[r].midi?.id {
                points=[MenuItem("Duplicate \(counted(keys.count,"Point"))",art:.symbol("plus.square.on.square"),shortcut:"⌘D"){self.duplicatePicked()},
                        MenuItem("Delete \(counted(keys.count,"Point"))",art:.symbol("trash"),shortcut:"⌫"){self.deletePicked()},.line]
            }
            showMenu(points+[MenuItem("Clear \(title) Automation",art:.symbol("eraser"),enabled:!p.tracks[r].points(key).isEmpty){self.edit{$0.tracks[r].clearPoints(key)}},
                      MenuItem("Hide Automation",art:.symbol("eye.slash")){self.toggleControls(r)},.line,
                      trackRow(r)],event,self);return
        }
        guard pt.x>=timelineX,t<editLimit else{showMenu(laneItems(r),event,self);return}
        guard let c=regionAt(r,t) else{
            showMenu([MenuItem("Create MIDI Region Here",art:.symbol("plus.rectangle"),enabled:t<p.length){self.newRegion(r,t)},
                      MenuItem("Paste at Playhead",art:.symbol("doc.on.clipboard"),shortcut:"⌘V",enabled:clip != nil){self.pasteItems()},.line,trackRow(r)],event,self);return
        }
        if chosen.count>1 && chosen.contains(RegionKey(r,c)) {regionKeys=chosen;redraw()}else{selectRegion(r,c)}
        showMenu(regionItems(r,c,t,pt),event,self)
    }
    private func trackRow(_ r:Int)->MenuItem {
        let t=p.tracks[r]
        return MenuItem(t.isFX ? "Effect":"Track",t.name,art:t.fx.map{.effect($0)} ?? .instrument(t.instrument),children:laneItems(r))
    }
    func regionItems(_ r:Int,_ c:MIDIRegion,_ t:Double,_ at:P)->[MenuItem] {
        let n=regionKeys.count
        var list=[MenuItem("Quantize",quantizeLabel,art:.symbol("squareshape.split.3x3"),children:quantizeItems(at)),speedMenu()]
        if n<2 {
            list.insert(MenuItem("Split Region Here",art:.symbol("square.split.2x1")){self.splitRegion(r,c,t)},at:0)
            if c.repeats {
                list.append(MenuItem("Loop",art:.symbol("repeat"),children:[
                    MenuItem("Remove Loops"){self.stopLoop(r,c)},MenuItem("Make Repeats Independent"){self.separateRepeats(r,c)}]))
            }
            list.append(MenuItem("Open in Piano Roll",art:.symbol("pianokeys")){
                self.openDock(r);self.rollStart=c.start;self.rollLength=c.length;self.rollFollow=false;self.constrainWindow()
            })
        }
        return list+[.line]+clipboardItems()+[.line,
            trackRow(r),.line,
            MenuItem(n>1 ? "Delete \(n) Regions":"Delete Region",art:.symbol("trash"),shortcut:"⌫"){self.removeRegions()}]
    }
    private func clipboardItems()->[MenuItem] {
        [MenuItem("Cut",art:.symbol("scissors"),shortcut:"⌘X"){self.cutItems()},
         MenuItem("Copy",art:.symbol("doc.on.doc"),shortcut:"⌘C"){self.copyItems()},
         MenuItem("Duplicate",art:.symbol("plus.square.on.square"),shortcut:"⌘D"){self.duplicateItems()}]
    }
    func quantizeItems(_ at:P)->[MenuItem] {
        let now=quantizeSettings,one=now.count==1 ? now[0]:nil
        func pick(_ q:Quantize?) {checkpoint();setQuantize(q)}
        func row(_ g:NoteGrid)->MenuItem {
            // Another grid keeps the strength and the swing.
            var q=one ?? Quantize(g)
            q.division=g.division;q.triplet=g.triplet
            return MenuItem(g.name,on:now==[q]){pick(q)}
        }
        let count=NoteGrid.divisions.count
        var list=[MenuItem("Off","As played",on:now==[nil]){pick(nil)},.line]+NoteGrid.choices.prefix(count).map(row)
        list+=[MenuItem("Triplets",on:one?.triplet==true,children:NoteGrid.choices.dropFirst(count).map(row)),.line,MenuItem("Quantize Settings…"){self.showQuantize(R(x:at.x,y:at.y,width:1,height:1))}]
        return list
    }
    func stackItems(_ id:UUID)->[MenuItem] {
        let rows=isPicked(.stack(id)) && chosenRows.count>1 ? chosenRows:[.stack(id)]
        var list=[MenuItem("Rename Stack…",art:.symbol("pencil")){self.renameStack(id)},speedMenu(rows)]
        if p.parent(.stack(id)) != nil {list.append(MenuItem("Move Out of Stack",art:.symbol("arrow.up.left")){self.moveOut(rows)})}
        return list+[MenuItem("Ungroup Stack","Keeps the tracks",art:.symbol("folder.badge.minus")){self.edit{$0.dissolve(id)}},.line,
            MenuItem("Duplicate "+menuTitle(rows,"Stack"),art:.symbol("plus.square.on.square"),shortcut:"⌘D"){self.duplicateRows(rows)},
            MenuItem("Delete "+menuTitle(rows,"Stack"),rows.count>1 ? nil:"With its tracks",art:.symbol("trash"),shortcut:"⌫"){self.deleteRows(rows)}]
    }
    func rulerMenu(_ event:NSEvent,_ pt:P)->Bool {
        guard arranging,pt.x>=timelineX,pt.y>=bottom+44,pt.y<laneStart else{return false}
        let beat=viewStart+(pt.x-timelineX)/beatScale
        if let m=p.markers?.last(where:{markerRect($0).contains(pt)}) {
            choose(.marker(m))
            showMenu([MenuItem("Rename Marker…",art:.symbol("pencil")){self.renameMarker(m)},.line,
                      MenuItem("Duplicate Marker",art:.symbol("plus.square.on.square"),shortcut:"⌘D"){self.repeatMarker(m)},
                      MenuItem("Delete Marker",art:.symbol("trash"),shortcut:"⌫"){self.choose(.marker(m));self.deletePicked()}],event,self)
            return true
        }
        var list=[MenuItem("Add Marker Here",art:.symbol("bookmark"),enabled:beat<p.length){self.addMarker(beat)},.line,
                  MenuItem("Loop Selected Regions",art:.symbol("repeat"),enabled:!regionKeys.isEmpty){self.cycleSelection()}]
        if let a=p.loopArea {
            let here=picked == .loop
            list+=[MenuItem("Loop",art:.symbol("power"),on:a.on){self.toggleLoop()},.line,
                   MenuItem("Copy Its Music After It",art:.symbol("plus.square.on.square"),shortcut:here ? "⌘D":nil){self.choose(.loop);self.duplicatePicked()},
                   MenuItem("Remove Loop Area",art:.symbol("trash"),shortcut:here ? "⌫":nil){self.clearLoopArea()}]
        }
        showMenu(list,event,self)
        return true
    }

    // MARK: Notes
    // The note under the pointer joins the selection. The empty grid has the
    // commands for the whole part.
    func noteMenu(_ event:NSEvent,_ pt:P)->Bool {
        guard docked,keyArea.contains(pt),let m=p.tracks[selected].midi else{return false}
        let beat=rollStart+(pt.x-keyArea.minX)/rollScale,pitch=Int(floor(keyOffset+(keyArea.maxY-pt.y)/pitchStep))
        // A loop draws its notes again, and every repeat stands for the first.
        let hit=scene.project.tracks[selected].midi?.notes.last{$0.pitch==pitch && $0.start<=beat && $0.end>beat}
        if let hit,m.notes.contains(where:{$0.id==hit.id}) {
            if !selection.contains(hit.id) {selection=[hit.id]}
            noteFocus=true;regionKeys=[];redraw()
            showMenu(noteItems(),event,self)
        }else{showMenu(gridItems(),event,self)}
        return true
    }
    func noteItems()->[MenuItem] {
        let notes=chosenNotes,t=p.tracks[selected]
        guard let first=notes.first else{return gridItems()}
        let one=notes.count==1,pitch=Set(notes.map(\.pitch)).count==1 ? first.pitch:nil
        func change(_ action:@escaping (inout Pitch)->Void) {
            let ids=Set(notes.map(\.id)),r=selected
            edit{q in
                for i in q.tracks[r].midi?.notes.indices ?? 0..<0 where ids.contains(q.tracks[r].midi!.notes[i].id) {action(&q.tracks[r].midi!.notes[i])}
                let end=q.tracks[r].midi?.notes.filter{ids.contains($0.id)}.map(\.end).max() ?? 0
                if !q.score {q.bars=max(q.bars,min(512,Int(ceil((end-0.0001)/4))))}
            }
        }
        let limit=editLimit
        var list=[MenuItem(one ? pitchName(first.pitch)+(t.visualFX ? " · "+t.effectNames[t.effect(first.pitch)]:""):"\(notes.count) notes")]
        if t.visualFX,let pitch {list.append(MenuItem("\(pitchName(pitch)) Plays",art:.color(helixColors[t.effect(pitch)]),children:effectRows(pitch)))}
        list+=[MenuItem("Velocity",art:.symbol("chart.bar.fill"),children:[("Soft",0.4),("Medium",0.65),("Strong",0.85),("Full",1.0)].map{name,v in
                   MenuItem(name,"\(Int((v*127).rounded()))",on:notes.allSatisfy{abs($0.velocity-v)<0.005}){change{$0.velocity=v}}
               }),
               MenuItem("Length",art:.symbol("arrow.left.and.right"),children:[("1/16",0.25),("1/8",0.5),("1/4",1.0),("1/2",2.0),("1 Bar",4.0),("2 Bars",8.0)].map{name,d in
                   MenuItem(name,on:notes.allSatisfy{abs($0.duration-d)<1e-6}){change{$0.duration=min(d,limit-$0.start);$0.settle()}}
               }),
               MenuItem("Move",art:.symbol("arrow.up.arrow.down"),children:[
                   MenuItem("Octave Up",shortcut:"⇧↑"){_=self.arrow(126,.shift)},MenuItem("Octave Down",shortcut:"⇧↓"){_=self.arrow(125,.shift)},
                   MenuItem("Semitone Up",shortcut:"↑"){_=self.arrow(126,[])},MenuItem("Semitone Down",shortcut:"↓"){_=self.arrow(125,[])},.line,
                   MenuItem("Bar Earlier",shortcut:"⇧←"){_=self.arrow(123,.shift)},MenuItem("Bar Later",shortcut:"⇧→"){_=self.arrow(124,.shift)}]),
               MenuItem("Quantize to \(noteGrid.title)",art:.symbol("squareshape.split.3x3"),shortcut:"⌘U"){self.quantize()},speedMenu(),.line]
        return list+clipboardItems()+[.line,MenuItem(one ? "Delete Note":"Delete \(notes.count) Notes",art:.symbol("trash"),shortcut:"⌫"){self.deleteNotes()}]
    }
    func gridItems()->[MenuItem] {
        let t=p.tracks[selected]
        return [MenuItem("Paste at Playhead",art:.symbol("doc.on.clipboard"),shortcut:"⌘V",enabled:clip != nil){self.pasteItems()},
                MenuItem("Select All Notes",art:.symbol("checkmark.circle"),shortcut:"⌘A",enabled:t.midi?.notes.isEmpty==false){self.selectAllNotes()},.line,
                MenuItem("Grid",art:.symbol("squareshape.split.3x3"),children:gridMenu()),
                MenuItem(t.visualFX ? "Map Rows":"Sound",art:.symbol(t.visualFX ? "square.grid.3x3.topleft.filled":"speaker.wave.2"),children:soundItems()),.line,
                MenuItem("Fit MIDI",art:.symbol("arrow.left.and.right.square"),shortcut:"⌘0"){self.fitPart()}]
    }
    func gridMenu()->[MenuItem] {
        let rows=NoteGrid.choices.map{g in MenuItem(g.name,on:g==noteGrid){self.setGrid(g)}},count=NoteGrid.divisions.count
        return Array(rows.prefix(count))+[.line]+rows.dropFirst(count)
    }

    // MARK: Sounds and pads
    // What a note does on the selected track: the effect it plays on a visual
    // instrument, or the sound on any other.
    func soundMenu(_ at:P,_ view:NSView?=nil) {showMenu(soundItems(),nil,view,at)}
    func soundItems()->[MenuItem] {
        let t=p.tracks[selected]
        if t.visualFX {return mapItems()}
        var list=[MenuItem]()
        if selected<3 && t.instrument != 8 {list=[MenuItem(drumNames[selected]+" · Kit",on:t.kitVoice != nil){self.chooseSound(-2)},.line]}
        return list+(-1...(t.instrument==8 ? 0:3)).map{i in
            MenuItem(i<0 ? "Visual Only":sounds[i],on:t.kitVoice==nil && i==t.patch){self.chooseSound(i)}
        }
    }
    func effectRows(_ pitch:Int)->[MenuItem] {
        let t=p.tracks[selected],on=t.effect(pitch)
        var list=t.effectNames.enumerated().map{j,name in MenuItem(name,art:.color(helixColors[j]),on:j==on){self.setEffect(pitch,j)}}
        if list.count>12 {list.insert(.line,at:12)}
        return list
    }
    private func mapItems()->[MenuItem] {
        let t=p.tracks[selected],r=selected
        func row(_ key:Int)->MenuItem {
            let j=t.effect(key)
            return MenuItem(pitchName(key),t.effectNames[j],art:.color(helixColors[j]),
                            shortcut:t.padIndex(key).map{typing?.label(for:key) ?? String(helixKeys[$0]).uppercased()},children:effectRows(key))
        }
        var list=[MenuItem(t.drumPads ? "Live pads · General MIDI drums":"Live pads · MIDI \(t.padKey(0))–\(t.padKey(11))")]
        list+=(0..<12).map{row(t.padKey($0))}
        list+=[.line,
            MenuItem("All MIDI Rows",children:(0...10).map{i in
                let keys=i*12...min(127,i*12+11)
                return MenuItem(pitchName(keys.lowerBound)+" – "+pitchName(keys.upperBound),children:keys.map(row))
            }),
            MenuItem("Reset Row Assignments",enabled:t.shapeMap != nil){self.edit{$0.tracks[r].shapeMap=nil}}]
        return list
    }

    // MARK: Song
    func lengthMenu(_ at:P) {
        showMenu([1,4,8,16,32].map{n in
            MenuItem("Add \(n) Bar"+(n==1 ? "":"s"),enabled:p.bars+n<=512){self.changeLength(self.p.bars+n)}
        }+[.line,MenuItem("Set Length…"){self.setLength()}],nil,self,at)
    }
    var tempoItems:[MenuItem] {
        let list=[MenuItem("Set BPM…",art:.symbol("number")){self.askTempo()},
                  MenuItem("Tap Tempo",art:.symbol("hand.tap"),shortcut:"T"){self.tapTempo()},
                  MenuItem("Half Tempo",bpmText(p.tempo/2),art:.symbol("tortoise"),enabled:p.tempo>=80){self.setTempo(self.p.tempo/2)},
                  MenuItem("Double Tempo",bpmText(p.tempo*2),art:.symbol("hare"),enabled:p.tempo<=120){self.setTempo(self.p.tempo*2)},.line,
                  MenuItem("Use Detected Tempo",p.detected.map(bpmText) ?? "None",art:.symbol("waveform"),enabled:p.detected != nil){if let v=self.p.detected {self.setTempo(v)}},
                  MenuItem("Analyze Audio Again",art:.symbol("arrow.clockwise"),enabled:audio.clip != nil){self.reanalyze()},.line,
                  MenuItem("Metronome",art:.symbol("metronome"),shortcut:"K",on:clickOn){self.toggleClick()},
                  MenuItem("Countdown Before Recording",art:.symbol("timer"),on:countIn){self.toggleCountIn()}]
        return list
    }
    func tempoMenu() {showMenu(tempoItems,nil,self,P(x:width/2+115,y:51))}
    func presets() {
        func load(_ title:String,_ detail:String?=nil,_ i:Int?=nil,_ make:@escaping ()->Project)->MenuItem {
            MenuItem(title,detail,art:i.map{.instrument($0)}){self.replace(make())}
        }
        func demo(_ i:Int,_ make:@escaping ()->Project)->MenuItem {load(instruments[i],Catalog.about(i),i,make)}
        showMenu([MenuItem("Start with a beat")]+(0..<4).map{i in load(Project.beat(i).name){.beat(i)}}+[.line,
            load("Empty Project"){Project(name:"Untitled")},.line,MenuItem("Demos"),
            MenuItem("Instruments",art:.symbol("sparkles"),children:[
                demo(6){.supernova()},demo(7){.eventide()},demo(8){.seismic()},demo(helixID){.helixDemo()},demo(latticeID){.latticeDemo()},
                demo(rosetteID){.rosetteDemo()},demo(loomID){.loomDemo()},demo(riftID){.riftDemo()},demo(murmurID){.murmurDemo()},
                demo(masqueID){.masqueDemo()},demo(solidsID){.solidsDemo()},demo(popID){.popDemo()},demo(passageID){.passageDemo()}]+stagings.map{demo($0.id,$0.demo)}),
            MenuItem("Effects",art:.symbol("circle.hexagongrid"),children:[
                load("Afterimage","Echo, Symmetry and Invert",helixID){.fxDemo()},
                load("Hyperspace","Light, Motion, Tunnel and Texture",solidsID){.hyperspace()},
                load("Hall of Copies","Clones and Mute",latticeID){.cloneDemo()}]),
            MenuItem("Songs",art:.symbol("music.note.list"),children:[
                MenuItem("Confluence Rush","The full song",art:.instrument(0)){self.demo()},
                load("Glass Garden","Two MIDI parts over drums",3){.glassGarden()},
                load("Afterglow","Track stacks and automation",4){.stackedDemo()}])],nil,self,P(x:12,y:bottom+39))
    }
}
extension NoteGrid {
    // For menus, where there is room to say it.
    var name:String {triplet ? "1/\(division) Triplet":title}
}

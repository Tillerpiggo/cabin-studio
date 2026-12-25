import AppKit

extension Editor {
    func addHelix(_ instrument:Int=helixID) {
        let index=p.tracks.count
        edit{q in
            q.tracks.append(.visual(instrument))
        }
        openDock(index);all=false
        message(instruments[instrument]+" · ⌘K for Musical Typing · Click a row name to reassign it")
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
    func effectMenu(_ pitch:Int)->NSMenu {
        let menu=NSMenu()
        for (j,name) in p.tracks[selected].effectNames.enumerated(){
            if j==12 {menu.addItem(.separator())}
            let item=menu.addItem(withTitle:name,action:#selector(assignEffect(_:)),keyEquivalent:"")
            item.target=self;item.tag=16*pitch+j
            if j==p.tracks[selected].effect(pitch) {item.state = .on}
        }
        return menu
    }
    @objc func assignEffect(_ item:NSMenuItem){
        setEffect(item.tag/16,item.tag%16)
    }
    @objc func resetEffects(_ item:NSMenuItem) {
        let r=selected
        edit{$0.tracks[r].shapeMap=nil}
    }
    func loomMenu(_ option:Int,_ point:P) {
        let menu=NSMenu(),lane=p.tracks[selected]
        for (j,name) in [loomPlays,loomInners,loomTurns][option].enumerated() {
            let item=menu.addItem(withTitle:name,action:#selector(assignLoom(_:)),keyEquivalent:"")
            item.target=self;item.tag=16*option+j
            if j==[lane.loomPlayMode,lane.loomInnerMode,lane.loomTurnSteps][option] {item.state = .on}
        }
        menu.popUp(positioning:nil,at:point,in:self)
    }
    @objc func assignLoom(_ item:NSMenuItem) {setLoom(item.tag/16,item.tag%16)}
    func setLoom(_ option:Int,_ value:Int) {
        let r=selected
        guard p.tracks[r].instrument==loomID else{return}
        edit{q in
            if option==0 {q.tracks[r].loomPlay=value}else if option==1 {q.tracks[r].loomInner=value}else{q.tracks[r].loomTurn=value}
        }
    }
    func mapMenu(_ point:P,_ view:NSView?=nil) {
        let menu=NSMenu()
        let lane=p.tracks[selected]
        func add(_ key:Int,_ group:NSMenu) {
            let suffix=lane.padIndex(key).map{"   ·   "+(typing?.label(for:key) ?? String(helixKeys[$0]).uppercased())} ?? ""
            let label=pitchName(key)+"     "+lane.effectNames[lane.effect(key)]+suffix
            let item=group.addItem(withTitle:label,action:nil,keyEquivalent:"")
            item.submenu=effectMenu(key)
        }
        menu.addItem(withTitle:lane.drumPads ? "Live pads  ·  General MIDI drums":"Live pads  ·  MIDI \(lane.padKey(0))–\(lane.padKey(11))",action:nil,keyEquivalent:"")
        for i in 0..<12 {add(lane.padKey(i),menu)}
        menu.addItem(.separator())
        let item=menu.addItem(withTitle:"All MIDI rows",action:nil,keyEquivalent:"")
        let octaves=NSMenu();item.submenu=octaves
        for i in 0...10 {
            let lo=i*12,hi=min(127,lo+11)
            let row=octaves.addItem(withTitle:pitchName(lo)+" – "+pitchName(hi),action:nil,keyEquivalent:"")
            let octave=NSMenu()
            for k in lo...hi {add(k,octave)}
            row.submenu=octave
        }
        let reset=menu.addItem(withTitle:"Reset row assignments",action:#selector(resetEffects(_:)),keyEquivalent:"")
        reset.target=self
        menu.popUp(positioning:nil,at:view.map{$0.convert(point,from:nil)} ?? point,in:view ?? self)
    }
}

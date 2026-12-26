import AppKit

// A drawn window that keeps the keyboard with the editor. Plugin windows and
// the mixer are both desks.
class Desk:NSView,Board {
    unowned let desk:Editor
    var zones=[Zone](),menuZones=[(rect:R,open:(NSEvent)->Void)](),meterSpots=[(rect:R,track:Int?)]()
    var pointer=P(x:-1,y:-1),shift=false,option=false,clicks=1
    var drag:Zone?,printing=false,hint=""
    let meters=MeterBank()
    init(_ e:Editor,_ size:NSSize) {
        desk=e
        super.init(frame:R(origin:.zero,size:size))
        wantsLayer=true
    }
    required init?(coder:NSCoder) {nil}
    override var isFlipped:Bool {true}
    override var isOpaque:Bool {true}
    override var acceptsFirstResponder:Bool {true}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    func hot(_ r:R)->Bool {r.contains(pointer)}
    func zone(_ r:R,_ help:String,resizeAt:((P)->Bool)?,_ action:@escaping(P,Bool)->Void) {
        if !r.isEmpty {zones.append(Zone(rect:r,help:help,action:action,resizeAt:resizeAt))}
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect:.zero,options:[.activeInActiveApp,.mouseMoved,.mouseEnteredAndExited,.inVisibleRect],owner:self))
    }
    private func read(_ e:NSEvent) {
        pointer=convert(e.locationInWindow,from:nil)
        shift=e.modifierFlags.contains(.shift);option=e.modifierFlags.contains(.option)
    }
    override func mouseMoved(with e:NSEvent) {
        let old=zones.lastIndex{$0.rect.contains(pointer)}
        read(e)
        let new=zones.lastIndex{$0.rect.contains(pointer)}
        if old != new {hint=new.map{zones[$0].help} ?? "";needsDisplay=true}
    }
    override func mouseExited(with e:NSEvent) {
        if drag==nil {pointer=P(x:-1,y:-1);hint="";needsDisplay=true}
    }
    override func mouseDown(with e:NSEvent) {
        read(e);clicks=e.clickCount
        // Picking and dragging are the editor's, so it needs the same keys.
        desk.shift=shift;desk.option=option;desk.commandHeld=e.modifierFlags.contains(.command);desk.clicks=clicks
        desk.beginGesture()
        drag=zones.last{$0.rect.contains(pointer)}
        let event=NSApp.currentEvent
        drag?.action(pointer,true);needsDisplay=true
        if NSApp.currentEvent !== event {drag=nil;desk.endGesture()}
    }
    override func mouseDragged(with e:NSEvent) {
        // Escape in the middle of a drag ends it.
        if desk.direct.before==nil {drag=nil}
        read(e);desk.option=option;drag?.action(pointer,false);desk.showBadge();needsDisplay=true
    }
    override func mouseUp(with e:NSEvent) {
        read(e);drag=nil;desk.release("plugin")
        if desk.haul != nil {desk.finishHaul()}else{finishSlot(pointer)}
        desk.endGesture();needsDisplay=true
    }
    override func flagsChanged(with e:NSEvent) {
        option=e.modifierFlags.contains(.option)
        if desk.haul != nil || desk.direct.level != nil,drag != nil {desk.option=option;drag?.action(pointer,false);desk.showBadge();needsDisplay=true}
        else{super.flagsChanged(with:e)}
    }
    override func rightMouseDown(with e:NSEvent) {
        read(e)
        menuZones.last{$0.rect.contains(pointer)}?.open(e)
    }
    // Keys always play the instrument, whichever window is in front.
    override func keyDown(with e:NSEvent) {desk.keyDown(with:e)}
    override func keyUp(with e:NSEvent) {desk.keyUp(with:e)}
    func paint() {}
    override func draw(_ dirtyRect:R) {
        zones.removeAll(keepingCapacity:true);menuZones.removeAll();meterSpots.removeAll();slotRects=[]
        paint()
        if printing {for m in meterSpots {drawLevel(m.rect,desk.level(m.track))}}
    }
    // On screen a desk is painted like the panes of the editor (Paint.swift).
    private let surfaces=PaneSurfaces()
    override var wantsUpdateLayer:Bool {desk.rasterUI}
    override func updateLayer() {layer?.contents=surfaces.paint(bounds,Double(window?.backingScaleFactor ?? 2)){draw(bounds)}}
    override func viewDidChangeBackingProperties() {super.viewDidChangeBackingProperties();needsDisplay=true}
    func tick() {
        let spots=meterSpots.map{(rect:$0.rect,level:desk.level($0.track))}
        meters.update(layer,spots){r in self.layer?.isGeometryFlipped==true ? r:self.convertToLayer(r)}
    }
}

// Everything a preset stores: the knobs and the switches, not the notes.
struct DeviceState:Codable,Equatable {
    var values:[Double],extra:[String:Double]?
    var helixMode:Int?,loomPlay:Int?,loomInner:Int?,loomTurn:Int?,burstMode:Int?,bassMode:Int?,riftBuild:Bool?,murmurPath:Int?
    var rig:CloneRig?,model:String?,styles:[Int:WordStyle]?
}
struct DevicePreset:Codable,Equatable {var name:String,state:DeviceState}
extension Track {
    var device:DeviceState {
        get {DeviceState(values:knobPaths.map{self[keyPath:$0]},extra:extra,helixMode:helixMode,loomPlay:loomPlay,loomInner:loomInner,loomTurn:loomTurn,burstMode:burstMode,bassMode:bassMode,riftBuild:riftBuild,murmurPath:murmurPath,rig:rig,model:model,styles:styles)}
        set {
            for (j,v) in newValue.values.enumerated() where j<5 {self[keyPath:knobPaths[j]]=clamp(v,0,knobLimits[j])}
            extra=newValue.extra;helixMode=newValue.helixMode;burstMode=newValue.burstMode;bassMode=newValue.bassMode
            loomPlay=newValue.loomPlay;loomInner=newValue.loomInner;loomTurn=newValue.loomTurn;riftBuild=newValue.riftBuild;murmurPath=newValue.murmurPath;rig=newValue.rig;model=newValue.model;styles=newValue.styles
        }
    }
    // A preset only names what it changes. The octave of the pads is not part
    // of the sound, so it stays.
    var factory:[DevicePreset] {
        if let kind {
            return kind.presets.map{f in
                var d=device,e=f.extra
                if let octave=extra?["octave"] {e["octave"]=octave}
                d.values=f.values;d.extra=e.isEmpty ? nil:e;d.rig=f.rig
                return DevicePreset(name:f.name,state:d)
            }
        }
        if instrument==masqueID {
            return [("House",[1,1,1,1,1],[:]),("Big and bold",[1.4,0.5,0.6,1.2,1],["palette":3,"door":2]),
                    ("Acid lace",[0.8,1.7,1.4,0.8,1],["palette":1,"step":1]),("Slow waltz",[0.5,0.9,1.2,1.3,0.9],["palette":2,"step":3]),
                    ("Test pattern",[1.2,1.3,0.3,0.5,1],["palette":4,"step":2,"door":0]),("Flat paint",[1,1,1,0,1],["palette":3])].map{
                var d=device,e=$0.2
                if let octave=extra?["octave"] {e["octave"]=octave}
                d.values=$0.1;d.extra=e.isEmpty ? nil:e
                return DevicePreset(name:$0.0,state:d)
            }
        }
        if instrument==chromaID {return chromaPresets}
        if instrument==textID {return textPresets}
        if instrument==passageID {
            // Shape, walls, light, morph length, then the knobs.
            return [("Default",[0,0,0,3],[1,1,1,1,1]),("Infinity mirror",[1,0,0,3],[1.1,0.5,1,0,1]),("Cloister at dawn",[2,3,1,4],[1.2,1,0.5,0.3,1]),
                    ("Twisted steel",[0,0,2,3],[1,1.5,0.8,1.5,1]),("Star temple",[3,2,3,4],[1.3,0.8,0.5,0.6,1]),("Block city",[1,1,2,2],[1.3,1,1.2,0.6,1]),
                    ("Gold flower",[3,3,3,3],[1,1,0.7,1.2,1])].map{
                var d=device,e=[String:Double]()
                for (k,v) in zip(passageKinds+["morph"],$0.1) where v != (k=="morph" ? 3:0) {e[k]=Double(v)}
                if let start=extra?["start"] {e["start"]=start}
                d.values=$0.2;d.extra=e.isEmpty ? nil:e
                return DevicePreset(name:$0.0,state:d)
            }
        }
        if let staging,!staging.presets.isEmpty {
            return ([("Default",[1,1,1,1],0)]+staging.presets).map{
                var d=device;d.values=$0.1+[1];d.helixMode=$0.2==0 ? nil:$0.2
                return DevicePreset(name:$0.0,state:d)
            }
        }
        return [("Default",[1,1,1,1,0.88]),("Delicate",[0.72,0.5,0.7,0.85,0.8]),("Heavy",[1.3,1.75,0.85,1.1,1]),
                ("Hyper",[1.4,0.85,1.5,1.45,1]),("Slow bloom",[1.15,1.25,0.35,1.3,0.9])].map{
            var d=device;d.values=Array($0.1.prefix(4))+[volume];return DevicePreset(name:$0.0,state:d)
        }
    }
}
enum PresetStore {
    static let key="DevicePresets"
    static var memory:[String:[DevicePreset]]?
    static var all:[String:[DevicePreset]] {
        get {
            if let memory {return memory}
            return UserDefaults.standard.data(forKey:key).flatMap{try? JSONDecoder().decode([String:[DevicePreset]].self,from:$0)} ?? [:]
        }
        set {
            if memory != nil {memory=newValue;return}
            if let data=try? JSONEncoder().encode(newValue) {UserDefaults.standard.set(data,forKey:key)}
        }
    }
}

final class PluginPanel:NSPanel {
    override var canBecomeKey:Bool {true}
    override var canBecomeMain:Bool {false}
    let view:PluginView
    init(_ e:Editor,_ id:UUID) {
        view=PluginView(e,id)
        super.init(contentRect:view.bounds,styleMask:[.titled,.closable,.nonactivatingPanel],backing:.buffered,defer:false)
        isReleasedWhenClosed=false;isFloatingPanel=true;hidesOnDeactivate=true;becomesKeyOnlyIfNeeded=true
        collectionBehavior=[.fullScreenAuxiliary,.moveToActiveSpace]
        appearance=NSAppearance(named:.darkAqua);titlebarAppearsTransparent=true
        backgroundColor=ink(panelFill);contentView=view
    }
    override func close() {
        super.close()
        view.desk.slotMap[ObjectIdentifier(view)]=nil
        view.desk.pluginClosed(view.id)
    }
}
extension Editor {
    func openPlugin(_ r:Int) {
        guard p.tracks.indices.contains(r),let id=p.tracks[r].midi?.id else{return}
        if let panel=plugins[id] {panel.orderFront(nil);panel.view.refresh();redraw();return}
        let panel=PluginPanel(self,id)
        plugins[id]=panel
        if let parent=window {
            // Cascade from the middle of the stage, inside the screen.
            let n=Double((plugins.count-1)%6)*26,frame=parent.frame
            let visible=parent.screen?.visibleFrame ?? frame
            panel.setFrameOrigin(P(x:clamp(frame.midX-panel.frame.width/2+n,visible.minX,visible.maxX-panel.frame.width),
                                   y:clamp(frame.midY-panel.frame.height/2+60-n,visible.minY,visible.maxY-panel.frame.height)))
        }
        panel.view.refresh()
        if !CommandLine.arguments.contains("--screens") {panel.orderFront(nil)}
        redraw()
    }
    func pluginClosed(_ id:UUID) {
        plugins[id]=nil
        if case .level(id,_,_)=picked {unpick()}
        redraw()
    }
    func refreshPlugins() {
        for (id,panel) in plugins {
            if lane(id)==nil {panel.close()}else{panel.view.refresh()}
        }
        mixerPanel?.board.needsDisplay=true
    }
    func tickPanels() {
        for panel in plugins.values where panel.isVisible {panel.view.tick()}
        if let m=mixerPanel,m.isVisible {m.board.tick()}
    }
    // The live state a preview needs, shared by the stage and every window.
    func liveScene(_ base:Scene)->Scene {
        var s=base
        s.audition = !playing;s.placed=placements;s.touches=passageTouches;s.coast=coast
        if !playing,let start=helixLiveStart {
            let last=tails.compactMap(\.released).max() ?? now
            let end=held.isEmpty ? min(now,last+0.55):now
            s.helixClock=pos+(end-start)*p.tempo/60
        }
        return s
    }
}

final class PluginView:Desk {
    let id:UUID
    // The other half of A/B, and which half is playing.
    var other:DeviceState?,useB=false
    private var scene:Scene?,revision=0,shown = -1,busy=false,lastBeat = -1.0
    private let screen=CALayer(),cross=CALayer()
    private static let worker=DispatchQueue(label:"studio.cabin.plugins",qos:.utility,autoreleaseFrequency:.workItem)
    // Which chain of a Clones rig is being edited, and which of its levels.
    var chain=0,level=0
    static func size(_ t:Track?)->NSSize {NSSize(width:668,height:404+(t?.fx==clonesFX ? rigHeight:0))}
    init(_ e:Editor,_ id:UUID) {
        self.id=id
        super.init(e,Self.size(e.lane(id).map{e.p.tracks[$0]}))
        screen.backgroundColor=rgb(0x07080b);screen.cornerRadius=6;screen.masksToBounds=true
        cross.bounds=R(x:0,y:0,width:15,height:15);cross.cornerRadius=7.5
        cross.borderWidth=2;cross.borderColor=rgb(white);cross.backgroundColor=rgb(white,0.22)
        cross.shadowOpacity=0.8;cross.shadowRadius=2;cross.shadowOffset = .zero
        layer?.addSublayer(screen);layer?.addSublayer(cross)
    }
    required init?(coder:NSCoder) {nil}
    var row:Int {desk.lane(id) ?? desk.selected}
    var track:Track {desk.p.tracks[row]}
    let monitor=R(x:14,y:52,width:240,height:240)
    // The pad under the picture moves the first and third knob together.
    var handle:P {
        let t=track
        return P(x:monitor.minX+monitor.width*clamp(t.drive/1.5,0,1),y:monitor.maxY-monitor.height*clamp(t.height/2,0,1))
    }
    func refresh() {
        guard desk.lane(id) != nil else{return}
        let r=row,p=desk.p,host=p.hostIndex(r) ?? r
        // This device's own output: its instrument and the inserts up to it.
        var keep:Set<Int>=[host]
        if r != host {for i in p.rack(host) {keep.insert(i);if i==r {break}}}
        var q=p.alone(keep)
        for i in keep where i != host {q.tracks[i].mute=p.tracks[i].mute}
        scene=Scene(q,desk.audio.clip)
        revision+=1
        // Another effect in the same slot can need more room.
        let room=Self.size(track)
        if bounds.size != room {window?.setContentSize(room)}
        window?.title=track.instrumentName+"  —  "+(track.isFX ? p.tracks[host].name:track.name)
        needsDisplay=true
    }
    override func tick() {
        super.tick()
        let moving=desk.playing || !desk.held.isEmpty || !desk.tails.isEmpty || !desk.padFlashes.isEmpty
        guard !busy,moving || shown != revision || lastBeat != desk.pos,let scene else{return}
        busy=true;shown=revision;lastBeat=desk.pos
        let s=desk.liveScene(scene),t=desk.pos,parts=desk.liveParts(),pads=desk.flashes()
        let ages=desk.live.map{(desk.now-$0)*desk.beatRate}
        Self.worker.async { [weak self] in
            let image=s.render(t,size:240,live:ages,midi:parts,pads:pads)
            DispatchQueue.main.async {
                guard let self else{return}
                self.busy=false
                CATransaction.begin();CATransaction.setDisableActions(true)
                self.screen.contents=image;CATransaction.commit()
            }
        }
        if moving && desk.p.tracks[row].curves != nil {needsDisplay=true}
    }
    override func mouseDown(with e:NSEvent) {
        if desk.selected != row {desk.selectLane(row)}
        super.mouseDown(with:e)
        if track.fx==clonesFX && pointer.y>=Self.rigTop {holdLevel()}
    }
    func change(_ action:(inout Track)->Void) {
        let r=row
        desk.edit{action(&$0.tracks[r]);if $0.tracks[r].extra != nil {$0.version=max($0.version,5)}}
    }
    func compare() {
        let now=track.device
        let next=other ?? now
        other=now;useB.toggle()
        if next != now {change{$0.device=next}}else{needsDisplay=true}
    }
    func matches(_ d:DevicePreset)->Bool {d.state==track.device}
    var presets:[DevicePreset] {track.factory+(PresetStore.all[track.instrumentName] ?? [])}
    func step(_ by:Int) {
        let list=presets,at=list.firstIndex(where:matches)
        let from:Int=at ?? (by>0 ? -1:0),next=list[(from+by+list.count)%list.count]
        change{$0.device=next.state};desk.message(track.instrumentName+" · "+next.name)
    }
    func presetMenu(_ at:P) {
        let kind=track.instrumentName,mine=PresetStore.all[kind] ?? []
        var list=desk.presetItems(row)+[.line,MenuItem("Save Preset…"){
            let a=NSAlert(),field=NSTextField(frame:R(x:0,y:0,width:240,height:25))
            a.messageText="Save \(kind) preset";a.accessoryView=field;a.window.initialFirstResponder=field
            a.addButton(withTitle:"Save");a.addButton(withTitle:"Cancel")
            if a.runModal() == .alertFirstButtonReturn && !field.stringValue.isEmpty {self.savePreset(field.stringValue)}
        }]
        if !mine.isEmpty {
            list.append(MenuItem("Delete Saved",children:mine.map{d in
                MenuItem(d.name){PresetStore.all[kind]?.removeAll{$0==d};self.needsDisplay=true}
            }))
        }
        desk.showMenu(list,nil,self,at)
    }
    func savePreset(_ name:String) {
        PresetStore.all[track.instrumentName,default:[]].removeAll{$0.name==name}
        PresetStore.all[track.instrumentName,default:[]].append(DevicePreset(name:name,state:track.device))
        needsDisplay=true
    }
    func scatter() {
        change{t in
            for j in 0..<4 {
                let d=t.knobDefault(j),v=d+(Double.random(in:-1...1))*0.75*max(0.6,d)
                t[keyPath:knobPaths[j]]=clamp((v*100).rounded()/100,j==0 ? 0.2:0,knobLimits[j])
            }
            if t.fx==clonesFX {t.scatterRig()}
        }
    }
    // Rows of switches this device has, drawn under the knobs.
    private func options(_ x:Double,_ y:Double,_ w:Double) {
        let t=track,c=tones[t.color]
        func row(_ y:Double,_ title:String,_ names:[String],_ help:String,_ on:Int,_ hints:[String]?=nil,_ pick:@escaping(Int)->Void) {
            text(title,x,y+11,10.5,dim,.semibold)
            let left=x+58,step=(w-58)/Double(names.count)
            for (j,name) in names.enumerated() {
                chip(R(x:left+step*Double(j),y:y,width:step-4,height:22),name,hints?[j] ?? help,j==on,c,names.count>5 ? 10:11){pick(j)}
            }
        }
        if t.isFX {
            row(y,"Gate",gateNames,"Hold follows note length · Latch stays until the next note · Hit ignores length",t.gate){j in self.change{$0.set("gate",j==0 ? nil:Double(j))}}
            if t.fx==echoFX {
                row(y+27,"Time",divisions.map(\.0),"Beats between repeats",Int(t.setting("division"))){j in self.change{$0.set("division",Double(j))}}
            }else if t.fx==symmetryFX {
                row(y+27,"Fold",foldStyles,"The octave you play chooses the fold: copies below C3, mirror from C3, grid from C4, tunnel from C5",t.octave){j in self.change{$0.set("octave",j==1 ? nil:Double(j))}}
            }else if t.fx==motionFX {
                row(y+27,"Tint",motionTints,"",Int(t.setting("tint")),["Every copy keeps the picture's colors","Colors turn a little from copy to copy","The copies share out the whole spectrum"]){j in self.change{$0.set("tint",j==0 ? nil:Double(j))}}
            }else if t.fx==muteFX {
                row(y+27,"Sound",["Keeps playing","Goes silent"],"",t.setting("sound")>0 ? 1:0,["Only the picture leaves","The instrument's notes go quiet by the same amount"]){j in self.change{$0.set("sound",j==0 ? nil:1)}}
            }else if t.fx==placeFX {
                // What is past the border, and how long the moves take.
                let edge=clamp(Int(t.setting("edges")),0,2),pace=clamp(Int(t.setting("pace")),0,placePaces.count-1),step=(w-58)/2
                text("Moves",x,y+38,10.5,dim,.semibold)
                for (i,o) in [("edges",placeEdges,edge,"Edges · ","What is past the border. Over Repeat and Mirror, Left, Right, Up and Down keep going while held"),
                              ("pace",placePaces.map(\.0),pace,"Pace · ","How long one turn, bounce, swing or screen takes")].enumerated() {
                    let b=R(x:x+58+step*Double(i),y:y+27,width:step-4,height:22)
                    chip(b,o.3+o.1[o.2]+"  ⌄",o.4,false,c){
                        self.desk.popUp(o.1.enumerated().map{j,name in (name,j==o.2,{self.change{$0.set(o.0,j==0 ? nil:Double(j))}})},nil,self,P(x:b.minX,y:b.maxY))
                    }
                }
            }else if t.fx==colorFX {
                row(y+27,"From",colorSources,"",clamp(Int(t.setting("from")),0,colorSources.count-1),["Dark parts take the dark end, bright parts the bright end","Colors go outward from the middle","Colors go from left to right","Each color of the picture gets one of its own"]){j in self.change{$0.set("from",j==0 ? nil:Double(j))}}
            }else if t.fx==clonesFX {
                let v=clamp(Int(t.setting("view")),0,3)
                row(y+27,"View",cloneViews,"",v,["Rocks from side to side","Goes all the way round","Straight on, without a tilt","From the middle of the structure"]){j in self.change{$0.set("view",j==0 ? nil:Double(j))}}
            }
            let on=Int(t.setting("always")),b=R(x:x+58,y:y+54,width:w-62,height:22)
            text("Drone",x,y+65,10.5,dim,.semibold)
            let now=on==0 ? "Off · Play it with MIDI":t.effectNames[on-1]+" · Always on"
            chip(b,now+"   ⌄","Keep one action running under the notes",on>0,c){
                let rows=(0...12).map{(j:Int)->(String,Bool,Action) in
                    let name=j==0 ? "Off":t.effectNames[j-1],value:Double?=j==0 ? nil:Double(j)
                    return (name,j==on,{self.change{$0.set("always",value)}})
                }
                self.desk.popUp(rows,nil,self,P(x:b.minX,y:b.maxY))
            }
            return
        }
        if t.instrument==riftID {
            row(y,"Look",riftLooks,"",t.helixMode ?? 0,["Bend the picture and leave its colors alone","Outlines light up in the voice color while a hit rings","Scan lines and noise while a hit rings"]){j in self.change{$0.helixMode=j}}
            row(y+27,"Damage",riftModes,"",t.riftBuilds ? 1:0,["Each hit springs back to the clean picture","Hits leave damage behind until a crash clears it"]){j in self.change{$0.riftBuild=j==1 ? true:nil}}
        }else if t.instrument==murmurID {
            row(y,"Light",murmurLights,"",t.helixMode ?? 0,["The voice color fades into its partner","The whole spectrum runs along each shape","Nearly white, with a hint of the voice color"]){j in self.change{$0.helixMode=j}}
            row(y+27,"Path",murmurPaths,"",t.murmurPathMode,["Snares lead through all eight shapes","Galaxies, planets and orbs","Strange attractors and a knot","Snares stir the galaxy but it keeps its shape"]){j in self.change{$0.murmurPath=j==0 ? nil:j}}
        }else if t.instrument==passageID {
            // One menu for each option, side by side.
            func menus(_ y:Double,_ title:String,_ list:[(String,[String],Int,String,(inout Track,Int)->Void)]) {
                text(title,x,y+11,10.5,dim,.semibold)
                let step=(w-58)/Double(list.count)
                for (i,o) in list.enumerated() {
                    let b=R(x:x+58+step*Double(i),y:y,width:step-4,height:22)
                    chip(b,o.1[o.2]+"  ⌄",o.3,false,c){
                        self.desk.popUp(o.1.enumerated().map{j,name in (name,j==o.2,{self.change{o.4(&$0,j)}})},nil,self,P(x:b.minX,y:b.maxY))
                    }
                }
            }
            let hints=["The outline of the tunnel until a note chooses one","How the walls are built until a note chooses","Lighting and color until a note chooses"]
            menus(y,"Look",(0..<3).map{k in
                (passageKinds[k],Array(passageNames[4*k..<4*k+4]),t.passageBase(k),hints[k],{$0.set(passageKinds[k],$1==0 ? nil:Double($1))})
            })
            menus(y+27,"Morph",[("start",passageArrivals,t.passageLands ? 0:1,"When a written note changes the look: finish on it, or begin on it. Pads always begin at once",{$0.set("start",$1==0 ? nil:1)}),
                                ("morph",passageMorphs.map(\.0),t.passageMorph,"How long a change takes",{$0.set("morph",$1==3 ? nil:Double($1))})])
        }else if t.instrument==chromaID {chromaOptions(x,y,w)
        }else if t.instrument==textID {textOptions(x,y,w)
        }else if t.instrument==masqueID {
            row(y,"Ink",masqueInks,"",t.octave,["The octave you play chooses the ink. Below C4: a color negative","From C4: a new palette on every beat","From C5: halftone dots on paper","From C6: black lines that swell with the light","From C7: the stage from the other side, its colors rolled"]){j in self.change{$0.set("octave",j==1 ? nil:Double(j))}}
            row(y+27,"Step",masqueSteps.map(\.0),"How often the patterns move",t.masqueChoice("step",5)){j in self.change{$0.set("step",j==0 ? nil:Double(j))}}
            let all=[("palette",masquePalettes,0,"Four palettes, one for each beat of the bar"),("door",masqueDoors,1,"How a mask enters and leaves")]
            for (i,o) in all.enumerated() {
                let on=t.masqueChoice(o.0,5),step=(w-58)/2,b=R(x:x+58+step*Double(i),y:y+54,width:step-4,height:22)
                chip(b,(i==0 ? "Palette · ":"Enter · ")+o.1[on]+"  ⌄",o.3,false,c){
                    self.desk.popUp(o.1.enumerated().map{j,name in (name,j==on,{self.change{$0.set(o.0,j==o.2 ? nil:Double(j))}})},nil,self,P(x:b.minX,y:b.maxY))
                }
            }
            text("Color",x,y+65,10.5,dim,.semibold)
            return
        }else if let s=t.staging {
            row(y,"Look",s.looks,"",t.helixMode ?? 0,s.lookHints){j in self.change{$0.helixMode=j==0 ? nil:j}}
            if t.instrument==exhibitID {modelRow(x,y+27,w)}
        }else if t.visualFX {
            if t.oneShape {
                let solid=t.instrument==solidsID
                row(y,solid ? "Surface":"Inks",solid ? solidsLooks:popLooks,"",t.helixMode ?? 0,
                    solid ? ["Mirrors under a thin film of color","Black glass with light running along it","Matt clay with soft shadows"]:["Six bright inks","Neon on midnight blue","Black and white with the voice color"]){j in self.change{$0.helixMode=j}}
            }else{row(y,t.drumPads ? "Paper":"Shape",t.instrument==loomID ? loomPapers:t.instrument==rosetteID ? ["Cream","Indigo","Onyx"]:t.instrument==latticeID ? ["Vault","Globes","Portal"]:["Silk","Petals","Facets"],
                t.drumPads ? "Paper stock":"Base geometry · Combine with notes",t.helixMode ?? 0){j in self.change{$0.helixMode=j}}}
            if t.instrument==loomID {
                let all=[("Kit",loomPlays,t.loomPlayMode,"How the drums play the threads"),("Eyes",loomInners,t.loomInnerMode,"Where every second kick draws the threads"),("Turn",loomTurns,t.loomTurnSteps,"How far the two layers turn against each other on each hit")]
                for (i,o) in all.enumerated() {
                    let step=(w-58)/3,b=R(x:x+58+step*Double(i),y:y+27,width:step-4,height:22)
                    chip(b,["Full kit","K + S","Poses"].indices.contains(o.2) && i==0 ? ["Full kit","K + S","Poses"][o.2]+" ⌄":i==1 ? ["Inner","Eyes","Both"][o.2]+" ⌄":o.1[o.2]+" ⌄",o.3){
                        self.desk.popUp(o.1.enumerated().map{j,name in (name,j==o.2,{self.change{t in if i==0 {t.loomPlay=j}else if i==1 {t.loomInner=j}else{t.loomTurn=j}}})},nil,self,P(x:b.minX,y:b.maxY))
                    }
                }
                text("Play",x,y+38,10.5,dim,.semibold)
            }
        }else if t.instrument==8 {
            row(y,"Source",bassNames,"Play audible bass, follow notes silently, or follow the backing audio",t.bassSource){j in self.change{$0.bassMode=j}}
        }else if t.instrument==6 || t.instrument==7 {
            let tide=t.instrument==7,r=self.row
            row(y,"Motion",tide ? ["Swell","Flare","Drops"]:["Blast","Vortex","Crown"],tide ? "Water shockwave, eclipse pulse or rain impact":"Particle motion · Metal GPU",t.burstMode ?? (tide ? min(2,r):0)){j in self.change{$0.burstMode=j}}
        }
        let b=R(x:x+58,y:y+54,width:w-62,height:22)
        text(t.visualFX ? "Pads":"Sound",x,y+65,10.5,dim,.semibold)
        chip(b,t.visualFX ? "Assign effects to notes  ⌄":t.soundTitle+"  ⌄",t.visualFX ? "Choose what each MIDI note does":"MIDI note sound",t.sounding,c){
            self.desk.selectLane(self.row);self.desk.soundMenu(P(x:b.minX,y:b.maxY),self)
        }
    }
    override func paint() {
        guard desk.lane(id) != nil else{return}
        let e=desk,r=row,t=track,c=tones[t.color],w=bounds.width,on = !t.mute
        box(bounds,panelFill)
        art(R(x:0,y:0,width:w,height:84),[84,c]){ctx,r in
            let g=CGGradient(colorsSpace:rgbSpace,colors:[rgb(c,0.17),rgb(c,0)] as CFArray,locations:[0,1])!
            ctx.drawLinearGradient(g,start:r.origin,end:P(x:r.minX,y:r.maxY),options:[])
        }
        // Header: power, name, presets, A/B.
        let power=R(x:14,y:9,width:32,height:28)
        box(power,on ? c:button,7,on ? 0.24:1);if hot(power) {box(power,white,7,0.07)}
        symbol("power",power.midX,power.midY,13,on ? c:dim)
        press(power,on ? "Bypass":"Turn on"){self.change{$0.mute.toggle()}}
        text(t.instrumentName,56,17,16,on ? white:dim,.bold,0,false,150)
        let host=e.p.hostIndex(r)
        text(host.map{"Insert \((e.p.rack($0).firstIndex(of:r) ?? 0)+1) on "+e.p.tracks[$0].name} ?? (t.instrument==chromaID ? (t.unnamed ? "":t.name+" · ")+e.p.paintLine(r):t.name),56,33,10.5,soft,.medium,0,false,150)
        let bank=R(x:w-442,y:11,width:204,height:25)
        box(bank,ground,6);outline(bank,border,6)
        let known=presets.first(where:matches)?.name
        text(known ?? "Edited",bank.midX,bank.midY,12,known==nil ? soft:white,.semibold,0.5,false,130)
        symbol("chevron.left",bank.minX+13,bank.midY,10,soft);symbol("chevron.right",bank.maxX-13,bank.midY,10,soft)
        press(bank,"Presets"){self.presetMenu(P(x:bank.minX,y:bank.maxY+2))}
        press(R(x:bank.minX,y:bank.minY,width:26,height:25),"Previous preset"){self.step(-1)}
        press(R(x:bank.maxX-26,y:bank.minY,width:26,height:25),"Next preset"){self.step(1)}
        for j in 0...1 {
            chip(R(x:w-230+Double(j)*28,y:11,width:26,height:25),["A","B"][j],"Compare two settings",(j==1)==useB,c,12){if (j==1) != self.useB {self.compare()}}
        }
        chip(R(x:w-170,y:11,width:52,height:25),"Copy","Copy these settings to the other side of A/B"){self.other=self.track.device;self.desk.message("A and B now match")}
        let dice=R(x:w-114,y:11,width:30,height:25)
        box(dice,button,5);if hot(dice) {box(dice,white,5,0.07)}
        symbol("dice",dice.midX,dice.midY,13,soft);press(dice,"Surprise me"){self.scatter()}
        chip(R(x:w-80,y:11,width:66,height:25),"Notes","Edit this lane in the piano roll"){e.openDock(self.row);e.window?.makeKeyAndOrderFront(nil)}

        // Picture and XY pad.
        box(monitor.insetBy(dx:-1,dy:-1),border,7)
        if printing,let scene {picture(e.liveScene(scene).render(e.pos,size:240),monitor,6)}
        CATransaction.begin();CATransaction.setDisableActions(true)
        screen.isHidden=printing;cross.isHidden=printing
        screen.frame=layer?.isGeometryFlipped==true ? monitor:convertToLayer(monitor)
        cross.position=layer?.isGeometryFlipped==true ? handle:convertToLayer(R(origin:handle,size:.zero)).origin
        CATransaction.commit()
        if printing {outline(R(x:handle.x-7,y:handle.y-7,width:14,height:14),white,7,1,2)}
        zone(monitor,"Drag to play \(t.knobTitle(0,r)) and \(t.knobTitle(2,r)) together",resizeAt:nil){pt,first in
            if first {e.checkpoint()}
            let i=self.row
            e.p.tracks[i].height=(200*clamp((self.monitor.maxY-pt.y)/self.monitor.height,0,1)).rounded()/100
            e.p.tracks[i].drive=(150*clamp((pt.x-self.monitor.minX)/self.monitor.width,0,1)).rounded()/100
            e.syncKnob()
        }

        // Axis names sit on the frame, so a bright picture cannot hide them.
        text("↕ "+t.knobTitle(0,r)+"     ↔ "+t.knobTitle(2,r),monitor.midX,monitor.minY-7,9.5,soft,.semibold,0.5)

        // Knobs.
        let left=274.0,area=w-left-14,count=t.isFX ? 6:5
        let deck=R(x:left-4,y:52,width:area+8,height:148)
        box(deck,0x101218,8,0.72);outline(deck,border,8)
        let step=area/Double(count)
        for j in 0..<5 {
            dial(.track(id,j),P(x:left+step*(Double(j)+0.5),y:52+54),min(27,step/2-7),t.knobTitle(j,r),t.knobHint(j,r),c,11)
        }
        if t.isFX {
            dial(.setting(id,"release"),P(x:left+step*5.5,y:52+54),min(27,step/2-7),"Tail","How long the effect takes to let go",tones[5],11)
        }
        text("Drag · Shift is fine · Double-click to type · Right-click to automate",deck.midX,deck.maxY-14,9.5,dim,.medium,0.5,false,area-6)
        options(left,212,area)

        // Twelve pads: the actions of an effect, or an octave of notes.
        let pads=R(x:14,y:304,width:w-28,height:72),cell=(pads.width+5)/6
        let names=t.effectNames,held=Set(e.held.filter{$0.lane==id}.map(\.event.pitch))
        let sounding=e.playing ? Set((e.scene.project.tracks[r].midi?.notes ?? []).filter{$0.start<=e.pos && $0.end>e.pos}.map(\.pitch)):[]
        for j in 0..<12 {
            let key=t.visualFX ? t.padKey(j):(r<3 && t.kitVoice != nil ? drumRoots[r]+j:t.instrument==8 ? 24+j:60+j)
            let effect=t.visualFX ? t.effect(key):0
            let tint=t.visualFX ? helixColors[effect]:c
            let b=R(x:pads.minX+Double(j%6)*cell,y:pads.minY+Double(j/6)*38,width:cell-5,height:34)
            let lit=held.contains(key) || sounding.contains(key)
            box(b,lit ? tint:0x20222b,6)
            if !lit {box(b,tint,6,hot(b) ? 0.17:0.06);outline(b,tint,6,hot(b) ? 0.85:0.25)}
            let cap=R(x:b.minX+5,y:b.midY-9,width:18,height:18)
            box(cap,ground,4,0.9)
            text(e.typing?.label(for:key) ?? String(helixKeys[j]).uppercased(),cap.midX,cap.midY,11.5,tint,.bold,0.5,true)
            // The name of a drum is too long to stand beside the action.
            let drums=t.visualFX && t.drumPads,y=drums ? b.midY-6:b.midY
            let name=t.visualFX ? names[effect]:pitchName(key),room=Double(b.width)-(drums ? 34:53)
            let long=Double((name as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:11.5,weight:.semibold)]).width)
            text(name,b.minX+28,y,long>room ? max(9,floor(23*room/long)/2):11.5,lit ? ground:white,.semibold,0,false,room+2)
            if drums {text(rosetteDrums[j],b.minX+28,b.midY+8,9,lit ? ground:dim,.medium)}
            else{text(pitchName(key),b.maxX-6,b.midY,9.5,lit ? ground:dim,.medium,1,true)}
            zone(b,"Play "+(t.visualFX ? t.effectLabel(key):pitchName(key))+" · Shift for a softer hit · Records when armed",resizeAt:nil){_,first in
                if first {e.selectLane(self.row);e.press(self.row,key,self.shift ? 0.46:1,"plugin")}
            }
        }
        if t.fx==clonesFX {rigDeck(Self.rigTop)}
        text(hint.isEmpty ? (e.learning != nil ? "Move a control on your MIDI device to link it":"The keys on the pads play whichever device is selected"):hint,14,bounds.height-14,10.5,dim,.medium,0,false,w-28)
    }
}

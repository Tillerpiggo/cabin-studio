import AppKit
import AVFoundation
import UniformTypeIdentifiers

typealias R=CGRect
typealias P=CGPoint
typealias Action=()->Void
struct Zone {
    var rect:R, help:String
    var action:(P,Bool)->Void
    var resizeAt:((P)->Bool)?
}
struct EditSnapshot {
    var project:Project,lane:Int,notes:Set<UUID>,regions:Set<RegionKey>,noteFocus:Bool
    var picked=Pick.none
}
final class Editor:NSView {
    var p=Project.beat()
    var scene=Scene(.beat()) {didSet{duo.serial &+= 1}}
    let duo=Duo(),deck=KeyDeck()
    var audio=Audio(),midi=Midi()
    var selected=0,bar=0,all=true,playing=false,record=false,perform=false,automate=false
    var songClock=SongClock()
    var pos=0.0,speed=1.0,live=[Double](repeating:-10,count:3),lastTick=0.0
    var history=[EditSnapshot](),future=[EditSnapshot](),saved=Project.beat(),file:URL?
    var roll=true,compactMixer=false
    var arranging=true, follow=true, clicks=1
    // Tracks over the full height. The view that floats meanwhile goes when it ends.
    var maximized=false {didSet{if !maximized {sinkStage()}}}
    var wheelDelta=P.zero,wheelAnchor=P.zero,wheelMods=NSEvent.ModifierFlags()
    var trackFraction=0.0,pitchFraction=0.0,navigationUntil=0.0
    var endPreview:Int?,endGrab=0.0,endLowerBound=1,endStartedFit=false,dragStart=0.0
    var zoneClip:R?,upperZones=0
    var rollStart=0.0,rollLength=0.0,rollFollow=true,endInPiano=false
    var manualRow:Double?,dismissTravel=0.0,lastDismissScroll=0.0,scrollLockUntil=0.0
    var gestureInPiano:Bool?,gestureOnHeader=false
    var noteGrid=NoteGrid.saved
    var viewStart=0.0, viewLength=0.0
    var regionRows=[[MIDIRegion]](),regionDrag:RegionDrag?,trackBox:TrackBox?
    var regionKeys=Set<RegionKey>() {didSet{if oldValue != regionKeys {trackCache=nil};if !regionKeys.isEmpty {unpick()}}}
    var strips=[Strip](), folded=Set<UUID>(),openControls=Set<Int>()
    // What Delete acts on when it is not a note or a region. See Direct.swift.
    var picked=Pick.none {didSet{if picked != oldValue {showPick(oldValue)}}}
    var direct=Direct()
    var activeMenu:StudioMenu?,nesting=0
    var cachedSelection=Set<UUID>()
    var trackCache:Plate?, cacheLayout=[Double]()
    var tails=[Held](),padFlashes=[(row:Int,start:Double,velocity:Double,serial:Int)]()
    var loomKicks=0,murmurTurns=0
    var grips=[Grip](),coast=0.0,coastSpeed=0.0
    var held=[Held](), trackTop=0,low=60, scrollTravel=0.0
    var previousLayout=[Double]()
    var libraryWidth:Double?,inspectorWidth:Double?
    var helixLiveStart:Double?,strikes=0
    var previewWindow:NSPanel?,stageWindow:NSPanel?,floater:NSPanel?,splitBefore:Double?,splitFloat=false
    var typingPanel:TypingPanel?
    var home:HomeView?,leftHome=false
    var typing:TypingKeys? {typingPanel?.isVisible==true ? typingPanel?.keys:nil}
    var selection=Set<UUID>() {didSet{if !selection.isEmpty {unpick()}}}
    var initialSelection=Set<UUID>(),commandHeld=false,selectTool=true,dragChanged=false
    var marquee:R?,dock=true,splitHeight:Double?,stageSplit:Double?
    // Explicit fits and pitch zoom set a new range. Resizing instead keeps
    // a continuous top pitch and points-per-semitone, even at the MIDI edges.
    var fixedPitches:(top:Double,step:Double)?
    var pitchRows=0.0 {didSet{fixedPitches=nil}}
    var noteOriginOffset=0.0
    var noteFocus=false
    var noteCopies=[UUID:UUID]()
    var overGrip=false
    // Boards: knobs, slots, meters and the windows that carry them.
    var knobStart=0.0,knobOrigin=P(x:-9e4,y:0),learning:Knob?
    var menuZones=[(rect:R,open:(NSEvent)->Void)](),meterSpots=[(rect:R,track:Int?)]()
    var slotMap=[ObjectIdentifier:[(lane:Int,rect:R)]]()
    var plugins=[UUID:PluginPanel](),mixerPanel:MixerPanel?,rackTop=0
    var audioLevels=[0.0,0.0],gated=false
    let levels=MeterBank()
    var nameField:NSTextField?,naming:UUID?
    // Everyday tools: metronome, loop area, clipboard and controllers.
    var clickOn=false,countIn=false,taps=[Double]()
    // Beats left before recording starts. The song waits until it reaches 0.
    var lead=0.0 {didSet{if lead==0 && oldValue>0 {display.count.isHidden=true}}}
    var carry:Carry?
    // Notes recorded since the project opened, and those not quantized yet.
    var takes=Set<UUID>(),pendingTakes=Set<UUID>(),quantizeRect=R.zero
    var cycleFrom:Double?,cycleBase:LoopArea?,cycleMoved=false,cyclePiano=false
    var smallFrame:R?
    var clip:Clipping?,turned=[Knob:Double](),lastTurn=0.0
    var velocityLane=true,velocityFrom=0.0,velocityBase=[UUID:Double]()
    var shelf=0,shelves=Shelves(),recentChanged:(()->Void)?
    var noteDrag:Pitch?,resizeNote=false,option=false
    var clipboard:BarSlice?
    var zones=[Zone](),drag:Zone?,pointer=P(x:-1,y:-1),origin=P.zero,shift=false
    var drawing=true,lastCell = -1, startValue=0.0
    var overviewCache:Plate?,overviewWidth=0.0
    var thumbs=[CGImage]() {didSet{thumbCache.removeAll()}}
    var thumbCache=[ThumbKey:CGImage]()
    var paintPane:Pane?,hoverPane=Pane.top,hoverRects=[[R]](repeating:[],count:4),drawnHint:String?
    var knobDrag=false,drawnKit=false
    let display=LiveDisplay(),index=EditIndex()
    var previewRevision=0 {didSet{display.reel.revision=previewRevision}}
    var printingFrame=false
    var pianoZones=0,dividerZones=0
    var hudTime=0.0,meterTime=0.0
    var timer:Timer?, movie:Movie?,progress=0.0,importing:Importer?
    var modelThumbs=[String:CGImage](),modelAsked=Set<String>()
    var notice="",until=0.0
    var now:Double {ProcessInfo.processInfo.systemUptime}
    override var isFlipped:Bool{true}
    override var acceptsFirstResponder:Bool{true}
    var dirty:Bool {p != saved}
    var accentColor:Int{tones[p.tracks[selected].color]}
    var width:Double{bounds.width}
    var height:Double{bounds.height}
    var side:Double{clamp(libraryWidth ?? min(258,floor(width*0.18)),216,min(width-790,342))}
    var right:Double{clamp(inspectorWidth ?? min(304,floor(width*0.205)),245,min(365,width-side-421))}
    var top:Double{62}
    var stageMin:Double {docked ? 296:410}
    var stageLimit:Double {max(stageMin,height-(docked ? 345+audioHeight:arranging ? 236+audioHeight:230))}
    var bottom:Double{
        if arranging {
            if tracksOnly {return top}
            if let y=stageSplit {return clamp(y,stageMin,stageLimit)}
            if docked {
                let pads=p.tracks[selected].visualFX,rows=Double(min(rowCount,pads ? 4:6))*(height>=860 && !pads ? 37:28)
                let room=height-143-audioHeight-(pads ? Self.padDock:minimumRoll)-rows
                return clamp(min(max(355,height*0.4),room),stageMin,stageLimit)
            }
            return max(410,height-min(490,max(285,height*0.41,Double(strips.count)*31+143+audioHeight)))
        }
        if let y=stageSplit {return clamp(y,stageMin,stageLimit)}
        return p.tracks.count>3 ? max(442,height-clamp(round(height*0.39),280,430)):height-clamp(round(height*0.315),236,322)}
    var stage:R{R(x:side+right,y:top,width:width-side-right,height:bottom-top)}
    func setup(_ startAudio:Bool=true){
        installDisplay()
        p=p.forEditing();saved=p
        sync()
        if startAudio {
            audio.open{ [weak self] in self?.silent($0)}
            midi.tap={ [weak self] r,k,v in self?.incoming(r,k,v) }
            midi.turn={ [weak self] ch,n,v in self?.controller(ch,n,v) }
            clickOn=UserDefaults.standard.bool(forKey:"Metronome");setClick(audio.mixer,clickOn)
            // On until it is switched off. The tests turn it on themselves.
            countIn = !CommandLine.arguments.contains("--screens") && (UserDefaults.standard.object(forKey:"CountIn") as? Bool ?? true)
            midi.changed={ [weak self] in self?.repaint(.footer) }
            midi.start()
            let clock=Timer(timeInterval:1/60,repeats:true){[weak self] _ in self?.tick()}
            RunLoop.main.add(clock,forMode:.common);timer=clock
        }
        registerForDraggedTypes([.fileURL])
    }
    func sync(){
        previewRevision &+= 1
        checkHaul()
        var next=min(selected,p.tracks.count-1)
        if p.tracks[next].gone==true {next=p.shown.first ?? next}
        if next != selected || scene.project.tracks.indices.contains(next) && scene.project.tracks[next].midi?.id != p.tracks[next].midi?.id {
            selection=[];pitchRows=0
        }
        selected=next
        for r in p.tracks.indices {
            guard !index.knows(p,r),var m=p.tracks[r].midi,let clips=m.regions else{continue}
            var changed=false
            for c in clips where c.repeats {
                for i in m.notes.indices where m.notes[i].start>=c.sourceEnd && m.notes[i].start<c.end {
                    m.notes[i].start=c.source(m.notes[i].start);changed=true
                }
            }
            if changed {p.tracks[r].midi=m}
        }
        if p.hasRegions {p.version=max(p.version,4)}
        if p.usesFX {p.version=5}
        p.trimLoopArea()
        rebuildRegions()
        if !selection.isEmpty,let rest=index.left(of:selection,in:selected) {selection=rest}
        if picked != .none {picked=valid(picked)}
        rebuildStrips()
        trackCache=nil;overviewCache=nil
        constrainWindow()
        scene=Scene(p,audio.clip,index)
        index.send(scene,audio.mixer,held)
        for h in held {
            if let r=p.tracks.firstIndex(where:{$0.midi?.id==h.lane}),p.enabled(r),p.tracks[r].patch>=0 {continue}
            keyBass(audio.mixer,bassToken(h.event.id),0,0,0,0)
        }
        if pos>=p.length {seek(0)}
        bar=clamp(bar,0,p.bars-1)
        window?.title="\(file?.deletingPathExtension().lastPathComponent ?? p.name)  —  Cabin Studio"
        window?.isDocumentEdited=dirty
        typing?.needsDisplay=true
        refreshPlugins()
        invalidate()
    }
    func invalidate(){
        display.pending=true;redraw()
    }
    var snapshot:EditSnapshot {
        EditSnapshot(project:p,lane:selected,notes:selection,regions:regionKeys,noteFocus:noteFocus,picked:picked)
    }
    func checkpoint(){
        if history.last?.project != p {history.append(snapshot);if history.count>120 {history.removeFirst()}}
        future.removeAll()
    }
    func edit(_ action:(inout Project)->Void){
        checkpoint();action(&p);sync()
    }
    func restore(_ redo:Bool=false){
        guard let q=(redo ? future:history).last else{return}
        do {try audio.load(q.project)}catch{errorPanel(error);return}
        if redo {history.append(snapshot);future.removeLast()}else{future.append(snapshot);history.removeLast()}
        drag=nil;noteDrag=nil;regionDrag=nil;marquee=nil;trackBox=nil;cycleFrom=nil;dropGesture()
        regionKeys=[];selection=[];picked = .none;keepCurves{p=q.project};sync()
        // A step can fall between playing a note and quantizing it.
        pendingTakes=takes;settleTakes(true)
        if p.tracks.indices.contains(q.lane) && (!q.notes.isEmpty || !q.regions.isEmpty || q.picked != .none) {
            if selected != q.lane {selectLane(q.lane)}
            selection=q.notes.intersection(p.tracks[selected].midi?.notes.map{$0.id} ?? [])
            regionKeys=q.regions.filter{regionRows.indices.contains($0.lane) && regionRows[$0.lane].contains($0.clip)}
        }
        noteFocus=q.noteFocus
        if q.picked != .none {picked=valid(q.picked)}
        redraw()
    }
    func message(_ s:String){notice=s;until=now+3;redraw()}
    func silent(_ e:Error){
        if playing {stop()}
        errorPanel(e)
    }
    func errorPanel(_ e:Error){
        let alert=NSAlert(error:e);alert.runModal()
    }
    // Damage from a live hit outlasts the hit while Rift builds up.
    func memory(_ h:Held)->Double {
        h.source==nil && p.tracks.contains{$0.midi?.id==h.lane && $0.riftKeeps} ? riftMemory:6
    }
    func tick(){
        let clock=now
        glide(clamp(clock-lastTick,0.001,0.05))
        let previousStart=viewStart,previousRoll=rollStart
        if lead>0 {lead=leadOf(audio.mixer)}
        if playing {
            pos=lead>0 ? positionOf(audio.mixer):songClock.read(positionOf(audio.mixer),clock,rate:beatRate,turn:p.turn,end:p.length)
            if record && !p.loops && !p.score && p.bars<512 && pos>=p.length-0.25 && pos<p.length {
                edit{$0.bars+=1}
            }
            if !p.loops && pos>=p.length {stop();return}
            settleTakes()
            if drag==nil {bar=min(p.bars-1,Int(pos/4));revealPlayhead(following:true)}
        }
        let decaying = coastPassage(clamp(clock-lastTick,0.001,0.05)) || !tails.isEmpty || !padFlashes.isEmpty
        tails.removeAll{(clock-($0.released ?? $0.started))*beatRate>memory($0)}
        if playing || (held.isEmpty && tails.isEmpty) {helixLiveStart=nil}
        padFlashes.removeAll{(clock-$0.start)*beatRate>(p.tracks[$0.row].riftKeeps ? riftMemory:6)}
        let active=playing || decaying || !held.isEmpty || live.contains(where:{(clock-$0)*beatRate<5}) || live.contains(where:{(lastTick-$0)*beatRate<5})
        display.reel.moving=active
        if active {
            display.pending=true
            if previousStart != viewStart || previousRoll != rollStart || (!perform && !arranging) {redraw()}
            if !perform && clock>=hudTime {
                hudTime=clock+(clock<navigationUntil ? 1.0/15:1.0/24)
                updateMeters()
                if !openControls.isEmpty && clock>=navigationUntil && arranging {
                    display.panels |= 1;needsDisplay=true
                }
            }
            updateCursors()
        }
        if display.refine != 0 && clock>=navigationUntil {
            display.panels |= display.refine;display.refine=0;display.motionCost=0
            needsDisplay=true
        }
        applyControllers()
        tickGates()
        if display.pending {requestPreview()}
        tickKeys()
        if until>0 && until<clock {until=0;repaint(.footer)}
        if clock>=meterTime {meterTime=clock+1.0/24;tickMeters()}
        lastTick=clock
    }
    func seek(_ beat:Double){
        previewRevision &+= 1;lead=0
        if !held.isEmpty {release()}
        helixLiveStart=nil;tails=[];padFlashes=[];grips=[];coast=0;coastSpeed=0
        pos=clamp(beat,0,p.length-0.0001);bar=min(p.bars-1,Int(pos/4))
        if drag==nil {revealPlayhead()}
        songClock.reset();transport(audio.mixer,pos,playing);typing?.needsDisplay=true;live=[-10,-10,-10];invalidate()
    }
    func play(countIn beats:Double=0){
        // The transport waits at the playhead until the output opens.
        if !playing && !audio.opening && !audio.engine.isRunning {
            audio.open{ [weak self] in self?.silent($0)}
        }
        if !held.isEmpty {release()}
        if !playing,let a=p.cycle,!a.contains(pos) {seek(a.start)}
        freePassage()
        previewRevision &+= 1;retime{playing.toggle()}
        if !playing {record=false;settleTakes(true)}
        songClock.reset();transport(audio.mixer,pos,playing)
        // Straight after the start, before any of the song can be heard.
        lead=playing ? beats:0
        if lead>0 {leadIn(audio.mixer,lead)}
        typing?.needsDisplay=true;invalidate()
    }
    func stop(){playing=false;record=false;seek(0);settleTakes(true)}
    func arm(){
        // During the countdown nothing is recorded yet, so R calls it off.
        if record && lead>0 {play();message("Recording cancelled");return}
        if record {release()}
        record.toggle()
        if record && !playing {
            play(countIn:countIn ? 4:0)
            if countIn {message("Recording to \(p.tracks[selected].name) after the countdown · R to cancel")}
        }
        typing?.needsDisplay=true;redraw()
    }
    func trigger(_ r:Int,_ v:Double){
        guard p.tracks[r].gone != true else{message("\(drumNames[r]) was deleted · Track > Add Drum Tracks brings it back");return}
        if !folded.isEmpty {
            let before=folded.count
            folded.subtract(p.lineage(.lane(r)))
            if folded.count != before {rebuildStrips()}
        }
        selectLane(r)
        if p.enabled(r) {
            if p.tracks[r].audibleBass {
                if !record {keyBass(audio.mixer,1,Float(hertz(bassKeys[r])),Float(v*p.tracks[r].volume),Float(0.42*60/p.tempo),0)}
            }else if let drum=p.tracks[r].kitVoice {
                strikePan(audio.mixer,Int32(drum),Float(v*p.tracks[r].volume),0,0.25,Float(p.tracks[r].pan ?? 0),Int32(r))
            }else if p.tracks[r].patch>=0 && !record {
                keyBass(audio.mixer,1,Float(hertz(drumRoots[r])),Float(v*p.tracks[r].volume),Float(0.25*60/p.tempo),Int32(p.tracks[r].patch))
            }
            panBass(audio.mixer,1,Float(p.tracks[r].pan ?? 0),Int32(r))
            live[r]=now
            if p.tracks[r].instrument>=6 && !record {padFlashes.append((r,now,v,strikeSerial(r,drumRoots[r]) ?? Int(now*7)))}
        }
        if recording {
            let raw=Int((positionOf(audio.mixer)*4).rounded())
            var step=p.loops ? raw%(p.bars*16):min(raw,Int(ceil(p.length*4))-1)
            if let a=p.cycle,raw==Int(a.end*4) {step=Int(a.start*4)}
            edit{$0.tracks[r].paintStep(r,step,v)}
        }
        invalidate()
    }
    func choose(_ i:Int){
        // Rift, Masque and Chroma change the other instruments, so they join them
        // instead of taking their place. Selected still turns a single lane into one.
        let over=overlays.contains(i)
        if over && all {
            if let r=p.tracks.firstIndex(where:{$0.instrument==i}) {openDock(r);redraw()}else{addHelix(i)}
            return
        }
        guard !over || p.rack(stripTrack).isEmpty else{message("Move or remove the effects on \(p.tracks[stripTrack].name) before turning it into \(instruments[i])");return}
        let rows=all ? p.shown.filter{!p.tracks[$0].isFX}:[stripTrack]
        edit {q in for r in rows {q.tracks[r].instrument=i}}
        if i==helixID || i==latticeID || i==rosetteID || i==loomID || i==murmurID || i==solidsID || i==popID || i==passageID || i==textID || Staging.of(i) != nil || over {
            openDock(stripTrack)
            message(p.tracks[stripTrack].drumPads || over ? instruments[i]+" · Silent · Play a drum kit or the pads · Click a row label to remap":instruments[i]+" · Silent · Hold pads to combine effects · Click a row label to remap")
        }
        if i==8 {selectLane(selected);message(typing==nil ? "Seismic · Q W E for three octaves on a MIDI lane · Audio follows your song":"Seismic · Choose Synth or MIDI to play with Musical Typing")}
    }
    func addBar(_ copy:Bool) {
        guard !p.score,p.bars<512 else{message("Use a pattern project to add bars.");return}
        let part=BarSlice(p,bar),dest=p.bars
        edit{q in
            q.bars+=1
            if copy {part.paste(&q,dest)}
        }
        seek(Double(dest*4))
    }
    func clearBar(){
        let b=bar, row=selected, auto=automate
        edit{q in
            if !auto {q.tracks[row].midi?.prepareBar(b);q.tracks[row].midi?.notes.removeAll{Int($0.start/4)==b}}
            for k in b*16..<(b+1)*16 {
            if auto {q.tracks[row].envelope[k]=nil} else {q.tracks[row].hits[k]=nil}
        }}
    }
    // The window as the stage found it, or nil when it was full screen already.
    func keepFrame(){
        if let window,let old=smallFrame,window.frame != old {window.setFrame(old,display:true)}
        smallFrame=nil
    }
    func togglePerformance(){
        guard let window else{return}
        perform.toggle();coverStage();invalidate()
        let full=window.styleMask.contains(.fullScreen)
        if perform {
            // A window that filled the screen before keeps doing so afterwards.
            smallFrame=full ? nil:window.frame
            if !full {window.toggleFullScreen(nil)}
            NSCursor.setHiddenUntilMouseMoves(true)
        }else if full,smallFrame != nil {window.toggleFullScreen(nil)}
    }
    func dismissOK()->Bool {
        if !dirty{return true}
        let a=NSAlert();a.messageText="Save changes to \(p.name)?"
        a.addButton(withTitle:"Save");a.addButton(withTitle:"Cancel");a.addButton(withTitle:"Discard")
        switch a.runModal(){case .alertFirstButtonReturn:return save();case .alertThirdButtonReturn:return true;default:return false}
    }
    func replace(_ q:Project,_ source:URL?=nil) {
        guard dismissOK() else{return}
        do{try q.validate();try audio.load(q)}catch{errorPanel(error);return}
        wheelDelta = .zero;trackFraction=0;pitchFraction=0;endPreview=nil
        typing?.reset()
        stop();drag=nil;noteFocus=false;marquee=nil;noteDrag=nil;trackBox=nil;regionDrag=nil;activeRegion=nil;trackTop=0;history=[];future=[];takes=[];pendingTakes=[];file=source;selected=0;automate=false;all=false
        compactMixer=false;dock=true;pitchRows=0;selection=[];selectTool=true;stageSplit=nil;splitHeight=nil
        arranging=true;maximized=false;openControls=[];folded=[];picked = .none;direct=Direct()
        viewStart=0;viewLength=0;follow=true;roll=true
        rollStart=0;rollLength=0;rollFollow=true;manualRow=nil;endInPiano=false
        gestureInPiano=nil;dismissTravel=0;scrollLockUntil=0;rackTop=0;learning=nil
        for panel in plugins.values {panel.close()}
        speed=1;mixSpeed(audio.mixer,1)
        p=q.forEditing()
        if p.shown.isEmpty {p.addDrums()}
        saved=p
        if p.tracks.contains(where:{$0.visualFX}) {
            for g in p.groups where g.name=="Drum kit" && p.members(g.id).allSatisfy({p.tracks[$0].mute}) {folded.insert(g.id)}
        }
        if height>=875 {
            openControls=Set(q.tracks.indices.filter{q.tracks[$0].curves != nil || !q.tracks[$0].envelope.isEmpty})
        }
        sync()
        activeMenu?.close()
        let first=p.tracks.count>3 && p.name != "Supernova" && p.name != "Eventide" ? 3:0
        openDock(p.tracks[first].gone==true ? p.shown[0]:first)
        if let source {Library.remember(source)}
        closeHome()
    }
    func remember(_ url:URL) {
        guard !CommandLine.arguments.contains("--screens") else{return}
        let list=[url.path]+(UserDefaults.standard.stringArray(forKey:"RecentProjects") ?? []).filter{$0 != url.path}
        UserDefaults.standard.set(Array(list.prefix(12)),forKey:"RecentProjects");recentChanged?()
    }
    func demo() {do {replace(try Project.song())}catch{errorPanel(error)}}
    @discardableResult func save(_ saveAs:Bool=false)->Bool {
        var dest=saveAs ? nil:file
        if dest==nil {
            let panel=NSSavePanel();panel.nameFieldStringValue=p.name+".cabin"
            panel.allowedContentTypes=[UTType(filenameExtension:"cabin") ?? .data]
            guard panel.runModal() == .OK else{return false}
            dest=panel.url
        }
        guard let url=dest else{return false}
        do {
            try p.write(url)
            saved=p;file=url;Library.remember(url);remember(url);sync();message("Saved \(url.lastPathComponent)");return true
        }catch{errorPanel(error);return false}
    }
    func open(_ media:Bool=false) {
        let panel=NSOpenPanel()
        panel.allowedContentTypes=media ? [.audio,UTType(filenameExtension:"mid")!] : [UTType(filenameExtension:"cabin") ?? .data,.json]
        if panel.runModal() == .OK,let url=panel.url{load(url)}
    }
    func load(_ url:URL){
        do {
            switch url.pathExtension.lowercased() {
            case "cabin","json":replace(try Project.read(url),url);if file==url {remember(url)}
            case "mid","midi":try insert(readMIDI(url))
            case let kind where Importer.kinds.contains(kind):importModel(url)
            default:
                let auto=untouched
                var q=p;q.music=url.path
                if auto {
                    q.kit=0;q.backing=0.9
                    if q.name=="Seismic" {
                        for i in q.tracks.indices where q.tracks[i].instrument==8 {q.tracks[i].bassMode=2}
                    }
                }
                try audio.load(q)
                stop()
                q.detected=audio.clip?.estimate()
                if let detected=q.detected {q.tempo=detected;q.manual=nil}
                if !q.score,let clip=audio.clip {
                    let bars=min(512,Int(ceil(clip.duration*q.tempo/240)))
                    let initial=q.bars
                    if bars>initial {
                        for r in 0..<3 where auto {
                            let pattern=q.tracks[r].midi?.notes ?? []
                            for i in 1...((bars-1)/initial) {
                                let offset=Double(i*initial*4)
                                for n in pattern where n.start+offset<Double(bars*4) {q.tracks[r].midi?.notes.append(n.shifted(offset))}
                            }
                        }
                        q.bars=bars
                    }
                }
                checkpoint();p=q;sync();showTracks(fit:true)
                maximized=false;openDock(selected)
                message(q.detected.map{"Detected "+bpmText($0)+" BPM · Grid updated"} ?? "No steady pulse found · Grid preserved")
            }
        }catch{errorPanel(error)}
    }
    func detach(){
        let name=audio.url?.deletingPathExtension().lastPathComponent ?? "the audio"
        var q=p;q.music="";q.detected=nil;q.kit=0.9
        try? audio.load(q);checkpoint();p=q;sync()
        message("Took \(name) out of the song · The file stays · ⌘Z to undo")
    }
    override func draggingEntered(_ sender:NSDraggingInfo)->NSDragOperation{.copy}
    override func performDragOperation(_ sender:NSDraggingInfo)->Bool{
        guard let url=NSURL(from:sender.draggingPasteboard) as URL? else{return false}
        closeHome()
        // A model dropped on an Exhibit takes the place of what stands there.
        if Importer.reads(url),let r=effectTarget(convert(sender.draggingLocation,from:nil)),p.tracks[r].instrument==exhibitID,p.tracks[r].fx==nil {importModel(url,into:r)}else{load(url)}
        return true
    }
    func export(){
        if let movie {movie.cancel();return}
        let panel=NSSavePanel();panel.allowedContentTypes=[.mpeg4Movie];panel.nameFieldStringValue=p.name+".mp4"
        let area=ExportArea(p)
        panel.accessoryView=area.view;panel.delegate=area
        guard panel.runModal() == .OK,let url=panel.url,let range=area.range else{return}
        let job=Movie(),snap=scene,clip=audio.clip,fps=area.fps
        UserDefaults.standard.set(fps,forKey:"ExportRate")
        movie=job;progress=0;redraw()
        DispatchQueue.global(qos:.userInitiated).async{
            do {
                let n=try job.write(snap,clip,to:url,fps:fps,range:range){ v in DispatchQueue.main.async{self.progress=v;self.redraw()} }
                DispatchQueue.main.async{self.message("Exported \(url.lastPathComponent) · all \(n) frames at \(fps) fps")}
            }catch{
                DispatchQueue.main.async{if !job.cancelled{self.errorPanel(error)}else{self.message("Export cancelled")}}
            }
            DispatchQueue.main.async{self.movie=nil;self.redraw()}
        }
    }
    override func keyDown(with e:NSEvent){
        wheelDelta = .zero
        if carry?.moved==true {
            if e.keyCode==53 {dropCarry()}
            return
        }
        if trackBox != nil {
            if e.keyCode==53 {drag=nil;finishTrackBox(cancel:true)}
            return
        }
        if marquee != nil {
            if e.keyCode==53 {selection=initialSelection;marquee=nil;drag=nil;redraw()}
            return
        }
        if regionDrag != nil {
            if e.keyCode==53 {regionDrag=nil;drag=nil;until=0;constrainWindow();redraw()}
            return
        }
        if haul != nil {
            if e.keyCode==53 {_=cancelGesture();message("Nothing moved")}
            return
        }
        if e.keyCode==53 && cancelGesture() {return}
        if e.keyCode==53 && !regionKeys.isEmpty && selection.isEmpty {activeRegion=nil;redraw();return}
        if e.keyCode==53 && endPreview != nil {endPreview=nil;drag=nil;constrainWindow();redraw();return}
        if e.keyCode==53 && picked != .none && !playing && !perform {
            // The track on show looks the same without its pick, so Escape goes on.
            let quiet=picked == .rows([p.tracks[selected].midi?.id ?? UUID()])
            choose(.none);if !quiet {return}
        }
        if !perform && (e.keyCode==51 || e.keyCode==117) {if !e.isARepeat {deletePicked()};return}
        if e.modifierFlags.contains(.command){super.keyDown(with:e);return}
        if !perform,(123...126).contains(e.keyCode),arrow(e.keyCode,e.modifierFlags) {return}
        guard !e.isARepeat else{return}
        if typing?.handle(e)==true {return}
        let key=e.charactersIgnoringModifiers?.lowercased() ?? ""
        if !perform {
            switch key {
            case "0":if docked {fitPart()}else{showTracks(fit:true)};return
            case "=","+":zoomTimeline(2);return
            case "-":zoomTimeline(0.5);return
            case "g":expandTracks();return
            default:break
            }
            if e.keyCode==48 {toggleEditor();return}
            if e.keyCode==53 && !selection.isEmpty {selection=[];invalidate();return}
            if e.keyCode==53 && arranging && maximized {expandTracks();return}
        }
        if p.tracks[selected].visualFX,let c=key.first,let i=helixKeys.firstIndex(of:c) {
            press(selected,p.tracks[selected].padKey(i),e.modifierFlags.contains(.shift) ? 0.46:1,"k\(e.keyCode)");redraw();return
        }
        if isPart,p.tracks[selected].instrument==8,let j=["q","w","e"].firstIndex(of:key) {
            if p.tracks[selected].bassSource==2 {
                message("Audio follows the backing track · Choose Synth or MIDI to play notes");return
            }
            press(selected,bassKeys[j],1,"k\(e.keyCode)");return
        }
        if (docked || isPart),let c=key.first,let i=pianoLetters.firstIndex(of:c){
            press(selected,min(127,low+[0,2,4,5,7,9,11,12,14,16][i]),e.modifierFlags.contains(.shift) ? 0.45:0.95,"k\(e.keyCode)")
            return
        }
        if let r=keys.firstIndex(of:key.uppercased()) {trigger(r,e.modifierFlags.contains(.shift) ? 0.48:1);return}
        switch e.keyCode {
        case 53:if perform {togglePerformance()}else{stop()}
        case 36,76:seek(0)
        case 49:play()
        case 123:seek(pos-0.25)
        case 124:seek(pos+0.25)
        default:
            switch key {
            case "r":arm()
            case "f":togglePerformance()
            case "l":toggleLoop()
            case "k":toggleClick()
            case "t":tapTempo()
            case "[":seek(Double(max(0,bar-1)*4))
            case "]":seek(Double(min(p.bars-1,bar+1)*4))
            default:super.keyDown(with:e)
            }
        }
    }
    override func updateTrackingAreas(){
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect:.zero,options:[.activeInKeyWindow,.mouseMoved,.mouseEnteredAndExited,.inVisibleRect],owner:self))
    }
    override func mouseMoved(with e:NSEvent){
        let previous=pointer
        guard home==nil else{return}
        pointer=convert(e.locationInWindow,from:nil)
        guard !perform else{return}
        let grip=zones.last{$0.rect.contains(pointer)}?.resizeAt?(pointer) ?? false
        if grip {NSCursor.resizeLeftRight.set()}
        else if overGrip {NSCursor.arrow.set()}
        overGrip=grip
        refreshHover(previous)
    }
    override func mouseExited(with e:NSEvent){
        guard drag==nil else{return}
        if overGrip {NSCursor.arrow.set();overGrip=false}
        let previous=pointer
        pointer=P(x:-1,y:-1);refreshHover(previous)
    }
    override func mouseDown(with e:NSEvent){
        // A double click on the projects screen closes it with the first click.
        // The second must not press what was underneath, such as Export.
        if leftHome && e.clickCount>1 {return}
        leftHome=false
        if perform {if e.clickCount==2 {togglePerformance()};return}
        window?.makeFirstResponder(self)
        wheelDelta = .zero;dragStart=now;knobDrag=false
        clicks=e.clickCount;commandHeld=e.modifierFlags.contains(.command)
        pointer=convert(e.locationInWindow,from:nil);origin=pointer;option=e.modifierFlags.contains(.option);shift=e.modifierFlags.contains(.shift)
        beginGesture()
        drag=zones.last{$0.rect.contains(pointer)}
        let event=NSApp.currentEvent
        drag?.action(pointer,true);endPress(event);redraw()
    }
    override func flagsChanged(with event:NSEvent){
        if !optionChanged(event.modifierFlags.contains(.option)) {super.flagsChanged(with:event)}
    }
    override func mouseDragged(with e:NSEvent){
        pointer=convert(e.locationInWindow,from:nil)
        if trackBox != nil {updateTrackBox(pointer);return}
        option=e.modifierFlags.contains(.option)
        if regionDrag != nil {updateRegion(pointer);showBadge();return}
        drag?.action(pointer,false);showBadge()
        if marquee != nil && docked {refreshTimeline(true)}else if !knobDrag {redraw()}
    }
    override func mouseUp(with e:NSEvent){
        pointer=convert(e.locationInWindow,from:nil)
        finishCarry(pointer);finishCycle();finishTrackBox();finishRegion();finishEndDrag()
        window?.invalidateCursorRects(for:self);release("bassPad");release("helixPad")
        if haul != nil {finishHaul()}else{finishSlot(pointer)}
        endGesture();drag=nil;noteDrag=nil;marquee=nil;redraw()
    }
    let rasterUI = !CommandLine.arguments.contains("--screens")
    override var wantsUpdateLayer:Bool {rasterUI}
    override var isOpaque:Bool {true}
    override func updateLayer(){updateBacking()}
    override func draw(_ rect:NSRect){drawEditor(rect)}
}

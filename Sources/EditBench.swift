import AppKit

// `--bench --only studio --giant`: what a person waits for in the editor, through
// native mouse events and the real panes. One number is one event together with
// everything it repaints, the longest the main thread is held between two chances
// to show something. `--huge` is 128 tracks and 200,000 notes, `--dense` a few
// tracks with 50,000 notes each. `--spin note` repeats one gesture for ten seconds
// instead, so that `sample` can see where its time goes.
//
// Other programs can take the processor away in the middle of an event, so the
// time this thread really worked is listed beside the time on the wall.
private func worked()->Double {Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID))/1e6}
final class Stopwatch {
    var rows=[(name:String,wall:[Double],work:[Double])]()
    // Tells a test which event is next.
    var begin:((String)->Void)?
    func lap(_ name:String,_ body:()->Void) {
        begin?(name)
        let a=benchClock(),b=worked()
        autoreleasepool(invoking:body)
        let work=worked()-b,wall=1000*(benchClock()-a)
        if let i=rows.firstIndex(where:{$0.name==name}) {rows[i].wall.append(wall);rows[i].work.append(work)}
        else {rows.append((name,[wall],[work]))}
    }
    func report() {
        print("                               events    median      p95    worst   | worked: median    worst")
        for r in rows {
            let a=r.wall.sorted(),b=r.work.sorted(),n=a.count
            print(String(format:"%-30@ %6d %9.2f %8.2f %8.2f   | %14.2f %8.2f",r.name as NSString,n,a[n/2],a[min(n-1,n*95/100)],a[n-1],b[n/2],b[n-1]))
        }
        fflush(stdout)
    }
}
func benchStudio(_ projects:[Project])throws {
    _=NSApplication.shared
    let w=NSWindow(contentRect:R(x:0,y:0,width:1440,height:950),styleMask:[.titled],backing:.buffered,defer:false)
    w.colorSpace = .sRGB
    for p in projects {
        print("— studio: \(p.name) · \(p.tracks.count) tracks · \(p.tracks.reduce(0){$0+($1.midi?.notes.count ?? 0)}) notes · \(p.bars) bars");fflush(stdout)
        let watch=Stopwatch(),e=Editor(frame:R(x:0,y:0,width:1440,height:950))
        w.contentView=e;e.wantsLayer=true
        e.setup(false)
        if let i=CommandLine.arguments.firstIndex(of:"--spin"),i+1<CommandLine.arguments.count {
            e.spin(p,CommandLine.arguments[i+1]);continue
        }
        try e.studio(p,watch)
        watch.report()
    }
}
extension Editor {
    func studio(_ q:Project,_ watch:Stopwatch)throws {
        guard let window else{return}
        func paint() {
            guard needsDisplay || display.panels != 0 else{return}
            needsDisplay=false;updateLayer()
        }
        func rest(_ seconds:Double) {RunLoop.main.run(until:Date(timeIntervalSinceNow:seconds))}
        func mouse(_ kind:NSEvent.EventType,_ at:P,_ mods:NSEvent.ModifierFlags=[]) {
            let ev=NSEvent.mouseEvent(with:kind,location:convert(at,to:nil),modifierFlags:mods,timestamp:now,windowNumber:window.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
            switch kind {
            case .leftMouseDown:mouseDown(with:ev)
            case .leftMouseDragged:mouseDragged(with:ev)
            case .mouseMoved:mouseMoved(with:ev)
            default:mouseUp(with:ev)
            }
        }
        func click(_ name:String,_ at:P) {
            watch.lap(name){mouse(.leftMouseDown,at);paint()}
            watch.lap(name){mouse(.leftMouseUp,at);paint()}
        }
        func drag(_ name:String,_ a:P,_ b:P,_ steps:Int=24)throws {
            watch.lap(name){mouse(.leftMouseDown,a);paint()}
            for i in 1...steps {
                let u=Double(i)/Double(steps)
                watch.lap(name){mouse(.leftMouseDragged,P(x:a.x+(b.x-a.x)*u,y:a.y+(b.y-a.y)*u));paint()}
            }
            watch.lap(name+", release"){mouse(.leftMouseUp,b);paint()}
        }
        func missing(_ what:String)->Problem {Problem("The studio bench found no \(what)")}
        func center(_ help:String)throws->P {
            guard let r=zones.last(where:{$0.help==help})?.rect else{throw missing(help)}
            return P(x:r.midX,y:r.midY)
        }

        // Open and save, through a file.
        let file=URL(fileURLWithPath:"build/bench-studio.cabin")
        try benchSave(q,file)
        saved=p
        for _ in 0..<3 {
            var read:Project?
            watch.lap("open: read the file"){read=try? benchOpen(file)}
            guard let read else{throw missing("project in \(file.path)")}
            watch.lap("open: into the editor"){replace(read);paint()}
        }
        until=0;redraw();paint()
        let start=p,controls=openControls

        // Tracks.
        let names=strips.indices.filter{strips[$0].track != nil && strips[$0].parameter==nil}
        for k in names.prefix(10) {
            ensureRow(strips[k].track!);redraw();paint()
            click("select a track",P(x:side*0.5,y:laneStart+(Double(k)+0.5-stripOffset)*arrangementRow))
        }
        // A lane with plenty of notes, and the piano roll at a readable zoom.
        guard let r=p.tracks.indices.filter({$0>=3 && !p.tracks[$0].isFX && !(p.tracks[$0].midi?.notes.isEmpty ?? true)}).max(by:{p.tracks[$0].midi!.notes.count<p.tracks[$1].midi!.notes.count}) else{throw missing("notes")}
        for _ in 0..<5 {
            watch.lap("hide the piano roll"){closeDock();paint()}
            watch.lap("open the piano roll"){openDock(r);paint()}
        }
        let notes=p.tracks[r].midi!.notes.sorted{$0.start<$1.start}
        rollLength=min(32,p.length);rollStart=floor(notes[notes.count/2].start/4)*4;rollFollow=false;constrainWindow();redraw();paint()
        func spot(_ n:Pitch)->P {
            P(x:timelineX+(n.start+min(0.05,n.duration*0.3)-rollStart)*rollScale,y:keyArea.maxY-(Double(n.pitch)+0.5-keyOffset)*pitchStep)
        }
        guard let held=p.tracks[r].midi!.notes.last(where:{keyArea.insetBy(dx:80,dy:20).contains(spot($0))}) else{throw missing("note on screen")}
        try drag("drag one note",spot(held),P(x:spot(held).x+rollScale*3,y:spot(held).y-pitchStep*3))
        guard p != start else{throw missing("moved note")}
        restore();paint()
        let near=notes.sorted{abs($0.start-held.start)<abs($1.start-held.start)}.prefix(500)
        selection=Set(near.map(\.id)).union([held.id]);noteFocus=true;redraw();paint()
        try drag("drag 500 notes",spot(held),P(x:spot(held).x+rollScale*3,y:spot(held).y))
        guard p != start else{throw missing("moved notes")}
        restore();paint()
        let grid=keyArea,corner=P(x:grid.minX+30,y:grid.minY+6)
        if let empty=(0..<40).map({P(x:corner.x+Double($0)*9,y:corner.y)}).first(where:{pt in zones.last{$0.rect.contains(pt)}?.resizeAt?(pt) != true}) {
            try drag("select notes with a box",empty,P(x:grid.maxX-60,y:grid.maxY-10))
        }
        selection=[];redraw();paint()

        // One region, then the same in the arrangement's other gestures.
        ensureRow(r);redraw();paint()
        func lane(_ r:Int,_ beat:Double)->P {
            let k=strips.firstIndex{$0.track==r && $0.parameter==nil} ?? 0
            return P(x:timelineX+(beat-viewStart)*beatScale,y:laneStart+(Double(k)+0.5-stripOffset)*arrangementRow)
        }
        guard let c=regionRows[r].first(where:{$0.length*beatScale>20 && lane(r,$0.start).x>timelineX-1}) else{throw missing("region")}
        try drag("drag a region",lane(r,c.start+c.length*0.4),lane(r,c.start+c.length*0.4+48))
        if p != start {restore();paint()}
        let far=min(names.count-1,14)
        try drag("select regions with a box",P(x:timelineX+timelineWidth*0.97,y:laneStart+4),P(x:timelineX+20,y:laneStart+Double(far)*arrangementRow))
        regionKeys=[];redraw();paint()

        // Controls.
        selectLane(r);redraw();paint()
        // A short window shows no dials of the track, only the master ones.
        let hints=[p.tracks[selected].knobHint(0,selected)]+masterHints
        guard let knob=zones.first(where:{hints.contains($0.help)})?.rect,let hint=zones.first(where:{$0.rect==knob})?.help else{throw missing("knob")}
        try drag("turn a knob",P(x:knob.midX,y:knob.midY),P(x:knob.midX+20,y:knob.midY-60))
        restore();paint()
        if let k=strips.firstIndex(where:{$0.parameter != nil}) {
            positionTracks(Double(max(0,k-1)));redraw();paint()
            let y=laneStart+(Double(k)+0.5-stripOffset)*arrangementRow
            try drag("draw automation",P(x:timelineX+timelineWidth*0.3,y:y),P(x:timelineX+timelineWidth*0.6,y:y-6))
            restore();paint()
        }
        ensureRow(r);redraw();paint()
        for _ in 0..<6 {click("mute",try center("Mute "+p.tracks[r].name))}
        for _ in 0..<4 {click("solo",try center("Solo "+p.tracks[r].name))}
        for _ in 0..<8 {watch.lap("undo"){restore();paint()}}
        for _ in 0..<8 {watch.lap("redo"){restore(true);paint()}}
        while !history.isEmpty {restore()}
        paint()
        guard p==start else{throw Problem("Undo did not return to the start")}

        // Notes in bulk.
        openDock(r);paint()
        for _ in 0..<4 {
            selection=Set(near.map(\.id));noteFocus=true;redraw();paint()
            watch.lap("copy 500 notes"){copyItems();paint()}
            let before=p
            watch.lap("paste 500 notes"){pasteItems();paint()}
            let pasted=p
            guard pasted != before else{throw missing("pasted notes")}
            watch.lap("delete 500 notes"){deleteNotes();paint()}
            guard p != pasted,selection.isEmpty else{throw missing("deleted notes")}
        }
        while !history.isEmpty {restore()}
        paint()
        for _ in 0..<2 {watch.lap("duplicate a track"){duplicateTrack(r);paint()};watch.lap("delete a track"){removeLane(p.tracks.count-1);paint()}}
        while !history.isEmpty {restore()}
        // Deleting a track closes every automation row.
        openControls=controls;rebuildStrips()
        openDock(r);rollLength=min(32,p.length);constrainWindow();paint()

        // Moving around.
        let overTracks=P(x:timelineX+timelineWidth*0.4,y:laneStart+arrangementHeight*0.5),overPiano=P(x:keyArea.midX,y:keyArea.midY)
        for (name,at) in [("tracks",overTracks),("piano",overPiano)] {
            // From far out, where most of the song is in view, and from close by.
            for (zoom,label) in [(p.length,""),(min(64,p.length),", close")] {
                if name=="tracks" {viewLength=zoom;viewStart=0}else{rollLength=zoom;rollStart=0}
                trackTop=0;trackFraction=0;constrainWindow();redraw();paint();rest(0.02)
                for i in 0..<40 {watch.lap("scroll \(name)"+label){scrollGrid(at,-5*cos(Double(i)*0.11),4*sin(Double(i)*0.16),[]);paint()}}
                rest(0.15)
                watch.lap("settle after \(name)"){tick();paint()}
            }
            for i in 0..<30 {watch.lap("zoom \(name)"){scrollGrid(at,i<15 ? -14:14,i<15 ? 6:-6,[.option]);paint()}}
            rest(0.15);tick();paint()
        }
        viewLength=0;viewStart=0;manualRow=nil;rollLength=min(32,p.length);constrainWindow();redraw();paint()
        for i in 0..<160 {
            let u=Double(i)/160
            watch.lap("hover"){mouse(.mouseMoved,P(x:20+1400*u,y:40+860*abs(sin(u*9))));paint()}
        }
        mouse(.mouseMoved,P(x:2,y:height-2));paint()

        // Transport. The output is open but silent.
        audio.engine.mainMixerNode.outputVolume=0
        audio.open{_ in};audio.wait();rest(0.05)
        for beat in [0.0,p.length*0.5] {
            seek(beat);paint()
            watch.lap("play"){play();paint()}
            for _ in 0..<60 {
                rest(0.004)
                watch.lap("one tick while playing"){meterTime=0;hudTime=0;tick();paint()}
            }
            if let knob=zones.first(where:{$0.help==hint})?.rect {
                try drag("turn a knob while playing",P(x:knob.midX,y:knob.midY),P(x:knob.midX+20,y:knob.midY-60),12)
            }
            for i in 0..<6 {
                watch.lap("record a note"){record=true;press(r,64+i,0.8,"bench\(i)");paint()}
                watch.lap("record a note"){release("bench\(i)");record=false;paint()}
            }
            watch.lap("stop"){stop();paint()}
        }
        while !history.isEmpty {restore()}
        paint()

        // The other windows. They are drawn here without being shown.
        let mixer=MixerPanel(self)
        for _ in 0..<10 {watch.lap("draw the mixer"){sketch(mixer.board)}}
        for _ in 0..<20 {watch.lap("meters in the mixer"){mixer.board.tick()}}
        if let lane=p.tracks.indices.first(where:{p.tracks[$0].isFX}),let id=p.tracks[lane].midi?.id {
            for _ in 0..<4 {
                watch.lap("open a device window"){let panel=PluginPanel(self,id);plugins[id]=panel;panel.view.refresh();sketch(panel.view)}
                plugins[id]=nil
            }
            let panel=PluginPanel(self,id);plugins[id]=panel
            for i in 0..<12 {watch.lap("knob with a device window"){checkpoint();p.tracks[lane].height=0.5+Double(i)*0.02;syncKnob();paint();sketch(panel.view)}}
            plugins[id]=nil
            while !history.isEmpty {restore()}
        }
        let out=URL(fileURLWithPath:"build/bench-studio-save.cabin")
        for i in 0..<3 {
            edit{$0.name="Saved \(i)"};paint()
            watch.lap("save"){try? benchSave(p,out);saved=p;sync();message("Saved");paint()}
        }
    }
}
extension Editor {
    func spin(_ q:Project,_ kind:String) {
        // Once, four seconds in: what only the first project pays for.
        if kind=="first" {
            needsDisplay=false;display.panels=0;usleep(4_000_000)
            let a=now
            saved=p;replace(q);let b=now
            display.panels=4;updateLayer()
            print(String(format:"first: into the editor %.1f ms, painted %.1f ms",1000*(b-a),1000*(now-b)));fflush(stdout);return
        }
        saved=p;replace(q)
        let r=p.tracks.indices.filter{$0>=3 && !p.tracks[$0].isFX}.max{p.tracks[$0].midi?.notes.count ?? 0<p.tracks[$1].midi?.notes.count ?? 0} ?? 0,data=try? p.text()
        openDock(r);rollLength=min(32,p.length);constrainWindow();redraw();updateLayer()
        let mixer=kind=="mixer" ? MixerPanel(self):nil,lane=p.tracks.indices.first{p.tracks[$0].isFX} ?? 0,id=p.tracks[lane].midi?.id ?? UUID()
        if kind=="device" {let panel=PluginPanel(self,id);plugins[id]=panel}
        let begin=now
        var i=0,turn=0.0,spare=0.0
        while now<begin+10 {
            autoreleasepool {
                i+=1
                let wave=(-5*cos(Double(i)*0.11),4*sin(Double(i)*0.16))
                switch kind {
                case "sync":sync()
                case "paste":
                    // Undo is in here too, so that the project stays the same.
                    if i==1 {let all=p.tracks[r].midi!.notes.sorted{$0.start<$1.start};selection=Set(all[(all.count/2)...].prefix(500).map(\.id));noteFocus=true;copyItems();rollStart=floor(all[all.count/2].start/4)*4;pos=0}
                    if i%2==1 {pasteItems()}else{restore();pos=0;rollStart=p.length/2;if display.panels != 0 {updateLayer()};spare+=now-turn}
                    turn=now
                case "mixer":sketch(mixer!.board)
                case "device":p.tracks[lane].height=0.5+Double(i%50)*0.01;syncKnob();sketch(plugins[id]!.view)
                case "opendevice":let panel=PluginPanel(self,id);plugins[id]=panel;panel.view.refresh();sketch(panel.view);plugins[id]=nil
                case "play":if playing {stop()}else{play()}
                case "copytrack":if i%2==1 {duplicateTrack(r)}else{restore()}
                case "open":saved=p;replace(q);display.panels=4
                case "edit":edit{$0.tracks[r].mute.toggle()}
                case "undo":if i%2==1 {edit{$0.tracks[r].mute.toggle()}}else{restore()}
                case "knob":p.tracks[r].height=0.5+Double(i%50)*0.01;syncKnob()
                case "note":checkpoint();p.tracks[r].midi?.notes[20].pitch=60+i%5;sync()
                case "tracks":scrollGrid(P(x:timelineX+300,y:laneStart+60),wave.0,wave.1,[])
                case "far":rollLength=0;selection=[];scrollGrid(P(x:keyArea.midX,y:keyArea.midY),wave.0,wave.1,[])
                case "piano":scrollGrid(P(x:keyArea.midX,y:keyArea.midY),wave.0,wave.1,[])
                case "top":display.panels=Pane.top.bits
                case "lanes":trackCache=nil;display.panels=Pane.tracks.bits
                case "dock":display.panels=Pane.piano.bits
                case "decode":if let data {_=try? Project.read(data)}
                case "encode":_=try? p.text()
                case "scene":scene=Scene(p,audio.clip)
                case "send":index.send(scene,audio.mixer,held)
                default:redraw()
                }
                if display.panels != 0 {updateLayer()}
            }
        }
        print(String(format:"%@: %d times, %.3f ms each",kind,i,1000*(now-begin)/Double(i))+(spare>0 ? String(format:", %.3f with what led up to it",1000*spare/Double(i/2)):""));fflush(stdout)
    }
}
// Draws a window's view the way AppKit would.
private func sketch(_ v:NSView) {
    if v.wantsUpdateLayer {v.updateLayer();return}
    let ctx=CGContext(data:nil,width:Int(v.bounds.width*2),height:Int(v.bounds.height*2),bitsPerComponent:8,bytesPerRow:0,space:rgbSpace,bitmapInfo:flags)!
    ctx.translateBy(x:0,y:v.bounds.height*2);ctx.scaleBy(x:2,y:-2)
    NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx,flipped:true)
    v.draw(v.bounds)
    NSGraphicsContext.restoreGraphicsState()
}
// What Open and Save do with a file, without adding it to the recent list.
private func benchOpen(_ url:URL)throws->Project {try Project.read(url)}
private func benchSave(_ p:Project,_ url:URL)throws {try p.write(url)}

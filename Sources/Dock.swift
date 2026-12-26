import AppKit

extension Editor {
    var docked:Bool {dock && arranging}
    var showingNotes:Bool {docked || (!arranging && roll && isPart && !automate)}
    var tracksOnly:Bool {arranging && maximized}
    var minimumRoll:Double {height<790 ? 134:148}
    // Twelve rows with room for a clip on each key.
    static let clipDock=93+12*17.0
    var dockHeight:Double {
        guard docked else{return 0}
        let available=height-bottom-143-audioHeight
        let tracks=Double(max(1,rowCount))
        let row=clamp(available*0.53/tracks,28,50)
        let room=max(minimumRoll,available-tracks*row)
        let ideal=tracksOnly ? min(available*0.61,room):room
        return clamp(splitHeight ?? (p.tracks[selected].visualFX ? max(Self.clipDock,ideal):ideal),minimumRoll,max(minimumRoll,available-49))
    }
    var dockY:Double {height-26-dockHeight}
    var stripHeight:Double {19}
    var keyArea:R {R(x:timelineX,y:dockY+59+stripHeight,width:timelineWidth,height:max(40,dockHeight-74-stripHeight-velocityHeight))}
    var pitchExtent:Double {
        if let fixedPitches {return keyArea.height/fixedPitches.step}
        return clamp(pitchRows,1,128)
    }
    var pitchStep:Double {fixedPitches?.step ?? keyArea.height/pitchExtent}
    var rowTotal:Int {Int(ceil(pitchExtent))}
    func fitPitches(all:Bool=false){
        guard let m=p.tracks[selected].midi else{return}
        let roomy=Int(keyArea.height/16)
        if p.tracks[selected].drumPads && m.notes.isEmpty {
            // Start on the drum keys, with rows tall enough for their clips.
            pitchFraction=0;pitchRows=Double(clamp(roomy,8,25));low=36;return
        }
        if p.tracks[selected].visualFX && m.notes.allSatisfy({(60...71).contains($0.pitch)}) {
            pitchFraction=0;pitchRows=12;low=60;return
        }
        let center=selected<3 ? p.tracks[selected].root(selected):(p.tracks[selected].instrument==8 ? 30:64)
        let lowKey=m.notes.map(\.pitch).min() ?? center
        let highKey=m.notes.map(\.pitch).max() ?? lowKey
        if !all,roomy>=8,highKey-lowKey+3>roomy {
            // A few stray notes would make every row too low for its clip.
            var count=[Int](repeating:0,count:128)
            for n in m.notes {count[clamp(n.pitch,0,127)]+=1}
            func held(_ k:Int)->Int {count[k..<(k+roomy)].reduce(0,+)}
            let best=(max(0,lowKey-1)...max(0,min(128-roomy,highKey))).max{held($0)<held($1)}!
            if held(best)*10>=m.notes.count*9 {pitchFraction=0;pitchRows=Double(roomy);low=best;return}
        }
        pitchFraction=0;pitchRows=Double(clamp(max(highKey-lowKey+3,roomy),8,128))
        low=clamp((lowKey+highKey+1-rowTotal)/2,0,128-rowTotal)
    }
    func fitPart(){
        rollStart=0;rollLength=0;rollFollow=true
        if let notes=scene.project.tracks[selected].midi?.notes,let first=notes.map(\.start).min(),let last=notes.map(\.end).max() {
            let start=floor(first/4)*4,end=ceil(last/4)*4
            if end-start<p.length && end>start {
                rollLength=end-start;rollStart=start;rollFollow=false
            }
        }
        constrainWindow();fitPitches(all:true);invalidate()
    }
    func openDock(_ r:Int){
        guard p.tracks.indices.contains(r) else{return}
        dock=true;arranging=true;automate=false;roll=true;until=0
        selectLane(r);fitPitches();ensureRow(r)
        invalidate()
    }
    func closeDock(){
        dock=false;wheelDelta = .zero;marquee=nil;invalidate()
    }
    func toggleDock(){
        if docked {closeDock()}
        else if arranging && pitchRows>0 {
            dock=true;roll=true;until=0;invalidate()
        }else {openDock(selected)}
    }
    func pitchZoom(_ factor:Double,_ focus:Double=0.5){
        let old=pitchExtent,anchor=keyOffset+old*focus
        // A narrow crop can show fewer than four rows, and an expanded
        // viewport can exceed 128. Never reverse zoom at either boundary.
        let rows=clamp(old/factor,min(4,old),max(128,old))
        guard rows != old else{return}
        if let fixed=fixedPitches {
            let top=clamp(anchor+rows*(1-focus),min(rows,fixed.top),128)
            fixedPitches=(top,keyArea.height/rows)
            syncPianoKeys()
        }else{
            pitchRows=rows
            positionPitches(anchor-rows*focus)
        }
        refreshTimeline(true)
    }
    func drawDividers(){
        beginHover(.dividers)
        func divider(_ y:Double,_ piano:Bool){
            let r=R(x:0,y:y-4,width:width,height:9)
            let hover=hot(r)
            box(R(x:0,y:y-2,width:width,height:4),hover ? 0x51486e:border)
            box(R(x:width/2-23,y:y-1.5,width:46,height:3),hover ? white:dim,1.5)
            zone(r,piano || !arranging ? "Drag to resize · Double-click to reset":tracksOnly ? "Drag down to bring the view back":"Drag to resize · All the way up floats the view in a window of its own · Double-click to reset"){pt,first in
                if first {
                    if !piano {self.splitBefore=self.stageSplit}
                    self.startValue=pt.y-y
                    if self.arranging {
                        self.manualRow=self.arrangementRow
                        if self.docked && self.fixedPitches==nil {
                            if self.pitchRows==0 {self.fitPitches()}
                            self.fixedPitches=(self.keyOffset+self.pitchExtent,self.pitchStep)
                        }
                    }
                }
                let edge=pt.y-self.startValue
                if first && self.clicks==2 {
                    if piano {self.splitHeight=nil}else{self.stageSplit=nil;self.maximized=false}
                    self.drag=nil
                }else if piano {
                    if !first && edge>self.height-26-self.minimumRoll*0.45 {
                        self.drag=nil;self.closeDock();return
                    }
                    self.splitHeight=clamp(self.height-26-edge,self.minimumRoll,max(self.minimumRoll,self.height-self.bottom-192-self.audioHeight))
                }else{
                    // Past half of the smallest view it lets go. The same drag can
                    // bring it back.
                    if self.arranging && edge<self.top+(self.stageMin-self.top)*0.5 {
                        if !self.tracksOnly {self.stageSplit=self.splitBefore;self.maximized=true;self.ensureRow(self.selected);self.floatStage()}
                    }else{
                        self.maximized=false
                        self.stageSplit=clamp(edge,self.stageMin,self.stageLimit)
                    }
                }
                if self.docked {self.syncPianoKeys()}
                self.window?.invalidateCursorRects(for:self)
                self.invalidate()
            }
        }
        if !tracksOnly {
            for left in [true,false] {
                let edge=left ? side:width-right
                let rect=R(x:edge-3,y:top,width:7,height:bottom-top)
                box(R(x:edge-1,y:stage.midY-19,width:3,height:38),hot(rect) ? white:dim,1.5,0.6)
                zone(rect,"Drag to resize sidebar · Double-click to reset"){pt,first in
                    let reset=first && self.clicks==2
                    if left {self.libraryWidth=reset ? nil:clamp(pt.x,216,342)}
                    else {self.inspectorWidth=reset ? nil:clamp(self.width-pt.x,245,365)}
                    if reset {self.drag=nil}
                    self.overviewCache=nil
                    self.invalidate()
                }
            }
        }
        divider(bottom,false)
        if docked {divider(dockY,true)}
    }
    override func resetCursorRects(){
        super.resetCursorRects()
        guard !perform,home==nil else{return}
        if arranging && !p.score && endX<=timelineX+timelineWidth && endX>=timelineX {
            addCursorRect(endHandle,cursor:.resizeLeftRight)
        }
        if !tracksOnly {
            for x in [side,width-right] {addCursorRect(R(x:x-3,y:top,width:7,height:bottom-top),cursor:.resizeLeftRight)}
        }
        addCursorRect(R(x:0,y:bottom-4,width:width,height:9),cursor:.resizeUpDown)
        if docked {
            addCursorRect(R(x:0,y:dockY-4,width:width,height:9),cursor:.resizeUpDown)
            if !p.score && pianoEndX>=timelineX && pianoEndX<=timelineX+timelineWidth {addCursorRect(pianoEndHandle,cursor:.resizeLeftRight)}
        }
    }
    func drawDock(){
        beginHover(.piano)
        drawnKit=p.kit==0
        guard docked,let m=p.tracks[selected].midi else{return}
        if pitchRows==0 {fitPitches()}
        syncPianoKeys()
        let tr=p.tracks[selected],c=accentColor,y=dockY,x=timelineX,grid=keyArea
        box(R(x:0,y:y,width:width,height:dockHeight),panelFill)
        symbol("pianokeys",25,y+21,14,c)
        text(tr.name,43,y+21,13,white,.semibold,0,false,side-51)
        if timelineWidth>844 && !tr.visualFX {
            let tint=velocityColors ? 0x9de88f:c
            let fill=R(x:width-437,y:y+9,width:104,height:24)
            box(fill,button,5)
            for j in 0..<4 {
                box(R(x:fill.minX+8+Double(j)*4,y:y+16,width:3,height:10),velocityColors ? velocityColor(Double(j)/3):c,0.8)
            }
            text(velocityColors ? "Velocity":"Track",fill.minX+30,y+21,11,tint,.semibold)
            tap(fill,"Toggle note colors by velocity or track"){
                self.velocityColors.toggle();UserDefaults.standard.set(self.velocityColors,forKey:"ColorByVelocity")
            }
        }
        let sound=R(x:x,y:y+9,width:135,height:24)
        pill(sound,tr.visualFX ? "Map rows  ⌄":"Sound · "+tr.soundTitle+" ⌄",tr.visualFX ? "Assign visual effects by MIDI pitch":"Set note playback for this track",tr.visualFX || tr.sounding,c){self.soundMenu(P(x:x,y:y+34))}
        pill(R(x:x+144,y:y+9,width:61,height:24),"Select","Drag to select · ⌘-click to draw a note",selectTool){self.selectTool=true}
        pill(R(x:x+208,y:y+9,width:66,height:24),selectTool ? "⌘ Draw":"Draw","Switch to continuous drawing · Shift-drag to select",!selectTool){self.selectTool=false}
        let count=selection.count,wide=timelineWidth>1010
        quantizeControl(x+283,wide ? 150:82)
        if count>0 {
            if wide {text("\(count) selected",x+445,y+21,11,c,.medium,0,true)}
            icon("trash",wide ? x+547:x+382,y+21,"Delete selected notes · ⌫",red,button,23){self.deleteNotes()}
        }
        let z=width-326
        text("Pitch",z+5,y+21,11,dim,.medium)
        icon("minus",z+54,y+21,"Show more pitches · ⌘ scroll",soft,button,21){self.pitchZoom(0.75)}
        icon("plus",z+79,y+21,"Make pitch rows taller · ⌘ scroll",soft,button,21){self.pitchZoom(1.33)}
        text("Time",z+102,y+21,11,dim)
        icon("minus",z+150,y+21,"Zoom time out · ⌥ scroll sideways",soft,button,21){self.zoomTimeline(0.5,piano:true)}
        icon("plus",z+175,y+21,"Zoom time in · ⌥ scroll sideways",soft,button,21){self.zoomTimeline(2,piano:true)}
        pill(R(x:z+196,y:y+9,width:81,height:24),"Fit MIDI","Fit the selected MIDI part · 0"){self.fitPart()}
        icon("chevron.down",width-25,y+21,"Hide piano roll · Scroll down over this toolbar or press Tab",soft,button,23){self.closeDock()}
        let step=rollScale,dy=pitchStep
        let keys=R(x:12,y:grid.minY,width:grid.minX-18,height:grid.height)
        let kitOff=tr.kitVoice != nil && p.kit==0
        // A narrow sidebar has room for the warning or the title, not both.
        let tight=x-12-Self.gridControlWidth<154
        if !(kitOff && tight) {text("PIANO ROLL",16,y+47,10,dim,.bold,0,true)}
        if timelineWidth>950 {
            icon("arrow.right.to.line.compact",width-458,y+21,"Follow playhead in Piano",rollFollow ? violet:dim,rollFollow ? plum:button,22){
                self.rollFollow.toggle();if self.rollFollow {self.revealPlayhead(following:true)}
            }
        }
        if kitOff {text("Kit at 0%",tight ? 16:100,y+47,10,tones[1],.semibold)}
        gridControl(x-12,y+47)
        box(keys,ground,4)
        box(grid,0x171920,3)
        let ctx=NSGraphicsContext.current!.cgContext
        ctx.saveGState()
        zoneClip=R(x:0,y:grid.minY,width:grid.maxX,height:grid.height)
        ctx.clip(to:zoneClip!)
        let sounding=playing && !rasterUI ? Set((scene.project.tracks[selected].midi?.notes ?? []).filter{$0.start<=pos && $0.end>pos}.map(\.pitch)):Set<Int>()
        let topPitch=keyOffset+pitchExtent,cast=castKeys(),picked=pickedPitches
        var screens=[KeyScreens.Place]()
        for key in low..<min(128,Int(ceil(topPitch))) {
            let sy=grid.minY+(topPitch-Double(key+1))*dy,black=[1,3,6,8,10].contains(key%12)
            let region=R(x:keys.minX,y:sy,width:keys.width,height:max(0.9,dy-0.45))
            let active=held.contains{$0.lane==m.id && $0.event.pitch==key} || sounding.contains(key)
            let hover=hot(region),lit=active || hover
            let split=region.maxX-min(103,keys.width*0.48),ebony=(region.maxX-split)*0.66
            let tint=tr.visualFX ? helixColors[tr.effect(key)]:c,marked=picked.contains(key)
            func face(_ plain:Int)->Int {lit ? c:marked ? mix(plain,tint,0.42):plain}
            box(R(x:split,y:sy,width:region.maxX-split,height:dy),black && !lit ? 0xcbd0d7:face(0xcbd0d7))
            if black {
                box(R(x:split,y:sy,width:ebony,height:dy),face(0x11141a),1.4)
                box(R(x:split+ebony,y:sy+dy*0.5,width:region.maxX-split-ebony,height:0.55),ground)
            }
            if [0,5].contains(key%12) {box(R(x:split,y:sy+dy-0.55,width:region.maxX-split,height:0.55),ground)}
            if key%12==0 {box(R(x:region.minX,y:sy+dy-0.7,width:split-region.minX,height:0.7),border)}
            if lit {box(R(x:region.minX,y:sy,width:split-region.minX,height:dy),c,0,0.24)}
            else if marked {box(R(x:region.minX,y:sy,width:split-region.minX,height:dy),tint,0,0.17)}
            if let cast,let r=keyScreen(R(x:split,y:sy,width:region.maxX-split,height:dy),ebony-22,cast.aspect),let action=keyAction(key) {
                box(r,0x0a0c11,2);box(r,tint,2,0.16)
                screens.append(.init(pitch:key,action:action,rect:r))
                if printingFrame {printKey(action,r)}
            }
            if dy>=9,let letter=keyLetter(key) {text(letter,split+ebony-10,region.midY,min(10,dy-2),black && !lit ? soft:0x343946,.bold,0.5)}
            let root=tr.kitVoice.map{drumRoots[$0]==key} ?? false
            if root {
                box(R(x:region.minX,y:sy,width:split-region.minX,height:dy),c,0,0.18)
                if dy>=8 {text(tr.soundTitle,region.minX+5,region.midY,10,c,.bold)}
            }
            if dy>=12 || (tr.visualFX && dy>=9) || (key%12==0 && dy>=1.3) || root {
                text(pitchName(key),split-10,region.midY,min(11,max(9,dy-1)),marked || key%12==0 ? white:soft,.semibold,1,true)
                if dy>=14 && !root && !tr.visualFX {
                    let label=tr.kitVoice.map{String(format:"%+d st",key-drumRoots[$0])} ?? String(format:"%.1f Hz",hertz(key))
                    text(label,region.minX+4,region.midY,10,soft,.medium,0,true)
                }
            }
            let row=R(x:x,y:sy,width:grid.width,height:dy),bed=black ? 0x1e2027:0x2b2e36
            if marked {markRow(row,bed,tint)}else{box(row,bed)}
            if root {box(row,c,0,0.10)}
            if key%12==0 {box(R(x:x,y:sy+dy-1,width:grid.width,height:1),dim,0,0.32)}
            zone(region,"Play "+pitchName(key)+" · Hold to keep it going · Scroll vertically for more pitches"){pt,first in
                self.strikeKey(first ? key:self.pianoKey(P(x:region.midX,y:pt.y))?.pitch ?? key,first)
            }
            if tr.visualFX {
                let j=tr.effect(key),color=helixColors[j]
                let label=R(x:region.minX,y:sy,width:split-region.minX-34,height:dy)
                box(R(x:label.minX,y:label.minY+0.5,width:3,height:max(1,dy-1)),color,0.8)
                if dy>=9 {
                    // Masque has an ink in each octave. It is named where it fits.
                    let size=min(11,dy-0.5),full=tr.effectLabel(key)+" ⌄"
                    text(tr.instrument==masqueID && deck.breadth(full)*size<=label.width-7 ? full:tr.effectNames[j]+" ⌄",label.minX+7,label.midY,size,color,.semibold,0,false,label.width-7)
                }
                tap(label,"Assign "+pitchName(key)+" to an effect · Click the piano key to audition"){
                    self.deck.hush=true
                    self.showMenu(self.effectRows(key),nil,self,P(x:label.maxX,y:label.minY-3))
                }
            }
        }
        ctx.restoreGState();zoneClip=nil
        showKeys(screens,in:keys)
        for b in noteGrid.lines(rollStart,rollVisible,step) where b<editLimit {
            let px=x+(b-rollStart)*step
            if px>=x && px<grid.maxX {box(R(x:px,y:grid.minY,width:1,height:grid.height),white,0,0.05)}
        }
        var spacing=1.0
        while spacing*step<5 {spacing*=2}
        let countLines=Int(ceil(rollVisible/spacing))+1
        var labelSpacing=4.0
        while labelSpacing*step<42 {labelSpacing*=2}
        for j in 0...countLines {
            let line=(floor(rollStart/spacing+1e-6)+Double(j))*spacing
            let b=abs(line-line.rounded())<1e-6 ? line.rounded():line,px=x+(b-rollStart)*step
            if px<x || px>=grid.maxX || b>=editLimit {continue}
            let bar=b.truncatingRemainder(dividingBy:4)==0
            box(R(x:px,y:grid.minY,width:1,height:grid.height),white,0,bar ? 0.26:0.13)
            if step>18 {box(R(x:px,y:grid.minY-5,width:1,height:5),dim,0,0.65)}
            if b.truncatingRemainder(dividingBy:labelSpacing)==0 && px<grid.maxX-24 {text("\(Int(b/4)+1)",px+4,y+47,10,soft,.medium,0,true)}
        }
        zone(R(x:x,y:y+36,width:grid.width,height:23),"Drag to seek · ⌃ drag to loop an area"){pt,_ in self.seek(self.rollStart+(pt.x-x)/step)}
        drawLoopArea(y+36,23,grid.maxY,true)
        loopShading(grid)
        drawEnd(grid.minY,grid.maxY,true)
        noteCanvas(grid,rollStart,rollVisible,rowTotal,noteGrid)
        drawVelocities(grid)
        pianoRegions(grid)
        let head=x+(pos-rollStart)*step
        if printingFrame && head>=x && head<grid.maxX {
            box(R(x:head-0.6,y:y+38,width:1.2,height:grid.maxY-y-38),white,0,0.9)
            box(R(x:head-3.5,y:y+38,width:7,height:5),white,1.5)
        }
        timeScrollBar(grid.maxY+4+velocityHeight,true)
        let vbar=R(x:grid.maxX+6,y:grid.minY,width:9,height:grid.height)
        box(vbar,ground,4)
        let bottomPitch=min(0,keyOffset)
        let size=min(vbar.height,max(12,vbar.height*pitchExtent/(128-bottomPitch)))
        let range=max(0.0001,128-bottomPitch-pitchExtent)
        box(R(x:vbar.minX,y:vbar.maxY-size-(vbar.height-size)*(keyOffset-bottomPitch)/range,width:9,height:size),dim,4,0.8)
        zone(vbar.insetBy(dx:-4,dy:0),"Drag for pitch range"){pt,_ in
            guard size<vbar.height else{return}
            self.positionPitches(bottomPitch+(vbar.maxY-pt.y-size/2)*range/(vbar.height-size))
        }
    }
}

// A second, independently resizable stage for a second monitor or for
// arranging in an expanded timeline. The editor and stage share one frame.
final class StageView:NSView {
    private let surface=CALayer()
    override func layout(){
        super.layout()
        CATransaction.begin();CATransaction.setDisableActions(true)
        surface.frame=bounds
        CATransaction.commit()
    }
    func present(_ frame:CGImage){
        CATransaction.begin();CATransaction.setDisableActions(true)
        if surface.superlayer==nil {surface.contentsGravity = .resizeAspect;layer?.addSublayer(surface)}
        surface.frame=bounds;surface.contents=frame
        CATransaction.commit()
    }
}
extension Editor {
    // Picture in picture: a small window without a frame, in the corner of the
    // editor until it is moved. ⇧⌘J hides and shows it like the stage window.
    func floatStage(){
        guard previewWindow?.isVisible != true,let window else{return}
        if floater==nil {
            let panel=NSPanel(contentRect:R(x:0,y:0,width:340,height:340),styleMask:[.titled,.closable,.resizable,.fullSizeContentView,.nonactivatingPanel],backing:.buffered,defer:false)
            panel.title="Cabin Studio · Picture in Picture"
            panel.titleVisibility = .hidden;panel.titlebarAppearsTransparent=true;panel.isMovableByWindowBackground=true
            panel.isReleasedWhenClosed=false;panel.isFloatingPanel=true;panel.hidesOnDeactivate=false
            panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]
            panel.appearance=NSAppearance(named:.darkAqua)
            let view=StageView(frame:panel.contentView!.bounds)
            view.wantsLayer=true;view.layer?.backgroundColor=rgb(0);panel.contentView=view
            floater=panel
        }
        let panel=floater!,old=panel.frame,w=max(160,old.width),h=w
        // In the corner where it was left.
        let home=window.frame,screen=(window.screen ?? NSScreen.main)?.visibleFrame ?? home
        var corner=splitFloat ? P(x:old.maxX,y:old.minY):P(x:home.maxX-24,y:home.minY+48)
        corner.x=clamp(corner.x,screen.minX+w,max(screen.minX+w,screen.maxX));corner.y=clamp(corner.y,screen.minY,max(screen.minY,screen.maxY-h))
        panel.contentMinSize=NSSize(width:160,height:160)
        panel.contentAspectRatio=NSSize(width:1,height:1)
        panel.setFrame(R(x:corner.x-w,y:corner.y,width:w,height:h),display:false)
        splitFloat=true;stageWindow=previewWindow;previewWindow=panel
        panel.orderFront(nil)
        message("The view floats on its own · Drag the line at the top down to bring it back")
        display.pending=true;invalidate()
    }
    func sinkStage(){
        guard let panel=floater,previewWindow===panel else{return}
        panel.orderOut(nil);previewWindow=stageWindow;stageWindow=nil;invalidate()
    }
    // It must not sit on top of the full-screen show.
    func coverStage(){
        guard let panel=floater,previewWindow===panel else{return}
        if perform {panel.orderOut(nil)}else{panel.orderFront(nil)}
    }
    func togglePreview(){
        if let panel=previewWindow,panel.isVisible {
            panel.orderOut(nil);invalidate();return
        }
        if previewWindow==nil {
            let panel=NSPanel(contentRect:R(x:0,y:0,width:640,height:640),styleMask:[.titled,.closable,.resizable,.nonactivatingPanel],backing:.buffered,defer:false)
            panel.title="Cabin Studio · Stage"
            panel.contentMinSize=NSSize(width:220,height:220)
            panel.isReleasedWhenClosed=false;panel.isFloatingPanel=true;panel.hidesOnDeactivate=false
            panel.appearance=NSAppearance(named:.darkAqua)
            let view=StageView(frame:panel.contentView!.bounds)
            view.wantsLayer=true;view.layer?.contentsGravity = .resizeAspect
            view.layer?.backgroundColor=rgb(0);panel.contentView=view
            panel.center();panel.setFrameAutosaveName("CabinStudio.stage")
            previewWindow=panel
        }
        previewWindow?.orderFront(nil)
        invalidate()
    }
}

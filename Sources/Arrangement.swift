import AppKit

extension Editor {
    // Horizontal positions use project beats, including the short last bar of Rush.
    var span:Double {viewLength>0 ? min(viewLength,p.length):p.length}
    var timelineX:Double {side+10}
    var timelineWidth:Double {width-timelineX-24}
    var audioHeight:Double {audio.clip==nil ? 0:(tracksOnly ? 68:height<790 ? 30:42)}
    // Two bars lie above the tracks: the upper one holds the loop area, the lower
    // one the bar numbers, where a click or a drag places the playhead.
    static let loopBar=16.0,ruler=52.0
    var laneStart:Double {bottom+44+Self.ruler+audioHeight}
    var arrangementHeight:Double {max(1,dockY-21-laneStart)}
    var autoRows:Int {min(rowCount,max(1,Int(arrangementHeight/(height<790 ? 24:27))))}
    var arrangementRow:Double {manualRow ?? min(112,arrangementHeight/Double(max(1,autoRows)))}
    var trackExtent:Double {arrangementHeight/arrangementRow}
    var rollSpan:Double {rollLength>0 ? min(rollLength,p.length):p.length}
    func zoomRows(_ factor:Double,_ y:Double) {
        let offset=clamp(y-laneStart,0,arrangementHeight)
        let focus=Double(trackTop)+trackFraction+offset/arrangementRow
        manualRow=clamp(arrangementRow*factor,23,220)
        positionTracks(focus-offset/arrangementRow)
        refreshTimeline()
    }
    func constrainWindow(){
        if viewLength>=p.length {viewLength=0}
        if rollLength>=p.length {rollLength=0}
        viewStart=clamp(viewStart,0,rightLimit)
        rollStart=clamp(rollStart,0,rollLimit)
    }
    func revealPlayhead(following:Bool=false){
        guard arranging else{return}
        if (!following || follow) && (pos<viewStart || pos>=viewStart+visibleBeats) {
            viewStart=min(p.length-span,floor(pos/span)*span)
        }
        if docked && (!following || rollFollow) && (pos<rollStart || pos>=rollStart+rollVisible) {
            rollStart=min(p.length-rollSpan,floor(pos/rollSpan)*rollSpan)
        }
        constrainWindow()
    }
    func fitSong(){
        manualRow=nil
        if docked {
            viewLength=0;viewStart=0;follow=true;trackTop=0;trackFraction=0
            if laneCount<rowCount {maximized=true}
            invalidate()
        }else{showTracks(fit:true)}
    }
    func showTracks(fit:Bool=false){
        arranging=true;automate=false;until=0;dock=false;selection=[]
        if fit {
            manualRow=nil
            viewLength=0;viewStart=0;follow=true;trackTop=0;trackFraction=0
            if laneCount<rowCount {maximized=true}
        }
        ensureRow(selected)
        constrainWindow();revealPlayhead()
        redraw()
    }
    func showDetail(_ row:Int){
        arranging=false;automate=false;dock=false;roll=row>=3;until=0
        selectLane(row)
        invalidate()
    }
    func toggleEditor(){
        toggleDock()
    }
    func expandTracks(){
        if !arranging {showTracks();maximized=true}
        else {maximized.toggle()}
        ensureRow(selected)
        invalidate()
    }
    func zoomTimeline(_ factor:Double,anchor:Double?=nil,piano:Bool=false){
        if !arranging {showTracks()}
        let scale=piano ? rollScale:beatScale
        let start=piano ? rollStart:viewStart
        let playX=(pos-start)*scale
        let x=clamp(anchor.map{$0-timelineX} ?? (playX>=0 && playX<=timelineWidth ? playX:timelineWidth/2),0,timelineWidth)
        let focus=start+x/scale
        let length=clamp((piano ? rollSpan:span)/factor,0.5,p.length)
        if piano {
            rollLength=length
            rollStart=length>=p.length ? 0:focus-x/rollScale
            constrainWindow()
            rollFollow=pos>=rollStart && pos<rollStart+rollVisible
        }else{
            viewLength=length
            viewStart=length>=p.length ? 0:focus-x/beatScale
            constrainWindow()
            follow=pos>=viewStart && pos<viewStart+visibleBeats
        }
        refreshTimeline(piano)
    }
    func panBy(_ pixels:Double,piano:Bool=false){
        if piano {rollStart+=pixels/rollScale;rollFollow=false}
        else {viewStart+=pixels/beatScale;follow=false}
        constrainWindow();refreshTimeline(piano)
    }
    override func magnify(with event:NSEvent){
        guard !perform,arranging,drag==nil else{return}
        let point=convert(event.locationInWindow,from:nil)
        if point.y>=bottom {zoomTimeline(max(0.1,1+event.magnification),anchor:point.x,piano:docked && point.y>=dockY)}
    }
    func arrangementTools(_ x:Double,_ y:Double){
        icon("minus",x+207,y,"Zoom out · −",soft,button,26){self.zoomTimeline(0.5)}
        icon("plus",x+238,y,"Zoom in around playhead · +",soft,button,26){self.zoomTimeline(2)}
        pill(R(x:x+258,y:y-13,width:73,height:26),"Fit Song","Fit all bars and reveal hidden lanes",viewLength==0 && viewStart==0){self.fitSong()}
        pill(R(x:x+336,y:y-13,width:77,height:26),tracksOnly ? "↙ Restore":"↗ Expand","Toggle full-height tracks · G",maximized){self.expandTracks()}
        if timelineWidth>792 {
            pill(R(x:x+420,y:y-13,width:78,height:26),"＋ Stack","Group selected tracks · Shift-click names to select · ⌘G"){self.newStack()}
        }else {
            icon("folder.badge.plus",x+434,y,"Group tracks · ⌘G",soft,button,24){self.newStack()}
        }
        if timelineWidth>850 {
            icon("arrow.right.to.line.compact",x+522,y,"Follow playhead when zoomed",follow ? violet:dim,follow ? plum:button,26){
                self.follow.toggle();if self.follow {self.revealPlayhead(following:true)}
            }
        }
        if timelineWidth>915 {
            icon("plus.rectangle",x+560,y,"Append an empty bar",p.score ? dim:soft,button,26){self.addBar(false)}
            icon("square.on.square",x+592,y,"Duplicate current bar",p.score ? dim:soft,button,26){self.addBar(true)}
        }
        if timelineWidth>1050 {
            text("Bars \(Int(viewStart/4)+1)–\(min(displayedBars,Int(ceil((viewStart+visibleBeats)/4)))) / \(displayedBars)",x+625,y,11,soft,.medium,0,true)
        }
    }
    func addTrackButton(_ y:Double){
        let r=R(x:side-70,y:y-13,width:62,height:26)
        primary(r)
        text("＋ Track",r.midX,r.midY,11.5,ground,.bold,0.5)
        tap(r,"Add a track · Pick an instrument, a plain MIDI track or a file"){self.trackAdder(P(x:r.minX,y:r.maxY))}
    }
    func drawArrangement(){
        let left=timelineX,w=timelineWidth, y=bottom+44
        let top=laneStart,row=arrangementRow,base=dockY-21
        let start=viewStart, scale=beatScale
        let ruler=R(x:left,y:y+Self.loopBar,width:w,height:Self.ruler-Self.loopBar)
        let scrollOffset=Double(trackTop)+trackFraction
        let layout=[w,height,dockY,bottom,top,start,span,scrollOffset,row,Double(laneCount),Double(selected),activeRegion?.start ?? -1]
        let ctx=NSGraphicsContext.current!.cgContext
        index.listen(p)
        if Sketch.live != nil || (now<navigationUntil && layout != cacheLayout) || endPreview != nil || noteDrag != nil || trackBox != nil {
            ctx.saveGState()
            ctx.translateBy(x:left,y:y)
            ctx.clip(to:R(x:0,y:0,width:w,height:base-y))
            drawRegions(w,top-y,row,scale)
            ctx.restoreGState()
        }else{
            if trackCache==nil || layout != cacheLayout || selection != cachedSelection {
                trackCache=plate(R(x:left,y:y,width:w,height:base-y),panelFill){drawRegions(w,top-y,row,scale)}
                cacheLayout=layout;cachedSelection=selection
            }
            trackCache?.draw()
        }
        drawLoopBar(y)
        drawLoopArea(y,Self.ruler,base)
        title("Loop",17,y+8)
        title("Bars",17,y+25)
        title("Time",17,y+41)
        if p.score {
            text("\(p.bars) bars",side-80,y+25,11,soft,.medium,1,true)
        }else{
            let field=R(x:side-161,y:y+13,width:86,height:21)
            pill(field,lengthLabel+" ⌄","Extend the song or type its exact length",true){
                self.lengthMenu(P(x:field.minX,y:field.maxY))
            }
        }
        text(timeLabel(endPreview.map{Double($0)*4} ?? p.length),side-80,y+41,11,dim,.medium,1,true)
        addTrackButton(y+32)
        if audio.clip != nil {
            let cy=top-audioHeight/2-2
            audioHandle()
            symbol("waveform",26,cy,15,violet)
            text(audio.url?.deletingPathExtension().lastPathComponent ?? "Audio",43,cy,11.5,soft,.medium,0,false,side-165)
            let label=p.detected.map{bpmText($0)+" BPM ⌄"} ?? "Detect ⌄"
            pill(R(x:side-119,y:cy-12,width:80,height:24),label,"Audio tempo options",true){
                if self.p.detected==nil {self.reanalyze()}else{self.tempoMenu()}
            }
            icon("xmark",side-24,cy,"Take the audio out of the song",dim,nil,22){self.detach()}
        }
        // Only the bar numbers move the playhead. A click anywhere below selects.
        if audioHeight>0 {
            zone(R(x:left,y:ruler.maxY,width:w,height:audioHeight),"The audio of this song · Click to select it"){_,first in if first {self.choose(.audio)}}
        }
        zone(ruler,"Click or drag here to place the playhead · ⌃ drag the ruler to loop an area"){point,_ in
            self.seek(start+(point.x-left)/scale)
        }
        cycleZone(R(x:left,y:y,width:w,height:Self.loopBar))
        drawMarkers(R(x:left,y:y,width:w,height:top-y))
        ctx.saveGState()
        zoneClip=R(x:0,y:top,width:width,height:base-top)
        ctx.clip(to:zoneClip!)
        zone(trackGrid,"Drag to select MIDI regions"){pt,first in
            if first {self.beginTrackBox(pt)}else{self.updateTrackBox(pt)}
        }
        for j in 0..<rowsOnScreen {
            let strip=strips[trackTop+j],t=top+(Double(j)-trackFraction)*row
            stripHeader(trackTop+j,t,row)
            let region=R(x:left,y:t,width:w,height:row-3)
            if leaving(strip.node) {box(R(x:0,y:t,width:width,height:row-1),panelFill,0,0.55)}
            guard let r=strip.track else {
                zone(region,"Drag to select MIDI regions · Click the folder to collapse or expand"){pt,first in if first {self.beginTrackBox(pt)}else{self.updateTrackBox(pt)}}
                continue
            }
            if let name=strip.parameter {
                let plot=Plot(x:left-start*scale,step:scale/4,top:t+4,height:row-12)
                drawPoints(r,name,plot,region)
                zone(region,"Draw "+p.tracks[r].parameterTitle(name).lowercased()+" automation · Drag a point to move it, ⌥ drag to copy · ⌘-click or ⌘-drag to select several · Shift-drag erases"){pt,first in
                    self.bend(r,name,plot,0...(Int(ceil(self.p.length*4))-1),pt,first)
                }
                continue
            }
            if r==selected {outline(region,tones[p.tracks[r].color],4,0.45)}
            if region.contains(pointer) && trackBox==nil && regionDrag==nil && regionAt(r,start+(pointer.x-left)/scale)==nil {
                let barX=left+(floor((start+(pointer.x-left)/scale)/4)*4-start)*scale
                let highlight=R(x:barX,y:t,width:scale*4,height:row-3).intersection(region)
                box(highlight,white,1,0.13)
            }
            zone(region,"Drag to select · ⌘-click to add a region · Double-click any bar to edit \(p.tracks[r].name)"){pt,first in
                guard first else{self.updateTrackBox(pt);return}
                if self.clicks==2 || self.commandHeld {
                    let beat=start+clamp(Double(pt.x-left)/scale,0,self.visibleBeats)
                    self.drag=nil
                    if !self.p.score && self.regionAt(r,beat)==nil {self.newRegion(r,beat)}
                    else {
                        self.openDock(r)
                        if beat<self.rollStart || beat>=self.rollStart+self.rollVisible {
                            self.rollStart=floor(beat/4)*4;self.rollFollow=false;self.constrainWindow()
                        }
                    }
                }else{self.beginTrackBox(pt)}
            }
            phraseControls(r,region)
        }
        ctx.restoreGState();zoneClip=nil
        drawLanding(base)
        drawEnd(y,base)
        regionPreview(top,row,base)
        drawTrackBox()
        let headX=left+(pos-start)*scale
        if printingFrame && ruler.minX...ruler.maxX ~= headX {
            box(R(x:headX-0.75,y:ruler.minY+2,width:1.5,height:base-ruler.minY-4),white,0,0.95)
            let path=NSBezierPath()
            let y=ruler.minY
            path.move(to:P(x:headX-5,y:y));path.line(to:P(x:headX+5,y:y))
            path.line(to:P(x:headX+5,y:y+6));path.line(to:P(x:headX,y:y+11));path.line(to:P(x:headX-5,y:y+6))
            path.close();ink(white).setFill();path.fill()
        }
        timeScrollBar(base+5,false)
        let distance=max(stripOffset,Double(rowCount)-trackExtent)
        if distance>0.001 {
            let rail=R(x:left+w+6,y:top,width:8,height:arrangementHeight)
            let size=max(13,rail.height*trackExtent/(distance+trackExtent))
            let y=rail.minY+(rail.height-size)*(Double(trackTop)+trackFraction)/distance
            box(rail,ground,4);box(R(x:rail.minX,y:y,width:8,height:size),dim,4,0.8)
            zone(rail.insetBy(dx:-4,dy:0),"Scroll tracks"){pt,first in
                if first {self.startValue=(y...y+size).contains(pt.y) ? pt.y-y:size/2}
                self.positionTracks((pt.y-rail.minY-self.startValue)*distance/(rail.height-size))
            }
        }
        if !regionKeys.isEmpty && !noteFocus {
            text("\(regionKeys.count) region"+(regionKeys.count==1 ? "":"s")+" selected",18,base+9,11,accentColor,.semibold)
        }
    }
    func timeLabel(_ beat:Double)->String {
        let s=Int(beat*60/p.tempo)
        return String(format:"%d:%02d",s/60,s%60)
    }

    // Static drawing is cached separately so playback need only move the cursor.
    func drawRegions(_ width:Double,_ top:Double,_ row:Double,_ scale:Double){
        let end=viewStart+visibleBeats
        func x(_ t:Double)->Double {(t-viewStart)*scale}
        let barWidth=scale*4
        var interval=1
        while Double(interval)*barWidth<55 {interval*=2}
        let base=top+arrangementHeight
        let ctx=NSGraphicsContext.current!.cgContext
        ctx.saveGState();ctx.clip(to:R(x:0,y:top,width:width,height:base-top))
        for j in 0..<rowsOnScreen {
            let strip=strips[j+trackTop],t=top+(Double(j)-trackFraction)*row
            let c=strip.track.map{tones[p.tracks[$0].color]} ?? violet
            let area=R(x:0,y:t,width:width,height:row-4)
            box(area,strip.track==selected ? 0x343942:0x242830,2)
            if strip.group != nil {box(area,c,2,0.06)}
        }
        ctx.restoreGState()
        if let clip=audio.clip {
            let band=R(x:0,y:Self.ruler,width:width,height:audioHeight-4)
            box(band,0x242334,4)
            let duration=clip.duration*p.tempo/60
            let count=clip.peaks.count
            for pixel in stride(from:0,to:Int(width),by:2) {
                let beat=viewStart+Double(pixel)/scale
                let first=Int(beat/duration*Double(count))
                guard first<count else{break}
                let last=min(count,max(first+1,Int((beat+2/scale)/duration*Double(count))))
                let half=clamp(Double(clip.peaks[first..<last].max() ?? 0)*band.height/2,0.6,band.height/2-1)
                box(R(x:Double(pixel),y:band.midY-half,width:1.5,height:half*2),violet)
            }
        }
        for b in Int(viewStart/4)...min(Int(ceil(editLimit/4)),Int(ceil(end/4))) {
            let start=x(Double(b*4))
            if b%2==1 && barWidth>=13 {
                box(R(x:start,y:Self.ruler,width:barWidth,height:base-Self.ruler),white,0,0.026)
            }
            if start>=0 && b%interval==0 && Double(b*4)<editLimit && start<width-28 {
                text("\(b+1)",start+5,Self.loopBar+9,11.5,white,.semibold,0,true)
                text(timeLabel(Double(b*4)),start+5,Self.loopBar+24,10,dim,.medium,0,true)
                box(R(x:start,y:Self.loopBar+4,width:1,height:base-Self.loopBar-8),white,0,0.17)
            } else if barWidth>11 {
                box(R(x:start,y:Self.ruler-7,width:1,height:base-Self.ruler+3),white,0,0.09)
            }
            if scale>=14 {
                for k in 1...3 {
                    let px=start+Double(k)*scale
                    box(R(x:px,y:Self.ruler-7,width:1,height:base-Self.ruler+3),white,0,0.06)
                    if scale>60 {text("\(k+1)",px+4,Self.loopBar+10,10,dim,.medium,0,true)}
                }
            }
        }
        ctx.saveGState();defer{ctx.restoreGState()}
        ctx.clip(to:R(x:0,y:top,width:width,height:base-top))
        for j in 0..<rowsOnScreen {
            let strip=strips[trackTop+j],topY=top+(Double(j)-trackFraction)*row+4,h=row-12
            if let id=strip.group {
                let members=p.members(id)
                let step=h/Double(max(1,members.count))
                for (k,r) in members.enumerated() {
                    let tr=scene.project.tracks[r],c=tones[tr.color]
                    let lineY=topY+Double(k)*step,alpha=index.heard[r] ? 0.76:0.19
                    if let m=tr.midi,let sketch=Sketch.live,sketch.takes(ctx) {
                        let high=max(1,step*0.78)
                        sketch.notes(index.table(r,m.notes),NoteLook(from:viewStart.nextDown,to:end,start:viewStart,scale:scale,least:1.3,middle:lineY+high/2,unit:0,high:high,corner:1),NoteDyes(dye(c,alpha)),nil)
                        continue
                    }
                    func segment(_ t:Double,_ d:Double){
                        if t>=end || t+d<viewStart{return}
                        box(R(x:x(t),y:lineY,width:max(1.3,d*scale),height:max(1,step*0.78)),c,1,alpha)
                    }
                    if let m=tr.midi {for note in m.notes {segment(note.start,note.duration)}}
                    else {for k in tr.hits.keys {segment(Double(k)/4,0.2)}}
                }
                continue
            }
            guard let r=strip.track else{continue}
            let tr=scene.project.tracks[r],c=tones[tr.color],gain=index.heard[r] ? 1.0:0.23
            if let name=strip.parameter {
                let path=NSBezierPath()
                func point(_ t:Double,_ v:Double)->P {P(x:x(t),y:topY+h*(1-v/2))}
                box(R(x:0,y:topY+h/2,width:width,height:1),white,0,0.12)
                path.move(to:point(viewStart,tr.value(viewStart,name)))
                let keys=tr.points(name)
                for k in keys.keys.sorted() {
                    let t=Double(k)/4
                    if t>=viewStart && t<end {
                        let dot=point(t,keys[k]!)
                        path.line(to:dot);box(R(x:dot.x-3,y:dot.y-3,width:6,height:6),c,3)
                    }
                }
                path.line(to:point(end,tr.value(end,name)))
                trace(path.cgPath,c,0.94*gain,line:1.7,flat:0.6)
                continue
            }
            if let m=tr.midi {
                let lane=R(x:0,y:topY-4,width:width,height:row-3)
                for clip in regionRows[r] where clip.start<end && clip.end>viewStart {
                    let rect=R(x:x(clip.start)+0.6,y:lane.minY,width:max(1,clip.length*scale-1.4),height:lane.height)
                    drawPhrase(r,clip,rect)
                }
                let table=index.table(r,m.notes),lo=table.low,hi=table.high
                let band=regionBand(lane.height)
                // Subtle beat divisions keep dense passages legible during a move.
                if scale>=9 {
                    for clip in regionRows[r] where clip.start<end && clip.end>viewStart {
                        let first=Int(ceil(max(viewStart,clip.start+0.00001)))
                        let last=Int(ceil(min(end,clip.end)))
                        if first>=last {continue}
                        for beat in first..<last where beat%4==0 || scale>45 {
                            box(R(x:x(Double(beat)),y:lane.minY+band,width:0.8,height:lane.height-band),mix(c,ground,0.75),0,beat%4==0 ? 0.26:0.10)
                        }
                    }
                }
                let room=lane.height-band-4
                let unit=min(6,room/Double(hi-lo+1))
                let center=lane.midY+band/2
                let thickness=min(4,max(2,unit*0.80))
                if let sketch=Sketch.live,sketch.takes(ctx) {
                    let look=NoteLook(from:viewStart,to:end,start:viewStart,scale:scale,dx:1.2,gap:1.45,least:max(1.8,min(7,scale*0.21)),middle:center,unit:unit,high:thickness,corner:0.7)
                    sketch.notes(table,look,table.dyes(mix(c,ground,0.84)),r==selected ? index.marks(r,table,selection):nil)
                }else{for e in m.notes where e.start<end && e.end>viewStart {
                    let y=center+Double(hi+lo-2*e.pitch)*unit/2
                    let rect=R(x:x(e.start)+1.2,y:y-thickness/2,width:max(1.8,min(7,scale*0.21),e.duration*scale-1.45),height:thickness)
                    let highlight=r==selected && selection.contains(e.id)
                    box(rect,highlight ? white:mix(c,ground,0.84),0.7,highlight ? 1:0.68+0.32*e.velocity)
                }}
            } else {
                for (k,hit) in tr.hits {
                    let beat=Double(k)/4
                    if beat>=end || beat+0.25<viewStart {continue}
                    let extent=max(1.25,scale*0.21)
                    let amp=h*(0.25+0.75*hit.v)
                    box(R(x:x(beat),y:topY+h-amp,width:extent,height:amp),c,min(2,extent/2),gain*(0.5+hit.v*0.48))
                }
            }
            if !tr.envelope.isEmpty && !openControls.contains(r) {
                let path=NSBezierPath()
                func point(_ time:Double,_ value:Double)->P {P(x:x(time),y:topY+h*(1-value/2))}
                path.move(to:point(viewStart,tr.value(viewStart)))
                for k in tr.envelope.keys.sorted() {
                    let t=Double(k)/4
                    if t>=viewStart && t<end {path.line(to:point(t,tr.envelope[k]!))}
                }
                path.line(to:point(end,tr.value(end)))
                trace(path.cgPath,white,0.85*gain,line:1.2,flat:0.6)
            }
        }
    }
}

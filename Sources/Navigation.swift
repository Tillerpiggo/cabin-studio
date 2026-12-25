import AppKit

// The song and the visible grid have separate ends. Browsing the empty
// space is a view change. Only writing there or moving End edits the song.
extension Editor {
    var displayedBars:Int {endPreview ?? p.bars}
    var lengthLabel:String {displayedBars==1 ? "1 bar":"\(displayedBars) bars"}
    // The last fifth of a fitted view is a writable continuation of the grid.
    // Keep its scale stable while dragging an end marker or drawing a note.
    var gridWidth:Double {timelineWidth*(p.score || p.bars==512 ? 1:0.80)}
    var beatScale:Double {gridWidth/span}
    var rollScale:Double {gridWidth/rollSpan}
    var visibleBeats:Double {timelineWidth/beatScale}
    var rollVisible:Double {timelineWidth/rollScale}
    var editLimit:Double {p.score ? p.length:2048}
    func panLimit(_ length:Double)->Double {
        if p.score {return max(0,p.length-length)}
        let end=max(Double(endPreview ?? p.bars)*4,regionDrag?.preview.end ?? 0)
        return max(0,min(editLimit-length,max(p.length,end)-length*0.22))
    }
    var rightLimit:Double {panLimit(span)}
    var rollLimit:Double {panLimit(rollSpan)}
    var endX:Double {timelineX+(Double(displayedBars)*4-viewStart)*beatScale}
    var pianoEndX:Double {timelineX+(Double(displayedBars)*4-rollStart)*rollScale}
    var endHandle:R {R(x:clamp(endX-3,timelineX,width-80),y:bottom+49,width:53,height:24)}
    var pianoEndHandle:R {R(x:clamp(pianoEndX-3,timelineX,width-75),y:dockY+38,width:47,height:18)}
    var rowsOnScreen:Int {max(0,min(rowCount-trackTop,Int(ceil(trackExtent+trackFraction-0.00001))))}
    var keyOffset:Double {
        if let fixedPitches {return fixedPitches.top-pitchExtent}
        return Double(low)+pitchFraction
    }
    func syncPianoKeys(){
        // Extra room below pitch zero is empty, never a playable negative key.
        if fixedPitches != nil {low=clamp(Int(floor(keyOffset)),0,127)}
    }
    func positionPitches(_ offset:Double){
        if let fixed=fixedPitches {
            let next=clamp(offset,min(0,keyOffset),128-pitchExtent)
            fixedPitches=(min(128,next+pitchExtent),fixed.step)
            syncPianoKeys()
        }else{
            let position=clamp(offset,0,128-pitchExtent)
            low=Int(position);pitchFraction=position-Double(low)
        }
    }
    func positionTracks(_ offset:Double){
        // When the viewport grows, preserve the scrolled top lane and let
        // empty space appear below the last lane until the user scrolls back.
        let retained=arranging && manualRow != nil ? min(stripOffset,Double(rowCount-1)):0
        let position=clamp(offset,0,max(0,retained,Double(rowCount)-(arranging ? trackExtent:Double(laneCount))))
        trackTop=Int(position);trackFraction=position-Double(trackTop)
    }
    func refreshTimeline(_ piano:Bool=false){
        navigationUntil=now+0.13
        display.panels |= piano && docked ? 2:1
        needsDisplay=true
    }
    func timeScrollBar(_ y:Double,_ piano:Bool) {
        let left=timelineX,w=timelineWidth,start=piano ? rollStart:viewStart
        let size=piano ? rollVisible:visibleBeats,range=piano ? rollLimit:rightLimit
        let rail=R(x:left,y:y,width:w,height:7)
        let thumb=min(w,max(32,w*size/(range+size))),travel=w-thumb
        let offset=travel*start/max(0.000001,range)
        box(rail,ground,3.5)
        let target=rail.insetBy(dx:0,dy:-4)
        box(R(x:left+offset,y:y,width:thumb,height:7),hot(target) ? white:dim,3.5,travel>0 ? 0.82:0.24)
        guard travel>0 else{return}
        zone(target,piano ? "Pan the piano roll independently":"Pan the arrangement independently"){pt,first in
            if first {
                self.startValue=pt.x-left-offset
                if !(0...thumb).contains(self.startValue) {self.startValue=thumb/2}
            }
            let start=clamp((pt.x-left-self.startValue)/travel,0,1)*range
            if piano {self.rollStart=start;self.rollFollow=false}
            else {self.viewStart=start;self.follow=false}
            self.refreshTimeline(piano)
        }
    }
    func dismissByScroll(_ dy:Double) {
        if now-lastDismissScroll>0.32 {dismissTravel=0}
        lastDismissScroll=now
        dismissTravel=max(0,dismissTravel-dy)
        if dismissTravel>=42 {
            dismissTravel=0;wheelDelta = .zero;scrollLockUntil=now+0.38
            closeDock();message("Piano roll hidden · Tab to reopen")
        }
    }
    func scrollGrid(_ pt:P,_ dx:Double,_ dy:Double,_ mods:NSEvent.ModifierFlags,piano:Bool?=nil){
        let roll=piano ?? (docked && pt.y>=dockY)
        if roll && !docked {return}
        let zoom=mods.contains(.option)
        let vertical=mods.contains(.command) || mods.contains(.control)
        if zoom || vertical {
            let timeOnly=zoom && mods.contains(.shift)
            let delta=timeOnly ? (abs(dx)>abs(dy) ? -dx:dy):zoom ? -dx:0
            if delta != 0 {zoomTimeline(exp(clamp(delta*0.008,-3,3)),anchor:pt.x,piano:roll)}
            if !timeOnly && dy != 0 {
                let factor=exp(clamp(dy*0.009,-3,3))
                if roll {pitchZoom(factor,clamp((keyArea.maxY-pt.y)/keyArea.height,0,1))}
                else {zoomRows(factor,pt.y)}
            }
        }else if mods.contains(.shift) {
            panBy(-(abs(dx)>abs(dy) ? dx:dy)*1.85,piano:roll)
        }else{
            if dx != 0 {panBy(-dx*1.65,piano:roll)}
            if dy != 0 {
                if roll {positionPitches(keyOffset+dy*1.35*pitchExtent/keyArea.height)}
                else {positionTracks(Double(trackTop)+trackFraction-dy*1.45/arrangementRow)}
            }
        }
        refreshTimeline(roll)
    }
    // Trackpads already include macOS momentum. Only ease discrete wheel
    // ticks, preserving their total travel at any refresh rate.
    func glide(_ seconds:Double){
        scrollHaul(seconds)
        if wheelDelta != .zero {
            let amount=1-exp(-seconds*34)
            let step=P(x:wheelDelta.x*amount,y:wheelDelta.y*amount)
            wheelDelta.x-=step.x;wheelDelta.y-=step.y
            if abs(wheelDelta.x)+abs(wheelDelta.y)<0.12 {wheelDelta = .zero}
            scrollGrid(wheelAnchor,step.x,step.y,wheelMods)
        }
        let noteBox=marquee != nil && docked
        let selecting=trackBox != nil || noteBox
        guard let drag,arranging,now-dragStart>0.17,
              selecting || loopDrag != nil || (!shift && (endPreview != nil || noteDrag != nil && docked || regionDrag != nil)) else{return}
        if selecting && abs(pointer.y-origin.y)>3 {
            let grid=noteBox ? keyArea:trackGrid,y=pointer.y
            let edge=y>grid.maxY-14 ? y-grid.maxY+14:min(0,y-grid.minY-14)
            if noteBox {
                let old=keyOffset
                positionPitches(old-seconds*clamp(edge*0.9,-45,45))
                if old != keyOffset {drag.action(pointer,false);refreshTimeline(true)}
            }else{
                let old=stripOffset
                positionTracks(old+seconds*clamp(edge*0.4,-18,18))
                if old != stripOffset {updateTrackBox(pointer)}
            }
        }
        let x=pointer.x
        let right=timelineX+timelineWidth
        let edge=x>right-24 ? x-right+24:min(0,x-timelineX-24)
        guard edge != 0,abs(pointer.x-origin.x)>3 else{return}
        let piano=noteBox || loopDrag?.piano==true || noteDrag != nil || regionDrag?.piano==true || (endPreview != nil && endInPiano)
        let scale=piano ? rollScale:beatScale
        let old=piano ? rollStart:viewStart
        let rate=clamp(edge*33,-1500,1500)
        // Limit the rate on very long arrangements to keep snapping controllable.
        let speed=clamp(rate/scale,-64,64)
        panBy(seconds*speed*scale,piano:piano)
        if old != (piano ? rollStart:viewStart) {
            if trackBox != nil {updateTrackBox(pointer)}else if regionDrag != nil {updateRegion(pointer)}else{drag.action(pointer,false)}
        }
    }
    func extendThrough(_ beat:Double){
        guard !p.score,beat>p.length,p.bars<512 else{return}
        let oldSpan=rollSpan
        p.bars=min(512,Int(ceil(beat/4)))
        rollLength=oldSpan;rollFollow=false
    }
    var minimumBars:Int {
        var end=min(p.length,(audio.clip?.duration ?? 0)*p.tempo/60)
        for track in p.tracks {
            for c in track.midi?.regions ?? [] {end=max(end,c.end)}
            for n in track.midi?.notes ?? [] {end=max(end,min(p.length,n.end))}
            for name in parameters {
                if let last=track.points(name).keys.max(){end=max(end,(Double(last)+1)/4)}
            }
        }
        return clamp(Int(ceil(end/4)),1,p.bars)
    }
    func changeLength(_ requested:Int,piano:Bool=false){
        guard !p.score else{return}
        let n=clamp(requested,minimumBars,512)
        if n != p.bars {
            let fit=piano ? rollLength==0 && rollStart==0:viewLength==0 && viewStart==0
            edit{$0.bars=n}
            if !fit {
                if piano {rollStart=max(0,p.length-rollSpan);rollFollow=false}
                else {viewStart=max(0,p.length-span);follow=false}
            }
            message("Project end · \(lengthLabel) · "+timeLabel(p.length)+" · ⌘Z to undo")
        }else if n != requested {message("Keep at least \(minimumBars) bars for existing material · Maximum 512")}
        else {constrainWindow();redraw()}
    }
    func finishEndDrag(){
        guard let end=endPreview else{return}
        endPreview=nil
        if end != p.bars && endStartedFit {
            if endInPiano {rollStart=0;rollLength=0}else{viewStart=0;viewLength=0}
        }
        changeLength(end,piano:endInPiano)
        endInPiano=false
    }
    func lengthMenu(_ at:P){
        let menu=NSMenu()
        for n in [1,4,8,16,32,0] {
            let item=menu.addItem(withTitle:n==0 ? "Set Length…":"Add \(n) bar"+(n==1 ? "":"s"),action:#selector(lengthChoice(_:)),keyEquivalent:"")
            item.tag=n;item.target=self
            if p.bars+n>512 {item.action=nil}
        }
        menu.popUp(positioning:nil,at:at,in:self)
    }
    @objc func lengthChoice(_ sender:NSMenuItem){
        if sender.tag>0 {changeLength(p.bars+sender.tag)}else{setLength()}
    }
    func setLength(){
        guard !p.score else{message("Confluence Rush uses the original score length");return}
        let a=NSAlert();a.messageText="Project length in bars"
        a.informativeText="Choose \(minimumBars)–512 bars. Existing notes, automation and audio stay in place."
        let input=NSTextField(frame:R(x:0,y:0,width:200,height:25))
        input.stringValue=String(p.bars);a.accessoryView=input;a.window.initialFirstResponder=input
        a.addButton(withTitle:"Set Length");a.addButton(withTitle:"Cancel")
        if a.runModal() == .alertFirstButtonReturn,let n=Int(input.stringValue),(minimumBars...512).contains(n) {changeLength(n)}
    }
    func drawEnd(_ top:Double,_ base:Double,_ roll:Bool=false){
        guard !p.score else{return}
        let endX=roll ? pianoEndX:self.endX
        let right=timelineX+timelineWidth,x=clamp(endX,timelineX,timelineX+timelineWidth)
        if (endPreview==nil || roll != endInPiano) && (endX>right || endX<timelineX) {return}
        let tint=0xf3c872,area=R(x:x,y:top,width:max(0,right-x),height:base-top)
        // ground at 33% followed by white at 3.5%, composed into one fill.
        box(area,0x26272c,0,0.35345)
        box(R(x:x-0.75,y:top,width:1.5,height:base-top),tint,0,0.82)
        if !roll && area.width>0 {
            zone(area,"Double-click a MIDI lane here to add a region and extend the song"){pt,first in
                guard first else{self.updateTrackBox(pt);return}
                if !self.commandHeld && self.clicks != 2 && self.trackGrid.contains(pt) {
                    self.beginTrackBox(pt);return
                }
                self.drag=nil
                if self.clicks==2 || self.commandHeld {
                    let beat=self.viewStart+(pt.x-self.timelineX)/self.beatScale
                    if let index=self.rowAt(pt),let r=self.strips[index].track,self.strips[index].parameter==nil {
                        self.newRegion(r,beat)
                    }else{self.changeLength(Int(floor(beat/4))+1)}
                }
            }
        }
        let handle=roll ? pianoEndHandle:endHandle
        box(handle.insetBy(dx:-1,dy:-1),panelFill,5)
        box(handle,tint,5,hot(handle) || endPreview != nil ? 1:0.88)
        if endPreview != nil {
            text(lengthLabel,handle.midX,handle.midY,roll ? 8:9,ground,.bold,0.5,true)
        }else{
            symbol("arrow.left.and.right",handle.minX+10,handle.midY,9,ground)
            text("End",handle.midX+6,handle.midY,10,ground,.bold,0.5,true)
        }
        if !roll && endPreview==nil && p.bars<512 {
            let add=R(x:x+6,y:laneStart+4,width:min(64,right-x-10),height:min(23,base-laneStart-6))
            if add.width>50 {
                pill(add,"+ Bar","Add a bar here · Shift-click for four",true,tint){self.changeLength(self.p.bars+(self.shift ? 4:1))}
            }
        }
        zone(handle,roll ? "Drag piano end marker to extend the project":"Drag End to set the last bar · Double-click to type a length"){pt,first in
            let scale=roll ? self.rollScale:self.beatScale
            if first {
                if self.clicks==2 {self.drag=nil;self.setLength();return}
                self.endInPiano=roll
                self.endStartedFit=roll ? self.rollLength==0 && self.rollStart==0:self.viewLength==0 && self.viewStart==0
                self.endLowerBound=self.minimumBars
                self.endGrab=(pt.x-x)/scale
                self.endPreview=self.p.bars
            }else{
                let target=(roll ? self.rollStart:self.viewStart)+(pt.x-self.timelineX)/scale-self.endGrab
                let delta=target-self.p.length
                let bars=delta*scale>4 ? max(self.p.bars+1,Int((target/4).rounded())):Int((target/4).rounded())
                self.endPreview=clamp(bars,self.endLowerBound,512)
            }
            self.redraw()
        }
    }
}

import AppKit

extension Editor {
    var laneCount:Int {
        if arranging {return min(rowCount,max(1,Int(floor(trackExtent+0.00001))))}
        if p.tracks.count==3 {return 3}
        return min(p.tracks.count,max(3,Int((height-bottom-129)/32)))
    }
    // The keys of a visual track need rows with room for a clip.
    var pitchCount:Int {clamp(p.tracks[selected].visualFX ? Int((height-bottom-133)/16.4):Int((height-bottom-129)/12),8,18)}
    func rollBounds()->R {
        R(x:side+10,y:bottom+102,width:width-side-34,height:floor((height-bottom-129)/Double(laneCount))*Double(laneCount)-4)
    }
    override func scrollWheel(with event:NSEvent){
        let point=convert(event.locationInWindow,from:nil)
        if scrollLibrary(event,point) {return}
        guard point.y>bottom,!perform else{return}
        if arranging {
            guard drag==nil else{return}
            let dx=event.scrollingDeltaX,dy=event.scrollingDeltaY,mods=event.modifierFlags
            // Latch a gesture and its inertia to the pane where it began.
            let precise=event.hasPreciseScrollingDeltas
            let discrete=event.phase.isEmpty && event.momentumPhase.isEmpty
            if event.phase.contains(.began) || discrete || gestureInPiano==nil {
                gestureInPiano=docked && point.y>=dockY-4
                gestureOnHeader=gestureInPiano==true && point.y<keyArea.minY
                if !discrete {dismissTravel=0;scrollLockUntil=0}
            }
            let piano=gestureInPiano==true
            guard now>=scrollLockUntil,!piano || docked else{return}
            let plain=mods.intersection([.command,.option,.control,.shift]).isEmpty
            if piano && plain && event.momentumPhase.isEmpty && abs(dy)>abs(dx)*1.5 {
                let bottomEdge=keyOffset<=0 && dy<0
                if gestureOnHeader || bottomEdge {
                    let amount=gestureOnHeader && event.isDirectionInvertedFromDevice ? -abs(dy):dy
                    dismissByScroll(amount*(precise ? 1:34))
                    return
                }
            }
            if precise {
                wheelDelta = .zero
                scrollGrid(point,dx,dy,mods,piano:piano)
            }else{
                if wheelMods != mods || (wheelAnchor.y>=dockY) != piano {wheelDelta = .zero}
                wheelAnchor=point;wheelMods=mods
                let scale=mods.intersection([.command,.option,.control]).isEmpty ? 34.0:23.0
                wheelDelta.x+=dx*scale;wheelDelta.y+=dy*scale
            }
            return
        }
        scrollTravel-=event.scrollingDeltaY
        let unit=event.hasPreciseScrollingDeltas ? 16.0:1.0
        let amount=Int(scrollTravel/unit)
        if amount==0{return}
        scrollTravel=0
        if !arranging && point.x>side && isPart && roll && !automate {low=clamp(low-amount,0,128-pitchCount)}
        else {trackTop=clamp(trackTop+amount,0,rowCount-laneCount)}
        redraw()
    }
    func laneHeader(_ start:Double){
        let y=start-13
        title("Tracks",16,y)
        if p.tracks.count>laneCount {
            icon("chevron.up",side-50,y,"Scroll to earlier tracks",dim,nil,22){self.trackTop=max(0,self.trackTop-1)}
            icon("chevron.down",side-23,y,"Scroll to later tracks",dim,nil,22){self.trackTop=min(self.p.tracks.count-self.laneCount,self.trackTop+1)}
        }
    }
    func lane(_ r:Int,_ top:Double,_ row:Double) {
        let tr=p.tracks[r],c=tones[tr.color],mid=top+(row-4)/2
        let pad=R(x:10,y:top,width:side-18,height:row-4)
        box(pad,r==selected ? c:button,6,r==selected ? 0.14:0.75)
        if r==selected {outline(pad,c,6,0.5)}
        let key=R(x:17,y:mid-10,width:24,height:20)
        tap(pad,"Select \(tr.name) · Scroll over track names to see more"){
            if self.arranging && self.clicks==2 {self.openDock(r)}
            else {self.selectLane(r);self.roll=r>=3}
        }
        if r>=3,let m=tr.midi {
            symbol("pianokeys",29,mid,14,c)
            let label=m.input==0 ? "Sel":"\(m.input)"
            let route=R(x:side-98,y:mid-10,width:27,height:20)
            box(route,c,4,0.15);text(label,route.midX,mid,10,c,.bold,0.5)
            tap(route,"MIDI input · Rename or change channel"){self.selectLane(r);self.settings()}
        }else{
            let hover=hot(key),lit=now-live[r]<0.16 || hover
            box(key,c,4,lit ? 1:0.18)
            text(keys[r],key.midX,mid,12,lit ? ground:c,.bold,0.5,true)
            tap(key,"Play \(tr.name)  ·  \(keys[r])"){self.trigger(r,1)}
        }
        text(tr.name,49,mid,12,c,.semibold,0,false,side-(r<3 ? 120:150))
        for i in 0...1 {
            let on=i==0 ? tr.mute:tr.solo
            let rect=R(x:side-66+Double(i*26),y:mid-10,width:23,height:20)
            box(rect,on ? (i==0 ? red:tones[5]):ground,4,hot(rect) || on ? 1:0.68)
            text(i==0 ? "M":"S",rect.midX,mid,10,on ? ground:soft,.bold,0.5,true)
            tap(rect,i==0 ? "Mute this track":"Solo this track"){
                self.edit{q in if i==0{q.tracks[r].mute.toggle()}else{q.tracks[r].solo.toggle()}}
            }
        }
    }
    func preview(_ r:Int,_ grid:R){
        guard let m=p.tracks[r].midi else{return}
        box(grid,ground,4)
        let begin=Double(bar*4), end=begin+4
        let events=m.notes.filter{$0.end>begin && $0.start<end}
        for i in 1..<16 {
            box(R(x:grid.minX+Double(i)*grid.width/16,y:grid.minY,width:1,height:grid.height),border,0,i%4==0 ? 1:0.4)
        }
        if events.isEmpty {text(selectTool ? "⌘-click to draw MIDI notes":"Click to draw MIDI notes",grid.midX,grid.midY,11,dim,.medium,0.5)}
        else {
            let minPitch=events.map{$0.pitch}.min()!-2,maxPitch=events.map{$0.pitch}.max()!+2
            let size=(grid.height-4)/Double(maxPitch-minPitch)
            for e in events {
                let x=grid.minX+max(0,e.start-begin)*grid.width/4
                let w=min(grid.maxX-x,(e.end-max(e.start,begin))*grid.width/4)
                box(R(x:x,y:grid.minY+size*Double(maxPitch-e.pitch),width:max(1,w-1),height:clamp(size,2,6)),tones[p.tracks[r].color],1,p.enabled(r) ? 0.35+0.65*e.velocity:0.2)
            }
        }
        tap(grid,"Open \(p.tracks[r].name) in the piano roll"){self.selectLane(r);self.roll=true}
    }
    func piano(_ area:R){
        let r=selected, c=accentColor
        guard let m=p.tracks[r].midi else{return}
        low=clamp(low,0,128-pitchCount)
        let dy=area.height/Double(pitchCount)
        let grid=R(x:area.minX+42,y:area.minY,width:area.width-42,height:area.height)
        let px=grid.width/4,begin=Double(bar*4),cast=castKeys(),picked=pickedPitches,tr=p.tracks[r]
        var screens=[KeyScreens.Place]()
        for j in 0..<pitchCount {
            let pitch=low+j, y=area.maxY-Double(j+1)*dy, black=[1,3,6,8,10].contains(pitch%12)
            let row=R(x:area.minX,y:y,width:41,height:dy-0.6)
            let lit=held.contains{$0.lane==m.id && $0.event.pitch==pitch}
            let tint=tr.visualFX ? helixColors[tr.effect(pitch)]:c,marked=picked.contains(pitch)
            box(row,lit ? c:black ? 0x31333f:0xabb1c3,1)
            if marked && !lit {box(row,tint,1,0.42)}
            var middle=row.midX
            if let cast,let action=keyAction(pitch),let r=keyScreen(R(x:row.minX-2,y:y,width:41,height:dy),18,cast.aspect) {
                box(r,0x0a0c11,2);box(r,tint,2,0.16);middle=(r.maxX+row.maxX)/2
                screens.append(.init(pitch:pitch,action:action,rect:r))
                if printingFrame {printKey(action,r)}
            }
            text(pitchName(pitch),middle,row.midY,min(10,dy-1),black && !lit ? white:ground,.medium,0.5,true)
            box(R(x:grid.minX,y:y,width:grid.width,height:dy-0.6),black ? 0x15161e:0x20222c)
            if marked {markRow(R(x:grid.minX,y:y,width:grid.width,height:dy-0.6),tint)}
            zone(row,"Play \(pitchName(pitch)) · Hold to keep it going · Scroll over the grid for other pitches"){pt,first in
                self.strikeKey(first ? pitch:self.pianoKey(P(x:row.midX,y:pt.y))?.pitch ?? pitch,first,0.9)
            }
        }
        showKeys(screens,in:R(x:area.minX,y:area.minY,width:41,height:area.height))
        for i in 0..<4 {box(R(x:grid.minX+px*Double(i),y:grid.minY,width:1,height:grid.height),soft,0,0.4)}
        for b in noteGrid.lines(begin,4,px) {
            box(R(x:grid.minX+(b-begin)*px,y:grid.minY,width:1,height:grid.height),soft,0,0.12)
        }
        noteCanvas(grid,begin,4,pitchCount,noteGrid)
    }
}

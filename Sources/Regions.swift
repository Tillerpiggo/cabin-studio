import AppKit

// Beat ranges are half-open. Notes belong to the range containing their
// attack, so moving a region never chops a held note at the next downbeat.
struct MIDIRegion:Codable,Hashable {
    var start:Double,cycle:Double,length:Double
    var quantize:Quantize?
    // The phrase of a block on a Text track. Its notes take the words in turn.
    var words:String?
    var end:Double {start+length}
    var sourceEnd:Double {start+cycle}
    var repeats:Bool {length>cycle}
    func contains(_ t:Double)->Bool {t>=start && t<end}
    func source(_ t:Double)->Double {
        if t<sourceEnd || t>=end {return t}
        return start+(t-start).truncatingRemainder(dividingBy:cycle)
    }
}

extension Part {
    func validateRegions(_ limit:Double)->Bool {
        var previous=0.0
        for clip in regions ?? [] {
            if clip.start<previous || clip.cycle<0.25 || clip.length<clip.cycle || clip.end>limit+0.00001 || clip.quantize?.valid==false {return false}
            previous=clip.end
        }
        return quantize?.valid ?? true
    }
    // Untouched legacy files need no migration or changes on disk. Infer a
    // phrase for each run of occupied bars, respecting manual boundaries.
    func phrases(_ limit:Double)->[MIDIRegion] {
        let fixed=regions ?? []
        var out=[MIDIRegion](),i=0
        for n in notes.sorted(by:{$0.start<$1.start}) where n.start<limit {
            while i<fixed.count && fixed[i].end<=n.start {i+=1}
            if i<fixed.count && fixed[i].contains(n.start) {continue}
            let a=max(floor(n.start/4)*4,i>0 ? fixed[i-1].end:0)
            let b=min(limit,ceil(n.end/4)*4,i<fixed.count ? fixed[i].start:limit)
            if let last=out.last,last.end>=a {
                let size=max(b,last.end)-last.start
                out[out.count-1]=MIDIRegion(start:last.start,cycle:size,length:size,quantize:quantize)
            }else if b>a {out.append(MIDIRegion(start:a,cycle:b-a,length:b-a,quantize:quantize))}
        }
        return (out+fixed).sorted{$0.start<$1.start}
    }
    func sourceTime(_ beat:Double)->Double {
        regions?.first(where:{$0.repeats && $0.contains(beat)})?.source(beat) ?? beat
    }
    // A repeated hit carries its source UUID in the editor. There is only
    // one editable note. Rendering and MIDI export use the same expansion.
    func performedNotes(_ independent:Bool=false)->[Pitch] {
        guard let regions,regions.contains(where:{$0.repeats}) else{return notes}
        var result=notes
        for c in regions where c.repeats {
            for n in notes where n.start>=c.start && n.start<c.sourceEnd {
                var t=n.start+c.cycle
                while t<c.end-1e-8 {
                    var echo=n
                    echo.start=t
                    echo.duration=min(n.duration,c.end-t)
                    if independent {echo.id=UUID()}
                    result.append(echo)
                    t+=c.cycle
                }
            }
        }
        return result.sorted{$0.start<$1.start}
    }
    // Destructive bar edits through a loop make that loop concrete so the
    // unaffected repetitions are preserved verbatim.
    mutating func unlink(_ c:MIDIRegion) {
        guard c.repeats,let i=regions?.firstIndex(of:c) else{return}
        let source=notes.filter{c.contains($0.start)}
        var temp=Part(notes:source)
        temp.regions=[c]
        notes.removeAll{c.contains($0.start)}
        notes+=temp.performedNotes(true)
        regions?[i]=c.piece(c.start,c.end,source)
    }
    mutating func prepareBar(_ bar:Int,delete:Bool=false){
        let a=Double(bar*4),b=a+4
        guard let list=regions else{return}
        for c in list where c.start<b && c.end>a {unlink(c)}
        if delete {
            regions=regions?.compactMap{c in
                if c.end<=a {return c}
                var next=c
                if c.start>=b {next.start-=4;return next}
                next.words=c.without(a,b,notes)
                next.start=min(a,c.start)
                next.length-=min(c.end,b)-max(c.start,a)
                next.cycle=next.length
                return next.length>=0.25 ? next:nil
            }
        }
    }
}
struct RegionDrag {
    var lane:Int,clip:MIDIRegion,loop:Bool,copy:Bool
    var grab:Double,target:Int,preview:MIDIRegion
    var moved=false,valid=true,resize=false,piano=false
    var group=[RegionKey:RegionKey]()
}

extension Editor {
    func rebuildRegions(){
        index.follow(p);regionRows=index.regions(p.length)
        regionKeys=Set(regionKeys.compactMap{key in
            guard regionRows.indices.contains(key.lane),
                  let clip=regionRows[key.lane].first(where:{$0.start==key.clip.start}) else{return nil}
            return RegionKey(key.lane,clip)
        })
    }
    func regionAt(_ r:Int,_ beat:Double)->MIDIRegion? {
        regionRows[r].first{$0.contains(beat)}
    }
    func selectRegion(_ r:Int,_ clip:MIDIRegion){
        noteFocus=false;selectLane(r);unpick();selection=[];activeRegion=clip;redraw()
    }
    func newRegion(_ r:Int,_ beat:Double) {
        guard regionAt(r,beat)==nil,beat>=0,beat<editLimit else{return}
        let rows=regionRows[r]
        let start=max(floor(beat/4)*4,rows.last{$0.end<=beat}?.end ?? 0)
        let end=min(editLimit,rows.first{$0.start>beat}?.start ?? editLimit,floor(beat/4)*4+4)
        guard end-start>=0.25 else{return}
        let clip=MIDIRegion(start:start,cycle:end-start,length:end-start,quantize:p.tracks[r].midi?.quantize)
        edit{q in
            q.bars=max(q.bars,Int(ceil(end/4)))
            q.tracks[r].midi?.regions=(rows+[clip]).sorted{$0.start<$1.start}
        }
        openDock(r);selectRegion(r,clip)
        if clip.start<rollStart || clip.end>rollStart+rollVisible {
            rollStart=clip.start;rollFollow=false;constrainWindow()
        }
        if !editWords(r,clip) {message("New region · ⌘-click in Piano to draw notes")}
    }
    func splitRegion(_ r:Int,_ c:MIDIRegion,_ beat:Double){
        split([RegionKey(r,c)],beat)
    }
    // Cuts all of them at one beat, in one step. The parts after it stay selected,
    // so Delete trims the ends off.
    private func split(_ keys:[RegionKey],_ beat:Double){
        let cut=(beat*4).rounded()/4,keys=keys.filter{cut-$0.clip.start>=0.25 && $0.clip.end-cut>=0.25}
        guard let first=keys.first else{message("Place the playhead inside a region, then press ⌘T");return}
        func part(_ k:RegionKey,_ a:Double,_ b:Double)->MIDIRegion {k.clip.piece(a,b,p.tracks[k.lane].midi?.notes ?? [])}
        let rights=keys.map{RegionKey($0.lane,part($0,cut,$0.clip.end))}
        let rows=zip(keys,rights).map{k,right in
            (regionRows[k.lane].filter{$0 != k.clip}+[part(k,k.clip.start,cut),right.clip]).sorted{$0.start<$1.start}
        }
        edit{q in
            for (k,row) in zip(keys,rows) {
                q.tracks[k.lane].midi?.unlink(k.clip)
                q.tracks[k.lane].midi?.regions=row
            }
        }
        let lane=keys.contains{$0.lane==selected} ? selected:first.lane
        selectRegion(lane,rights.first{$0.lane==lane}!.clip);regionKeys=Set(rights)
        message("Split "+(keys.count==1 ? p.tracks[lane].name:"\(keys.count) regions")+" at \(barLabel(cut)) · Delete removes the part after the cut")
    }
    // The selected regions under the playhead, or else the one on the selected
    // track.
    func splitAtHead(){
        let hits=regionKeys.filter{$0.clip.contains(pos)}.sorted{$0.lane<$1.lane}
        split(hits.isEmpty ? regionAt(selected,pos).map{[RegionKey(selected,$0)]} ?? []:hits,pos)
    }
    func stopLoop(_ r:Int,_ c:MIDIRegion){
        guard c.repeats else{return}
        var base=c;base.length=c.cycle
        let rows=regionRows[r].map{$0==c ? base:$0}
        edit{$0.tracks[r].midi?.regions=rows}
        selectRegion(r,base)
    }
    func startRegion(_ r:Int,_ c:MIDIRegion,_ pt:P,_ loop:Bool,resize:Bool=false,piano:Bool=false){
        let key=RegionKey(r,c)
        let sizing=resize && !option
        let preserveNotes=sizing && selected==r && !selection.isEmpty
        let prior=selection
        if !loop && !sizing && clicks==1 && (shift || commandHeld) {
            if piano {
                drag=nil;noteFocus=false;selection=[]
                if regionKeys.contains(key) {regionKeys.remove(key)}else{regionKeys.insert(key)}
                redraw()
            }else{beginTrackBox(pt,hit:key)}
            return
        }
        if !loop && clicks==1 && regionKeys.count>1 && regionKeys.contains(key) {
            let chosen=regionKeys
            noteFocus=false;selectLane(r);regionKeys=chosen;selection=[]
        }else{selectRegion(r,c)}
        if preserveNotes {selection=prior;noteFocus=true}
        let t=piano ? rollStart+(pt.x-timelineX)/rollScale:viewStart+(pt.x-timelineX)/beatScale
        if clicks==2 && !sizing && !option {
            drag=nil
            if loop {stopLoop(r,c)}else if !editWords(r,c) {
                openDock(r);rollStart=c.start;rollLength=c.length;rollFollow=false;constrainWindow()
            }
            return
        }
        regionDrag=RegionDrag(lane:r,clip:c,loop:loop,copy:option && !loop,grab:t-(loop || sizing ? c.end:c.start),target:r,preview:c,resize:sizing,piano:piano)
    }
    func updateRegion(_ pt:P){
        guard var d=regionDrag,abs(pt.x-origin.x)>3 || abs(pt.y-origin.y)>3 || d.moved else{return}
        d.moved=true
        if !d.loop && !d.resize {d.copy=option}
        let scale=d.piano ? rollScale:beatScale
        let beat=(d.piano ? rollStart:viewStart)+(pt.x-timelineX)/scale-d.grab
        let snap=scale<5 ? 4.0:scale<18 ? 1.0:0.25
        if d.resize {previewLength(d,beat,snap);return}
        let c=d.clip
        d.valid=true
        if d.loop {
            let bound=regionRows[d.lane].first{$0.start>=c.end}?.start ?? editLimit
            let size=beat-c.start
            let whole=(size/c.cycle).rounded()*c.cycle
            let snapped=abs(size-whole)*beatScale<8 ? whole:(size/snap).rounded()*snap
            d.preview.length=clamp(snapped,c.cycle,bound-c.start)
        }else{
            if d.piano {d.target=d.lane}
            else if let j=rowAt(pt),let r=strips[j].track,strips[j].parameter==nil {d.target=r}
            else {d.valid=false}
            let wanted=clamp((beat/snap).rounded()*snap,0,editLimit-c.length)
            if regionKeys.count>1 {planGroup(&d,wanted)}else{
                let taken=regionRows[d.target].filter{d.copy || d.lane != d.target || $0 != c}
                // Snap a copy to the nearest open gap. Never erase a neighbour.
                var a=0.0,best:Double?
                for i in 0...taken.count {
                    let b=i<taken.count ? taken[i].start:editLimit
                    if b-a>=c.length-0.000001 {
                        let x=clamp(wanted,a,b-c.length)
                        if best==nil || abs(wanted-x)<abs(wanted-best!) {best=x}
                    }
                    if i<taken.count {a=taken[i].end}
                }
                d.preview.start=best ?? wanted
                if best==nil {d.valid=false}
            }
        }
        regionDrag=d
        let kind=d.loop ? "Loop":d.copy ? "Copy":"Move"
        let bars=String(format:"%.2f",d.preview.start/4+1)
        let value=d.loop ? String(format:"%.2f ×",d.preview.length/c.cycle):p.tracks[d.target].name+" · Bar "+bars
        message(d.valid ? kind+" · "+value+" · Esc to cancel":"No free space at this destination")
        redraw()
    }
    func finishRegion(){
        guard let d=regionDrag else{return}
        regionDrag=nil;redraw()
        defer{constrainWindow()}
        guard p.tracks.indices.contains(d.lane),p.tracks.indices.contains(d.target),regionRows[d.lane].contains(d.clip) else{return}
        if !d.moved {
            if d.resize {noteFocus=false;selection=[]}
            else if !d.loop && !option && regionKeys.count>1 {regionKeys=[RegionKey(d.lane,d.clip)]}
            return
        }
        guard d.valid else{message("Region unchanged");return}
        let src=d.lane,dst=d.target,c=d.clip,next=d.preview
        if src==dst && c==next && !d.copy {until=0;return}
        if d.resize {commitLength(d);return}
        if !d.group.isEmpty {commitGroup(d);return}
        guard let part=p.tracks[src].midi else{return}
        let from=regionRows[src].filter{$0 != c}
        let target=(src==dst && !d.copy ? from:regionRows[dst])+[next]
        let moved=part.notes.filter{c.contains($0.start)}.map{n -> Pitch in
            var copy=n;copy.start=next.start+(n.start-c.start)
            if d.copy {copy.id=UUID()}
            return copy
        }
        let last=max(next.end,moved.map(\.end).max() ?? 0)
        let fitted=viewLength==0
        let oldStart=viewStart
        edit{q in
            if !q.score {q.bars=max(q.bars,min(512,Int(ceil(last/4))))}
            if !d.loop {
                if !d.copy {
                    q.tracks[src].midi?.notes.removeAll{c.contains($0.start)}
                    q.tracks[src].midi?.regions=from
                }
                q.tracks[dst].midi?.notes+=moved
            }
            q.tracks[dst].midi?.regions=target.sorted{$0.start<$1.start}
        }
        if fitted {viewStart=0;viewLength=0}
        else if next.start>=oldStart+visibleBeats {viewStart=next.start;constrainWindow()}
        selectRegion(dst,next)
        message((d.loop ? "Loop updated":d.copy ? "Independent copy":"Region moved")+" · ⌘Z to undo")
    }
}

extension Editor {
    func separateRepeats(_ r:Int,_ c:MIDIRegion){
        var rows=regionRows[r].filter{$0 != c}
        var start=c.start
        while start<c.end-0.00001 {
            let len=min(c.end-start,c.cycle)
            if len<0.25 && !rows.isEmpty {
                let i=rows.count-1
                rows[i].cycle+=len;rows[i].length+=len
            }else{rows.append(c.piece(start,start+len,p.tracks[r].midi?.notes ?? []))}
            start+=len
        }
        edit{q in
            q.tracks[r].midi?.unlink(c)
            q.tracks[r].midi?.regions=rows.sorted{$0.start<$1.start}
        }
        message("Repeats are now independent regions")
    }
    func regionRect(_ c:MIDIRegion,_ lane:R)->R {
        R(x:timelineX+(c.start-viewStart)*beatScale+0.6,y:lane.minY,width:max(1,c.length*beatScale-1.4),height:lane.height)
    }
    func regionBand(_ h:Double)->Double {h>=30 ? (h>=48 ? 16:13):0}
    func drawPhrase(_ r:Int,_ c:MIDIRegion,_ rect:R,_ ghost:Bool=false){
        let active=regionKeys.contains(RegionKey(r,c))
        let enabled=index.heard[r],tone=tones[p.tracks[r].color]
        let tint=ghost && regionDrag?.valid==false ? red:enabled ? (active ? mix(tone,white,0.30):mix(tone,ground,0.16)):0x6b7079
        let ctx=NSGraphicsContext.current!.cgContext
        ctx.saveGState();defer{ctx.restoreGState()}
        ctx.clip(to:rect)
        box(rect,tint,4,ghost ? 0.63:enabled ? 1:0.78)
        let band=regionBand(rect.height)
        if band>0 {
            box(R(x:rect.minX,y:rect.minY,width:rect.width,height:band),active ? mix(tone,white,0.62):enabled ? mix(tone,ground,0.62):0x484c55,2)
        }
        if c.repeats {
            let step=c.cycle*beatScale
            let x=rect.minX+step
            box(R(x:x,y:rect.minY,width:max(0,rect.maxX-x),height:rect.height),ground,0,0.26)
            var mark=x
            while mark<rect.maxX {
                box(R(x:mark,y:rect.minY,width:1,height:rect.height),ground,0,0.65)
                box(R(x:mark+1,y:rect.minY,width:1,height:rect.height),white,0,0.40)
                mark+=max(3,step)
            }
        }
        if band>0 && rect.width>62 {
            let label=max(rect.minX,ghost ? timelineX:0)
            let limit=min(180,rect.maxX-label-33)
            if limit>30 {
                box(R(x:label+6,y:Double(rect.minY)+band/2-3,width:6,height:6),active ? ground:tone,3)
                text((c.words ?? p.tracks[r].name)+(c.quantize.map{"  ·  Q "+$0.title} ?? ""),label+17,rect.minY+band/2,band>14 ? 11:10,active ? ground:white,.semibold,0,false,limit)
            }
        }
        if ghost {outline(rect,white,4,0.95,2)}
        else {outline(rect,white,4,0.19,0.75)}
    }
    func phraseControls(_ r:Int,_ lane:R) {
        let ctx=NSGraphicsContext.current!.cgContext
        ctx.saveGState();ctx.clip(to:lane);defer{ctx.restoreGState()}
        for c in regionRows[r] where c.start<viewStart+visibleBeats && c.end>viewStart {
            let rect=regionRect(c,lane)
            let hover=hot(rect)
            if regionKeys.contains(RegionKey(r,c)) {outline(rect,white,4,1,1.6)}
            else if hover {outline(rect,white,4,0.88,1)}
            let target=rect.intersection(lane)
            zone(target,"Drag region to move · ⌥ drag to copy · Shift-drag to box-select · Right-click to split"){pt,first in
                if first {self.startRegion(r,c,pt,false)}else{self.updateRegion(pt)}
            }
            if rect.maxX<=lane.maxX+1 && rect.width>=7 {
                let w=min(23,max(6,rect.width*0.42))
                let handle=R(x:rect.maxX-w,y:rect.minY,width:w,height:min(16,rect.height*0.5))
                let tint=white
                let grab=hot(handle)
                box(handle,grab ? white:mix(tones[p.tracks[r].color],ground,0.80),3,grab ? 1:0.62)
                if w>=14 {symbol("arrow.clockwise",handle.midX,handle.midY,10,grab ? ground:tint)}
                else {box(R(x:handle.midX-1,y:handle.minY+3,width:2,height:handle.height-6),tint,1)}
                let grip=R(x:rect.maxX-w,y:rect.midY,width:w,height:rect.height/2)
                lengthGrip(grip)
                let hit=R(x:grip.minX,y:grip.minY,width:grip.width+4,height:grip.height).intersection(lane)
                zone(hit,"Drag lower right to resize · Upper right to loop · ⌥ drag to copy",resizeAt:{_ in true}){pt,first in
                    if first {self.startRegion(r,c,pt,false,resize:true)}else{self.updateRegion(pt)}
                }
                zone(handle,"Drag to loop · Pull left to shorten · Double-click to remove repeats"){pt,first in
                    if first {self.startRegion(r,c,pt,!self.option)}else{self.updateRegion(pt)}
                }
            }
        }
    }
    func regionPreview(_ top:Double,_ row:Double,_ base:Double) {
        guard let d=regionDrag,d.moved,let index=strips.firstIndex(where:{$0.track==d.target && $0.parameter==nil}) else{return}
        let t=top+(Double(index-trackTop)-trackFraction)*row
        let lane=R(x:timelineX,y:t,width:timelineWidth,height:row-3)
        let ctx=NSGraphicsContext.current!.cgContext
        ctx.saveGState();defer{ctx.restoreGState()}
        ctx.clip(to:R(x:timelineX,y:top,width:timelineWidth,height:base-top))
        for (source,dest) in d.group where source != RegionKey(d.lane,d.clip) {
            guard let j=strips.firstIndex(where:{$0.track==dest.lane && $0.parameter==nil}) else{continue}
            let y=top+(Double(j)-stripOffset)*row
            if y+row>top && y<base {
                let strip=R(x:timelineX,y:y,width:timelineWidth,height:row-3)
                drawPhrase(dest.lane,dest.clip,regionRect(dest.clip,strip),true)
            }
        }
        let rect=regionRect(d.preview,lane)
        drawPhrase(d.target,d.preview,rect,true)
        let source=(p.tracks[d.lane].midi?.notes ?? []).filter{d.clip.contains($0.start)}
        if let lo=source.map(\.pitch).min(),let hi=source.map(\.pitch).max() {
            let unit=min(7,(rect.height-7)/Double(hi-lo+1))
            for n in source {
                let y=rect.midY+Double(hi+lo-2*n.pitch)*unit*0.5
                var t=d.preview.start+n.start-d.clip.start
                if t<viewStart-d.clip.cycle {t+=floor((viewStart-t)/d.clip.cycle)*d.clip.cycle}
                while t<min(d.preview.end,viewStart+visibleBeats) {
                    let x=timelineX+(t-viewStart)*beatScale
                    box(R(x:x,y:y-unit*0.32,width:max(1.5,min(n.duration,d.preview.end-t)*beatScale-1),height:max(1.5,unit*0.64)),white,1,0.87)
                    if d.resize && !d.clip.repeats {break}
                    t+=d.clip.cycle
                }
            }
        }
        let x=d.loop || d.resize ? rect.maxX:rect.minX
        box(R(x:x-1,y:top,width:2,height:base-top),white,0,0.85)
        let label=d.resize ? String(format:"%.2f b",d.preview.length):d.loop ? String(format:"↻ %.2f×",d.preview.length/d.clip.cycle):d.copy ? "＋ Copy":"Move"
        let chip=R(x:clamp(x-33,lane.minX,lane.maxX-70),y:lane.midY-9,width:70,height:18)
        box(chip,ground,4,0.93)
        text(d.valid ? label:"No space",chip.midX,chip.midY,11,d.valid ? white:red,.bold,0.5)
    }
    func loopShading(_ grid:R){
        let ctx=NSGraphicsContext.current!.cgContext
        ctx.saveGState();defer{ctx.restoreGState()}
        ctx.clip(to:grid)
        for c in regionRows[selected] where c.start<rollStart+rollVisible && c.end>rollStart {
            let rect=R(x:grid.minX+(c.start-rollStart)*rollScale,y:grid.minY,width:c.length*rollScale,height:grid.height)
            if regionKeys.contains(RegionKey(selected,c)) {box(rect,accentColor,0,0.09);outline(rect,accentColor,1,0.6)}
            if c.repeats {
                let step=c.cycle*rollScale
                var x=rect.minX+step
                box(R(x:x,y:grid.minY,width:max(0,rect.maxX-x),height:grid.height),accentColor,0,0.09)
                while x<rect.maxX {
                    box(R(x:x,y:grid.minY,width:1,height:grid.height),accentColor,0,0.65)
                    x+=max(3,step)
                }
            }
        }
    }
}

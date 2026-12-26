import AppKit

extension Editor {
    // A trim changes the range, never the timing or number of source notes.
    // Find one feasible delta for all selected clips, even across lanes.
    func previewLength(_ drag:RegionDrag,_ beat:Double,_ snap:Double) {
        var d=drag
        let key=RegionKey(d.lane,d.clip)
        let targets=regionKeys.contains(key) ? regionKeys:[key]
        var minChange = -editLimit,maxChange=editLimit
        for k in targets {
            let c=k.clip
            let next=regionRows[k.lane].first{$0.start>=c.end}?.start ?? editLimit
            maxChange=min(maxChange,next-c.end)
            var shortest=c.repeats ? c.cycle:0.25
            if !c.repeats {
                for n in p.tracks[k.lane].midi?.notes ?? [] where c.contains(n.start) {
                    shortest=max(shortest,min(n.end,c.end)-c.start)
                }
            }
            minChange=max(minChange,shortest-c.length)
        }
        let raw=((beat-d.clip.end)/snap).rounded()*snap
        let delta=clamp(raw,min(0,minChange),max(0,maxChange))
        d.group.removeAll(keepingCapacity:true)
        for k in targets {
            var next=k.clip
            next.length+=delta
            if !k.clip.repeats {next.cycle=next.length}
            d.group[k]=RegionKey(k.lane,next)
        }
        guard let primary=d.group[key] else{return}
        d.preview=primary.clip
        regionDrag=d
        let hint=raw<minChange ? " · At last note or loop source":raw>maxChange ? " · At next region or song limit":""
        message(String(format:"Length  %.2f beats",d.preview.length)+hint+" · Esc to cancel")
    }

    func commitLength(_ d:RegionDrag) {
        guard Set(d.group.keys)==regionKeys,
              d.group.keys.allSatisfy({regionRows[$0.lane].contains($0.clip)}) else{return}
        var rows=regionRows
        let lanes=Set(d.group.keys.map(\.lane))
        for r in lanes {
            rows[r]=rows[r].map{d.group[RegionKey(r,$0)]?.clip ?? $0}
        }
        let end=d.group.values.map{$0.clip.end}.max() ?? 0
        edit{q in
            if !q.score {q.bars=max(q.bars,min(512,Int(ceil(end/4))))}
            for r in lanes {q.tracks[r].midi?.regions=rows[r]}
        }
        regionKeys=Set(d.group.values)
        message(String(format:"Length  %.2f beats",d.preview.length)+" · ⌘Z to undo")
    }

    func lengthGrip(_ area:R) {
        let lit=hot(area)
        let w=min(area.width,lit ? 17:10)
        let h=min(area.height,lit ? 16:12)
        let grip=R(x:area.maxX-w,y:area.maxY-h,width:w,height:h)
        box(grip,lit ? white:0x1a1c24,2,lit ? 1:0.70)
        if w>10 {symbol("arrow.left.and.right",grip.midX,grip.midY,9,ground)}
        else{
            for x in [grip.midX-2,grip.midX+1] {
                box(R(x:x,y:grip.minY+2,width:1.3,height:max(1,h-4)),lit ? ground:white,0.6,0.9)
            }
        }
    }

    // The Piano ruler uses its own time transform, independent of Tracks.
    func pianoRegions(_ grid:R) {
        let lane=R(x:grid.minX,y:grid.minY-stripHeight,width:grid.width,height:stripHeight-2)
        let r=selected
        text("REGIONS",16,lane.midY,10,dim,.bold,0,true)
        if side>195 {text("Drag end ↔",lane.minX-12,lane.midY,10,soft,.medium,1)}
        let ctx=NSGraphicsContext.current!.cgContext
        ctx.saveGState();defer{ctx.restoreGState()}
        ctx.clip(to:R(x:lane.minX,y:lane.minY,width:lane.width,height:grid.maxY-lane.minY))
        box(lane,ground,2)
        if !p.score,pianoEndX<lane.maxX {pastEnd(R(x:max(lane.minX,pianoEndX),y:lane.minY,width:lane.maxX-max(lane.minX,pianoEndX),height:lane.height))}
        zone(lane,"⌘-click to create a MIDI region"){pt,first in
            guard first else{return}
            self.drag=nil
            let t=self.rollStart+(pt.x-lane.minX)/self.rollScale
            if self.commandHeld && !self.p.score {self.newRegion(r,t)}
            else {self.selection=[];self.regionKeys=[];self.noteFocus=false;self.redraw()}
        }
        func frame(_ c:MIDIRegion)->R{
            R(x:lane.minX+(c.start-rollStart)*rollScale+0.5,y:lane.minY,width:max(1,c.length*rollScale-1),height:lane.height)
        }
        for clip in regionRows[r] where clip.start<rollStart+rollVisible && clip.end>rollStart {
            let rect=frame(clip),active=regionKeys.contains(RegionKey(r,clip))
            let color=active ? mix(accentColor,white,0.55):mix(accentColor,ground,0.42)
            box(rect,color,3,active ? 1:0.86)
            let over=hot(rect)
            if active || over {outline(rect,white,3,0.94)}
            let label=max(lane.minX,rect.minX)+7
            if rect.maxX-label>55 && lane.height>12 {
                let suffix=(clip.quantize.map{"  ·  Q "+$0.title} ?? "")+(clip.repeats ? "   ↻":"")
                text((clip.words ?? p.tracks[r].name)+suffix,label,lane.midY,10.5,active ? ground:white,.semibold,0,false,rect.maxX-label-27)
            }
            zone(rect.intersection(lane),"Select region · Drag to move · ⌥ drag to copy · Delete to remove"){pt,first in
                if first {self.startRegion(r,clip,pt,false,piano:true)}else{self.updateRegion(pt)}
            }
            if rect.maxX<=lane.maxX && rect.width>=6 {
                let w=min(22,rect.width*0.45)
                let grip=R(x:rect.maxX-w,y:rect.minY,width:w,height:rect.height)
                lengthGrip(grip)
                let x=rect.maxX
                let hover=hot(R(x:x-5,y:grid.minY,width:10,height:grid.height).intersection(grid))
                box(R(x:x,y:grid.minY,width:hover ? 2:1,height:grid.height),hover ? white:color,0,hover ? 0.85:0.40)
                let hit=R(x:grip.minX,y:grip.minY,width:grip.width+4,height:grip.height)
                zone(hit.intersection(lane),"Resize region · Drag right to extend",resizeAt:{_ in true}){pt,first in
                    if first {self.startRegion(r,clip,pt,false,resize:true,piano:true)}
                    else{self.updateRegion(pt)}
                }
            }
        }
        if let d=regionDrag,d.moved {
            let clips=d.group.isEmpty ? (d.target==r ? [d.preview]:[]):d.group.values.filter{$0.lane==r}.map(\.clip)
            for c in clips {
                let rect=frame(c)
                box(rect,mix(accentColor,white,0.55),2,0.88);outline(rect,white,2)
                let x=d.resize || d.loop ? rect.maxX:rect.minX
                box(R(x:x-1,y:lane.minY,width:2,height:grid.maxY-lane.minY),white,0,0.95)
                if rect.width>100 {
                    text(String(format:"%.2f beats",c.length),rect.maxX-6,lane.midY,10,ground,.bold,1)
                }
            }
        }
    }
}

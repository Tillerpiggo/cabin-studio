import AppKit

struct RegionKey:Hashable {
    let lane:Int
    let clip:MIDIRegion
    init(_ lane:Int,_ clip:MIDIRegion){self.lane=lane;self.clip=clip}
}

// Keep the anchor in musical time and strip coordinates so the box stays
// attached to the music when the user reaches an edge and the view pans.
struct TrackBox {
    var beat:Double,row:Double
    var before:Set<RegionKey>
    var additive:Bool
    var hit:RegionKey?
    var moved=false
}

extension Editor {
    var activeRegion:MIDIRegion? {
        get {regionKeys.first(where:{$0.lane==selected})?.clip}
        set {regionKeys=newValue.map{[RegionKey(selected,$0)]} ?? []}
    }
    var trackGrid:R {R(x:timelineX,y:laneStart,width:timelineWidth,height:arrangementHeight)}
    var stripOffset:Double {Double(trackTop)+trackFraction}
    func beginTrackBox(_ pt:P,hit:RegionKey?=nil){
        let beat=viewStart+(pt.x-timelineX)/beatScale
        let row=stripOffset+(pt.y-laneStart)/arrangementRow
        trackBox=TrackBox(beat:beat,row:row,before:regionKeys,additive:shift || hit != nil,hit:hit)
        noteFocus=false;marked=[];selection=[]
        if !shift && hit==nil {regionKeys=[]}
        until=0
    }
    func updateTrackBox(_ pt:P){
        guard var anchor=trackBox,anchor.moved || hypot(pt.x-origin.x,pt.y-origin.y)>3 else{return}
        anchor.moved=true;trackBox=anchor
        let grid=trackGrid
        let beat=viewStart+clamp(pt.x-timelineX,0,timelineWidth)/beatScale
        let row=stripOffset+clamp(pt.y-laneStart,0,grid.height)/arrangementRow
        let start=min(beat,anchor.beat),end=max(beat,anchor.beat)
        var selected=anchor.additive ? anchor.before:[]
        let first=max(0,Int(floor(min(row,anchor.row))))
        let last=min(strips.count-1,Int(floor(max(row,anchor.row))))
        if first<=last {
            for j in first...last {
                guard let lane=strips[j].track,strips[j].parameter==nil else{continue}
                for clip in regionRows[lane] where clip.end>start && clip.start<=end {
                    selected.insert(RegionKey(lane,clip))
                }
            }
        }
        regionKeys=selected
        refreshTimeline()
    }
    func finishTrackBox(cancel:Bool=false){
        guard let b=trackBox else{return}
        trackBox=nil
        if cancel {regionKeys=b.before}
        else if !b.moved {
            if let hit=b.hit {
                if regionKeys.contains(hit){regionKeys.remove(hit)}else{regionKeys.insert(hit)}
            }else if !b.additive {
                let j=Int(floor(b.row))
                if strips.indices.contains(j),let r=strips[j].track {selectLane(r)}
                if b.beat<p.length {seek(b.beat)}
            }
        }
        if !cancel && !regionKeys.isEmpty {
            let chosen=regionKeys
            if !chosen.contains(where:{$0.lane==selected}),
               let lane=strips.compactMap(\.track).first(where:{r in chosen.contains{$0.lane==r}}) {
                // A marquee must not scroll back to its first row on release.
                let old=stripOffset
                selectLane(lane);positionTracks(old);regionKeys=chosen
            }
        }
        redraw()
    }
    func drawTrackBox(){
        guard let b=trackBox,b.moved else{return}
        let grid=trackGrid
        let x=timelineX+(b.beat-viewStart)*beatScale,y=laneStart+(b.row-stripOffset)*arrangementRow
        let area=R(x:min(x,pointer.x),y:min(y,pointer.y),width:max(1,abs(x-pointer.x)),height:max(1,abs(y-pointer.y))).intersection(grid)
        guard !area.isEmpty else{return}
        box(area,0xafd6ff,1,0.22)
        outline(area,0xe1eeff,1,1,1.5)
        let label=R(x:clamp(pointer.x+10,grid.minX,grid.maxX-91),y:clamp(pointer.y+8,grid.minY,grid.maxY-22),width:90,height:21)
        box(label,ground,5,0.96)
        text("\(regionKeys.count) region"+(regionKeys.count==1 ? "":"s"),label.midX,label.midY,11,white,.semibold,0.5)
    }
    func removeRegions(){
        let chosen=regionKeys,rows=regionRows
        guard !chosen.isEmpty else{return}
        edit {q in
            for (r,keys) in Dictionary(grouping:chosen,by:\.lane) {
                q.tracks[r].midi?.notes.removeAll{note in keys.contains{$0.clip.contains(note.start)}}
                q.tracks[r].midi?.regions=rows[r].filter{!chosen.contains(RegionKey(r,$0))}
            }
        }
        regionKeys=[]
        message(chosen.count==1 ? "Region removed · ⌘Z to undo":"Removed \(chosen.count) regions · ⌘Z to undo")
    }
    // Apply a single time offset to the entire selection. Every occupied
    // destination restricts that offset. Never squeeze gaps or overwrite music.
    func planGroup(_ d:inout RegionDrag,_ wanted:Double) {
        let order=strips.compactMap{$0.parameter==nil ? $0.track:nil}
        guard let from=order.firstIndex(of:d.lane),let to=order.firstIndex(of:d.target) else{d.valid=false;return}
        var lower = -editLimit,upper=editLimit
        var blocked=[(Double,Double)]()
        var plan=[RegionKey:RegionKey]()
        for key in regionKeys {
            guard let i=order.firstIndex(of:key.lane),order.indices.contains(i+to-from) else{d.valid=false;return}
            let r=order[i+to-from],c=key.clip
            lower=max(lower,-c.start);upper=min(upper,editLimit-c.end)
            for other in regionRows[r] where d.copy || !regionKeys.contains(RegionKey(r,other)) {
                blocked.append((other.start-c.end,other.end-c.start))
            }
            plan[key]=RegionKey(r,c)
        }
        guard lower<=upper else{d.valid=false;return}
        let preferred=clamp(wanted-d.clip.start,lower,upper)
        var delta:Double?,left=lower
        func consider(_ hi:Double){
            if left>hi {return}
            let x=clamp(preferred,left,hi)
            if delta==nil || abs(x-preferred)<abs(delta!-preferred) {delta=x}
        }
        for (a,b) in blocked.sorted(by:{$0.0<$1.0}) where b>left {
            if a>upper {break}
            consider(a)
            left=max(left,b)
        }
        consider(upper)
        guard let shift=delta else{d.valid=false;return}
        d.group=plan.mapValues{target in
            var clip=target.clip;clip.start+=shift
            return RegionKey(target.lane,clip)
        }
        d.preview.start=d.clip.start+shift
    }
    func commitGroup(_ d:RegionDrag){
        let chosen=Set(d.group.keys)
        guard chosen==regionKeys,chosen.allSatisfy({regionRows[$0.lane].contains($0.clip)}) else{return}
        var rows=regionRows,tracks=p.tracks,last=p.length
        // Read from the original parts even when a destination is a source.
        if !d.copy {
            for (r,keys) in Dictionary(grouping:chosen,by:\.lane) {
                rows[r].removeAll{chosen.contains(RegionKey(r,$0))}
                tracks[r].midi?.notes.removeAll{note in keys.contains{$0.clip.contains(note.start)}}
            }
        }
        for (key,target) in d.group {
            let r=target.lane
            rows[r].append(target.clip)
            last=max(last,target.clip.end)
            for var note in p.tracks[key.lane].midi!.notes where key.clip.contains(note.start) {
                note.start=target.clip.start+(note.start-key.clip.start)
                if d.copy {note.id=UUID()}
                last=max(last,note.end)
                tracks[r].midi?.notes.append(note)
            }
        }
        for r in Set(chosen.map(\.lane)+d.group.values.map(\.lane)) {
            tracks[r].midi?.regions=rows[r].sorted{$0.start<$1.start}
        }
        edit{q in
            if !q.score {q.bars=max(q.bars,min(512,Int(ceil(last/4))))}
            q.tracks=tracks
        }
        selectLane(d.target);regionKeys=Set(d.group.values)
        if d.preview.start>=viewStart+visibleBeats {viewStart=d.preview.start;constrainWindow()}
        message((d.copy ? "Copied ":"Moved ")+"\(chosen.count) regions · ⌘Z to undo")
    }
}

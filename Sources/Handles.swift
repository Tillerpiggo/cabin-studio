import AppKit

// The small things on a time line: markers, the loop area, the points of a
// curve and the hits of the step grid. Every move is worked out again from
// what was there when the button went down, so pressing Option halfway turns
// a move into a copy and letting go turns it back.
struct MarkerDrag {let from:Marker,list:[Marker],at:Double;var moved=false}
struct CurveDrag {
    let lane:UUID,name:String,base:[Int:Double],at:P
    // The points in hand, and the one under the pointer.
    var keys:Set<Int>,hit=0
    // Sweeping over empty space chooses the points it passes.
    var sweep=false,moved=false
}
struct StepDrag {let lane:UUID,base:[Pitch],ids:Set<UUID>,hit:Set<UUID>,copies:[UUID:UUID],at:Int;var now:Int}

// Where a curve is on screen. Values run from 0 at the bottom to 2.
struct Plot {
    let x:Double,step:Double,top:Double,height:Double
    func spot(_ k:Int,_ v:Double)->P {P(x:x+Double(k)*step,y:top+height*(1-v/2))}
    func key(_ px:Double)->Int {Int(((px-x)/step).rounded())}
    func value(_ y:Double)->Double {clamp(2*(top+height-y)/height,0,2)}
    func near(_ points:[Int:Double],_ pt:P)->Int? {
        func gap(_ p:(key:Int,value:Double))->Double {let s=spot(p.key,p.value);return hypot(s.x-pt.x,s.y-pt.y)}
        return points.filter{gap($0)<=7}.min{gap($0)<gap($1)}?.key
    }
}
extension Track {
    mutating func setPoints(_ name:String,_ all:[Int:Double]) {
        if name=="Height" {envelope=all}else{if curves==nil {curves=[:]};curves?[name]=all}
    }
}

extension Editor {
    // One undo step for a whole drag, taken just before the first change.
    func stepOnce() {
        guard !direct.stepped else{return}
        direct.stepped=true;checkpoint()
    }

    // MARK: Markers
    func pressMarker(_ m:Marker,_ pt:P) {
        choose(.marker(m))
        if clicks==2 {drag=nil;renameMarker(m);return}
        seek(m.beat);direct.stepped=false
        direct.marker=MarkerDrag(from:m,list:p.markers ?? [],at:viewStart+(pt.x-timelineX)/beatScale)
    }
    func dragMarker(_ pt:P) {
        guard let d=direct.marker,d.moved || hypot(pt.x-origin.x,pt.y-origin.y)>=4 else{return}
        direct.marker?.moved=true
        let step=beatScale>18 ? 1.0:4,by=viewStart+(pt.x-timelineX)/beatScale-d.at
        var m=d.from
        if abs(by)*beatScale>=4 {m.beat=clamp(((m.beat+by)/step).rounded()*step,0,max(0,p.length-step))}
        // Two markers never share a beat.
        var list=option ? d.list:d.list.filter{$0 != d.from}
        if list.contains(where:{$0.beat==m.beat}) {m=d.from;list=d.list}
        else{list=(list+[m]).sorted{$0.beat<$1.beat}}
        message((option ? "Copy ":"")+"\(m.name) · \(barLabel(m.beat))")
        guard p.markers != list else{return}
        stepOnce();p.markers=list;picked = .marker(m);sync()
    }
    // The name stays, as a chorus is still the chorus the second time.
    func repeatMarker(_ m:Marker) {
        let list=p.markers ?? []
        var b=(floor(m.beat/4)+1)*4
        while list.contains(where:{$0.beat==b}) {b+=4}
        guard b<p.length else{message("There is no free bar after \(m.name)");return}
        let copy=Marker(beat:b,name:m.name)
        edit{$0.markers=(list+[copy]).sorted{$0.beat<$1.beat}}
        choose(.marker(copy));message("Duplicated \(m.name) at \(barLabel(b)) · ⌘Z to undo")
    }

    // MARK: Loop area
    // A copy takes the music along, on every track, and replaces what it
    // lands on. The rest of the song stays where it is, so it still fits a
    // backing track.
    func repeatSection(_ a:LoopArea,at beat:Double) {
        guard beat != a.start else{return}
        var q=p
        guard q.copySection(a.start,a.end,to:beat) else{message("There is no room at the end of the song");return}
        q.loopArea=LoopArea(start:beat,end:beat+a.length,on:a.on)
        let from=p.rangeLabel(a.start,a.end)
        stepOnce();p=q;sync();choose(.loop);joinLoop()
        message("Copied \(from) to \(barLabel(beat)) on every track · ⌘Z to undo")
    }

    // MARK: The backing audio
    // Its row beside the waveform. It always starts with the song, so there is
    // nowhere to drag it.
    var audioRow:R {arranging ? R(x:10,y:laneStart-audioHeight,width:side-18,height:audioHeight-4):R(x:10,y:bottom+46,width:side-18,height:30)}
    func audioHandle() {
        if picked == .audio {box(audioRow,violet,5,0.16);outline(audioRow,mix(violet,white,0.6),5,0.95)}
        zone(audioRow,"The audio of this song · Click to select it · Delete takes it out of the song, and the file stays"){_,first in if first {self.choose(.audio)}}
    }
    func audioMenu(_ event:NSEvent) {
        choose(.audio)
        showMenu([MenuItem("Tempo",bpmText(p.tempo)+" BPM",art:.symbol("metronome"),children:tempoItems),.line,
                  MenuItem("Remove Audio","The file stays",art:.symbol("trash"),shortcut:"⌫"){self.choose(.audio);self.deletePicked()}],event,self)
    }

    // MARK: Curves
    // Near a point a press takes it. Anywhere else it draws, and Shift erases.
    func bend(_ r:Int,_ name:String,_ plot:Plot,_ keys:ClosedRange<Int>,_ pt:P,_ first:Bool) {
        guard p.tracks.indices.contains(r),let id=p.tracks[r].midi?.id else{return}
        let all=p.tracks[r].points(name)
        if first {
            direct.curve=nil;direct.stepped=false;lastCell = -1
            if arranging {selectLane(r)}
            var chosen=Set<Int>()
            if case .points(id,name,let now)=picked {chosen=now}
            if !shift,let hit=plot.near(all,pt) {
                if commandHeld {
                    if chosen.remove(hit)==nil {chosen.insert(hit)}
                    drag=nil;choose(chosen.isEmpty ? .none:.points(id,name,chosen));return
                }
                if !chosen.contains(hit) {chosen=[hit]}
                choose(.points(id,name,chosen))
                direct.curve=CurveDrag(lane:id,name:name,base:all,at:pt,keys:chosen,hit:hit)
                return
            }
            if commandHeld && !shift {
                direct.curve=CurveDrag(lane:id,name:name,base:all,at:pt,keys:chosen,sweep:true);return
            }
            choose(.none)
        }else if let d=direct.curve {
            if d.sweep {sweepCurve(plot,pt)}else{moveCurve(r,plot,keys,pt)}
            return
        }
        let k=clamp(plot.key(pt.x),keys.lowerBound,keys.upperBound),last=lastCell<0 ? k:lastCell
        stepOnce()
        if shift {
            for key in min(k,last)...max(k,last) where all[key] != nil {p.tracks[r].setPoint(name,key,nil)}
            unpick()
        }else{
            p.tracks[r].setPoint(name,k,plot.value(pt.y))
            var drawn=Set([k])
            if case .points(id,name,let now)=picked {drawn.formUnion(now)}
            picked = .points(id,name,drawn)
        }
        lastCell=k;sync()
    }
    private func sweepCurve(_ plot:Plot,_ pt:P) {
        guard let d=direct.curve else{return}
        let a=min(d.at.x,pt.x),b=max(d.at.x,pt.x)
        let hit=Set(d.base.keys.filter{let x=plot.spot($0,0).x;return x>=a && x<=b}).union(d.keys)
        picked=hit.isEmpty ? .none:.points(d.lane,d.name,hit)
        message(hit.isEmpty ? "Drag across points to select them":"Selected \(counted(hit.count,"point"))")
    }
    private func moveCurve(_ r:Int,_ plot:Plot,_ keys:ClosedRange<Int>,_ pt:P) {
        guard let d=direct.curve,p.tracks[r].midi?.id==d.lane,d.moved || hypot(pt.x-d.at.x,pt.y-d.at.y)>=4 else{return}
        direct.curve?.moved=true
        let chosen=d.base.filter{d.keys.contains($0.key)}
        guard let from=chosen.keys.min(),let to=chosen.keys.max(),let low=chosen.values.min(),let high=chosen.values.max() else{return}
        let by=clamp(Int(((pt.x-d.at.x)/plot.step).rounded()),min(0,keys.lowerBound-from),max(0,keys.upperBound-to))
        let lift=clamp((d.at.y-pt.y)*2/plot.height,-low,max(0,2-high))
        // A copy needs a step of its own.
        let stay=option && by==0
        var next=option ? d.base:d.base.filter{!d.keys.contains($0.key)}
        if stay {next=d.base}else{for (k,v) in chosen {next[k+by]=v+lift}}
        let hand=stay ? d.keys:Set(d.keys.map{$0+by})
        message((option ? "Copy ":"")+(chosen.count==1 ? "\(Int(((stay ? low:low+lift)*100).rounded()))%":counted(chosen.count,"point"))+" · "+barLabel(Double(from+by)/4))
        guard p.tracks[r].points(d.name) != next else{return}
        stepOnce();p.tracks[r].setPoints(d.name,next)
        picked = .points(d.lane,d.name,hand);sync()
    }
    // The copy follows at the pace of the original.
    func repeatPoints(_ id:UUID,_ name:String,_ keys:Set<Int>) {
        guard let r=lane(id) else{return}
        let all=p.tracks[r].points(name),list=keys.filter{all[$0] != nil}.sorted()
        guard let a=list.first,let b=list.last else{return}
        let by=b-a+(list.count>1 ? max(1,Int((Double(b-a)/Double(list.count-1)).rounded())):4)
        guard Double(b+by)<p.length*4 else{message("There is no room before the end of the song");return}
        edit{q in for k in list {q.tracks[r].setPoint(name,k+by,all[k])}}
        choose(.points(id,name,Set(list.map{$0+by})))
        message("Duplicated \(counted(list.count,"point")) · ⌘Z to undo")
    }
    // Chosen points stand out, and so does the one under the pointer.
    func drawPoints(_ r:Int,_ name:String,_ plot:Plot,_ area:R) {
        let c=tones[p.tracks[r].color]
        var chosen=Set<Int>()
        if case .points(let id,name,let keys)=picked,id==p.tracks[r].midi?.id {chosen=keys}
        for (k,v) in p.tracks[r].points(name) {
            let s=plot.spot(k,v)
            guard s.x>area.minX-5,s.x<area.maxX+5 else{continue}
            let dot=R(x:s.x-5.5,y:s.y-5.5,width:11,height:11)
            if chosen.contains(k) {box(dot,white,5.5);box(dot.insetBy(dx:2.5,dy:2.5),c,3)}
            else if hot(dot.insetBy(dx:-1.5,dy:-1.5)),drag==nil {box(dot,c,5.5);outline(dot,white,5.5,0.95,1.5)}
        }
    }

    // MARK: Drum hits
    // The notes that light one step. A repeat lights with its source.
    func hits(_ r:Int,_ step:Int)->Set<UUID> {
        Set((scene.project.tracks[r].midi?.notes ?? []).filter{Int($0.start*4)==step}.map(\.id))
    }
    // Takes the hit under the pointer. False leaves the press to painting.
    func pressHit(_ r:Int,_ step:Int)->Bool {
        let hit=hits(r,step)
        guard !hit.isEmpty,let m=p.tracks[r].midi else{return false}
        let before=selected==r ? selection:[]
        selectLane(r);noteFocus=true;regionKeys=[]
        if commandHeld {
            selection=hit.isSubset(of:before) ? before.subtracting(hit):before.union(hit)
            drag=nil;redraw();return true
        }
        selection=hit.isSubset(of:before) ? before:hit
        direct.stepped=false
        direct.steps=StepDrag(lane:m.id,base:m.notes,ids:selection,hit:hit,copies:Dictionary(uniqueKeysWithValues:selection.map{($0,UUID())}),at:step,now:step)
        if let n=m.notes.first(where:{hit.contains($0.id)}) {listen(n)}
        redraw();return true
    }
    func dragHit(_ r:Int,_ step:Int) {
        guard let d=direct.steps,p.tracks[r].midi?.id==d.lane else{return}
        let chosen=d.base.filter{d.ids.contains($0.id)},cells=chosen.map{Int($0.start*4)}
        guard let a=cells.min(),let b=cells.max() else{return}
        let by=clamp(step-d.at,-a,max(0,Int(ceil(p.length*4))-1-b)),copy=option && by != 0
        let moved=chosen.map{n -> Pitch in
            var m=n
            m.start+=Double(by)/4;m.settle()
            if copy {m.id=d.copies[n.id] ?? UUID()}
            return m
        }
        // One hit to a step. The one that was there gives way.
        let taken=Set(moved.map{Int($0.start*4)})
        let rest=by==0 ? d.base.filter{!d.ids.contains($0.id)}:d.base.filter{n in
            !taken.contains(Int(n.start*4)) && (copy || !d.ids.contains(n.id))
        }
        let next=by==0 ? d.base:rest+moved
        guard p.tracks[r].midi?.notes != next else{return}
        stepOnce();p.tracks[r].midi?.notes=next
        selection=Set(moved.map(\.id));sync()
        message((copy ? "Copy ":"")+(moved.count==1 ? p.tracks[r].name:counted(moved.count,"hit"))+" · "+barLabel(Double(a+by)/4))
        if d.now != step,let n=moved.first {listen(n)}
        direct.steps?.now=step
    }
}

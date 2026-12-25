import AppKit

// One rule for everything on screen. A click picks a thing, Delete takes it
// away, a plain drag moves it, Option copies it and Command-D repeats it.
// Notes and regions keep selections of their own. The rest is picked here, and
// the last thing clicked is what Delete acts on.
enum Pick:Equatable {
    case none,loop,audio,marker(Marker)
    // Tracks and effects by the id of their part, stacks by their own.
    case rows(Set<UUID>)
    // One curve: its lane, its parameter and the steps of the chosen points.
    case points(UUID,String,Set<Int>)
    // One level of a Clones effect: its lane, the chain and the place in it.
    case level(UUID,Int,Int)
}
// The project and its undo steps as they were when the button went down.
struct Gesture {var edit:EditSnapshot,history:[EditSnapshot],future:[EditSnapshot]}
struct Direct {
    var before:Gesture?
    // The row a Shift-click reaches from, and the one of several chosen rows
    // that is chosen alone if the button comes up without a drag.
    var anchor:UUID?,alone:UUID?
    var haul:Haul?,curve:CurveDrag?,steps:StepDrag?,marker:MarkerDrag?,level:LevelDrag?
    // What the card under the pointer shows, whether the pointer has a plus, and
    // whether the drag has made its undo step.
    var card="",badge=false,stepped=false
}

extension Editor {
    // MARK: Picking
    func choose(_ next:Pick) {
        if !selection.isEmpty {selection=[]}
        if !regionKeys.isEmpty {regionKeys=[]}
        noteFocus=false;picked=next;redraw()
    }
    func unpick() {if picked != .none {picked = .none}}
    // The mixer and the window of an effect show the pick too.
    func showPick(_ old:Pick) {
        mixerPanel?.board.needsDisplay=true
        for q in [old,picked] {if case .level(let id,_,_)=q {plugins[id]?.view.needsDisplay=true}}
        if case .level(let id,let c,let k)=picked,let v=plugins[id]?.view {v.chain=c;v.level=k}
    }
    func rowID(_ n:Node)->UUID? {
        switch n {
        case .lane(let r):return p.tracks.indices.contains(r) ? p.tracks[r].midi?.id:nil
        case .stack(let id):return id
        }
    }
    func rowNode(_ id:UUID)->Node? {lane(id).map(Node.lane) ?? (p.group(id)==nil ? nil:.stack(id))}
    var pickedRows:Set<UUID> {if case .rows(let ids)=picked {return ids};return []}
    func isPicked(_ n:Node)->Bool {
        let ids=pickedRows
        return !ids.isEmpty && rowID(n).map(ids.contains)==true
    }
    func pickRows(_ ids:Set<UUID>) {choose(ids.isEmpty ? .none:.rows(ids))}
    func pickLane(_ r:Int) {pickRows(Set(p.tracks[r].midi.map{[$0.id]} ?? []))}
    // The tracks and effects among the chosen rows.
    var marked:Set<Int> {
        get {Set(pickedRows.compactMap(lane))}
        set {picked=newValue.isEmpty ? .none:.rows(Set(newValue.compactMap{p.tracks[$0].midi?.id}))}
    }
    func isEffect(_ n:Node)->Bool {if case .lane(let r)=n {return p.tracks[r].isFX};return false}
    // The chosen rows from top to bottom, without those that belong to another.
    var chosenRows:[Node] {
        let all=Set(pickedRows.compactMap(rowNode))
        guard !all.isEmpty else{return []}
        return p.rows([],[]).map(\.node).filter{n in
            guard all.contains(n),!p.lineage(n).contains(where:{all.contains(.stack($0))}) else{return false}
            if case .lane(let r)=n,let host=p.hostIndex(r) {return !all.contains(.lane(host))}
            return true
        }
    }
    // Shift reaches from the last plain click and Command adds or takes out one
    // row. A press on one of several keeps them together for a drag.
    func pressRow(_ n:Node) {
        guard let id=rowID(n) else{return}
        var ids=pickedRows
        direct.alone=nil
        // The track on show already looks chosen, so it counts.
        if ids.isEmpty,shift || commandHeld,let now=p.tracks[selected].midi?.id {ids=[now]}
        let list=strips.filter{$0.parameter==nil}.compactMap{rowID($0.node)}
        if shift,let to=list.firstIndex(of:id),let from=list.firstIndex(where:{$0==direct.anchor && ids.contains($0)}) ?? list.firstIndex(where:ids.contains) {
            ids=Set(list[min(from,to)...max(from,to)])
        }else if commandHeld {
            if ids.contains(id) && ids.count>1 {ids.remove(id)}else{ids.insert(id)}
            direct.anchor=id
        }else{
            if ids.contains(id) && ids.count>1 {direct.alone=id}else{ids=[id]}
            direct.anchor=id
        }
        if case .lane(let r)=n,ids.contains(id) {selectLane(r)}
        else if let now=p.tracks[selected].midi?.id,!ids.contains(now),let r=list.lazy.filter(ids.contains).compactMap({self.lane($0)}).first {selectLane(r)}
        pickRows(ids)
    }

    // MARK: Delete and duplicate
    func deletePicked() {
        switch picked {
        case .none:
            if selection.isEmpty && regionKeys.isEmpty {message("Click a note, region, track, effect or marker first, then press Delete")}else{deleteNotes()}
        case .rows:deleteRows(chosenRows)
        case .loop:clearLoopArea();picked = .none
        case .audio:detach();picked = .none
        case .level(let id,let c,let k):deleteLevel(id,c,k)
        case .marker(let m):
            edit{q in q.markers?.removeAll{$0==m};if q.markers?.isEmpty==true {q.markers=nil}}
            picked = .none
            message("Deleted the marker \(m.name) · ⌘Z to undo")
        case .points(let id,let name,let keys):
            guard let r=lane(id),!keys.isEmpty else{picked = .none;return}
            edit{q in for k in keys {q.tracks[r].setPoint(name,k,nil)}}
            picked = .none
            message("Deleted \(counted(keys.count,"point")) · ⌘Z to undo")
        }
    }
    func duplicatePicked() {
        switch picked {
        case .none:duplicateItems()
        case .rows:duplicateRows(chosenRows)
        case .loop:
            guard let a=p.loopArea else{return}
            direct.stepped=false;repeatSection(a,at:a.end)
        case .audio:message("A song has one backing audio")
        case .level(let id,let c,let k):repeatLevel(id,c,k)
        case .marker(let m):repeatMarker(m)
        case .points(let id,let name,let keys):repeatPoints(id,name,keys)
        }
    }
    func counted(_ n:Int,_ word:String)->String {"\(n) \(word)"+(n==1 ? "":"s")}
    // Names one row, or counts several.
    func rowTitle(_ rows:[Node],_ full:Bool=false)->String {
        if rows.count==1 {
            switch rows[0] {
            case .lane(let r):
                let name=p.tracks[r].name,n=p.tracks[r].isFX ? 0:p.rack(r).count
                if full,let host=p.hostIndex(r) {return name+" from "+p.tracks[host].name}
                return name+(full && n>0 ? n==1 ? " and its effect":" and its \(n) effects":"")
            case .stack(let id):
                let n=p.members(id).filter{!p.tracks[$0].isFX}.count
                return (p.group(id)?.name ?? "Stack")+(full ? n==1 ? " and its track":" and its \(n) tracks":"")
            }
        }
        let effects=rows.filter(isEffect).count,tracks=p.under(rows).lanes.filter{!p.tracks[$0].isFX}.count
        return [tracks>0 ? counted(tracks,"track"):nil,effects>0 ? counted(effects,"effect"):nil].compactMap{$0}.joined(separator:" and ")
    }
    // The same for a row of a menu, which says "Delete" or "Duplicate" first.
    func menuTitle(_ rows:[Node],_ one:String)->String {
        rows.count<2 ? one:rowTitle(rows).replacingOccurrences(of:"track",with:"Track").replacingOccurrences(of:"effect",with:"Effect")
    }
    // An edit after which lanes can have other numbers. Open curves stay with
    // their track.
    func keepCurves(_ body:()->Void) {
        let open=openControls.compactMap{p.tracks.indices.contains($0) ? p.tracks[$0].midi?.id:nil}
        body()
        openControls=Set(open.compactMap{lane($0)})
    }
    func change(_ action:(inout Project)->Void) {
        checkpoint();keepCurves{action(&p)};sync()
    }
    func deleteRows(_ rows:[Node]) {
        guard !rows.isEmpty else{return}
        let lanes=p.under(rows).lanes,title=rowTitle(rows,true)
        if !held.isEmpty {release()}
        // An effect hands over to its instrument, a track to the next one.
        var next:UUID?=p.tracks[selected].midi?.id
        if lanes.contains(selected) {
            let order=p.rows([],[]).compactMap(\.track),at=order.firstIndex(of:selected) ?? 0
            let host=p.hostIndex(selected).flatMap{lanes.contains($0) ? nil:$0}
            func stays(_ r:Int)->Bool {!lanes.contains(r) && !p.tracks[r].isFX}
            next=(host ?? order[at...].first(where:stays) ?? order[..<at].last(where:stays)).flatMap{p.tracks[$0].midi?.id}
        }
        change{$0.remove(rows)}
        choose(.none)
        selectLane(next.flatMap{lane($0)} ?? p.shown.first ?? 0)
        message("Deleted \(title) · ⌘Z to undo")
    }
    @discardableResult func duplicateRows(_ rows:[Node])->[Node] {
        guard !rows.isEmpty else{return []}
        var fresh=[Node]()
        change{fresh=$0.duplicate(rows)}
        showCopies(fresh)
        message("Duplicated \(rows.count==1 ? "as ":"")\(rowTitle(fresh)) · ⌘Z to undo")
        return fresh
    }
    // Copies are chosen, so the next key or drag acts on them.
    func showCopies(_ rows:[Node]) {
        if let r=rows.lazy.compactMap({n -> Int? in if case .lane(let r)=n {return r};return nil}).first {
            if let host=p.hostIndex(r).flatMap({p.tracks[$0].midi?.id}),folded.remove(host) != nil {rebuildStrips()}
            all=false;selectLane(r)
        }
        pickRows(Set(rows.compactMap(rowID)))
    }
    func removeLane(_ r:Int) {if p.tracks.indices.contains(r) {deleteRows([.lane(r)])}}
    // Menus act on every chosen track when the one they were opened on is one of them.
    func rows(at r:Int)->[Node] {isPicked(.lane(r)) && chosenRows.count>1 ? chosenRows:[.lane(r)]}
    // A menu is about the row it opens on, or about all the chosen ones when
    // that is one of them. Either way Delete then means the same rows.
    func aim(_ n:Node) {
        if isPicked(n) {if case .lane(let r)=n {selectLane(r)};return}
        shift=false;commandHeld=false;pressRow(n)
    }
    func addDrums() {
        guard p.drumsMissing else{message("All three drum tracks are here");return}
        let back=(0..<3).filter{p.tracks[$0].gone==true}
        change{$0.addDrums()}
        selectLane(back[0]);pickRows(Set(back.compactMap{p.tracks[$0].midi?.id}))
        message("Added \(back.map{p.tracks[$0].name}.joined(separator:", ")) · ⌘Z to undo")
    }

    // MARK: The mouse button
    func beginGesture() {
        direct.before=Gesture(edit:snapshot,history:history,future:future)
        direct.badge=false;direct.stepped=false;direct.alone=nil
    }
    // A click that changed nothing leaves no undo step behind. On one of several
    // chosen things it leaves only that one chosen.
    func endGesture() {
        defer{direct.before=nil}
        if let id=direct.alone {direct.alone=nil;pickRows([id])}
        if let d=direct.curve,!d.moved,!d.sweep,d.keys.count>1 {choose(.points(d.lane,d.name,[d.hit]))}
        if let d=direct.steps,d.now==d.at,d.ids.count>d.hit.count {selection=d.hit}
        if let n=noteDrag,!dragChanged,!shift,!option,selection.count>1,selection.contains(n.id) {selection=[n.id]}
        direct.curve=nil;direct.steps=nil;direct.marker=nil;direct.level=nil
        if direct.badge {direct.badge=false;NSCursor.arrow.set()}
        guard let b=direct.before,b.history.count != history.count || b.future.count != future.count,p==b.edit.project else{return}
        history=b.history;future=b.future
    }
    // A menu or a dialog takes the mouse-up for itself, and a button leaves
    // nothing to follow. Such a press is over when its action comes back, or
    // Escape would later take back what was chosen there.
    func endPress(_ event:NSEvent?) {
        if NSApp.currentEvent !== event {drag=nil}
        if drag==nil && regionDrag==nil && trackBox==nil {endGesture()}
    }
    // An undo in the middle of a drag ends it.
    func dropGesture() {
        if haul != nil {dropHaul()}
        direct.before=nil;direct.curve=nil;direct.steps=nil;direct.marker=nil;direct.level=nil;direct.alone=nil
        showBadge()
    }
    // Escape puts everything back as it was when the button went down.
    func cancelGesture()->Bool {
        guard let b=direct.before else{return false}
        if haul != nil {dropHaul();direct.before=nil;showBadge();return true}
        guard !recording,p != b.edit.project else{return false}
        keepCurves{p=b.edit.project}
        history=b.history;future=b.future
        if let d=direct.level {plugins[d.lane]?.view.level=d.from}
        drag=nil;noteDrag=nil;cycleFrom=nil;cycleBase=nil;cycleMoved=false
        direct.before=nil;endGesture();sync()
        if selected != b.edit.lane {selectLane(b.edit.lane)}
        choose(.none);selection=b.edit.notes;regionKeys=b.edit.regions;noteFocus=b.edit.noteFocus;picked=b.edit.picked
        until=0;redraw()
        return true
    }
    // Whether letting go now would leave a copy.
    var copying:Bool {
        if let h=haul {return h.copy}
        if let d=regionDrag {return d.moved && d.copy}
        guard option,direct.before != nil else{return false}
        return noteDrag != nil && !resizeNote || direct.curve != nil || direct.steps != nil || direct.marker != nil || direct.level?.moved==true || cycleBase != nil && cycleMoved
    }
    func showBadge() {
        guard copying != direct.badge else{return}
        direct.badge.toggle()
        (direct.badge ? NSCursor.dragCopy:NSCursor.arrow).set()
    }
    // Option can be pressed or let go at any point of a drag.
    func optionChanged(_ on:Bool)->Bool {
        guard direct.before != nil,on != option else{return false}
        option=on
        if regionDrag != nil {if regionDrag!.moved {updateRegion(pointer)}}
        else if haul != nil || noteDrag != nil || direct.curve != nil || direct.steps != nil || direct.marker != nil || cycleBase != nil {drag?.action(pointer,false)}
        showBadge();redraw()
        return true
    }
    // What is still there after an undo.
    func valid(_ q:Pick)->Pick {
        switch q {
        case .none:return .none
        case .loop:return p.loopArea==nil ? .none:.loop
        case .audio:return audio.clip==nil ? .none:.audio
        case .level(let id,let c,let k):return plugins[id] != nil && hasLevel(id,c,k) ? q:.none
        case .marker(let m):return p.markers?.contains(m)==true ? q:.none
        case .rows(let ids):
            let left=ids.filter{rowNode($0) != nil}
            return left.isEmpty ? .none:.rows(left)
        case .points(let id,let name,let keys):
            guard let r=lane(id) else{return .none}
            let left=keys.filter{p.tracks[r].points(name)[$0] != nil}
            return left.isEmpty ? .none:.points(id,name,left)
        }
    }
}

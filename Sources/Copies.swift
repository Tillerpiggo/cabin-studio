import AppKit

// Whole rows as plain data: copies with their own identities, rows that leave,
// and rows that move together. The editor only decides which rows and where.
extension Track {
    // The sampler, the scores and the Rush picture find the three drums by
    // index. A deleted drum lane keeps its place, empty and out of sight.
    static func drum(_ r:Int,gone:Bool=false)->Track {
        var t=Track(name:drumNames[r],color:r,midi:Part(drum:r))
        if gone {t.gone=true}
        return t
    }
    // Octaves pick an ink on Masque, a palette on Chroma and a kind of fold on
    // Symmetry. On other pads they change nothing.
    var octavesMatter:Bool {!visualFX || fx==symmetryFX || instrument==masqueID || instrument==chromaID}
    func canShift(_ steps:Int)->Bool {
        let keys=(midi?.notes ?? []).map(\.pitch)
        return !keys.isEmpty && keys.allSatisfy{(0...127).contains($0+steps)}
    }
    mutating func mapPitch(_ change:(Int)->Int) {
        guard var m=midi else{return}
        for i in m.notes.indices {m.notes[i].pitch=clamp(change(m.notes[i].pitch),0,127)}
        midi=m
    }
    // High becomes low around the middle of what is played.
    mutating func mirrorPitch() {
        let keys=(midi?.notes ?? []).map(\.pitch)
        guard let low=keys.min(),let high=keys.max() else{return}
        mapPitch{low+high-$0}
    }
    // The same rhythm on another of the twelve pads, in the same octave.
    mutating func movePads(_ change:(Int)->Int) {
        let drums=drumPads
        mapPitch{key in
            let j=((change(drums ? rosetteEffect(key):key%12))%12+12)%12
            if drums {return rosetteKeys[j]}
            let next=key/12*12+j
            return next>127 ? next-12:next
        }
    }
    mutating func empty() {
        midi?.notes=[];midi?.regions=nil;hits=[:];envelope=[:];curves=nil
    }
}
extension Project {
    // What the track list, the mixer and the menus show.
    var shown:[Int] {tracks.indices.filter{tracks[$0].gone != true}}
    var drumsMissing:Bool {tracks.prefix(3).contains{$0.gone==true}}
    // The lane with new ids everywhere. A second copy of a drum would only
    // play over the first, so a copied drum lane is silent.
    func copied(_ r:Int)->Track {
        var t=tracks[r]
        t.solo=false;t.hits=[:]
        if var m=t.midi {
            m.id=UUID();m.drum=nil
            m.notes=m.notes.map{var n=$0;n.id=UUID();return n}
            if r<3 {m.sound = -1;m.pitchedInput=nil}
            t.midi=m
        }
        return t
    }
    // Adds a copy of a track with its effects, of one effect, or of a stack
    // with all it holds. The caller gives the copy its place.
    mutating func clone(_ n:Node)->Node {
        switch n {
        case .lane(let r):
            var t=copied(r)
            let first=tracks.count,inserts=tracks[r].isFX ? []:rack(r)
            if !tracks[r].isFX {t.name=freshName(t.name)}
            tracks.append(t)
            for (j,i) in inserts.enumerated() {
                var e=copied(i)
                e.host=t.midi?.id;e.laneOrder=Double(j);tracks.append(e)
            }
            return .lane(first)
        case .stack(let id):
            guard var g=group(id) else{return n}
            let inside=children(id)
            g.id=UUID();g.name=freshStack(g.name);g.solo=false
            stacks?.append(g)
            seat(inside.map{clone($0)},g.id)
            return .stack(g.id)
        }
    }
    func freshStack(_ name:String)->String {
        var base=name,i=2
        if let space=base.lastIndex(of:" "),Int(base[base.index(after:space)...]) != nil {base=String(base[..<space])}
        while groups.contains(where:{$0.name=="\(base) \(i)"}) {i+=1}
        return "\(base) \(i)"
    }
    var stackName:String {
        var i=groups.count+1
        while groups.contains(where:{$0.name=="Stack \(i)"}) {i+=1}
        return "Stack \(i)"
    }
    // Gives rows their order inside a folder.
    private mutating func seat(_ rows:[Node],_ folder:UUID?) {
        for (j,n) in rows.enumerated() {
            switch n {
            case .lane(let i):tracks[i].parent=folder;tracks[i].laneOrder=Double(j)
            case .stack(let id):
                if let k=groups.firstIndex(where:{$0.id==id}) {stacks?[k].parent=folder;stacks?[k].order=Double(j)}
            }
        }
    }
    // Moves rows together into a folder, before one of its rows or to its end.
    // A stack never goes into itself.
    mutating func place(_ nodes:[Node],in folder:UUID?,before mark:Node?) {
        let above=folder.map{f in Set([Node.stack(f)]+lineage(.stack(f)).map(Node.stack))} ?? []
        let moving=nodes.filter{!above.contains($0)},chosen=Set(moving),old=children(folder)
        guard !moving.isEmpty else{return}
        let gap=mark.flatMap{old.firstIndex(of:$0)} ?? old.count
        var rows=old.filter{!chosen.contains($0)}
        rows.insert(contentsOf:moving,at:old[..<gap].filter{!chosen.contains($0)}.count)
        seat(rows,folder);prune()
    }
    // The same for effects and the inserts of a track.
    mutating func rack(_ lanes:[Int],on host:Int,before mark:Int?) {
        guard let id=tracks[host].midi?.id else{return}
        let chosen=Set(lanes),old=rack(host)
        let gap=mark.flatMap{old.firstIndex(of:$0)} ?? old.count
        var rows=old.filter{!chosen.contains($0)}
        rows.insert(contentsOf:lanes,at:old[..<gap].filter{!chosen.contains($0)}.count)
        for i in lanes {tracks[i].host=id;tracks[i].parent=nil}
        for (j,i) in rows.enumerated() {tracks[i].laneOrder=Double(j)}
    }
    // Copies rows and puts each copy after the last of the originals that
    // share its folder or its rack. Returns the copies in the same order.
    mutating func duplicate(_ rows:[Node])->[Node] {
        func home(_ n:Node)->UUID? {if case .lane(let r)=n,let host=tracks[r].host {return host};return parent(n)}
        var left=rows,out=[Node]()
        while let first=left.first {
            let place=home(first),mates=left.filter{home($0)==place}
            left.removeAll{mates.contains($0)}
            let fresh=mates.map{clone($0)}
            out+=fresh
            if case .lane(let r)=first,let host=hostIndex(r) {
                let list=rack(host),lanes=fresh.compactMap{n -> Int? in if case .lane(let i)=n {return i};return nil}
                let rest=list.filter{!lanes.contains($0)},at=(rest.lastIndex{mates.contains(.lane($0))} ?? -1)+1
                rack(lanes,on:host,before:at<rest.count ? rest[at]:nil)
            }else{
                let rest=children(place).filter{!fresh.contains($0)},at=(rest.lastIndex{mates.contains($0)} ?? -1)+1
                self.place(fresh,in:place,before:at<rest.count ? rest[at]:nil)
            }
        }
        return out
    }
    // Every lane that leaves with these rows: the inserts of a track, and all
    // that a stack holds.
    func under(_ nodes:[Node])->(lanes:Set<Int>,folders:Set<UUID>) {
        var lanes=Set<Int>(),folders=Set<UUID>()
        func take(_ n:Node) {
            switch n {
            case .lane(let r):lanes.insert(r);if !tracks[r].isFX {lanes.formUnion(rack(r))}
            case .stack(let id):if folders.insert(id).inserted {children(id).forEach(take)}
            }
        }
        nodes.forEach(take)
        return (lanes,folders)
    }
    mutating func remove(_ nodes:[Node]) {
        let (lanes,folders)=under(nodes)
        for r in lanes where r<3 {tracks[r] = .drum(r,gone:true)}
        tracks=tracks.enumerated().filter{$0.offset<3 || !lanes.contains($0.offset)}.map(\.element)
        if !folders.isEmpty {stacks?.removeAll{folders.contains($0.id)}}
        prune()
        // There is always a track to select and to draw in.
        if shown.isEmpty {tracks.append(Track(name:"MIDI 1",color:3,instrument:2,midi:Part()))}
    }
    // Empty drum tracks again, above the rest.
    mutating func addDrums() {
        let back=tracks.indices.prefix(3).filter{tracks[$0].gone==true}
        for r in back {tracks[r].gone=nil}
        place(back.map(Node.lane),in:nil,before:children(nil).first)
    }
}

extension Track {
    // Something that a copy could play later, faster or backwards.
    var timed:Bool {midi?.notes.isEmpty==false || !envelope.isEmpty || curves?.values.contains{!$0.isEmpty}==true}
}
// The pad that shows each preset best, in the order of the presets.
private let showcase=[clonesFX:[4,2,6,7,8,8,4,4],motionFX:[2,1,7,10,4],echoFX:[0,1,3,4]]
extension Project {
    static func showcasePad(_ kind:Int,_ preset:Int)->Int {
        guard let pads=showcase[kind],pads.indices.contains(preset) else{return 0}
        return pads[preset]
    }
    // A copy for the eye. Its effect does nothing until a pad plays it, so one
    // is held down. The original already plays these notes, so the copy is silent.
    mutating func dress(_ r:Int,_ kind:Int,_ preset:Int,_ pad:Int?=nil) {
        guard !tracks[r].isFX,!overlays.contains(tracks[r].instrument) else{return}
        let lane=insertEffect(kind,on:r)
        tracks[lane].device=tracks[lane].factory[preset].state
        tracks[lane].set("always",Double((pad ?? Self.showcasePad(kind,preset))+1))
        tracks[r].midi?.sound = -1;version=max(version,5)
    }
}

// The ways to duplicate a track, as one row for its menus.
extension Editor {
    // Every chosen track is copied when `r` is one of them. `alter` gets the
    // copies one by one, and all of it is one undo step.
    func duplicateTrack(_ r:Int,_ how:String="",_ alter:(inout Project,Int)->Void={_,_ in}) {
        guard p.tracks[r].midi != nil else{return}
        let rows=rows(at:r)
        var fresh=[Node]()
        change{q in
            fresh=q.duplicate(rows)
            // Changes can add and remove lanes, so the copies go by their ids.
            let copies=q.under(fresh).lanes.sorted().filter{!q.tracks[$0].isFX || fresh.contains(.lane($0))}.compactMap{q.tracks[$0].midi?.id}
            let folders=fresh.map{n -> UUID? in switch n {case .lane(let i):return q.tracks[i].midi?.id;case .stack(let id):return id}}
            for id in copies {if let i=q.tracks.firstIndex(where:{$0.midi?.id==id}) {alter(&q,i)}}
            fresh=folders.compactMap{id in q.tracks.firstIndex{$0.midi?.id==id}.map(Node.lane) ?? id.map(Node.stack)}
        }
        showCopies(fresh)
        if fresh.count==1,case .lane(let copy)=fresh[0] {let kept=picked;openDock(copy);picked=kept}
        message("Duplicated \(fresh.count==1 ? "as ":"")\(rowTitle(fresh))\(how.isEmpty ? "":", "+how) · ⌘Z to undo")
    }
    func duplicateMenu(_ r:Int)->MenuItem {
        let t=p.tracks[r],lanes=t.isFX ? [r]:[r]+p.rack(r),keys=Set((t.midi?.notes ?? []).map(\.pitch))
        func row(_ title:String,_ how:String,_ able:Bool=true,_ detail:String?=nil,_ alter:@escaping (inout Project,Int)->Void)->MenuItem {
            MenuItem(title,detail,enabled:able){self.duplicateTrack(r,how,alter)}
        }
        let several=rows(at:r),hint=isPicked(.lane(r)) ? "⌘D":nil
        var list=[MenuItem("Copy",art:.symbol("plus.square.on.square"),shortcut:hint){self.duplicateTrack(r)}]
        var empty=row("Empty Copy","without its notes",lanes.contains{p.tracks[$0].timed}){q,i in
            for j in q.under([.lane(i)]).lanes {q.tracks[j].empty()}
        }
        empty.art = .symbol("square.dashed");list.append(empty)
        if !t.isFX {
            var plain=row("Copy Without Effects","without its effects",lanes.count>1){q,i in q.remove(q.rack(i).map(Node.lane))}
            plain.art = .symbol("square.slash");list.append(plain)
        }
        // In time. In a loop a copy that is late by its whole length is no different.
        let moves=lanes.contains{p.tracks[$0].timed}
        func later(_ title:String,_ how:String,_ d:Double)->MenuItem {
            row(title,how,moves && (p.looping ? d.truncatingRemainder(dividingBy:p.length) != 0:d<p.length)){$0.warp($1,.later(d))}
        }
        list+=[.line,MenuItem("In Time",art:.symbol("clock"),enabled:moves,children:[
            MenuItem("Canon"),later("A Beat Later","a beat later",1),later("Half a Bar Later","half a bar later",2),later("A Bar Later","a bar later",4),.line,
            row("Half Time","in half time",moves){$0.warp($1,.half)},row("Double Time","in double time",moves){$0.warp($1,.double)},
            row("Reversed","played backwards",moves){$0.warp($1,.reversed)}])]
        // Pitch, or for the instruments that are played with pads the next pads.
        let mirror=row("Mirrored","mirrored",t.visualFX ? !keys.isEmpty:keys.count>1){q,i in
            if q.tracks[i].visualFX {q.tracks[i].movePads{11-$0}}else{q.tracks[i].mirrorPitch()}
        }
        let octaves=[row("Octave Up","an octave up",t.canShift(12)){q,i in q.tracks[i].mapPitch{$0+12}},
                     row("Octave Down","an octave down",t.canShift(-12)){q,i in q.tracks[i].mapPitch{$0-12}}]
        let pads=[row("Next Pads","on the next pads",!keys.isEmpty){q,i in q.tracks[i].movePads{$0+1}},
                  row("Previous Pads","on the pads before",!keys.isEmpty){q,i in q.tracks[i].movePads{$0-1}}]
        list.append(MenuItem(t.visualFX ? "On Other Pads":"In Pitch",art:.symbol(t.visualFX ? "square.grid.3x3":"arrow.up.arrow.down"),enabled:!keys.isEmpty,
                             children:(t.visualFX ? pads:[])+(t.octavesMatter ? octaves:[])+[mirror]))
        if !t.isFX {
            let able=takesQuietly(r)
            list.append(.line)
            for (title,kind) in [("In Space",clonesFX),("In Motion",motionFX),("As an Echo",echoFX)] {
                let name=fxKinds[kind].name
                guard able else{list.append(MenuItem(title,"Not on \(t.instrumentName)",art:.effect(kind),enabled:false){});continue}
                list.append(MenuItem(title,name,art:.effect(kind),children:fxKinds[kind].presets.enumerated().map{k,f in
                    let pad=Project.showcasePad(kind,k),names=kind==clonesFX ? (f.rig ?? .standard).names:fxKinds[kind].actions
                    return row(f.name,"with \(name) · \(f.name)",true,names[pad]){$0.dress($1,kind,k)}
                }))
            }
        }
        return MenuItem("Duplicate "+menuTitle(several,t.isFX ? "Effect":"Track"),art:.symbol("plus.square.on.square"),shortcut:hint,children:list){self.duplicateTrack(r)}
    }
}

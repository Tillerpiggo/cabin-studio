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
    // Octaves pick an ink on Masque and a kind of fold on Symmetry. On other
    // pads they change nothing.
    var octavesMatter:Bool {!visualFX || fx==symmetryFX || instrument==masqueID}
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

// The ways to duplicate a track, as one row for its menus.
extension Editor {
    func duplicateMenu(_ r:Int)->MenuItem {
        MenuItem(p.tracks[r].isFX ? "Duplicate Effect":"Duplicate Track",shortcut:"⌘D"){self.duplicateTrack(r)}
    }
}

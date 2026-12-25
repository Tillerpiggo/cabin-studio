import Foundation

// Music moved in time: the copies that answer, crawl, race or run backwards,
// the stretch commands, and a section played again somewhere else.

// A curve that is read many times. Track.value walks every point for a beat.
struct Ramp {
    let keys:[Int],values:[Double]
    init(_ points:[Int:Double]) {let k=points.keys.sorted();keys=k;values=k.map{points[$0]!}}
    func at(_ beat:Double)->Double {
        guard !keys.isEmpty else{return 1}
        let x=beat*4
        var lo=0,hi=keys.count
        while lo<hi {let m=(lo+hi)/2;if Double(keys[m])<=x {lo=m+1}else{hi=m}}
        if lo==0 {return values[0]}
        if lo==keys.count {return values[lo-1]}
        let a=Double(keys[lo-1]),b=Double(keys[lo])
        return values[lo-1]+(values[lo]-values[lo-1])*(x-a)/(b-a)
    }
}
extension [Int:Double] {
    // Takes out helper points that the line passes through anyway.
    func without(_ spare:Set<Int>)->[Int:Double] {
        var q=self
        for k in spare.sorted() {
            guard let v=q[k],q.count>1 else{continue}
            q[k]=nil
            if abs(Ramp(q).at(Double(k)/4)-v)>1e-6 {q[k]=v}
        }
        return q
    }
}

// Where the copy plays each note, and which beat of the original it has
// reached at any moment. `a` to `b` are the bars that hold the music.
struct Warp {
    enum Kind:Equatable {case later(Double),half,double,quick,reversed}
    var kind:Kind,a:Double,b:Double,length:Double,wraps=false
    // The song is a loop, so what is pushed past its end comes round again.
    // In a song with an end it falls away.
    func land(_ n:Pitch)->[Pitch] {
        func at(_ t:Double,_ k:Double=1)->Pitch {
            var q=Pitch(pitch:n.pitch,start:t,duration:n.duration*k,velocity:n.velocity)
            q.settle();return q
        }
        switch kind {
        case .reversed:
            guard n.start>=a && n.start<b else{return [at(n.start)]}
            // A step keeps its place on the grid: the first of sixteen becomes the last.
            let room=max(0.25,(n.duration*4-0.001).rounded(.up)/4),t=a+b-n.start-room
            if t>=a {return [at(t)]}
            return [Pitch(pitch:n.pitch,start:a,duration:max(0.0625,min(n.duration,t+room-a)),velocity:n.velocity)]
        case .later:return places(n.start).filter{$0<length}.map{at($0)}
        case .half:return places(n.start).filter{$0<length}.map{at($0,2)}
        case .double,.quick:return places(n.start).map{at($0,0.5)}
        }
    }
    func places(_ t:Double)->[Double] {
        switch kind {
        case .later(let d):return t+d<length ? [t+d]:wraps ? [t+d-length]:[]
        case .half:return [t<a ? t:a+(t-a)*2]
        case .quick:return [t<a ? t:a+(t-a)/2]
        case .double:return t>=a && t<b ? [a+(t-a)/2,(a+b)/2+(t-a)/2]:[t]
        case .reversed:return [t>=a && t<=b ? a+b-t:t]
        }
    }
    func source(_ t:Double)->Double {
        switch kind {
        case .later(let d):return t>=d ? t-d:wraps ? t-d+length:0
        case .half:return t<a ? t:a+(t-a)/2
        case .quick:return t<a ? t:a+(t-a)*2
        case .double:return t>=a && t<b ? a+((t-a)*2).truncatingRemainder(dividingBy:b-a):t
        case .reversed:return t>=a && t<=b ? a+b-t:t
        }
    }
    // Beats where the copy jumps to another part of the original.
    var seams:[Double] {
        switch kind {
        case .later(let d):return wraps ? [d]:[]
        case .double:return [a,(a+b)/2,b]
        case .reversed:return [a,b]
        case .half,.quick:return []
        }
    }
    func curve(_ points:[Int:Double])->[Int:Double] {
        guard !points.isEmpty else{return points}
        let line=Ramp(points),last=min(8200,Int(ceil(length*4)))
        func key(_ t:Double)->Int? {let k=Int((t*4).rounded());return (0...last).contains(k) ? k:nil}
        // What lies past either end still bends the line up to it.
        let edges=Set((seams.flatMap{[$0-0.25,$0]}+[0,Double(last)/4]).compactMap(key))
        let landed=points.keys.flatMap{places(Double($0)/4)}.compactMap(key)
        var out=[Int:Double]()
        for k in edges.union(landed) {out[k]=line.at(source(Double(k)/4))}
        return out.without(edges.subtracting(landed))
    }
}
extension Track {
    // Regions keep their shape where that is possible. Otherwise every repeat
    // of a loop becomes notes of its own.
    mutating func warp(_ w:Warp,regions keep:Bool=false) {
        guard var m=midi else{return}
        let scale:Double?=w.kind == .half ? 2:w.kind == .quick ? 0.5:nil
        if keep,let k=scale,let old=m.regions,old.allSatisfy({$0.cycle*k>=0.25}) {
            m.notes=m.notes.flatMap(w.land)
            m.regions=old.map{MIDIRegion(start:w.places($0.start)[0],cycle:$0.cycle*k,length:$0.length*k)}
        }else{
            m.notes=m.performedNotes(true).flatMap(w.land)
            m.regions=nil
        }
        m.notes.sort{$0.start<$1.start}
        m.quantize=nil
        midi=m
        envelope=w.curve(envelope)
        curves=curves?.mapValues{w.curve($0)}
    }
}
extension Project {
    var limit:Double {score ? length:2048}
    // The bars that these lanes play in together.
    func span(_ lanes:[Int])->(Double,Double)? {
        let clips=lanes.flatMap{tracks[$0].midi?.phrases(length) ?? []}
        guard let a=clips.map(\.start).min(),let b=clips.map(\.end).max() else{return nil}
        return (floor(a/4+1e-6)*4,min(length,ceil(b/4-1e-6)*4))
    }
    // A track and its effects move as one. The song only grows for a stretch.
    mutating func warp(_ r:Int,_ kind:Warp.Kind) {
        let lanes=tracks[r].isFX ? [r]:[r]+rack(r),(a,b)=span(lanes) ?? (0,length)
        guard b>a else{return}
        for i in lanes {tracks[i].warp(Warp(kind:kind,a:a,b:b,length:length,wraps:looping))}
    }
    // Half or double speed for whole tracks, from the first bar they play in.
    mutating func stretch(_ lanes:[Int],slower:Bool)->Bool {
        let all=Array(under(lanes.map(Node.lane)).lanes)
        guard let (a,b)=span(all),b>a else{return false}
        if slower {
            let end=a+2*(b-a)
            guard end<=limit+0.001 else{return false}
            if !score {bars=max(bars,Int(ceil(end/4-1e-6)))}
        }
        for i in all {tracks[i].warp(Warp(kind:slower ? .half:.quick,a:a,b:b,length:length),regions:true)}
        return true
    }
    // The same for notes, from the first one.
    mutating func stretch(notes ids:Set<UUID>,on r:Int,slower:Bool)->Bool {
        guard var m=tracks[r].midi else{return false}
        let k=slower ? 2.0:0.5,chosen=m.notes.filter{ids.contains($0.id)}
        guard let a=chosen.map(\.start).min() else{return false}
        let end=chosen.map{a+($0.end-a)*k}.max()!,last=chosen.map{a+($0.start-a)*k}.max()!
        guard last<limit && end<=max(limit,m.notes.map(\.end).max()!) else{return false}
        // What lands in the repeats of a loop would come round with them, so
        // that loop is written out first.
        for c in m.regions ?? [] where c.repeats && chosen.contains(where:{let t=a+($0.start-a)*k;return t>=c.sourceEnd && t<c.end}) {m.unlink(c)}
        for i in m.notes.indices where ids.contains(m.notes[i].id) {
            m.notes[i].start=a+(m.notes[i].start-a)*k;m.notes[i].duration=max(0.03125,m.notes[i].duration*k)
            m.notes[i].feel=nil;m.notes[i].calibration=nil;m.notes[i].settle()
        }
        tracks[r].midi=m
        if !score {bars=max(bars,min(512,Int(ceil(end/4-1e-6))))}
        return true
    }
    // The same for regions, together from the start of the first. They never
    // cover another region. Returns where they are now.
    mutating func stretch(regions keys:Set<RegionKey>,_ rows:[[MIDIRegion]],slower:Bool)->Set<RegionKey>? {
        let k=slower ? 2.0:0.5
        guard let a=keys.map(\.clip.start).min() else{return nil}
        var q=self,out=Set<RegionKey>(),end=0.0
        for (r,list) in Dictionary(grouping:keys,by:\.lane) {
            guard var m=tracks[r].midi else{return nil}
            let old=list.map(\.clip),rest=rows[r].filter{!old.contains($0)}
            let new=old.map{MIDIRegion(start:a+($0.start-a)*k,cycle:$0.cycle*k,length:$0.length*k)}
            guard new.allSatisfy({c in c.cycle>=0.25 && !rest.contains{$0.start<c.end-1e-6 && $0.end>c.start+1e-6}}) else{return nil}
            for i in m.notes.indices {
                guard let c=old.first(where:{$0.contains(m.notes[i].start)}) else{continue}
                let n=m.notes[i],start=a+(c.start-a)*k+(n.start-c.start)*k
                m.notes[i]=Pitch(id:n.id,pitch:n.pitch,start:start,duration:max(0.03125,n.duration*k),velocity:n.velocity)
                m.notes[i].settle()
            }
            m.regions=(rest+new).sorted{$0.start<$1.start}
            q.tracks[r].midi=m
            for c in new {out.insert(RegionKey(r,c));end=max(end,c.end)}
        }
        guard end<=limit+0.001 else{return nil}
        if !score {q.bars=max(q.bars,Int(ceil(end/4-1e-6)))}
        self=q
        return out
    }
    // Plays the bars from a to b again at c. The copy replaces what is there on
    // every track, silence included, so the section looks the same again.
    mutating func copySection(_ a:Double,_ b:Double,to c:Double)->Bool {
        let w=b-a
        guard w>0,c>=0,c+w<=limit+0.001 else{return false}
        if !score {bars=max(bars,Int(ceil((c+w)/4-1e-6)))}
        for r in shown {
            guard let m=tracks[r].midi else{continue}
            var next=m
            next.clear(c,c+w)
            let notes=m.performedNotes(true).filter{$0.start>=a && $0.start<b}
            next.notes+=notes.map{n in var q=n;q.id=UUID();q.start+=c-a;q.settle();return q}
            if m.regions != nil {
                next.regions=((next.regions ?? [])+m.cut(a,b).map{MIDIRegion(start:$0.start+c-a,cycle:$0.length,length:$0.length,quantize:$0.quantize)}).sorted{$0.start<$1.start}
            }
            var t=tracks[r]
            t.midi=next
            t.envelope=section(t.envelope,a,b,c)
            t.curves=t.curves?.mapValues{section($0,a,b,c)}
            tracks[r]=t
        }
        return true
    }
    private func section(_ points:[Int:Double],_ a:Double,_ b:Double,_ c:Double)->[Int:Double] {
        guard !points.isEmpty else{return points}
        let line=Ramp(points),from=Int((a*4).rounded()),to=Int((b*4).rounded()),move=Int(((c-a)*4).rounded())
        var out=points.filter{!((from+move)..<(to+move)).contains($0.key)},edges=Set<Int>()
        func pin(_ k:Int,_ beat:Int) {
            guard k>=0,k<=8200,out[k]==nil else{return}
            out[k]=line.at(Double(beat)/4);edges.insert(k)
        }
        for k in from..<to {if let v=points[k] {out[k+move]=v}}
        pin(from+move,from);pin(to+move-1,to-1)
        pin(from+move-1,from+move-1);pin(to+move,to+move)
        return out.without(edges)
    }
}
extension Part {
    // The parts of the regions inside a range.
    func cut(_ a:Double,_ b:Double)->[MIDIRegion] {
        (regions ?? []).compactMap{c in
            let x=max(a,c.start),y=min(b,c.end)
            return y-x>=0.25 ? MIDIRegion(start:x,cycle:y-x,length:y-x,quantize:c.quantize):nil
        }
    }
    // Empties a range. A loop that reaches into it is written out first.
    mutating func clear(_ a:Double,_ b:Double) {
        for c in regions ?? [] where c.start<b && c.end>a {unlink(c)}
        notes.removeAll{$0.start>=a && $0.start<b}
        regions=regions?.flatMap{c -> [MIDIRegion] in
            guard c.start<b,c.end>a else{return [c]}
            return [(c.start,a),(b,c.end)].compactMap{x,y in y-x>=0.25 ? MIDIRegion(start:x,cycle:y-x,length:y-x,quantize:c.quantize):nil}
        }
    }
}

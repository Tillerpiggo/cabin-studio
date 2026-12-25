import AppKit

// Looking things up in a project with hundreds of lanes. These read single
// fields in plain loops, because handing a whole track to a closure copies it.
extension Project {
    // Any solo, on a track or on a stack, silences everything outside it.
    var soloed:Bool {
        for i in tracks.indices where tracks[i].solo {return true}
        for g in groups where g.solo {return true}
        return false
    }
    // `enabled` for every lane, in one pass over the project.
    func heard()->[Bool] {
        let soloed=soloed
        var stacks=[UUID:(mute:Bool,solo:Bool)]()
        for g in groups where stacks[g.id]==nil {
            var mute=g.mute,solo=g.solo
            for id in lineage(.stack(g.id)) {
                if let outer=group(id) {mute=mute || outer.mute;solo=solo || outer.solo}
            }
            stacks[g.id]=(mute,solo)
        }
        var out=[Bool](repeating:false,count:tracks.count),places=[UUID:Int](),effects=false
        for i in tracks.indices {
            if let id=tracks[i].midi?.id,places[id]==nil {places[id]=i}
            if tracks[i].isFX {effects=true;continue}
            if tracks[i].mute {continue}
            var solo=tracks[i].solo
            if let id=tracks[i].parent,let s=stacks[id] {
                if s.mute {continue}
                solo=solo || s.solo
            }
            out[i]=solo || !soloed
        }
        // An effect lane follows its host.
        if effects {
            for i in tracks.indices where tracks[i].isFX && !tracks[i].mute {
                if let id=tracks[i].host,let h=places[id] {out[i]=out[h]}
            }
        }
        return out
    }
    func place(of lane:UUID)->Int? {
        for i in tracks.indices where tracks[i].midi?.id==lane {return i}
        return nil
    }
}

extension Project {
    var hasRegions:Bool {
        for i in tracks.indices where tracks[i].midi?.regions != nil {return true}
        return false
    }
}
private let keyHertz=(0..<128).map{Float(hertz($0))}
// `hertz` without a power of two for every note.
func tuned(_ key:Int)->Float {keyHertz.indices.contains(key) ? keyHertz[key]:Float(hertz(key))}
// An automation curve in order. `Track.value` gets the same numbers by going
// through every point each time.
struct Slope {
    private var keys=[Double](),values=[Double]()
    init(_ points:[Int:Double]) {
        // `value` looks no further back than -1.
        let list=points.sorted{$0.key<$1.key}.drop{$0.key < -1}
        keys=list.map{Double($0.key)};values=list.map(\.value)
    }
    func value(_ t:Double)->Double {
        let x=t*4
        var a=0,b=keys.count
        while a<b {let m=(a+b)/2;if keys[m]<=x {a=m+1}else{b=m}}
        if a==0 {return values.first ?? 1}
        if a==keys.count {return values[a-1]}
        let l=values[a-1],h=values[a]
        return l+(h-l)*(x-keys[a-1])/(keys[a]-keys[a-1])
    }
}
extension Part {
    // The same as `phrases`, without sorting. A bar only needs its longest
    // note, and notes inside regions that are written down change nothing.
    func laidRegions(_ limit:Double)->[MIDIRegion] {
        guard let fixed=regions,!fixed.isEmpty else{
            // The Rush score ends inside a bar, and there the order of rounding counts.
            guard limit>0,limit.truncatingRemainder(dividingBy:4)==0 else{return phrases(limit)}
            var last=[Double](repeating:-1,count:Int(limit/4)),out=[MIDIRegion]()
            for i in notes.indices where notes[i].start<limit {
                if notes[i].start<0 {return phrases(limit)}
                let bar=Int(notes[i].start/4)
                last[bar]=max(last[bar],notes[i].end)
            }
            for (bar,end) in last.enumerated() where end>=0 {
                let a=Double(bar*4),b=min(limit,ceil(end/4)*4)
                if let run=out.last,run.end>=a {
                    let size=max(b,run.end)-run.start
                    out[out.count-1]=MIDIRegion(start:run.start,cycle:size,length:size,quantize:quantize)
                }else if b>a {out.append(MIDIRegion(start:a,cycle:b-a,length:b-a,quantize:quantize))}
            }
            return out
        }
        for i in 1..<fixed.count where fixed[i].start<fixed[i-1].end {return phrases(limit)}
        var rest=Part(notes:[],regions:fixed,quantize:quantize)
        notes.withUnsafeBufferPointer{notes in
            for i in notes.indices where notes[i].start<limit {
                let t=notes[i].start
                var a=0,b=fixed.count
                while a<b {let m=(a+b)/2;if fixed[m].end<=t {a=m+1}else{b=m}}
                if a==fixed.count || !fixed[a].contains(t) {rest.notes.append(notes[i])}
            }
        }
        return rest.phrases(limit)
    }
}
// The notes of one lane as flat columns, in the order they are drawn.
final class NoteTable {
    let start:[Double],end:[Double],velocity:[Double],pitch:[Int32]
    var low=60,high=60
    // Where the list stands in time order, and the latest end in each run of 64.
    private(set) var order:[Int32]?,reach=[Double]()
    var count:Int {start.count}
    init(_ notes:[Pitch]) {
        start=notes.map(\.start);end=notes.map(\.end);velocity=notes.map(\.velocity);pitch=notes.map{Int32($0.pitch)}
        if let a=pitch.min(),let b=pitch.max() {low=Int(a);high=Int(b)}
        var sorted=true
        for i in 1..<max(1,count) where start[i]<start[i-1] {sorted=false;break}
        if !sorted {let start=start;order=(0..<Int32(count)).sorted{start[Int($0)]<start[Int($1)]}}
        for a in stride(from:0,to:count,by:64) {
            var most = -Double.infinity
            for k in a..<min(a+64,count) {most=max(most,end[at(k)])}
            reach.append(most)
        }
    }
    @inline(__always) func at(_ k:Int)->Int {order.map{Int($0[k])} ?? k}
    // How many notes start before `t`, or at it.
    func before(_ t:Double,_ including:Bool)->Int {
        var a=0,b=count
        while a<b {
            let m=(a+b)/2,s=start[at(m)]
            if s<t || including && s==t {a=m+1}else{b=m}
        }
        return a
    }
    // Every note that starts by `to` and ends after `from`, in time order.
    func each(from:Double,to:Double,_ body:(Int)->Void) {
        let stop=before(to,true)
        for b in 0..<(stop+63)/64 where reach[b]>from {
            for k in b*64..<min(stop,b*64+64) {
                let i=at(k)
                if end[i]>from {body(i)}
            }
        }
    }
}

// What the editor works out about the open project and keeps between edits.
// One edit touches one lane, so everything here is kept lane by lane and only
// worked out again where something it depends on has changed.
final class EditIndex {
    struct Lane {
        var id:UUID?,part:Part?
        // A new number whenever the notes, the regions or the quantize change.
        var stamp=0
        var limit = -1.0,rows=[MIDIRegion]()
        var played:[Pitch]?,table:NoteTable?
    }
    // Everything the sound of a lane depends on.
    struct Voice:Equatable {
        var stamp:Int,patch:Int,volume:Double,pan:Double?,level:[Int:Double]?,limit:Double,hush:Set<UUID>,hits:[Int:Hit]?
    }
    private(set) var lanes=[Lane](),heard=[Bool]()
    private var serial=0
    private func fresh()->Int {serial+=1;return serial}

    // Compare the project with the last one. Untouched lanes share their notes
    // with it, so this looks at a few words for each.
    func follow(_ p:Project) {
        let n=p.tracks.count
        var match=lanes.count==n
        if match {for i in 0..<n where lanes[i].id != p.tracks[i].midi?.id {match=false;break}}
        if !match {
            // Tracks came, went or moved. What is known about each follows its id.
            var known=[UUID:Lane]()
            for lane in lanes {if let id=lane.id {known[id]=lane}}
            lanes=(0..<n).map{i in
                let id=p.tracks[i].midi?.id
                return id.flatMap{known[$0]} ?? Lane(id:id,stamp:fresh())
            }
        }
        for i in 0..<n {
            guard let part=p.tracks[i].midi else{continue}
            if let old=lanes[i].part,old.notes==part.notes,old.regions==part.regions,old.quantize==part.quantize {lanes[i].part=part;continue}
            lanes[i]=Lane(id:part.id,part:part,stamp:fresh())
        }
        heard=p.heard()
    }
    // Whether a lane still has the very notes and regions of the last visit.
    func knows(_ p:Project,_ r:Int)->Bool {
        guard lanes.indices.contains(r),let old=lanes[r].part,let part=p.tracks[r].midi else{return false}
        return old.id==part.id && shared(old.notes,part.notes) && old.regions==part.regions
    }
    private func shared<T>(_ a:[T],_ b:[T])->Bool {
        a.count==b.count && a.withUnsafeBufferPointer{$0.baseAddress}==b.withUnsafeBufferPointer{$0.baseAddress}
    }
    func regions(_ limit:Double)->[[MIDIRegion]] {
        for i in lanes.indices where lanes[i].limit != limit {
            lanes[i].rows=lanes[i].part?.laidRegions(limit) ?? [];lanes[i].limit=limit
        }
        return lanes.map(\.rows)
    }
    // A lane with its repeats written out.
    func played(_ r:Int,_ part:Part)->[Pitch] {
        if let notes=lanes[r].played {return notes}
        let notes=part.performedNotes()
        lanes[r].played=notes
        return notes
    }
    // The same notes as columns, for drawing and for the meters.
    func table(_ r:Int)->NoteTable? {
        guard lanes.indices.contains(r),let part=lanes[r].part else{return nil}
        if let t=lanes[r].table {return t}
        let t=NoteTable(played(r,part))
        lanes[r].table=t
        return t
    }

    // MARK: Rows
    private var shape:(tracks:[Track],stacks:[Stack]?,folded:Set<UUID>,open:Set<Int>)?
    // Whether the rows of the timeline are still the ones of the last call.
    // Only what is named here can change without moving a row, so anything new
    // that a track learns to store counts as a change.
    func keepsRows(_ p:Project,_ folded:Set<UUID>,_ open:Set<Int>)->Bool {
        defer{shape=(p.tracks,p.stacks,folded,open)}
        guard let old=shape,old.tracks.count==p.tracks.count,old.stacks==p.stacks,old.folded==folded,old.open==open else{return false}
        func bare(_ t:Track)->Track {
            var t=t
            t.midi?.notes=[];t.midi?.regions=nil;t.midi?.quantize=nil
            t.curves=t.curves?.mapValues{_ in [:]};t.envelope=[:];t.hits=[:];t.extra=nil
            t.volume=0;t.pan=nil;t.height=0;t.width=0;t.drive=0;t.gap=0;t.mute=false;t.solo=false
            return t
        }
        for i in p.tracks.indices where old.tracks[i] != p.tracks[i] && bare(old.tracks[i]) != bare(p.tracks[i]) {return false}
        return true
    }

    // MARK: Selection
    private var spots=[UUID:Int]()
    // What is left of a selection after an edit, or nil when all of it is.
    // Notes mostly stay where they are in the list, so look there first.
    func left(of chosen:Set<UUID>,in r:Int)->Set<UUID>? {
        guard let notes=lanes[r].part?.notes else{return []}
        if chosen.allSatisfy({id in spots[id].map{$0<notes.count && notes[$0].id==id} ?? false}) {return nil}
        spots.removeAll(keepingCapacity:true)
        for i in notes.indices where chosen.contains(notes[i].id) {spots[notes[i].id]=i}
        return spots.count==chosen.count ? nil:Set(spots.keys)
    }
    private var takes=(chosen:Set<UUID>(),found:[(stamp:Int,at:[Int])]())
    // Where the notes of a set are in a lane. It is asked on every tick while
    // a recording waits to be quantized.
    func places(of chosen:Set<UUID>,in r:Int,_ notes:[Pitch])->[Int] {
        guard lanes.indices.contains(r),let part=lanes[r].part,shared(part.notes,notes) else{return notes.indices.filter{chosen.contains(notes[$0].id)}}
        if takes.chosen != chosen || takes.found.count != lanes.count {takes=(chosen,Array(repeating:(-1,[]),count:lanes.count))}
        if takes.found[r].stamp != lanes[r].stamp {takes.found[r]=(lanes[r].stamp,notes.indices.filter{chosen.contains(notes[$0].id)})}
        return takes.found[r].at
    }

    // MARK: Sound
    private struct Clock:Equatable {var tempo:Double,length:Double,loops:Bool,backing:Double,kit:Double}
    private struct Hushers:Equatable {var hosts=[Int](),rows=[[Int]](),lanes=[Track](),length=0.0,looping=false}
    private var mixer:UnsafeMutableRawPointer?,clock:Clock?,drums=[Note](),hushers:Hushers?
    // What the mixer has for each row.
    private var sent=[Voice?]()
    // The drum rows of the last scene, and what they were made from.
    private var kit:(tracks:[Track],on:[Bool],clock:[Double],events:[[E]],notes:[Note])?
    func drumRows(_ p:Project,_ make:()->([[E]],[Note]))->([[E]],[Note]) {
        let tracks=Array(p.tracks.prefix(3)),on=Array(heard.prefix(3)),clock=[p.length,p.looping ? 1:0,p.score ? 1:0]
        if let kit,kit.tracks==tracks,kit.on==on,kit.clock==clock {return (kit.events,kit.notes)}
        let (events,notes)=make()
        kit=(tracks,on,clock,events,notes)
        return (events,notes)
    }
    // Hand the mixer what is different since the last time. `Scene.configure`
    // sends everything, for movies and tests.
    func send(_ s:Scene,_ to:UnsafeMutableRawPointer,_ held:[Held]) {
        let p=s.project
        if mixer != to {mixer=to;clock=nil;hushers=nil;sent=[]}
        let now=Clock(tempo:p.tempo,length:p.length,loops:p.loops,backing:p.backing,kit:p.kit)
        if clock != now || !shared(drums,s.notes) {
            updateMix(to,s.notes,Int32(s.notes.count),p.tempo,p.length,p.loops,Float(p.backing),Float(p.kit))
            clock=now;drums=s.notes
        }
        loopRange(to,p.cycle?.start ?? 0,p.cycle?.end ?? 0)
        let ids=Set(held.map{$0.event.id}),busy=Set(held.map(\.lane)),n=p.tracks.count
        var rows=[Int32](),counts=[Int32](),notes=[BassNote]()
        for r in 0..<n {
            // `patch` is looked up once here, not for every note.
            let patch=heard[r] ? p.tracks[r].patch:-1
            var voice:Voice?
            if patch>=0 {
                voice=Voice(stamp:lanes[r].stamp,patch:patch,volume:p.tracks[r].volume,pan:p.tracks[r].pan,level:p.tracks[r].curves?["Level"],limit:p.length,
                            hush:lanes[r].id.map(busy.contains)==true ? ids:[],hits:p.tracks[r].midi==nil ? p.tracks[r].hits:nil)
            }
            if r<sent.count {if sent[r]==voice {continue};sent[r]=voice}else{sent.append(voice);if voice==nil {continue}}
            let list=voice==nil ? []:s.voices(r,ids)
            rows.append(Int32(r));counts.append(Int32(list.count));notes+=list
        }
        while sent.count>n {
            if sent.removeLast() != nil {rows.append(Int32(sent.count));counts.append(0)}
        }
        if !rows.isEmpty {setLanes(to,rows,counts,Int32(rows.count),notes)}
        var next=Hushers(length:p.length,looping:p.looping)
        for r in 0..<n where heard[r] && p.tracks[r].silences {
            guard let host=p.hostIndex(r),!next.hosts.contains(host),p.tracks[host].sounding else{continue}
            let rows=p.rack(host).filter{heard[$0] && p.tracks[$0].silences}
            next.hosts.append(host);next.rows.append(rows);next.lanes+=rows.map{p.tracks[$0]}
        }
        if hushers != next {
            let gates=s.muteGates()
            setGates(to,gates,Int32(gates.count));hushers=next
        }
    }
}

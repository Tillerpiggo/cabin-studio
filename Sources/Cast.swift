import Foundation

// What frames read of a project, worked out once for each scene on the thread
// that draws it. A frame looks only at the lanes that sound, and there only at
// the notes near its beat, so a long song with many tracks costs no more to
// draw than the part of it that is on screen.

// Spans of time filed by bar.
struct Bars {
    private let from:[Double],to:[Double]
    // For each bar, what begins in it, and what began earlier and still sounds.
    private var fresh:[Int32],freshAt:[Int],held:[Int32],heldAt:[Int]
    let end:Double
    init(_ spans:[(from:Double,to:Double)]) {
        from=spans.map(\.from);to=spans.map(\.to);end=to.max() ?? 0
        // Nothing begins after the last of these bars, so it stands for all later ones.
        let count=Int(max(0,from.max() ?? 0)/4)+1
        func bar(_ t:Double)->Int {Int(clamp(t/4,0,Double(count-1)))}
        var a=[Int](repeating:0,count:count+1),b=a
        for (x,y) in spans {
            let i=bar(x),j=bar(y)
            a[i+1]+=1
            if j>i {for k in i+1...j {b[k+1]+=1}}
        }
        for i in 1...count {a[i]+=a[i-1];b[i]+=b[i-1]}
        freshAt=a;heldAt=b
        fresh=[Int32](repeating:0,count:a[count]);held=[Int32](repeating:0,count:b[count])
        for (n,(x,y)) in spans.enumerated() {
            let i=bar(x),j=bar(y)
            fresh[a[i]]=Int32(n);a[i]+=1
            if j>i {for k in i+1...j {held[b[k]]=Int32(n);b[k]+=1}}
        }
    }
    // The places of all spans that touch the beats from a to b.
    func near(_ a:Double,_ b:Double)->[Int] {
        guard b>=a,!from.isEmpty else{return []}
        let last=Double(freshAt.count-2),x=Int(clamp(a/4,0,last)),y=Int(clamp(b/4,0,last))
        var out=[Int]()
        for i in heldAt[x]..<heldAt[x+1] {let n=Int(held[i]);if from[n]<=b && to[n]>=a {out.append(n)}}
        for i in freshAt[x]..<freshAt[y+1] {let n=Int(fresh[i]);if from[n]<=b && to[n]>=a {out.append(n)}}
        return out
    }
    // The same for everything that ended up to `back` beats before t or begins
    // within `ahead`, in its own order. In a loop of `lap` beats the end comes
    // round again before the beginning, as often as the longest span lasts.
    func near(_ t:Double,back:Double,ahead:Double=0,lap:Double?)->[Int] {
        // Callers do the exact sums themselves, and theirs may round differently.
        let back=back+1e-6,ahead=ahead+1e-6
        var out=near(t-back,t+ahead)
        if let lap {
            if ahead>1e-3 {out+=near(t-lap-back,t-lap+ahead)}
            var x=t+lap
            while x-back<=end {out+=near(x-back,x+ahead);x+=lap}
        }
        for i in out.indices.dropFirst() where out[i]<=out[i-1] {return Array(Set(out)).sorted()}
        return out
    }
}

// The notes of one lane.
final class Notes {
    let all:[Pitch]
    private let bars:Bars,gate=NSLock()
    private var places:[UUID:Int]?,sum:Int?
    init(_ list:[Pitch]) {all=list;bars=Bars(list.map{($0.start,$0.end)})}
    // Every note that may still show at beat t, in the order of the lane.
    func near(_ t:Double,back:Double,ahead:Double=0,lap:Double?)->[Pitch] {
        bars.near(t,back:back,ahead:ahead,lap:lap).map{all[$0]}
    }
    // The same, with those that hands hold right now. A drum being recorded is
    // on the timeline before its length is known.
    func near(_ t:Double,back:Double,lap:Double?,holding hands:[Pitch])->[Pitch] {
        var list=bars.near(t,back:back,lap:lap)
        let extra=hands.compactMap{place($0.id)}.filter{!list.contains($0)}
        if !extra.isEmpty {list=Array(Set(list+extra)).sorted()}
        return list.map{all[$0]}
    }
    func place(_ id:UUID)->Int? {
        gate.withLock {
            if places==nil {places=Dictionary(all.enumerated().map{($1.id,$0)},uniquingKeysWith:{a,_ in a})}
            return places![id]
        }
    }
    // The same for a copy, which has other ids.
    func matches(_ other:Notes)->Bool {all.count==other.all.count && (holds(other.all) || content==other.content)}
    private var content:Int {
        gate.withLock {
            if let sum {return sum}
            var h=Hasher()
            for n in all {h.combine(n.pitch);h.combine(n.start);h.combine(n.duration);h.combine(n.velocity)}
            sum=h.finalize()
            return sum!
        }
    }
    // Edits leave the notes of other lanes where they are in memory.
    func holds(_ list:[Pitch])->Bool {
        list.count==all.count && list.withUnsafeBufferPointer{a in all.withUnsafeBufferPointer{a.baseAddress==$0.baseAddress}}
    }
}

// A curve that is read many times. Track.value walks every point for a beat.
struct Ramp {
    let keys:[Int],values:[Double]
    // Track.value looks no further back than -1.
    init(_ points:[Int:Double]) {let k=points.keys.filter{$0 >= -1}.sorted();keys=k;values=k.map{points[$0]!}}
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

// A track whose automation is in order.
class Automation {
    let track:Track,height:Ramp,speed:Ramp
    private let weight:Ramp,travel:Ramp,level:Ramp,moves:Bool
    init(_ track:Track,_ old:Automation?=nil) {
        self.track=track;moves=track.curves != nil
        height=old.flatMap{$0.track.envelope==track.envelope ? $0.height:nil} ?? Ramp(track.envelope)
        if let old,old.track.curves==track.curves {
            weight=old.weight;speed=old.speed;travel=old.travel;level=old.level
        }else{
            weight=Ramp(track.points("Weight"));speed=Ramp(track.points("Bounce"))
            travel=Ramp(track.points("Travel"));level=Ramp(track.points("Level"))
        }
    }
    func value(_ beat:Double)->Double {height.at(beat)}
    // The same as Track.animated.
    func at(_ beat:Double)->Track {
        guard moves else{return track}
        var copy=track
        copy.width*=weight.at(beat)
        copy.drive=min(1.5,track.drive*speed.at(beat))
        copy.gap=min(1.5,track.gap*travel.at(beat))
        copy.volume=min(1,track.volume*level.at(beat))
        return copy
    }
}
// An instrument that sounds, with its notes.
final class Player:Automation {
    let row:Int,notes:Notes
    private init(_ row:Int,_ track:Track,_ old:Player?) {
        self.row=row
        if let old,let list=track.midi?.notes,old.notes.holds(list) {notes=old.notes}
        else{notes=Notes(track.midi?.notes ?? (row<3 ? track.drumNotes(row):[]))}
        super.init(track,old)
    }
    // Every edit makes a new scene, and nearly every lane is still the same.
    private static let known=Lasting<UUID,Player>()
    static func of(_ row:Int,_ track:Track)->Player {
        guard let id=track.midi?.id else{return Player(row,track,nil)}
        return known.keep(id){old in old.flatMap{$0.row==row && $0.track==track ? $0:nil} ?? Player(row,track,old)}
    }
}

final class Cast {
    let project:Project
    // Only these lanes, whatever is muted or soloed, or everything that sounds.
    let only:Set<Int>?
    private let gate=NSRecursiveLock()
    private var kept=[String:Any](),lanes:(all:[Player],by:[Int:[Player]])?
    private let whole:Cast?,gone:Set<Int>
    private var less=[Set<Int>:Cast]()
    init(_ project:Project,only:Set<Int>?=nil) {self.project=project;self.only=only;whole=nil;gone=[]}
    private init(_ whole:Cast,without out:Set<Int>) {
        project=whole.project;only=Set(whole.players.map(\.row)).subtracting(out)
        self.whole=whole;gone=Set(out.map{whole.project.tracks[$0].instrument})
    }
    // The same stage without these lanes. Effects come and go all the time, so
    // the last few of them are kept.
    func without(_ out:Set<Int>)->Cast {
        gate.withLock {
            if let ready=less[out] {return ready}
            if less.count>=24 {less=[:]}
            let made=Cast(self,without:out);less[out]=made
            return made
        }
    }
    // Works something out the first time a frame needs it. What only depends on
    // the lanes of one instrument is shared with the whole stage, as long as
    // none of those lanes is missing.
    func once<T>(_ name:String,of instrument:Int?=nil,_ make:()->T)->T {
        if let whole,let instrument,!gone.contains(instrument) {return whole.once(name,of:instrument,make)}
        return gate.withLock {
            if let ready=kept[name] as? T {return ready}
            let made=make();kept[name]=made
            return made
        }
    }
    // Which rows sound, effects included.
    var heard:[Bool] {
        once("heard"){only.map{keep in project.tracks.indices.map{keep.contains($0)}} ?? project.heard()}
    }
    private var sorted:(all:[Player],by:[Int:[Player]]) {
        gate.withLock {
            if let lanes {return lanes}
            let on=heard
            var all=[Player]()
            for r in project.tracks.indices where on[r] && !project.tracks[r].isFX {all.append(.of(r,project.tracks[r]))}
            let made=(all,Dictionary(grouping:all){$0.track.instrument})
            lanes=made
            return made
        }
    }
    // The instruments that sound, in the order of the project.
    var players:[Player] {sorted.all}
    func playing(_ instrument:Int)->[Player] {sorted.by[instrument] ?? []}
    var visualOnly:Bool {
        once("visualOnly") {
            let on=heard
            var some=false
            for r in project.tracks.indices where !project.tracks[r].isFX {
                if project.tracks[r].visualFX {some=some || only==nil || on[r]}else if on[r] {return false}
            }
            return some
        }
    }
}
extension Scene {
    // Beats until the song comes round again, if it does.
    var lap:Double? {project.looping ? project.length:nil}
}

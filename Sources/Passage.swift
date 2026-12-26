import AppKit
import Metal

// Passage flies down an endless tunnel. Four pads choose its outline, four how
// the walls are built and four the light. A choice stays until the next one of
// its kind, and every change is a morph. Written notes are known ahead, so a
// morph can finish exactly on its note. Tunnel.swift draws the result.
let passageID=18
let passageNames=["Triangle","Square","Arch","Star","Frames","Blocks","Lace","Petals","Neon","Dawn","Duotone","Ember","Off"]
let passageKinds=["shape","walls","light"]
let passageMorphs=[("¼ beat",0.25),("½ beat",0.5),("1 beat",1.0),("2 beats",2.0),("1 bar",4.0),("2 bars",8.0)]
let passageArrivals=["Land on the note","Start on the note"]
extension Track {
    // The look before any note has chosen one: shape, walls or light, 0 to 3.
    func passageBase(_ kind:Int)->Int {clamp(Int(extra?[passageKinds[kind]] ?? 0),0,3)}
    var passageMorph:Int {clamp(Int(extra?["morph"] ?? 3),0,passageMorphs.count-1)}
    var passageLands:Bool {(extra?["start"] ?? 0)==0}
}
extension Project {
    var usesPassage:Bool {tracks.indices.contains{tracks[$0].instrument==passageID && enabled($0) && tracks[$0].volume>0}}
    var allPassage:Bool {usesPassage && tracks.indices.allSatisfy{tracks[$0].instrument==passageID || !enabled($0) || tracks[$0].volume==0}}
}

// A pad played by hand. Its choice outlives the press, so it is kept apart from
// the notes being held. Ages are in beats.
struct Touch {
    var lane:UUID,id:UUID,pitch:Int,velocity:Double,age:Double
    var idle:Bool        // played while the transport stood still
    var freed:Double?    // since play or pause gave the tunnel back to the notes
}

private func ease(_ u:Double)->Double {let x=clamp(u,0,1);return x*x*(3-2*x)}
func only(_ i:Int)->SIMD4<Double> {var v=SIMD4<Double>.zero;v[i]=1;return v}
private struct Choice {var t:Double,to:SIMD4<Double>,lands:Bool}
private typealias Wish=(t:Double,choice:Int,v:Double)
private struct Move {
    var t0 = -1e9,t1 = -1e9,from:SIMD4<Double>,to:SIMD4<Double>
    func at(_ x:Double)->SIMD4<Double> {t1>t0 ? from+(to-from)*ease((x-t0)/(t1-t0)):to}
}
// Follows choices in order. Each one leaves from wherever the last had got to.
private func follow(_ list:[Choice],from start:SIMD4<Double>,to x:Double,_ span:Double)->SIMD4<Double> {
    var move=Move(from:start,to:start),last = -1e9
    for c in list {
        let t0=c.lands ? max(last,c.t-span):c.t
        if t0>x {break}
        move=Move(t0:t0,t1:c.lands ? c.t:c.t+span,from:move.at(t0),to:c.to)
        last=c.t
    }
    return move.at(x)
}
// Notes of one kind struck together share the tunnel in proportion.
private func gathered(_ notes:[Wish],_ lands:Bool)->[Choice] {
    var out=[Choice]()
    for n in notes.sorted(by:{$0.t<$1.t}) {
        if let last=out.last,n.t-last.t<0.04 {out[out.count-1].to+=only(n.choice)*max(0.05,n.v)}
        else{out.append(Choice(t:n.t,to:only(n.choice)*max(0.05,n.v),lands:lands))}
    }
    for i in out.indices {out[i].to/=out[i].to.sum()}
    return out
}

extension Scene {
    // Beats of travel up to t with the Speed knob and its automation. The
    // curve is a string of straight lines, so its area is exact.
    private func passageTravel(_ lane:Player,_ t:Double)->Double {
        let drive=lane.track.drive,curve=lane.speed
        guard let first=curve.keys.first else{return drive*t}
        func speed(_ i:Int)->Double {min(1.5,drive*curve.values[i])}
        var x=min(t,Double(first)/4),y=speed(0),sum=x*y
        for i in curve.keys.indices.dropFirst() where x<t {
            let at=Double(curve.keys[i])/4,next=speed(i)
            if at<=t {sum+=(at-x)*(y+next)/2;x=at;y=next}else{
                let v=y+(next-y)*(t-x)/(at-x)
                sum+=(t-x)*(y+v)/2;x=t
            }
        }
        return sum+max(0,t-x)*y
    }
    // The three blends at a moment: shape, walls and light.
    func passageLook(_ t:Double,_ midi:[UUID:[Pitch]],_ pads:[Int:[Pitch]])->[SIMD4<Double>]? {
        let lanes=cast.playing(passageID).filter{$0.track.volume>0}
        guard let lead=lanes.first?.track else{return nil}
        let span=passageMorphs[lead.passageMorph].1,length=project.length
        var played=[[Wish]](repeating:[],count:3),idle=played,passing=played
        var keepPlayed=1.0,keepIdle=1.0,keepPassing=0.0,fresh=Set<UUID>()
        for player in lanes {
            func add(_ list:inout [[Wish]],_ pitch:Int,_ at:Double,_ v:Double) {
                let j=player.track.effect(pitch)
                if j<12 {list[j/4].append((at,j%4,v))}
            }
            let part=player.track.midi?.id,hands=touches.filter{$0.lane==part}
            // A take being recorded still morphs the way it was played.
            fresh.formUnion(hands.filter{h in !h.idle && h.freed==nil && h.age<span && player.notes.place(h.id) != nil}.map(\.id))
            for h in hands {
                let keep=h.freed.map{1-ease($0)} ?? 1
                if h.idle {keepIdle=min(keepIdle,keep);add(&idle,h.pitch,-h.age,h.velocity)}
                else{keepPlayed=min(keepPlayed,keep);add(&played,h.pitch,t-h.age,h.velocity)}
            }
            // Previews of written notes only visit. The notes take over again.
            let known=Set(hands.map(\.id))
            for n in (part.flatMap{midi[$0]} ?? [])+(pads[player.row] ?? []) where !known.contains(n.id) && player.notes.place(n.id)==nil && n.start<=t {
                keepPassing=max(keepPassing,1-ease((t-n.start-n.duration-2.5)/3))
                add(&passing,n.pitch,n.start-t,n.velocity)
            }
        }
        // The choices of the arrangement, by kind and in order.
        func written()->[[Choice]] {
            var list=[[Wish]](repeating:[],count:3)
            for player in lanes {
                for n in player.notes.all where n.start<length && !fresh.contains(n.id) {
                    let j=player.track.effect(n.pitch)
                    if j<12 {list[j/4].append((n.start,j%4,n.velocity))}
                }
            }
            return list.map{gathered($0,lead.passageLands)}
        }
        let scores=fresh.isEmpty ? cast.once("passage",of:passageID,written):written()
        return (0..<3).map{kind in
            let score=scores[kind],count=score.count,base=only(lead.passageBase(kind))
            func hit(_ i:Int)->Choice? {
                guard count>0 else{return nil}
                let lap=Int(floor(Double(i)/Double(count)))
                guard project.looping || lap==0 else{return nil}
                var c=score[i-lap*count];c.t+=Double(lap)*length;return c
            }
            func following(_ x:Double)->Int {
                guard count>0 else{return 0}
                let lap=project.looping ? floor(x/length):0,y=x-lap*length
                var lo=0,hi=count
                while lo<hi {let m=(lo+hi)/2;if score[m].t<=y {lo=m+1}else{hi=m}}
                return lo+Int(lap)*count
            }
            func scheduled(_ x:Double,with hand:[Choice]=[])->SIMD4<Double> {
                guard count>0 || !hand.isEmpty else{return base}
                // A landed note is a fresh start. So is one that comes after the
                // last morph is over. Between those, morphs interrupt each other.
                let next=following(min(x,hand.first?.t ?? x)),far=next-min(2*count,2000)
                var from=next-2
                if !lead.passageLands {
                    from=next-1
                    while from>far {
                        if let a=hit(from-1),let b=hit(from),b.t-a.t<span {from-=1}else{break}
                    }
                }
                let to=max(from,following(x))
                let list=((from...to).compactMap(hit)+hand).sorted{$0.t<$1.t}
                return follow(list,from:hit(from-1)?.to ?? base,to:x,span)
            }
            var now=scheduled(t)
            if !played[kind].isEmpty {now+=(scheduled(t,with:gathered(played[kind],false))-now)*keepPlayed}
            if !idle[kind].isEmpty {now+=(follow(gathered(idle[kind],false),from:now,to:0,span)-now)*keepIdle}
            if !passing[kind].isEmpty {now+=(follow(gathered(passing[kind],false),from:now,to:0,span)-now)*keepPassing}
            return now
        }
    }
    func passageView(_ t:Double,_ midi:[UUID:[Pitch]],_ pads:[Int:[Pitch]])->Tunnel? {
        guard let look=passageLook(t,midi,pads) else{return nil}
        let lanes=cast.playing(passageID).filter{$0.track.volume>0}
        let source=lanes[0],lane=source.at(t),length=project.length
        func f(_ v:SIMD4<Double>)->SIMD4<Float> {SIMD4<Float>(v)}
        // A loop covers a whole, even number of hoops, so its ends meet.
        let total=passageTravel(source,length),cells=project.looping ? (total<0.5 ? 0:max(2,2*(total/2).rounded())):0
        let stretch=cells>0 ? cells/total:project.looping ? 0:1,wrap=cells>0 ? cells:4096.0
        let clock=t+coast,lap=floor(clock/length),into=clock-lap*length
        let gone=project.looping ? passageTravel(source,into)*stretch:passageTravel(source,clock)
        // A hoop goes by on every beat at full speed.
        var z=(gone+0.5).truncatingRemainder(dividingBy:wrap);if z<0 {z+=wrap}
        func swing(_ beats:Double)->Double {
            let turns=project.looping ? max(1,(length/beats).rounded())/length:1/beats
            return clock*tau*turns
        }
        let twist=lane.gap,size=clamp(0.36+0.64*lane.height*source.value(t),0.36,1.7)
        var view=Tunnel()
        view.camera=f(SIMD4(z+wrap,0.075*twist,0.0040*sin(swing(16)),0.0028*sin(swing(8)+1)))
        view.body=f(SIMD4(0.24*twist*sin(swing(16)+0.6),size,max(0.25,lane.width),wrap))
        view.shape=f(look[0]);view.walls=f(look[1])
        view.film.z=Float(min(1,lanes.map{$0.at(t).volume}.max()!))
        view.film.w=Float(swing(4).truncatingRemainder(dividingBy:tau))
        let dye=[(0.0,1.0),(-2.9,1),(-0.75,1),(2.2,1),(0.75,1),(-2.45,1),(0,0)][lane.color]
        view.rig=TunnelRig.blend(f(look[2])).dyed(Float(dye.0),Float(dye.1))

        // Every hit sends a wave of light away down the tunnel.
        var waves=[(age:Double,v:Double)]()
        func send(_ age:Double,_ v:Double) {if age>=0 && age<4.5 {waves.append((age,v))}}
        for player in lanes {
            let tr=player.track,hands=touches.filter{$0.lane==tr.midi?.id && !($0.idle && $0.freed != nil)}
            var known=Set(hands.map(\.id))
            for h in hands where tr.effect(h.pitch)<12 {send(h.age,h.velocity)}
            for n in (tr.midi.flatMap{midi[$0.id]} ?? [])+(pads[player.row] ?? []) where known.insert(n.id).inserted && tr.effect(n.pitch)<12 {send(t-n.start,n.velocity)}
            for n in player.notes.near(t,back:4.5,lap:self.lap) where n.start<length && !known.contains(n.id) && tr.effect(n.pitch)<12 {
                send(t-n.start,n.velocity)
                if project.looping {send(t-n.start+length,n.velocity)}
            }
        }
        // Notes struck together make one wave, a little stronger than the hardest.
        var fronts=[(age:Double,v:Double)]()
        for w in waves.sorted(by:{$0.age<$1.age}) {
            if let last=fronts.last,w.age-last.age<0.04 {fronts[fronts.count-1].v=max(last.v,w.v)+0.12*min(last.v,w.v)}else{fronts.append(w)}
        }
        view.pulses=fronts.prefix(8).map{w in
            let fade=exp(-0.55*w.age)*(1-ease((w.age-3)/1.5))
            return f(SIMD4(0.9+w.age*6.5,1.5*w.v*fade,0.5+0.16*w.age,0))
        }
        return view
    }
}

// Live playing. The pads choose a look that stays after they are let go.
struct Grip {var lane:UUID,event:Pitch,started:Double,idle:Bool,recorded:Bool,freed:Double?=nil}
extension Editor {
    func gripPassage(_ r:Int,_ lane:UUID,_ event:Pitch) {
        guard p.tracks[r].instrument==passageID else{return}
        grips.append(Grip(lane:lane,event:event,started:now,idle:!playing,recorded:recording))
        if grips.count>24 {grips.removeFirst()}
    }
    // Play and pause hand the tunnel back over one beat.
    func freePassage() {for i in grips.indices where grips[i].freed==nil {grips[i].freed=now}}
    var passageTouches:[Touch] {
        let rate=beatRate
        return grips.map{g in
            // The playhead stops at a pause, so a choice made before it does too.
            let end=g.idle ? now:min(now,playing ? now:g.freed ?? now)
            return Touch(lane:g.lane,id:g.event.id,pitch:g.event.pitch,velocity:g.event.velocity,age:(end-g.started)*rate,
                         idle:g.idle,freed:g.freed.map{(now-$0)*rate})
        }
    }
    // Keeps the flight going while a pad morphs a paused stage, then lets it
    // coast to a stop. Returns whether the picture is still moving.
    func coastPassage(_ dt:Double)->Bool {
        if grips.isEmpty && coastSpeed==0 {return false}
        let rate=beatRate,clock=now
        func span(_ g:Grip)->Double {p.tracks.first{$0.midi?.id==g.lane}.map{passageMorphs[$0.passageMorph].1} ?? 0}
        grips.removeAll{g in
            if let f=g.freed {return (clock-f)*rate>1}
            return g.recorded && (clock-g.started)*rate>span(g)+0.5
        }
        if playing {
            coastSpeed=0
            coast+=(coast.rounded()-coast)*(1-exp(-3*dt))
            return true
        }
        let lanes=Set(grips.map(\.lane))
        let busy=grips.contains{$0.idle && $0.freed==nil && (clock-$0.started)*rate<span($0)+2} || held.contains{lanes.contains($0.lane)}
        coastSpeed+=((busy ? 1:0)-coastSpeed)*(1-exp(-4*dt))
        if !busy && coastSpeed<0.004 {coastSpeed=0}
        coast+=coastSpeed*dt*rate
        return coastSpeed>0 || grips.contains{$0.freed != nil}
    }
}

extension Project {
    static func passageDemo()->Project {
        var p=Project()
        p.name="Passage";p.tempo=112;p.bars=16;p.version=2
        for r in 0..<3 {p.tracks[r].mute=true}
        var notes=[Pitch]()
        func look(_ bar:Double,_ choices:[Int],_ v:Double=1) {
            for j in choices {notes.append(Pitch(pitch:60+j,start:bar*4,duration:1,velocity:v))}
        }
        // Shape, walls and light change one at a time, then together.
        look(0,[0,4,8]);look(1,[1],0.8);look(2,[7]);look(3,[3],0.8)
        look(4,[9]);look(5,[2],0.8);look(6,[4]);look(7,[1],0.7);look(7.5,[5],0.8)
        look(8,[10,5]);look(9,[0],0.8);look(10,[6]);look(10.5,[3],0.7)
        look(11,[2,3],0.8);look(12,[11,7]);look(13,[1],0.8);look(13.5,[6],0.7)
        look(14,[2],0.9);look(15,[5,8],0.9)
        // Repeats of the light in force only send waves.
        for bar in 0..<16 {
            let light=[8,9,10,11][bar/4]
            for b in bar%4==3 ? [1.5,2.5,3]:[1.5,3] where !(bar==15) {notes.append(Pitch(pitch:60+light,start:Double(bar*4)+b,duration:0.25,velocity:0.45))}
        }
        p.tracks.append(Track(name:"Passage",color:0,instrument:passageID,volume:1,midi:Part(notes:notes.sorted{$0.start<$1.start},sound:-1)))
        p.makeStack([.lane(0),.lane(1),.lane(2)],name:"Drum kit")
        p.place(.lane(3),in:nil,at:0)
        return p
    }
}

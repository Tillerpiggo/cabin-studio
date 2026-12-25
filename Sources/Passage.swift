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
private func only(_ i:Int)->SIMD4<Double> {var v=SIMD4<Double>.zero;v[i]=1;return v}
private struct Choice {var t:Double,to:SIMD4<Double>,lands:Bool}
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
private func gathered(_ notes:[(t:Double,choice:Int,v:Double)],_ lands:Bool)->[Choice] {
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
    private func passageTravel(_ lane:Track,_ t:Double)->Double {
        let points=lane.points("Bounce").sorted{$0.key<$1.key}
        guard let first=points.first else{return lane.drive*t}
        func speed(_ v:Double)->Double {min(1.5,lane.drive*v)}
        var x=min(t,Double(first.key)/4),y=speed(first.value),sum=x*y
        for p in points.dropFirst() where x<t {
            let at=Double(p.key)/4,next=speed(p.value)
            if at<=t {sum+=(at-x)*(y+next)/2;x=at;y=next}else{
                let v=y+(next-y)*(t-x)/(at-x)
                sum+=(t-x)*(y+v)/2;x=t
            }
        }
        return sum+max(0,t-x)*y
    }
    // The three blends at a moment: shape, walls and light.
    func passageLook(_ t:Double,_ midi:[UUID:[Pitch]],_ pads:[Int:[Pitch]])->[SIMD4<Double>]? {
        guard let first=project.tracks.indices.first(where:{project.tracks[$0].instrument==passageID && project.enabled($0) && project.tracks[$0].volume>0}) else{return nil}
        let lead=project.tracks[first],span=passageMorphs[lead.passageMorph].1,length=project.length
        var written=[[(t:Double,choice:Int,v:Double)]](repeating:[],count:3),played=written,idle=written,passing=written
        var keepPlayed=1.0,keepIdle=1.0,keepPassing=0.0
        for (r,lane) in project.tracks.enumerated() where lane.instrument==passageID && project.enabled(r) && lane.volume>0 {
            func add(_ list:inout [[(t:Double,choice:Int,v:Double)]],_ pitch:Int,_ at:Double,_ v:Double) {
                let j=lane.effect(pitch)
                if j<12 {list[j/4].append((at,j%4,v))}
            }
            let hands=touches.filter{$0.lane==lane.midi?.id}
            // A take being recorded still morphs the way it was played.
            let fresh=Set(hands.filter{!$0.idle && $0.freed==nil && $0.age<span}.map(\.id))
            for n in lane.midi?.notes ?? (r<3 ? lane.drumNotes(r):[]) where n.start<length && !fresh.contains(n.id) {add(&written,n.pitch,n.start,n.velocity)}
            for h in hands {
                let keep=h.freed.map{1-ease($0)} ?? 1
                if h.idle {keepIdle=min(keepIdle,keep);add(&idle,h.pitch,-h.age,h.velocity)}
                else{keepPlayed=min(keepPlayed,keep);add(&played,h.pitch,t-h.age,h.velocity)}
            }
            // Previews of written notes only visit. The notes take over again.
            let known=Set(hands.map(\.id)).union((lane.midi?.notes ?? []).map(\.id))
            for n in (lane.midi.flatMap{midi[$0.id]} ?? [])+(pads[r] ?? []) where !known.contains(n.id) && n.start<=t {
                keepPassing=max(keepPassing,1-ease((t-n.start-n.duration-2.5)/3))
                add(&passing,n.pitch,n.start-t,n.velocity)
            }
        }
        return (0..<3).map{kind in
            let score=gathered(written[kind],lead.passageLands),count=score.count,base=only(lead.passageBase(kind))
            func hit(_ i:Int)->Choice? {
                guard count>0 else{return nil}
                let lap=Int(floor(Double(i)/Double(count)))
                guard project.looping || lap==0 else{return nil}
                var c=score[i-lap*count];c.t+=Double(lap)*length;return c
            }
            func following(_ x:Double)->Int {
                guard count>0 else{return 0}
                let lap=project.looping ? floor(x/length):0,y=x-lap*length
                return (score.firstIndex{$0.t>y} ?? count)+Int(lap)*count
            }
            func scheduled(_ x:Double,with hand:[Choice]=[])->SIMD4<Double> {
                guard count>0 || !hand.isEmpty else{return base}
                // A landed note is a fresh start. Otherwise morphs may still be
                // interrupting each other, so a whole lap is followed.
                let from=following(min(x,hand.first?.t ?? x))-(lead.passageLands ? 2:min(2*count,2000)),to=max(from,following(x))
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
        let lanes=project.tracks.indices.filter{project.tracks[$0].instrument==passageID && project.enabled($0) && project.tracks[$0].volume>0}
        let source=project.tracks[lanes[0]],lane=source.animated(t),length=project.length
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
        let twist=lane.gap,size=clamp(0.36+0.64*lane.height*lane.value(t),0.36,1.7)
        var view=Tunnel()
        view.camera=f(SIMD4(z+wrap,0.075*twist,0.0040*sin(swing(16)),0.0028*sin(swing(8)+1)))
        view.body=f(SIMD4(0.24*twist*sin(swing(16)+0.6),size,max(0.25,lane.width),wrap))
        view.shape=f(look[0]);view.walls=f(look[1])
        view.film.z=Float(min(1,lanes.map{project.tracks[$0].animated(t).volume}.max()!))
        view.film.w=Float(swing(4).truncatingRemainder(dividingBy:tau))
        let dye=[(0.0,1.0),(-2.9,1),(-0.75,1),(2.2,1),(0.75,1),(-2.45,1),(0,0)][lane.color]
        view.rig=TunnelRig.blend(f(look[2])).dyed(Float(dye.0),Float(dye.1))

        // Every hit sends a wave of light away down the tunnel.
        var waves=[(age:Double,v:Double)]()
        func send(_ age:Double,_ v:Double) {if age>=0 && age<4.5 {waves.append((age,v))}}
        for r in lanes {
            let tr=project.tracks[r],hands=touches.filter{$0.lane==tr.midi?.id && !($0.idle && $0.freed != nil)}
            var known=Set(hands.map(\.id))
            for h in hands where tr.effect(h.pitch)<12 {send(h.age,h.velocity)}
            for n in (tr.midi.flatMap{midi[$0.id]} ?? [])+(pads[r] ?? []) where known.insert(n.id).inserted && tr.effect(n.pitch)<12 {send(t-n.start,n.velocity)}
            for n in tr.midi?.notes ?? (r<3 ? tr.drumNotes(r):[]) where n.start<length && !known.contains(n.id) && tr.effect(n.pitch)<12 {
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
        let rate=p.tempo/60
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
        let rate=p.tempo/60,clock=now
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

func checkPassage() throws {
    setvbuf(stdout,nil,_IOLBF,0)
    guard TunnelEngine.shared != nil else{throw Problem("Passage shader not ready")}
    let args=CommandLine.arguments,parts=["logic","looks","smooth","stills","speed"],chosen=parts.filter{args.contains("--"+$0)}
    func on(_ part:String)->Bool {chosen.isEmpty || chosen.contains(part)}
    func need(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Passage: "+what)}}
    let demo=Project.passageDemo().forEditing()
    try demo.validate()
    let scene=Scene(demo),lane=demo.tracks[3].midi!.id
    func pixels(_ s:Scene,_ t:Double,_ midi:[UUID:[Pitch]]=[:],size:Int=240)->[UInt8] {Array(s.render(t,size:size,midi:midi).dataProvider!.data! as Data)}
    func change(_ a:[UInt8],_ b:[UInt8])->Double {Double(zip(a,b).reduce(0){$0+abs(Int($1.0)-Int($1.1))})/Double(a.count)}
    func apart(_ a:SIMD4<Double>,_ b:SIMD4<Double>)->Double {let d=a-b;return (d*d).sum().squareRoot()}
    func with(_ notes:[(Int,Double)],_ body:(inout Project)->Void={_ in})->Scene {
        var q=demo;q.tracks[3].midi?.notes=notes.map{Pitch(pitch:60+$0.0,start:$0.1,duration:0.5,velocity:1)}
        body(&q);return Scene(q)
    }
    if on("logic") {
        try need(scene.visualOnly && scene.notes.isEmpty && scene.synthNotes([]).isEmpty,"must stay silent")
        for i in 0..<12 {try need(demo.tracks[3].effect(60+i)==i,"pad \(i) is on the wrong key")}
        let first=pixels(scene,21.3);_=pixels(scene,2)
        try need(first==pixels(scene,21.3),"a frame must not depend on the one before")

        // Landing: done on the note, underway before it, at rest until then.
        let two=[(0,0.0),(3,8.0)]
        let lands=with(two){$0.looping=false},starts=with(two){$0.looping=false;$0.tracks[3].set("start",1)}
        func shape(_ s:Scene,_ t:Double)->SIMD4<Double> {s.passageLook(t,[:],[:])![0]}
        try need(shape(lands,5.9)==only(0) && shape(lands,8)==only(3),"must land on the note")
        try need(abs(shape(lands,7)[3]-0.5)<1e-9,"must be halfway one beat before a two-beat landing")
        try need(shape(starts,8)==only(0) && abs(shape(starts,9)[3]-0.5)<1e-9 && shape(starts,10)==only(3),"must start on the note")
        try need(shape(lands,40)==only(3),"a choice must stay")
        // An interrupted morph leaves from where it was, in both modes.
        for start in [0.0,1] {
            let busy=with([(0,0.0),(1,4.0),(2,4.5),(3,5.25),(0,5.5),(2,9.0),(1,9.1)]){$0.tracks[3].set("start",start);$0.tracks[3].set("morph",4)}
            var worst=0.0,before=busy.passageLook(0,[:],[:])![0]
            for i in 1...12800 {let now=busy.passageLook(Double(i)/200,[:],[:])![0];worst=max(worst,apart(before,now));before=now;try need(abs(now.sum()-1)<1e-9 && now.min() > -1e-9,"a blend must stay a blend")}
            print(start==0 ? "Landing":"Starting","largest step in 1/200 beat",worst);try need(worst<0.13,"a morph jumped")
        }
        let chord=with([(0,0.0),(3,0.0)]);try need(apart(shape(chord,4),SIMD4(0.5,0,0,0.5))<1e-9,"two shapes together must share")

        // Pads: answer in a frame, stay when let go, and hand over to notes.
        func touch(_ j:Int,_ age:Double,idle:Bool,freed:Double?=nil)->Touch {Touch(lane:lane,id:UUID(),pitch:60+j,velocity:1,age:age,idle:idle,freed:freed)}
        var live=with([(0,0.0),(1,16.0)]);live.audition=true
        let rest=pixels(live,4),frame=demo.tempo/3600
        for j in 0..<12 {
            live.touches=[touch(j,frame,idle:true)];let d=change(rest,pixels(live,4))
            live.touches=[touch(j,50,idle:true)];let look=live.passageLook(4,[:],[:])!
            print(String(format:"%-10@ first frame %.2f",passageNames[j] as NSString,d))
            try need(d>0.05,"\(passageNames[j]) must show at once");try need(look[j/4]==only(j%4),"\(passageNames[j]) must stay")
        }
        live.audition=false;live.touches=[touch(3,3,idle:false)]
        try need(shape(live,8)==only(3) && shape(live,13)==only(3),"a live choice must hold")
        live.touches=[touch(3,11,idle:false)];try need(shape(live,16)==only(1),"the next written note must take over")
        live.touches=[touch(3,11,idle:true,freed:1)];try need(shape(live,8)==only(0),"play must hand back to the notes")

        for bars in [1,3,16] {
            for speed in [0.0,0.3,1,1.37] {
                var q=demo;q.bars=bars;q.tracks[3].drive=speed
                q.tracks[3].midi?.notes.removeAll{$0.start>=Double(bars*4)}
                if bars==16 {q.tracks[3].curves=["Bounce":[8:0.4,40:1.8,200:1]]}
                let s=Scene(q),jump=change(pixels(s,q.length-0.0005),pixels(s,0.0005))
                // A note on beat one lights the tunnel at once, so compare without waves.
                func picture(_ t:Double)->[UInt8] {
                    var v=s.passageView(t,[:],[:])!;v.pulses=[]
                    let c=bitmap(240);TunnelEngine.shared!.draw(v,c);return Array(UnsafeRawBufferPointer(start:c.data!,count:240*c.bytesPerRow))
                }
                // The seam may move the picture no more than the same step does just after it.
                let seam=change(picture(q.length-0.0005),picture(0.0005)),step=change(picture(0.0005),picture(0.0015))
                print("Loop of \(bars) bars at speed \(speed): seam",seam,"ordinary step",step,"with the hit",jump);try need(seam<step*1.5+0.15,"the loop does not meet")
            }
        }
        let serial=try JSONEncoder().encode(demo)
        try serial.write(to:URL(fileURLWithPath:"build/Passage.cabin"))
        try need(try JSONDecoder().decode(Project.self,from:serial)==demo,"must save and load")
        var kit=Project.beat();for r in 0..<3 {kit.tracks[r].instrument=passageID}
        let drums=Scene(kit.forEditing());try need(change(pixels(drums,0.2),pixels(drums,1.2))>1,"drum lanes must play it")
    }
    if on("looks") {
        // All 64 mixes: lit, not washed out, and each unlike the others.
        var small=[[UInt8]]()
        let sheet=CGContext(data:nil,width:8*240,height:8*240,bitsPerComponent:8,bytesPerRow:0,space:rgbSpace,bitmapInfo:flags)!
        for i in 0..<64 {
            let s=with([(i/16,0.0),(4+(i/4)%4,0.0),(8+i%4,0.0)]),image=s.render(5.3,size:240),px=Array(image.dataProvider!.data! as Data)
            let light=stride(from:0,to:px.count,by:4).map{(Double(px[$0])+Double(px[$0+1])+Double(px[$0+2]))/765}
            let mean=light.reduce(0,+)/Double(light.count),spread=(light.reduce(0){$0+($1-mean)*($1-mean)}/Double(light.count)).squareRoot()
            let name=[passageNames[i/16],passageNames[4+(i/4)%4],passageNames[8+i%4]].joined(separator:" ")
            try need(mean>0.05 && mean<0.8 && spread>0.05,"\(name) is too flat: mean \(mean), spread \(spread)")
            small.append(px)
            sheet.draw(image,in:CGRect(x:i%8*240,y:(7-i/8)*240,width:240,height:240))
        }
        try png(sheet.makeImage()!,"build/PassageLooks.png")
        var closest=1e9,pair=(0,0)
        for i in 0..<64 {for j in i+1..<64 {let d=change(small[i],small[j]);if d<closest {closest=d;pair=(i,j)}}}
        print("64 looks. The closest two differ by",closest,"levels:",pair);try need(closest>4,"two looks are the same")
    }
    if on("smooth") {
        var before=pixels(scene,0,size:120),last=0.0,worst=0.0,at=0.0
        let hits=demo.tracks[3].midi!.notes.map(\.start)
        for i in 1...1920 {
            let t=Double(i)/30,now=pixels(scene,t,size:120),d=change(before,now)
            if !hits.contains(where:{t-$0>=0 && t-$0<0.12}) && last>0 && d/(last+1)>worst {worst=d/(last+1);at=t}
            last=d;before=now
        }
        print("Largest sudden step away from a hit",worst,"at beat",at)
        guard worst<2.2 else{throw Problem("Passage jumps at beat \(at)")}
    }
    if on("stills") {
        for (j,t) in [0.4,3.1,7.2,11,13.6,17,19.3,23,26.4,30.6,33,38,41.4,45,49,51.4,55,59,62.5].enumerated() {try png(scene.render(t,size:1080),"build/Passage\(j).png")}
        for color in tones.indices {var q=demo;q.tracks[3].color=color;try png(Scene(q).render(11,size:480),"build/PassageTone\(color).png")}
        var mixed=Project.beat();mixed.tracks.append(Track(name:"Passage",color:4,instrument:passageID,volume:1,midi:demo.tracks[3].midi))
        try png(Scene(mixed).render(1.2,size:720),"build/PassageMixed.png")
    }
    if on("speed") {
        for n in [480,720,960,1080] {
            _=scene.render(1,size:n)
            measure("Passage \(n)",192){i in _=scene.render(Double(i)/192*64,size:n)}
        }
    }
    if args.contains("--movie") {try Movie().write(scene,nil,to:URL(fileURLWithPath:"build/Passage.mp4")){_ in}}
    print("Passage checks passed")
}

func passageUI(_ e:Editor,_ capture:(String)throws->Void)throws {
    e.saved=e.p;e.replace(.passageDemo());e.until=0
    let demo=e.p
    func need(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Passage UI: "+what)}}
    try need(e.selected==3 && e.scene.visualOnly && e.p.allPassage,"the demo must open on its track")
    e.window?.setContentSize(NSSize(width:1440,height:950))
    e.seek(17);try capture("PassageStudio")
    try need(Set(e.effectPads.keys)==Set(60...71),"twelve pads from C4")
    func look()->[SIMD4<Double>] {e.liveScene(e.scene).passageLook(e.pos,e.liveParts(),e.flashes())!}
    func pad(_ letter:String)throws {
        guard let z=e.zones.first(where:{$0.help.hasPrefix("Hold \(letter) ·")}) else{throw Problem("No pad "+letter)}
        z.action(z.rect.origin,true);e.release("helixPad")
    }
    // A tap on a stopped stage chooses for good, even after the tap is forgotten.
    try pad("V");try need(e.grips.count==1 && e.grips[0].idle,"a tap must be kept")
    e.grips[0].started-=30;e.tails=[]
    try need(look()[0]==SIMD4(0,0,0,1),"the star must stay")
    try need(e.p==demo,"playing must not edit")
    _=e.coastPassage(0.02);try need(e.coast>=0 && e.liveScene(e.scene).touches.count==1,"the stage must hear about it")
    e.freePassage();e.grips[0].freed! -= 10;_=e.coastPassage(0.02)
    try need(e.grips.isEmpty,"play must let go")
    try pad("C");e.seek(17);try need(e.grips.isEmpty && e.coast==0,"seeking must return to the notes")

    e.openPlugin(3)
    guard let view=e.plugins[demo.tracks[3].midi!.id]?.view else{throw Problem("No Passage window")}
    // The window draws its picture on a worker, so wait for it to arrive.
    view.tick()
    let patience=Date(timeIntervalSinceNow:10)
    while !(view.layer?.sublayers ?? []).contains(where:{$0.contents != nil}),Date()<patience {RunLoop.main.run(until:Date(timeIntervalSinceNow:0.02))}
    try need((view.layer?.sublayers ?? []).contains{$0.contents != nil},"the window must show the tunnel")
    view.printing=true;let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!;view.cacheDisplay(in:view.bounds,to:rep)
    view.printing=false
    try png(rep.cgImage!,"build/PassageDevice.png")
    for help in ["The outline","How the walls","Lighting and color","How long","When a written"] {
        try need(view.zones.contains{$0.help.hasPrefix(help)},"no control: "+help)
    }
    view.change{$0.set("morph",4);$0.set("start",1);$0.set("light",2)}
    try need(e.p.tracks[3].passageMorph==4 && !e.p.tracks[3].passageLands && e.p.tracks[3].passageBase(2)==2,"options must reach the track")
    try e.p.validate()
    var state=e.p.tracks[3];state.resetControls();try need(state.passageMorph==3 && state.passageLands,"reset")
    state.device=e.p.tracks[3].device;try need(state.passageMorph==4 && !state.passageLands,"presets must keep the options")
    for f in state.factory {state.device=f.state;var q=e.p;q.tracks[3]=state;try q.validate()}
    for panel in e.plugins.values {panel.close()}
    e.window?.setContentSize(NSSize(width:1024,height:704));try capture("PassageSmall")
    e.window?.setContentSize(NSSize(width:1440,height:950))
    e.restore();try need(e.p==demo,"undo")

    // Live playback writes to the screen surface. It must match export.
    let plane=CAMetalLayer(),scene=e.scene,direct=DispatchSemaphore(value:0)
    plane.device=TunnelEngine.shared!.device;plane.pixelFormat = .bgra8Unorm
    plane.framebufferOnly=false;plane.drawableSize=CGSize(width:480,height:480)
    var shown=[UInt8](repeating:0,count:480*480*4)
    DispatchQueue.global().async {
        if let d=scene.renderDirect(plane,17,480,[10,10,10],[:],[:]) {
            let gpu=TunnelEngine.shared!,b=gpu.device.makeBuffer(length:shown.count,options:.storageModeShared)!
            let cmd=gpu.queue.makeCommandBuffer()!,copy=cmd.makeBlitCommandEncoder()!
            copy.copy(from:d.texture,sourceSlice:0,sourceLevel:0,sourceOrigin:MTLOrigin(),sourceSize:MTLSize(width:480,height:480,depth:1),
                      to:b,destinationOffset:0,destinationBytesPerRow:480*4,destinationBytesPerImage:shown.count)
            copy.endEncoding();cmd.commit();cmd.waitUntilCompleted()
            memcpy(&shown,b.contents(),shown.count)
        }
        direct.signal()
    }
    direct.wait()
    let still=scene.render(17,size:480).dataProvider!.data! as Data
    try need(shown.contains{$0 != 0} && zip(shown,still).allSatisfy{abs(Int($0)-Int($1))<=1},"the live stage must match export")
    e.saved=e.p;e.replace(Project(name:"Untitled"));e.addHelix(passageID)
    e.arm();e.press(3,63,1,"a");e.release("a");e.press(3,69,0.8,"b");e.release("b")
    try need(e.grips.count==2 && e.grips.allSatisfy{$0.recorded && !$0.idle},"recorded pads are played live")
    e.stop()
    try need(e.p.tracks[3].midi!.notes.map(\.pitch)==[63,69] && e.scene.synthNotes([]).isEmpty,"recording")
    e.saved=e.p;e.replace(demo)
    print("Passage UI, lasting pads, options, recording, undo and live display passed")
}

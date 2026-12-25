import Foundation

// Mute takes an instrument off the stage while a note is held. Vanish, the
// first pad, does it between two frames. The rest fade, chop or eat the
// picture away. The Sound switch silences the instrument by the same amount.
//
// Every pad is an amount from 0, untouched, to 1, gone. The picture and the
// sound read the same amounts, so they always leave together.
let muteFX=5
let mutePads=["Vanish","Fade out","Fade in","Dip","Chop 1/4","Chop 1/8","Chop 1/16","Dissolve","Iris","Wipe","Shrink","Embers","Off"]
private func ease(_ x:Double)->Double {let u=clamp(x,0,1);return u*u*(3-2*u)}

extension Track {
    // A Mute that takes the sound along with the picture.
    var silences:Bool {fx==muteFX && setting("sound")>0}
}
extension FXUnit {
    // How far gone each pad has taken the instrument at beat t.
    func absence(_ hits:[FXHit],_ t:Double)->[Double] {
        let lane=track.animated(t),depth=clamp(lane.height*lane.value(t),0,1)
        // The Fade knob is in bars. The tail is how long coming back takes.
        let fade=max(0.02,lane.width*4),back=track.setting("release")
        var out=[Double](repeating:0,count:12)
        for h in hits where h.t<=t {
            let age=t-h.t,held=min(age,h.d)
            var a:Double
            switch h.j {
            case 0:a=1
            case 2:a=1-ease(held/fade)
            case 3:a=0.35+0.5*h.v
            case 4,5,6:
                // Silent first, so the strike itself is what cuts.
                let half=[0.5,0.25,0.125][h.j-4]
                a=Int(floor(held/half+1e-6))%2==0 ? 1:0
            default:a=ease(held/fade)
            }
            if age>=h.d-1e-9 {a*=back>0.01 ? 1-ease((age-h.d)/back):0}
            out[h.j]=max(out[h.j],a*depth)
        }
        return out
    }
    // How much of the sound is left.
    func loudness(_ hits:[FXHit],_ t:Double)->Double {
        let left=absence(hits,t).reduce(1){$0*(1-$1)}
        return 1-track.animated(t).volume*(1-left)
    }
}
extension Scene {
    private func silencers(_ r:Int)->[FXUnit] {
        project.rack(r).filter{project.enabled($0) && project.tracks[$0].silences}.map{FXUnit(project,$0)}
    }
    // The written mutes as a curve for the mixer, for playback and movies.
    func muteGates()->[Gate] {
        guard project.tracks.contains(where:{$0.silences}) else{return []}
        let still=FXInput(live:[],midi:[:],pads:[:],clock:nil,audition:false),end=project.length
        var out=[Gate]()
        for r in project.tracks.indices where !project.tracks[r].isFX && project.tracks[r].sounding && project.enabled(r) {
            let units=silencers(r)
            if units.isEmpty {continue}
            var times:Set<Double>=[0,end]
            // 1/32 beat inside anything that moves. An edge takes 4 ms at 120 BPM.
            func grid(_ a:Double,_ b:Double) {
                let lo=Int(ceil(max(0,a)*32)),hi=Int(floor(min(end,b)*32))
                if lo<=hi {for k in lo...hi {times.insert(Double(k)/32)}}
            }
            for u in units {
                let tr=u.track,tail=tr.setting("release"),bent=tr.curves != nil || !tr.envelope.isEmpty
                let always=Int(tr.setting("always"))
                if (1...12).contains(always) && ((5...7).contains(always) || bent) {grid(0,end)}
                for n in u.notes {
                    for lap in u.looping ? [0,-end]:[0] {
                        let a=n.t+lap,b=a+min(n.d,2*end)
                        for t in [a-0.008,a,b-1e-4,b+0.008] where t>0 && t<end {times.insert(t)}
                        if bent || (n.j != 0 && n.j != 3) {grid(a,b)}
                        if tail>0.01 {grid(b,b+tail)}
                    }
                }
            }
            // Walk forward with only the notes that still count, so a long song
            // costs one pass.
            var ahead=units.map{u in
                (u.looping ? [-end,0,end]:[0]).flatMap{lap in u.notes.map{n in var h=n;h.t+=lap;return h}}.sorted{$0.t>$1.t}
            }
            var live=units.map{$0.played(0,still,true)}
            let curve=times.sorted().map{t in
                var gain=1.0
                for (i,u) in units.enumerated() {
                    let tail=u.track.setting("release")
                    live[i].removeAll{$0.t+$0.d+tail<t-0.01}
                    while let h=ahead[i].last,h.t<=t {live[i].append(h);ahead[i].removeLast()}
                    gain*=u.loudness(live[i],t)
                }
                return Gate(t:t,gain:Float(gain),lane:Int32(r))
            }
            // Only corners matter.
            for (i,g) in curve.enumerated() where i==0 || i==curve.count-1 || curve[i-1].gain != g.gain || curve[i+1].gain != g.gain {out.append(g)}
        }
        return out
    }
    // Hands on the pads. While the song plays, the written part is already in
    // the mixer, so only what is held right now counts here.
    func liveGates(_ t:Double,_ input:FXInput,_ playing:Bool)->[Int:Double] {
        var out=[Int:Double]()
        for r in project.tracks.indices where !project.tracks[r].isFX && project.tracks[r].sounding && project.enabled(r) {
            let units=silencers(r)
            if units.isEmpty {continue}
            out[r]=units.reduce(1.0){$0*$1.loudness($1.played(t,input,!playing),t)}
        }
        return out
    }
}
extension Editor {
    // Sends the mixer what the player is muting, sixty times a second.
    func tickGates() {
        guard gated || scene.project.tracks.contains(where:{$0.silences}) else{return}
        let next=scene.liveGates(pos,FXInput(live:[],midi:liveParts(),pads:flashes(),clock:nil,audition: !playing),playing)
        for r in p.tracks.indices {liveGate(audio.mixer,Int32(r),Float(next[r] ?? 1))}
        gated=next.values.contains{$0<1}
    }
}

func muteChecks()throws {
    func check(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Mute: "+what)};print("ok  "+what);fflush(stdout)}
    func pixels(_ s:Scene,_ t:Double,_ n:Int=240,_ midi:[UUID:[Pitch]]=[:])->[UInt8] {Array(s.render(t,size:n,midi:midi).dataProvider!.data! as Data)}
    func far(_ a:[UInt8],_ b:[UInt8])->Double {Double(zip(a,b).reduce(0){$0+abs(Int($1.0)-Int($1.1))})/Double(a.count)}
    func note(_ k:Int,_ t:Double,_ d:Double,_ v:Double=0.3)->Pitch {Pitch(pitch:60+k,start:t,duration:d,velocity:v)}
    // Gone means gone: the stage is what it would be without the instrument.
    for host in [0,1,helixID,latticeID,rosetteID,loomID] {
        var p=(host==loomID ? Project.loomDemo():host==rosetteID ? .rosetteDemo():host==helixID ? .helixDemo():host==latticeID ? .latticeDemo():.beat(1)).forEditing()
        if host<helixID {p.tracks[0].instrument=host}
        let r=p.tracks.firstIndex{$0.instrument==host}!
        var q=p;q.version=5;let lane=q.insertEffect(muteFX,on:r);q.tracks[lane].midi?.notes=[note(0,1,1)]
        var gone=p;gone.tracks[r].mute=true
        let s=Scene(q),a=Scene(p),b=Scene(gone)
        // A muted track that was alone gives way to the empty night sky. An
        // effect must not light the stage up, so there it leaves black.
        let black=pixels(a,1).indices.map{UInt8($0%4==3 ? 255:0)}
        func without(_ t:Double)->[UInt8] {host<helixID ? pixels(b,t):black}
        let left=far(pixels(s,1.5),without(1.5)),first=far(pixels(s,1),without(1))
        try check(left<0.6 && first<0.6 && pixels(s,0.999)==pixels(a,0.999) && pixels(s,2)==pixels(a,2),
                  "\(instruments[host]) is gone from the first frame to the last, and back at once · \(left)")
    }
    var p=Project.helixDemo().forEditing();p.version=5
    let r=p.tracks.firstIndex{$0.instrument==helixID}!,lane=p.insertEffect(muteFX,on:r)
    func light(_ q:Project,_ t:Double)->Int {pixels(Scene(q),t,120).enumerated().reduce(0){$0+($1.offset%4==3 ? 0:Int($1.element))}}
    p.tracks[lane].midi?.notes=[note(1,1,4)]
    let open=[1.02,1.5,2,2.5,3.1].map{light(p,$0)}
    p.tracks[lane].mute=true
    let fade=zip(open,[1.02,1.5,2,2.5,3.1]).map{Double($0)/Double(light(p,$1))}
    p.tracks[lane].mute=false
    try check(zip(fade,fade.dropFirst()).allSatisfy{$0>$1} && fade.last==0,"Fade out falls to nothing over half a bar \(fade)")
    for k in [1,7,8,9,10,11] {p.tracks[lane].midi?.notes=[note(k,1,4)];if light(p,3.2) != 0 {throw Problem("Mute: \(mutePads[k]) leaves something behind")}}
    p.tracks[lane].midi?.notes=[note(2,1,4)];try check(light(p,1.01)<light(p,2.5) && light(p,3.1)>0,"Fade in comes back over the note")
    p.tracks[lane].midi?.notes=[note(5,1,2)];try check(light(p,1.1)==0 && light(p,1.35)>0 && light(p,1.6)==0,"Chop cuts on the strike and in time")

    // By hand, while the song is stopped. A key that is down is as long as it
    // is old, and lets go when it is lifted.
    p.tracks[lane].midi?.notes=[]
    var still=Scene(p);still.audition=true
    func press(_ age:Double,_ length:Double)->[UInt8] {pixels(still,1.5,120,[p.tracks[lane].midi!.id:[note(0,1.5-age,length)]])}
    let open2=pixels(still,1.5,120)
    try check([0.001,0.1,2].allSatisfy{press($0,$0).enumerated().allSatisfy{$0.offset%4==3 || $0.element==0}} && press(0.5,0.4)==open2,"a pad held by hand hides it until it is lifted")

    // Sound. Run the mixer by hand and measure every quarter beat.
    func hear(_ q:Project,_ beats:Double=8,_ live:((UnsafeMutableRawPointer,Double)->Void)?=nil)->(power:[Double],raw:[Float]) {
        let m=newMixer()!;defer{freeMixer(m)}
        Scene(q).configure(m);transport(m,0,true)
        let n=Int(60/q.tempo*48000/4)
        var out=[Double](),raw=[Float](),l=[Float](repeating:0,count:n),rr=l
        for i in 0..<Int(beats*4) {live?(m,Double(i)/4);audioBlock(m,&l,&rr,Int32(n));out.append(l.reduce(0){$0+Double($1*$1)});raw+=l}
        return (out,raw)
    }
    var song=Project(name:"Mute test").forEditing();song.version=5;song.tempo=120;song.bars=2
    song.tracks.append(Track(name:"Pad",color:0,instrument:2,volume:1,midi:Part(notes:[Pitch(pitch:57,start:0,duration:8,velocity:0.9)],sound:2)))
    let pad=3,cut=song.insertEffect(muteFX,on:pad)
    let clean=hear(song)
    song.tracks[cut].midi?.notes=[note(0,2,2)]
    try check(hear(song).raw==clean.raw,"without the switch the sound is untouched, sample for sample")
    song.tracks[cut].set("sound",1)
    let silent=hear(song)
    try check(silent.power[8..<16].allSatisfy{$0<1e-3*clean.power[10]} && silent.power[7]>0.8*clean.power[7] && silent.power[17]>0.8*clean.power[17],"Vanish silences the note it covers and nothing else")
    try check(silent.raw.prefix(47000)==clean.raw.prefix(47000),"the sound before it is untouched")
    song.tracks[cut].midi?.notes=[note(1,2,4)]
    let slope=hear(song).power
    try check(slope[9]>slope[12] && slope[12]>slope[15] && slope[17]<1e-3*clean.power[17],"Fade out takes the sound with it")
    song.tracks[cut].midi?.notes=[note(0,7,2)]
    try check(hear(song,12).power[33]<1e-3*clean.power[1],"a mute that rings over the loop point holds at the start")
    song.tracks[cut].midi?.notes=[]
    let hand=hear(song){m,b in liveGate(m,Int32(pad),b>=2 && b<4 ? 0:1)}
    try check(hand.power[9]<1e-3*clean.power[9] && hand.power[20]>0.5*clean.power[20],"a pad held by hand mutes the sound too")
    // Switched off in the middle of a note, the sound swells back in 2 ms.
    song.tracks[cut].midi?.notes=[note(0,0,8)]
    var freed=song;freed.tracks[cut].mute=true
    let back=hear(song){m,b in if b==2 {Scene(freed).configure(m)}}.raw,step=48000
    let bare=hear(freed).raw
    try check(abs(back[step])<0.02*max(0.001,abs(bare[step]))+1e-4 && back[(step+200)..<(step+2000)].elementsEqual(bare[(step+200)..<(step+2000)],by:{abs($0-$1)<2e-3}),"switching Mute off mid-note does not click")
    song.tracks[cut].midi?.notes=[]
    let id=song.tracks[cut].midi!.id
    let held=Scene(song).liveGates(2,FXInput(live:[],midi:[id:[note(0,1.9,0.1)]],pads:[:],clock:nil,audition:true),false)
    try check(held==[pad:0],"the editor sends what is held")
    // Drums, and a long song.
    var kit=Project.beat(1).forEditing();kit.version=5
    let kick=kit.insertEffect(muteFX,on:0);kit.tracks[kick].set("sound",1);kit.tracks[kick].midi?.notes=[note(0,0,4)]
    var other=Project.beat(1).forEditing();other.tracks[0].mute=true
    let a=hear(kit,4).power.reduce(0,+),b=hear(other,4).power.reduce(0,+)
    try check(abs(a-b)<1e-3*b,"a muted drum leaves the rest of the kit")
    var long=song;long.bars=512
    long.tracks[cut].midi?.notes=(0..<2000).map{note(5,Double($0),0.9)}
    let begin=ProcessInfo.processInfo.systemUptime,curve=Scene(long).muteGates(),points=curve.count
    print("    \(points) points for 2000 chops in \(Int((ProcessInfo.processInfo.systemUptime-begin)*1000)) ms")
    // Through the encoder and back.
    song.tracks[cut].midi?.notes=[note(0,2,2)]
    let film=URL(fileURLWithPath:"build/Muted.mp4")
    try Movie().write(Scene(song),nil,to:film,size:240,fps:30){_ in}
    let sound=try Clip(film)
    func loud(_ a:Double,_ b:Double)->Float {sound.samples[Int(a*sound.rate)*2..<Int(b*sound.rate)*2].reduce(0){max($0,abs($1))}}
    try check(loud(1.05,1.95)<0.01*loud(0.8,0.95) && loud(2.05,2.2)>0.4*loud(0.8,0.95),"an exported movie is silent there too")
    // The quick walk must agree with asking for each beat on its own.
    let idle=FXInput(live:[],midi:[:],pads:[:],clock:nil,audition:false)
    for (tail,gate) in [(0.0,0),(1.5,0),(0.5,1),(0.5,2)] {
        song.tracks[cut].set("release",tail);song.tracks[cut].set("gate",Double(gate))
        song.tracks[cut].midi?.notes=[note(0,0.5,0.5),note(1,1,3),note(5,2,1.5),note(3,3.9,0.2),note(7,6.5,2)]
        let u=FXUnit(song,cut)
        try check(Scene(song).muteGates().allSatisfy{$0.gain==Float(u.loudness(u.hits($0.t,idle),$0.t))},"the curve matches every beat with tail \(tail) and gate \(gate)")
    }
}

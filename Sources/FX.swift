import AppKit
import Metal

// Effects are instruments that play another instrument. An effect lane is a
// track with a `host`: it has its own MIDI, piano roll and automation, sits
// indented under the track it processes, and is also that track's insert slot.
// Its notes choose what happens, so nothing changes until something is played.
//
// The picture stays a pure function of the notes. An echo is the host drawn
// again as it was some beats ago, never a saved frame, so scrubbing, live
// playback and export agree.
let fxLane=99
struct FXPreset {let name:String,values:[Double],extra:[String:Double];var rig:CloneRig?=nil}
struct FXKind {
    let name:String,family:String,icon:String,color:Int
    let actions:[String],labels:[String],hints:[String],defaults:[Double],presets:[FXPreset]
}
let fxKinds:[FXKind]=[
    FXKind(name:"Echo",family:"Delay",icon:"dot.radiowaves.right",color:0,
           actions:["Float","Rise","Trail","Orbit","Rush","Ping-pong","Prism","Freeze","Stutter","Rewind","Half time","Swarm","Off"],
           labels:["Drift","Feedback","Swirl","Color","Mix"],
           hints:["How far each repeat travels","How many repeats survive","How much each repeat turns","How far each repeat shifts in hue","Level of the repeats"],
           defaults:[1,1,0,0.2,1],
           presets:[FXPreset(name:"Float back",values:[1,1,0,0.2,1],extra:[:]),
                    FXPreset(name:"Long tail",values:[0.55,1.38,0.1,0.35,1],extra:["division":2]),
                    FXPreset(name:"Spiral stair",values:[1.1,1.25,0.9,0.5,1],extra:["division":1]),
                    FXPreset(name:"Tight slap",values:[0.35,0.7,0,0,0.9],extra:["division":0])]),
    FXKind(name:"Invert",family:"Color",icon:"circle.lefthalf.filled",color:3,
           actions:["Iris","Wipe","Blinds","Shatter","Tiles","Clock","Strobe","Solar","Hue spin","Duotone","Thermal","RGB roll","Off"],
           labels:["Amount","Edge glow","Speed","Detail","Mix"],
           hints:["How far colors turn over","Light along the moving edge","How fast each flip travels","Number of blinds, tiles and shards","Blend with the clean picture"],
           defaults:[1,1,1,1,1],
           presets:[FXPreset(name:"Clean flip",values:[1,0.4,1,1,1],extra:[:]),
                    FXPreset(name:"Neon edge",values:[1,2,0.6,0.8,1],extra:["release":1]),
                    FXPreset(name:"Fine mosaic",values:[1,0.8,0.75,1.5,1],extra:[:]),
                    FXPreset(name:"Half negative",values:[0.55,0.6,1,1,0.8],extra:[:])]),
    FXKind(name:"Reverb",family:"Space",icon:"aqi.medium",color:2,
           actions:["Hall","Shimmer","Plate","Cathedral","Spring","Room","Tunnel","Fog","Halo","Drip","Reverse","Infinite","Off"],
           labels:["Size","Bloom","Motion","Color","Mix"],
           hints:["How far light spreads","How bright the tail is","How much the space moves","Tint of the tail","Level of the space"],
           defaults:[1,1,1,0.5,1],
           presets:[FXPreset(name:"Open hall",values:[1,1,1,0.5,1],extra:["release":2]),
                    FXPreset(name:"Small plate",values:[0.5,0.8,0.7,0.2,0.85],extra:["release":0.5]),
                    FXPreset(name:"Aurora",values:[1.6,1.1,1.3,1.4,1],extra:["release":4]),
                    FXPreset(name:"Washed out",values:[1.9,1.6,0.5,0.3,1],extra:["release":6])]),
    FXKind(name:"Distort",family:"Drive",icon:"waveform.path.ecg",color:1,
           actions:["Crunch","Bitcrush","Shockwave","Tear","Fold","Melt","Glass","Split","Sway","Static","Halftone","Neon edge","Off"],
           labels:["Drive","Detail","Speed","Color","Mix"],
           hints:["How hard the picture is pushed","Size of blocks, dots and waves","How fast the damage moves","Color added by the damage","Blend with the clean picture"],
           defaults:[1,1,1,0.5,1],
           presets:[FXPreset(name:"Warm drive",values:[0.6,1,0.8,0.3,0.85],extra:[:]),
                    FXPreset(name:"Blown speaker",values:[1.7,1.2,1.4,0.9,1],extra:[:]),
                    FXPreset(name:"Tape chew",values:[0.8,0.6,0.35,0.6,1],extra:["release":1]),
                    FXPreset(name:"Print shop",values:[1,0.7,0.5,0,1],extra:[:])]),
    FXKind(name:"Symmetry",family:"Mirror",icon:"snowflake",color:5,
           actions:["×2","×3","×4","×5","×6","×7","×8","×9","×10","×12","×16","×24","Off"],
           labels:["Zoom","Seam glow","Spin","Wander","Mix"],
           hints:["Size of the picture inside each sector","Light along the folds","How fast the folds turn","How far the source moves behind the mirrors","Blend with the clean picture"],
           defaults:[1,0.8,0.5,0.5,1],
           presets:[FXPreset(name:"Kaleidoscope",values:[1,0.8,0.5,0.5,1],extra:[:]),
                    FXPreset(name:"Still glass",values:[1,0,0,0,1],extra:[:]),
                    FXPreset(name:"Turning rose",values:[0.7,1.2,1.3,0.9,1],extra:["release":1]),
                    FXPreset(name:"Close up",values:[1.7,0.5,0.25,1.4,1],extra:[:])])]+vividKinds+[
    FXKind(name:"Mute",family:"Level",icon:"eye.slash",color:6,
           actions:mutePads,
           labels:["Depth","Fade","Edge","Grain","Mix"],
           hints:["How much of the instrument a mute takes away","How long a fade takes. 100% is one bar","How soft the edge of Dissolve, Iris, Wipe and Embers is","How coarse Dissolve is","Blend with the untouched picture"],
           defaults:[1,0.5,0.5,0.5,1],
           presets:[FXPreset(name:"Vanish",values:[1,0.5,0.5,0.5,1],extra:[:]),
                    FXPreset(name:"Soft return",values:[1,0.5,0.5,0.5,1],extra:["release":1]),
                    FXPreset(name:"Slow fade",values:[1,2,1,0.5,1],extra:["gate":1]),
                    FXPreset(name:"Duck",values:[0.6,0.125,0.5,0.5,1],extra:["release":0.5]),
                    FXPreset(name:"Silence too",values:[1,0.5,0.5,0.5,1],extra:["sound":1])]),
    FXKind(name:"Clones",family:"3D copies",icon:"cube.transparent",color:0,
           actions:CloneRig.standard.names,
           labels:["Spread","Size","Spin","Color","Mix"],
           hints:["How far the copies stand apart","Size of every copy","How fast everything turns","How far copies shift in hue","Blend with the single picture"],
           defaults:[1,1,1,0.25,1],
           presets:clonePresets)]+basicKinds
let echoFX=0,invertFX=1,reverbFX=2,distortFX=3,symmetryFX=4
let foldCounts=[2,3,4,5,6,7,8,9,10,12,16,24]
let foldStyles=["Copies","Mirror","Grid","Tunnel"]
let divisions:[(String,Double)]=[("1/16",0.25),("1/8",0.5),("1/8 dot",0.75),("1/4",1),("1/2",2),("1/32",0.125)]
let gateNames=["Hold","Latch","Hit"]

extension Track {
    var isFX:Bool {fx != nil}
    var kind:FXKind? {fx.map{fxKinds[$0]}}
    var instrumentName:String {kind?.name ?? instruments[instrument]}
    // The octave chooses the kind of symmetry and the note chooses its count.
    func foldStyle(_ key:Int)->Int {key<60 ? 0:key<72 ? 1:key<84 ? 2:3}
    func effectLabel(_ key:Int)->String {
        let j=effect(key)
        if instrument==masqueID && j<12 {return effectNames[j]+" · "+masqueInks[masqueInk(key)]}
        if instrument==chromaID && j<12 {return effectNames[j]+" · "+chromaPalettes[chromaPalette(key)].name}
        return fx==symmetryFX && j<12 ? foldStyles[foldStyle(key)]+" "+effectNames[j]:effectNames[j]
    }
    func setting(_ name:String)->Double {
        extra?[name] ?? ["division":1,"octave":1,"release":usualTail][name] ?? 0
    }
    var usualTail:Double {fx==reverbFX ? 2:fx==muteFX ? 0:0.5}
    mutating func set(_ name:String,_ value:Double?){
        if extra==nil {extra=[:]}
        extra?[name]=value
        if extra?.isEmpty==true {extra=nil}
    }
    var division:Double {divisions[clamp(Int(setting("division")),0,divisions.count-1)].1}
    // Where the pads sit: symmetry has a kind of fold in each octave, Masque an
    // ink and Chroma a palette.
    var octave:Int {fx==symmetryFX || instrument==masqueID || instrument==chromaID ? clamp(Int(extra?["octave"] ?? 1),0,fx==symmetryFX ? 3:instrument==chromaID ? chromaPalettes.count-1:4):1}
    var gate:Int {clamp(Int(setting("gate")),0,2)}
    static func effect(_ kind:Int,on host:UUID)->Track {
        let k=fxKinds[kind],v=k.defaults
        var t=Track(name:k.name,color:k.color,instrument:fxLane,volume:v[4],height:v[0],width:v[1],drive:v[2],gap:v[3],midi:Part(sound:-1))
        t.fx=kind;t.host=host
        return t
    }
}
extension Project {
    func hostIndex(_ r:Int)->Int? {
        guard let id=tracks[r].host else{return nil}
        return place(of:id)
    }
    // The inserts of a track, first to last in signal order.
    func rack(_ r:Int)->[Int] {
        guard let id=tracks[r].midi?.id else{return []}
        var out=[Int]()
        for i in tracks.indices where tracks[i].host==id {out.append(i)}
        return out.count<2 ? out:out.sorted{order(.lane($0))<order(.lane($1))}
    }
    mutating func insertEffect(_ kind:Int,on r:Int,at slot:Int=Int.max)->Int {
        guard let id=tracks[r].midi?.id else{return r}
        tracks.append(.effect(kind,on:id))
        arrangeRack(r,moving:tracks.count-1,to:slot)
        return tracks.count-1
    }
    mutating func arrangeRack(_ r:Int,moving lane:Int,to slot:Int){
        var order=rack(r).filter{$0 != lane}
        order.insert(lane,at:clamp(slot,0,order.count))
        for (j,i) in order.enumerated() {tracks[i].laneOrder=Double(j)}
    }
    // Removing an instrument takes its inserts along.
    mutating func removeTrack(_ r:Int){
        let doomed=Set(rack(r)+[r])
        tracks=tracks.enumerated().filter{!doomed.contains($0.offset)}.map(\.element)
        prune()
    }
    var usesFX:Bool {tracks.contains{$0.isFX}}
}

struct FXHit {var j:Int,key:Int,t:Double,d:Double,v:Double}
struct FXAct {var level=0.0,open=0.0,shut=0.0,age=99.0}
// What a player is doing right now, seen from any earlier beat.
struct FXInput {
    var live:[Double],midi:[UUID:[Pitch]],pads:[Int:[Pitch]],clock:Double?,audition:Bool
    func past(_ d:Double,_ t:Double)->FXInput {
        guard d>0 else{return self}
        var out=self
        out.live=live.map{$0<d ? 10:$0-d}
        out.midi=midi.mapValues{$0.filter{$0.start<=t-d}}
        out.pads=pads.mapValues{$0.filter{$0.start<=t-d}}
        out.clock=clock.map{$0-d}
        return out
    }
}
struct FXTap {var back=0.0,gain=0.0,scale=1.0,angle=0.0,x=0.0,y=0.0,hue=0.0}
private func ease(_ x:Double)->Double {let u=clamp(x,0,1);return u*u*(3-2*u)}

// One effect lane with its notes in order.
final class FXUnit {
    let dials:Automation,row:Int,kind:Int,notes:[FXHit],length:Double,looping:Bool
    private let bars:Bars
    var track:Track {dials.track}
    // Edits elsewhere leave an insert as it is, and with it the pictures of
    // the past that were drawn through it.
    private static let known=Lasting<UUID,FXUnit>()
    static func of(_ p:Project,_ r:Int)->FXUnit {
        guard let id=p.tracks[r].midi?.id else{return FXUnit(p,r)}
        return known.keep(id){old in
            old.flatMap{$0.row==r && $0.length==p.length && $0.looping==p.looping && $0.track==p.tracks[r] ? $0:nil} ?? FXUnit(p,r)
        }
    }
    init(_ p:Project,_ r:Int){
        let lane=p.tracks[r]
        dials=Automation(lane);row=r;kind=lane.fx ?? chromaCoat;length=p.length;looping=p.looping
        var list=(lane.midi?.notes ?? (r<3 ? lane.drumNotes(r):[])).filter{$0.start<p.length}.sorted{$0.start<$1.start}.compactMap{n in
            let j=lane.effect(n.pitch)
            return j<12 ? FXHit(j:j,key:n.pitch,t:n.start,d:n.duration,v:n.velocity):nil
        }
        // A latched action holds until the next note, a hit ignores length.
        if lane.gate>0 {
            for i in list.indices {
                let next=list[(i+1)...].first{$0.t>list[i].t+1e-6}?.t ?? (p.looping ? p.length+(list.first?.t ?? 0):1e6)
                list[i].d=lane.gate==1 ? next-list[i].t:0.25
            }
        }
        notes=list;bars=Bars(list.map{($0.t,$0.t+$0.d+16)})
    }
    // Everything that can still be heard at beat t, plus what is about to come.
    func hits(_ t:Double,_ input:FXInput,ahead:Double=0)->[FXHit] {
        var out=[FXHit]()
        let always=Int(track.setting("always"))
        if (1...12).contains(always) {out.append(FXHit(j:always-1,key:59+always,t:-1e5,d:1e9,v:1))}
        let hands=played(t,input,false)
        if !(input.audition && !((track.midi.flatMap{input.midi[$0.id]} ?? [])+(input.pads[row] ?? [])).isEmpty) {
            for lap in looping ? [-1.0,0,1]:[0] {
                let x=t-lap*length
                for i in bars.near(x-1e-6,x+ahead+1e-6) {
                    var h=notes[i];h.t+=lap*length
                    if h.t<=t+ahead && h.t+h.d+16>=t {out.append(h)}
                }
            }
        }
        return out+hands
    }
    // Only what hands are playing, with the drone if it is asked for.
    func played(_ t:Double,_ input:FXInput,_ drone:Bool)->[FXHit] {
        var out=[FXHit]()
        let always=Int(track.setting("always"))
        if drone && (1...12).contains(always) {out.append(FXHit(j:always-1,key:59+always,t:-1e5,d:1e9,v:1))}
        // A key still down is as long as it is old. Mute lets go at once, so
        // there it needs to be a little longer to count as held.
        let grace=kind==muteFX ? 0.02:0
        for n in (track.midi.flatMap{input.midi[$0.id]} ?? [])+(input.pads[row] ?? []) {
            let j=track.effect(n.pitch)
            if j<12 {out.append(FXHit(j:j,key:n.pitch,t:min(t,n.start),d:track.gate==1 ? 1e6:track.gate==2 ? 0.25:n.duration+grace,v:n.velocity))}
        }
        return out
    }
    func level(_ hits:[FXHit],_ j:Int,_ t:Double,_ attack:Double,_ release:Double)->Double {
        var best=0.0
        for h in hits where h.j==j && h.t<=t {
            let age=t-h.t
            best=max(best,h.v*ease(age/attack+0.12)*(1-ease((age-max(h.d,attack))/max(0.01,release))))
        }
        return best
    }
    func act(_ hits:[FXHit],_ j:Int,_ t:Double,_ speed:Double,_ release:Double)->FXAct {
        var a=FXAct()
        a.level=level(hits,j,t,0.10/speed,release)
        guard let h=hits.last(where:{$0.j==j && $0.t<=t}) else{return a}
        let age=t-h.t,travel=0.55/speed
        a.age=age
        a.open=ease(age/travel+0.05)
        a.shut=ease((age-max(h.d,travel*0.5))/max(0.05,travel*0.8+release-0.5))
        return a
    }
    // Which beat of the host is on screen. Freeze and Stutter hold it, and show
    // the same few moments again and again.
    func remap(_ hits:[FXHit],_ t:Double)->(beat:Double,again:Bool) {
        guard kind==echoFX,let h=hits.last(where:{(7...10).contains($0.j) && $0.t<=t && t<$0.t+$0.d}) else{return (t,false)}
        let age=t-h.t
        switch h.j {
        case 7:return (h.t,true)
        case 8:return (h.t+age.truncatingRemainder(dividingBy:track.division/2),true)
        case 9:return (max(0,h.t-age),false)
        default:return (h.t+age/2,false)
        }
    }
    func taps(_ hits:[FXHit],_ t:Double,_ limit:Int)->[FXTap] {
        if kind==reverbFX {return tail(hits,t,limit)}
        guard kind==echoFX else{return []}
        let lane=dials.at(t),drift=lane.height*dials.value(t),turn=lane.drive*0.42,hue=lane.gap*0.11
        let keep=clamp(0.74*lane.width,0,0.94)
        var out=[FXTap]()
        for j in [0,1,2,3,4,5,6,11] where hits.contains(where:{$0.j==j}) {
            let close=j==2 ? 0.2:j==6 ? 0.22:1.0,count=j==2 ? 9:7,step=lane.division*close
            let now=level(hits,j,t,0.1,0.12)
            let since=t-(hits.last{$0.j==j && $0.t<=t}?.t ?? -99)
            for k in 1...count {
                let q=Double(k),back=q*step
                // A send: what was on screen while the note was down keeps
                // coming back after it is released. While it is held, the
                // repeats behind it fan out at once.
                let sent=level(hits,j,t-back,0.05,0.05)
                let gain=max(sent,now*ease((since-0.035*q)/0.16))*pow(j==2 ? min(0.9,keep+0.16):keep,q-0.4)
                if gain<0.012 {continue}
                var tap=FXTap(back:back,gain:gain)
                let settle=1-0.5*exp(-max(0,since-0.035*q)*5)
                switch j {
                case 0:tap.scale=exp(-0.19*drift*q*settle);tap.y = -0.035*drift*q
                case 1:tap.y = -0.15*drift*q*settle;tap.scale=exp(-0.06*q);tap.x=0.02*q*sin(t*1.3+q)
                case 2:tap.scale=exp(-0.018*drift*q);tap.angle=0.012*drift*q
                case 3:
                    let a=q*0.9+t*0.35;tap.x=0.17*drift*q.squareRoot()*cos(a);tap.y=0.17*drift*q.squareRoot()*sin(a)
                    tap.scale=exp(-0.12*q);tap.angle=0.2*q
                case 4:tap.scale=exp(0.21*drift*q*settle)
                case 5:tap.x=(k%2==0 ? 1.0:-1)*0.15*drift*(q+1)/1.6*settle;tap.scale=exp(-0.10*q)
                case 6:tap.scale=exp(0.028*drift*q);tap.hue=0.13*q
                default:
                    let a=q*2.39996+t*0.25,r=0.24*drift*(1+0.32*q).squareRoot()
                    tap.x=r*cos(a)*1.5;tap.y=r*sin(a)*1.5;tap.scale=0.42*exp(-0.035*q);tap.gain=min(1,gain*1.5)
                }
                tap.angle+=turn*q;tap.hue+=hue*q
                out.append(tap)
            }
        }
        return Array(out.sorted{$0.gain>$1.gain}.prefix(limit)).sorted{$0.back<$1.back}
    }
    // Reverb hears the last two beats, softer and later. Reverse hears the
    // picture its note is about to land on.
    func tail(_ hits:[FXHit],_ t:Double,_ limit:Int)->[FXTap] {
        let size=track.height,release=max(0.2,track.setting("release"))
        var out=[FXTap]()
        for h in hits where h.j==10 && h.t>t && h.t<=t+1.5 {
            out.append(FXTap(back:t-h.t-0.04,gain:1));break
        }
        for (back,gain) in [(0.0,0.9),(0.2,0.75),(0.5,0.6),(1.0,0.45),(1.8,0.32)] {
            let d=back*(0.5+0.5*size)
            let now=(0..<12).map{$0==10 ? 0:max(level(hits,$0,t-d,0.05,0.2),level(hits,$0,t,0.1,release))}.max() ?? 0
            if now>0.01 {out.append(FXTap(back:d,gain:now*gain))}
        }
        return Array(out.prefix(limit))
    }
    // The current fold and the one it is replacing.
    func folds(_ hits:[FXHit],_ t:Double)->(SIMD4<Float>,SIMD4<Float>,Double) {
        let started=hits.filter{$0.t<=t}.sorted{$0.t<$1.t}
        let release=max(0.08,track.setting("release"))
        func state(_ h:FXHit)->SIMD4<Float> {
            let age=t-h.t
            let shut=ease((age-max(h.d,0.12))/release)
            return SIMD4(Float(foldCounts[h.j]),Float(track.foldStyle(h.key)),Float(ease(age/0.42+0.04)),Float(shut))
        }
        guard let last=started.last else{return (.zero,.zero,0)}
        let before=started.dropLast().last{$0.key != last.key}
        return (state(last),before.map(state) ?? .zero,last.v*exp(-5*(t-last.t)))
    }
    // The numbers one frame of the shader needs, or nil when nothing sounds.
    func uniforms(_ t:Double,_ input:FXInput,_ size:Int,_ taps:Int)->[SIMD4<Float>]? {
        if kind==placeFX {return placed(t,input,size)}
        let lane=dials.at(t),release=max(0.04,track.setting("release"))
        let speed=clamp(lane.drive,0.15,1.5)
        let near=hits(t,input,ahead:kind==reverbFX ? 1.5:0)
        guard !near.isEmpty else{return nil}
        let clock=input.clock ?? t
        let c=tones[lane.color]
        var out=[SIMD4<Float>](repeating:.zero,count:18)
        out[0]=SIMD4(Float(size),Float(clock),Float(lane.volume),Float(taps))
        out[1]=SIMD4(Float(lane.height*dials.value(t)),Float(lane.width),Float(lane.drive),Float(lane.gap))
        out[2]=SIMD4(Float(c>>16)/255,Float((c>>8)&255)/255,Float(c&255)/255,0)
        var busy=taps>0 && kind==echoFX
        if kind==symmetryFX {
            let f=folds(near,t)
            out[16]=f.0;out[17]=f.1;out[3].x=Float(f.2)
            busy=(f.0.x>0 && f.0.w<1) || (f.1.x>0 && f.1.w<1)
        }else if kind==muteFX {
            for (j,a) in absence(near,t).enumerated() where a>0 {out[4+j].x=Float(a);busy=true}
        }else if kind==clonesFX {
            busy=near.contains{unfold($0,t)>0}
        }else if kind != echoFX {
            for j in 0..<12 {
                var a=act(near,j,t,kind==invertFX ? speed:1,release)
                if kind==reverbFX && j==10 {
                    // Reverse swells into the note instead of out of it.
                    a.level=0
                    for h in near where h.j==10 {
                        let lead=h.t-t
                        a.level=max(a.level,h.v*(lead>0 ? pow(clamp(1-lead/1.5,0,1),2):1-ease((-lead)/0.22)))
                    }
                }
                if kind==reverbFX && j==11 {a.level=level(near,j,t,0.3,max(8,release))}
                out[4+j]=SIMD4(Float(a.level),Float(a.open),Float(a.shut),Float(min(a.age,64)))
                if a.level>0.002 || (kind==invertFX && a.open>0 && a.shut<1) {busy=true}
            }
        }
        return busy ? out:nil
    }
}

// One instrument alone, and the inserts it runs through.
struct FXLayer {
    var host:Int,scene:Scene,units:[FXUnit],blend:Blend
    // What it shows as an instrument, after its first insert, and so on.
    var reels:[Reel]
    // The first host whose instrument shows exactly the same, often its own.
    var twin:Int
}
extension Track {
    // All that decides its picture, apart from its notes and its place.
    var look:Track {
        var t=self
        t.name="";t.mute=false;t.solo=false;t.pan=nil;t.parent=nil;t.laneOrder=nil;t.host=nil;t.hits=[:];t.midi=nil
        // Two Text tracks can have the same notes and say something else.
        if instrument==textID {t.midi=Part(id:UUID(uuid:UUID_NULL),regions:midi?.regions)}
        return t
    }
}
// How an instrument goes over what is already there.
struct Blend {
    // Ink on a sheet, which lies under everything. Things that hide what is
    // behind them, however dark they are. All others are light.
    var paper=false,solid=false
    // How much of the light behind it its own light takes away: all of it as on
    // film, or nothing in a plain sum. Water shows the brighter of the two.
    var share:Float=1,most=false
    static func of(_ instrument:Int)->Blend {
        switch instrument {
        case 0:return Blend(solid:true,share:0)
        case 1...5:return Blend(share:0)
        case 7,8:return Blend(most:true)
        case rosetteID,loomID:return Blend(paper:true)
        case solidsID,popID,textID:return Blend(solid:true,share:0)
        default:return Staging.of(instrument)==nil ? Blend():Blend(solid:true,share:0.6)
        }
    }
}
extension Project {
    // The same project with only some instruments left in it. The rest keep
    // their places, because pads and live notes refer to lanes by index.
    func alone(_ keep:Set<Int>)->Project {
        var p=self
        p.glow=0;p.spin=0
        for i in p.tracks.indices {
            let on=keep.contains(i)
            p.tracks[i].mute = !on;p.tracks[i].solo=false
            if !on {p.tracks[i].instrument=0;p.tracks[i].fx=nil;p.tracks[i].host=nil}
        }
        p.stacks=p.stacks?.map{var g=$0;g.mute=false;g.solo=false;return g}
        return p
    }
}
extension Scene {
    // The lanes of effects by the row they work on, first to last in signal order.
    var inserts:[Int:[FXUnit]] {
        cast.once("inserts") {
            let p=project,on=cast.heard
            guard p.usesFX || p.tracks.contains(where:{$0.paints != nil}) else{return [:]}
            var rows=[UUID:[Int]]()
            for r in p.tracks.indices where on[r] {if let id=p.tracks[r].host {rows[id,default:[]].append(r)}}
            var out=[Int:[FXUnit]]()
            for r in p.tracks.indices where on[r] && !p.tracks[r].isFX {
                guard let id=p.tracks[r].midi?.id,let list=rows.removeValue(forKey:id) else{continue}
                out[r]=list.sorted{p.order(.lane($0))<p.order(.lane($1))}.map{FXUnit.of(p,$0)}
            }
            // Chroma colors the tracks chosen for it when their own effects are done.
            if p.tracks.contains(where:{$0.paints != nil}) {
                for r in p.listed() where on[r] && p.tracks[r].instrument==chromaID {
                    for host in painted(by:r) {out[host,default:[]].append(FXUnit.of(p,r))}
                }
            }
            return out
        }
    }
    // Every track with inserts, ready to be drawn on its own.
    var backstage:[FXLayer] {
        cast.once("backstage") {
            guard cast.only==nil else{return []}
            // Copies of a track differ in their effects, not in what they play.
            var looks=[[Int]:[(host:Int,look:Track,notes:Notes)]](),made=[FXLayer]()
            for r in inserts.keys.sorted() where !overlays.contains(project.tracks[r].instrument) {
                var scene=self
                scene.cast=Cast(project,only:[r]);scene.bare=true;scene.nightly=false
                let kind=project.tracks[r].instrument,units=inserts[r]!,player=(kind==exhibitID ? cast.playing(kind):scene.cast.players) as [AnyObject]
                var twin=r
                // The bursts and the lake look at the row as well, and a model has a
                // place beside the others.
                if r>=3,!(6...8).contains(kind),kind != exhibitID,let own=scene.cast.players.first {
                    let key=[kind,own.notes.all.count],look=own.track.look
                    if let first=looks[key]?.first(where:{$0.look==look && $0.notes.matches(own.notes)}) {twin=first.host}
                    else{looks[key,default:[]].append((r,look,own.notes))}
                }
                made.append(FXLayer(host:r,scene:scene,units:units,blend:.of(kind),
                                    reels:(0...units.count).map{Reel.of(player+units.prefix($0).map{$0 as AnyObject},project,spectrum)},twin:twin))
            }
            return made
        }
    }
    // Draws the stage with the tracks whose inserts sound right now, each in its
    // place among the others. Returns false when there are none, and then the
    // ordinary picture is already right.
    func stackLayers(_ take:Take,_ t:Double,_ input:FXInput,_ out:MTLTexture)->Bool {
        let busy=backstage.filter{$0.units.contains{$0.sounding(t,input)}}
        guard !busy.isEmpty,let engine=FXEngine.shared else{return false}
        var rest=self
        rest.cast=cast.without(Set(busy.map(\.host)));rest.company=cast
        rest.ensemble(take,t,input,out,FXFrame(engine,self,busy,take,t,input))
        return true
    }
}
extension FXUnit {
    func sounding(_ t:Double,_ input:FXInput)->Bool {
        if kind==placeFX {return placed(t,input,0) != nil}
        if kind==chromaCoat {return coat(t,input) != nil}
        let near=hits(t,input,ahead:kind==reverbFX ? 1.5:0)
        if near.isEmpty {return false}
        return kind==echoFX && (remap(near,t).beat != t || !taps(near,t,1).isEmpty) || kind != echoFX && uniforms(t,input,0,0) != nil
    }
}

final class FXEngine {
    static let shared:FXEngine? = {
        do{return try FXEngine()}catch{print("Effect shader error",error);return nil}
    }()
    private(set) var pipelines=[String:Gpu.Kernel]()
    let cards:MTLRenderPipelineState
    init() throws {
        guard let shared=Gpu.shared,let url=Bundle.main.url(forResource:"FX",withExtension:"metal"),
              let more=Bundle.main.url(forResource:"Vivid",withExtension:"metal") else{throw Problem("Missing effect shaders")}
        let gpu=shared.device
        // Both files share the helpers above the first kernel. They compile side by side.
        let first=try String(contentsOf:url,encoding:.utf8),second=try String(contentsOf:more,encoding:.utf8)
        let sources=[first,first.components(separatedBy:"kernel void shrinkLayer")[0]+second]
        var libraries=[Result<MTLLibrary,Error>?](repeating:nil,count:2)
        let door=NSLock()
        DispatchQueue.concurrentPerform(iterations:2){i in
            let result=Result{try gpu.makeLibrary(source:sources[i],options:nil)}
            door.withLock{libraries[i]=result}
        }
        let lib=try libraries[0]!.get(),vivid=try libraries[1]!.get()
        let names=["lay","gather","shrinkLayer","cloneSource","cloneFinish","place","recolor"]+fxShaders
        var built=[Result<Gpu.Kernel,Error>?](repeating:nil,count:names.count)
        let gate=NSLock()
        DispatchQueue.concurrentPerform(iterations:names.count){i in
            let result=Result{try shared.kernel((lib.makeFunction(name:names[i]) ?? vivid.makeFunction(name:names[i]))!)}
            gate.withLock{built[i]=result}
        }
        for (name,result) in zip(names,built) {pipelines[name]=try result!.get()}
        let d=MTLRenderPipelineDescriptor(),color=d.colorAttachments[0]!
        d.vertexFunction=lib.makeFunction(name:"cloneCard");d.fragmentFunction=lib.makeFunction(name:"clonePicture")
        color.pixelFormat = .rgba16Float;color.isBlendingEnabled=true
        // A copy covers what is behind it by its alpha. At alpha 0 it only adds.
        color.sourceRGBBlendFactor = .one;color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.sourceAlphaBlendFactor = .one;color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        cards=try gpu.makeRenderPipelineState(descriptor:d)
    }
}
let fxShaders=["echo","invert","reverb","distort","symmetry","light","motion","tunnel","surface","mute"]

// Everything one picture needs. Inserts run in order, and an echo asks the
// chain before it for older pictures, so any order of effects is exact.
final class FXFrame {
    let engine:FXEngine,scene:Scene,layers:[FXLayer],take:Take
    // The host at each moment and size it was asked for, until its layer is
    // done and those of all its twins.
    private struct Moment:Hashable {var look:Int,size:Int,time:Int,ground:Ground}
    private var drawn=[Moment:MTLTexture]()
    private let t:Double,input:FXInput
    // Those not yet in the picture, and what lies under this one: nothing, the
    // night sky, other instruments, or also models that share its floor.
    enum Ground:Int {case none,night,others,floor}
    private var waiting:Set<Int>,ground=Ground.none
    init(_ engine:FXEngine,_ scene:Scene,_ layers:[FXLayer],_ take:Take,_ t:Double,_ input:FXInput) {
        self.engine=engine;self.scene=scene;self.layers=layers;self.take=take;self.t=t;self.input=input;waiting=Set(layers.indices)
    }
    private func run(_ name:String,_ out:MTLTexture,_ textures:[MTLTexture],_ values:[SIMD4<Float>]=[],_ taps:[SIMD4<Float>]=[]) {
        // Every slot of an array of pictures needs something bound.
        let slots=name=="echo" ? 12:name=="motion" ? 7:textures.count
        let all=[out]+textures+Array(repeating:textures[0],count:max(0,slots-textures.count))
        take.enter("fx \(name) \(out.width)"){take.compute(engine.pipelines[name]!,all,values){$0.rows(taps,1)}}
    }
    // Whether a layer is a page, or turns into one: Invert makes light on black
    // white. Among others a solid only turns itself, not the space around it.
    func page(_ i:Int,_ ground:Ground)->Bool {
        let l=layers[i]
        return l.blend.paper || !(l.blend.solid && ground.rawValue>1) && l.units.contains{$0.kind==invertFX && $0.sounding(t,input)}
    }
    // Lays a track, through its inserts, over the picture so far.
    func lay(_ i:Int,_ under:MTLTexture?,_ ground:Ground,paged:Bool,_ out:MTLTexture,last:Bool) {
        let layer=layers[i]
        // Only solid things and the sky of a flock change with what is under them.
        self.ground=layer.blend.solid || scene.project.tracks[layer.host].instrument==murmurID ? ground:.none
        var blend=layer.blend
        blend.most=blend.most || ground == .floor
        _=take.scope{put(signal(layer,layer.units.count-1,t,input,out.width,0),blend,under,paged,out,last);return out}
        waiting.remove(i)
        for (k,t) in drawn where !waiting.contains(where:{layers[$0].twin==k.look}) {take.letGo([t]);drawn[k]=nil}
    }
    // The same for an instrument without inserts, where light would not show.
    func lay(_ kind:Int,_ under:MTLTexture?,_ out:MTLTexture,last:Bool,_ draw:(MTLTexture)->Void) {
        let blend=Blend.of(kind),top=blend.solid ? take.light(out.width):take.picture(out.width)
        draw(top)
        put(blend.solid ? top:take.sheet(top,paper:blend.paper),blend,under,true,out,last)
        take.done(top)
    }
    private func put(_ top:MTLTexture,_ blend:Blend,_ under:MTLTexture?,_ paged:Bool,_ out:MTLTexture,_ last:Bool) {
        run("lay",out,[under ?? take.blank,top],[SIMD4(blend.share,blend.most ? 1:0,paged ? 1:0,last ? 1:0)])
    }
    // The instrument itself at any beat.
    private func instrument(_ layer:FXLayer,_ time:Double,_ input:FXInput,_ n:Int)->MTLTexture {
        let key=Moment(look:rests([layer.host],input) ? layer.twin:-1-layer.host,size:n,time:Int((time*100000).rounded()),ground:ground == .others ? .night:ground)
        if let t=drawn[key] {return t}
        var s=layer.scene,t=time,input=input
        if t<0 && s.project.looping {
            // Before the first beat of a loop is the end of the last lap.
            let l=s.project.length,shift=ceil(-t/l)*l
            t+=shift
            input.midi=input.midi.mapValues{$0.map{var a=$0;a.start+=shift;return a}}
            input.pads=input.pads.mapValues{$0.map{var a=$0;a.start+=shift;return a}}
        }
        s.company=scene.cast;s.helixClock=input.clock;s.audition=scene.audition;s.placed=scene.placed;s.touches=scene.touches;s.coast=scene.coast
        // A solid says itself what it hides. Alone it fills the whole picture.
        let solid=layer.blend.solid && ground != .none,picture=solid ? take.light(n):take.picture(n)
        s.ensemble(take,t,input,picture,ground:ground)
        let out=solid ? picture:take.sheet(picture,paper:layer.blend.paper)
        take.keep(out)
        drawn[key]=out
        return out
    }
    // The output of insert k some beats ago. Such moments lie on a grid of a
    // sixtieth of a second, so that the next frames find most of them done.
    // Halves are common there, and all of them have to round the same way.
    private func past(_ layer:FXLayer,_ k:Int,_ t:Double,_ back:Double,_ input:FXInput,_ n:Int,_ depth:Int)->MTLTexture {
        let grid=scene.project.tempo/3600,time=((t-back)/grid+0.5001).rounded(.down)*grid,then=input.past(back,t)
        guard written(layer,k,then) else{return signal(layer,k,time,then,n,depth)}
        // How deep it is asked for only matters to inserts that look back.
        let deep=k>=0 && layer.units[...k].contains{$0.kind==echoFX || $0.kind==reverbFX}
        return take.recall(Reel.Key(reel:layer.reels[k+1].id,size:n,depth:deep ? min(depth,2):0,time:time,ground:ground.rawValue)){signal(layer,k,time,then,n,depth)}
    }
    // Whether the notes alone decide what a layer shows. Hands on its keys, or
    // on anything that turns while the song stands still, make it a one-off.
    private func written(_ layer:FXLayer,_ k:Int,_ input:FXInput)->Bool {
        let tracks=scene.project.tracks,row=layer.host
        guard input.clock==nil,scene.coast==0 || tracks[row].instrument != passageID,
              row>=3 || !input.live.indices.contains(row) || input.live[row]>=10 else{return false}
        let near=tracks[row].instrument==exhibitID ? scene.cast.playing(exhibitID).map(\.row):[row]
        return rests(near+layer.units.prefix(k+1).map(\.row),input)
    }
    // Nobody has a hand on these lanes.
    private func rests(_ rows:[Int],_ input:FXInput)->Bool {
        let tracks=scene.project.tracks
        return rows.allSatisfy {r in
            guard input.pads[r]?.isEmpty != false else{return false}
            guard let id=tracks[r].midi?.id else{return true}
            return input.midi[id]?.isEmpty != false && !scene.touches.contains{$0.lane==id}
        }
    }
    // The output of insert k. -1 is the instrument.
    private func signal(_ layer:FXLayer,_ k:Int,_ t:Double,_ input:FXInput,_ n:Int,_ depth:Int)->MTLTexture {
        if k<0 {return instrument(layer,t,input,n)}
        return take.scope{insert(layer,k,t,input,n,depth)}
    }
    private func insert(_ layer:FXLayer,_ k:Int,_ t:Double,_ input:FXInput,_ n:Int,_ depth:Int)->MTLTexture {
        let unit=layer.units[k]
        if unit.kind==chromaCoat {
            let dry=signal(layer,k-1,t,input,n,depth),part=scene.painted(by:unit.row).firstIndex(of:layer.host) ?? 0
            return Chroma.engine?.layer(take,unit.coat(t,input,part:part),dry){self.past(layer,k-1,t,$0,input,$1,depth+1)} ?? dry
        }
        let hits=unit.hits(t,input,ahead:unit.kind==reverbFX ? 1.5:0)
        let (held,again)=unit.remap(hits,t)
        let taps=unit.taps(hits,t,[unit.kind==reverbFX ? 5:9,3,1][min(depth,2)])
        let dry=again ? self.past(layer,k-1,t,t-held,input,n,depth):signal(layer,k-1,held,input.past(t-held,t),n,depth)
        guard var u=unit.uniforms(t,input,n,taps.count) else{return dry}
        if unit.kind != placeFX {u[2].w=layer.blend.solid && ground.rawValue>1 ? 1:0}
        func small(_ share:Int)->Int {max(64,n/share/4*4)}
        func past(_ back:Double,_ size:Int)->MTLTexture {self.past(layer,k-1,t,back,input,size,depth+1)}
        let out=take.light(n)
        if unit.kind==echoFX {
            let list=taps.flatMap{[SIMD4(Float($0.scale),Float($0.angle),Float($0.x),Float($0.y)),SIMD4(Float($0.gain),Float($0.hue),0,0)]}
            let old=taps.map{past($0.back,small($0.scale>0.7 && $0.gain>0.4 ? 2:$0.scale<0.5 ? 4:3))}
            run("echo",out,[dry,dry]+old,u,list)
            return out
        }
        if unit.kind==reverbFX {
            let size=small(4)
            var tail=take.light(size),started=false
            for tap in taps.sorted(by:{$0.back>$1.back}) {
                let next=past(tap.back,size),sum=take.light(size),blurred=take.light(size)
                run("gather",sum,[tail,next],[SIMD4(Float(tap.gain*0.62),started ? 1:0,0,0)])
                take.blur(3,sum,blurred,held:true)
                take.done(tail,sum,next)
                tail=blurred;started=true
            }
            if !started {run("gather",tail,[dry,dry],[SIMD4(0,0,0,0)])}
            let wide=take.light(size)
            take.blur(11,tail,wide,held:true)
            run("reverb",out,[dry,tail,wide],u)
            return out
        }
        if unit.kind==motionFX {
            let stage=unit.clones(t,input)
            guard !stage.copies.isEmpty else{return dry}
            // Copies are small, so each earlier moment is drawn at half size.
            let moments=stage.back.dropFirst().map{past($0,small(2))}
            var v=u
            v[0].w=Float(stage.copies.count);v[3].x=Float(stage.formed)
            run("motion",out,[dry,dry]+moments,v,stage.copies.flatMap{[$0.x,$0.y,$0.w,$0.look]})
            return out
        }
        if unit.kind==lightFX || unit.kind==tunnelFX || unit.kind==textureFX {
            // The layer twice more, softer each time: its slopes and its glow.
            let half=take.light(small(2)),near=take.light(small(2)),quarter=take.light(small(4)),wide=take.light(small(4))
            run("shrinkLayer",half,[dry]);take.blur(3,half,near,held:true)
            run("shrinkLayer",quarter,[near]);take.blur(11,quarter,wide,held:true)
            run(fxShaders[unit.kind],out,[dry,near,wide],u)
            return out
        }
        if unit.kind==clonesFX {
            var build=unit.build(hits,t,input.clock ?? t)
            build.view.z=layer.blend.paper ? 1:layer.blend.solid && ground != .none ? -1:0
            let source=take.light(n,.mips),stage=take.light(n,.ink)
            run("cloneSource",source,[dry])
            take.mips(source)
            take.render([stage]) {pass in
                guard !build.cards.isEmpty else{return}
                let (cards,at)=take.store(build.cards)
                pass.setRenderPipelineState(engine.cards)
                pass.setVertexBuffer(cards,offset:at,index:0)
                pass.setVertexBytes(&build.view,length:16,index:1);pass.setFragmentBytes(&build.view,length:16,index:1)
                pass.setFragmentTexture(source,index:0)
                pass.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:4,instanceCount:build.cards.count)
            }
            run("cloneFinish",out,[dry,stage],[u[0],build.view])
            return out
        }
        if unit.kind==placeFX {run("place",out,[dry],u);return out}
        if unit.kind==colorFX {run("recolor",out,[dry],u,unit.palette(u));return out}
        run(fxShaders[unit.kind],out,[dry],u)
        return out
    }
}

extension Project {
    // Four bars of Helix through a rack: echoes answer the first half of each
    // phrase, mirrors open in the second, and a color flip marks the turn.
    static func fxDemo()->Project {
        var p=Project.helixDemo().forEditing()
        p.name="Afterimage";p.version=5
        let host=p.tracks.firstIndex{$0.instrument==helixID}!
        p.tracks[host].name="Helix"
        let end=p.length
        func part(_ kind:Int,_ notes:[(Int,Double,Double)]) {
            let r=p.insertEffect(kind,on:host)
            p.tracks[r].midi?.notes=notes.filter{$0.1<end}.map{Pitch(pitch:$0.0,start:$0.1,duration:min($0.2,end-$0.1),velocity:0.95)}
        }
        var echo=[(Int,Double,Double)](),fold=[(Int,Double,Double)](),flip=[(Int,Double,Double)]()
        for bar in 0..<p.bars {
            let t=Double(bar*4)
            echo.append((60+[0,3,1,5,2,11,4,6][bar%8],t,3))
            if bar%2==1 {fold.append(([64,74,66,87][(bar/2)%4],t+2,1.9))}
            if bar%4==3 {flip.append((60+[0,3,5,2][(bar/4)%4],t+3,0.9))}
        }
        part(echoFX,echo);part(symmetryFX,fold);part(invertFX,flip)
        return p
    }
}

import simd

// Contraption: a brass music machine on a small stage. It shoots steel balls
// that fly in arcs and land on drums, bars and bells exactly on their notes.
// Everything was modelled for it in Blender (art/models/contraption.py). A ball
// is kept nowhere: where it is follows from how long ago its note began.
extension Staging {
    static let contraption=Staging(id:contraptionID,name:"Contraption",family:"Metal · Brass machine",note:"Balls that hit the beat",
        pads:["Big drum","Snare","Cymbals","Tom","Low bar","Middle bar","High bar","Bell","Gong","Strings","Whistles","Gears","Off"],
        looks:["Workshop","Midnight show","Rose dream"],
        lookHints:["Lamplight on brass, and night in the windows","One cold spotlight before a velvet curtain","Dusk in pink, with rose gold"],
        dials:["Force","Light","Clockwork","Distance"],
        hints:["How hard balls hit and how high they bounce","How much light everything gives off","How fast things move while nothing plays","How far away you stand","Brightness"],
        color:1,tail:4,ahead:2,
        presets:[("Grand opening",[1.3,1.25,1,1.05],1),("Music box",[0.7,0.9,1.4,0.7],0),("Sweet dreams",[0.8,1.2,0.6,1],2),("Full steam",[1.6,1.4,1.8,1.1],0)],
        still:17.1,set:Diorama.contraption,demo:Project.contraptionDemo)
}

// Where things stand, in the numbers of their models.
private let deck:Float=0.32,machine=V3(0,0.32,-0.10),axle=V3(0,0.94,0.03),mouth=V3(0,1.79,-0.27),bead:Float=0.066,gravity:Float=4
private struct Drum {
    let name:String,base:V3,yaw:Float,skin:V3,tilt:Float,wide:Float
    var turn:simd_quatf {spin(yaw)*spin(tilt,V3(1,0,0))}
    var top:V3 {base+spin(yaw).act(skin)}
    var way:V3 {turn.act(V3(0,1,0))}
}
private let drums=[0:Drum(name:"ctkick",base:V3(-1.22,deck,0.62),yaw:0.32,skin:V3(0,0.7063,0.1138),tilt:0.733,wide:0.43),
                   1:Drum(name:"ctsnare",base:V3(1.10,deck,0.86),yaw:-0.22,skin:V3(0,0.5296,0.0488),tilt:0.611,wide:0.288),
                   3:Drum(name:"cttom",base:V3(1.60,deck,0.12),yaw:-0.40,skin:V3(0,0.8434,0.0868),tilt:0.698,wide:0.228)]
private let bars:[(turn:Float,size:Float)]=[(-0.3927,1.0),(0,0.94),(0.3927,0.88)]
private let cymbals:[(at:V3,wide:Float,rest:simd_quatf)]=[(V3(-1.72,deck+1.02,0.02),0.40,spin(0.38,V3(1,0,0))*spin(-0.12,V3(0,0,1))),(V3(-1.56,deck+1.60,-0.22),0.29,spin(0.38,V3(1,0,0))*spin(-0.20,V3(0,0,1)))]
private let bellAt=V3(1.385,deck+1.63,-0.45),gongAt=V3(0,2.45,-1.45),lyre=V3(-0.92,deck,-0.95),chest=V3(0.90,deck,-0.95),pipes:[Float]=[-0.29,-0.15,0,0.15,0.29]
private let funnel=V3(0.61,1.67,0.10),dish=spin(0.52,V3(1,0,0))*spin(-0.10,V3(0,0,1))
// The wheels: their place, their teeth, which one drives them and from what side.
private let wheels:[(name:String,at:V3,teeth:Float,from:Int,way:Float)]=[("ctwheel",axle,40,0,0),("ctgear",axle+V3(-0.5969,0.4026,0),24,0,2.5482),("ctpinion",axle+V3(0.5563,0.2958,0),16,0,0.4887),("ctgear",axle+V3(0.8333,-0.0588,0),24,2,-0.9076)]

// Whoever plays gets the eye and the light: what we look at and from where, then
// where the light falls, how wide it is there, and how far the others step back.
private let solos:[(aim:V3,from:V3,at:V3,wide:Float,hush:Float)]=[
    (V3(-0.32,1.12,0.10),V3(-1.75,0.85,5.6),V3(-1.22,0.98,0.70),0.70,0.55),(V3(0.32,1.10,0.10),V3(1.75,0.80,5.6),V3(1.10,0.82,0.92),0.55,0.55),
    (V3(-0.42,1.38,0),V3(-2.1,0.35,5.5),V3(-1.66,1.55,-0.05),0.75,0.70),(V3(0.42,1.22,0.05),V3(2.1,0.70,5.5),V3(1.60,1.14,0.20),0.50,0.65),
    (V3(-0.12,1.14,0.25),V3(-0.75,2.05,5.4),V3(-0.49,0.70,1.17),0.50,0.75),(V3(0,1.14,0.25),V3(0.12,2.05,5.4),V3(0,0.70,1.27),0.50,0.75),
    (V3(0.12,1.14,0.25),V3(0.75,2.05,5.4),V3(0.49,0.70,1.17),0.50,0.75),(V3(0.50,1.56,-0.20),V3(1.50,0.30,5.5),V3(1.385,1.78,-0.45),0.48,1),
    (V3(0,1.72,-0.60),V3(0.35,-0.15,6.6),V3(0,2.45,-1.45),0.95,1),(V3(-0.46,1.46,-0.35),V3(-1.6,0.60,5.4),V3(-0.92,1.60,-0.90),0.62,1),
    (V3(0.42,1.62,-0.40),V3(1.15,0.10,5.6),V3(0.90,1.95,-0.95),0.75,1),(V3(0.03,1.20,0),V3(0.45,0.70,5.7),V3(0,1.00,0),0.95,0.80)]
// The channel around the stage: how far out it is, and how high a ball lies in it.
private let channel:Float=2.175,bed:Float=0.088

private struct Mood {let pads:[V3],bulb,night:V3,metal,wood:V4}
private let moods=[
    Mood(pads:[0xff8a30,0xffb45c,0xffdc94,0xff9a44,0xff7a18,0xffb03c,0xfff0b4,0xffefc4,0x1ff0d6,0xff8a70,0xffe6c8,0xffb050].map{light($0)},bulb:light(0xffa044),night:light(0x2f62ff),metal:V4(1,1,1,1),wood:V4(1,1,1,1)),
    Mood(pads:[0xffd8b0,0xf2f4ff,0xffe9bc,0xffd8b0,0xff9a5c,0xffdc9a,0xe4ecff,0xf2f4ff,0x2a6cff,0xe6ecff,0xe8eeff,0xffcf8a].map{light($0)},bulb:light(0xffc27a),night:light(0x9fc2ff),metal:V4(0.96,1.0,1.10,1),wood:V4(0.8,0.8,1.0,1)),
    Mood(pads:[0xff5c8a,0xffa3b4,0xffd0c4,0xff7fb0,0xff4f7e,0xffa07a,0xffe6cc,0xfff0ea,0x5affc4,0xd58cff,0xffd6f0,0xffa0b8].map{light($0)},bulb:light(0xffa58c),night:light(0xff7eb0),metal:V4(1.08,0.88,1.75,1),wood:V4(1.1,0.8,1.3,1))]

// One ball: from the horn to its target in one arc, from there into the channel
// in another, and round the stage until it is behind the machine.
private struct Throw {
    let from:V3,to:V3,fly:Float,land:Float,drop:Float
    static let home:Float=3.85
    var start:V3 {(to-from)/fly+V3(0,gravity*fly/2,0)}
    // Where it is so many beats after it landed, or before.
    func at(_ t:Float)->V3 {
        if t<0 {let u=max(0,t+fly);return from+start*u-V3(0,gravity*u*u/2,0)}
        if t<drop {
            let v=(V3(channel*sin(land),bed,channel*cos(land))-to)/drop+V3(0,gravity*drop/2,0)
            return to+v*t-V3(0,gravity*t*t/2,0)
        }
        // Two small hops, from wall to wall for a while, and faster all the way.
        let u=t-drop,left=Throw.home-drop,far=2.6-abs(land),slow=min(0.30,0.6*far/left),way:Float=land<0 ? -1:1
        let a=land+way*(slow*u+(far-slow*left)*u*u/(left*left)),side=0.055*exp(-1.6*u)*sin(8*u)
        let hop=u<0.42 ? 2*u*(0.42-u):u<0.66 ? 2*(u-0.42)*(0.66-u):0
        // Behind the machine it goes down a hole.
        return V3((channel+side)*sin(a),bed+hop+side*side/0.18-1.2*max(0,abs(a)-2.45),(channel+side)*cos(a))
    }
}

extension Diorama {
    static func contraption(_ c:Cue)->Diorama? {
        var s=Diorama()
        let m=moods[c.look],shine=c.weight,force=0.35+0.65*c.size,warm=blend(m.bulb,c.tone,0.5)
        func upright(_ p:V3,_ turn:Float=0,_ tint:V4=V4(1,1,1,1),_ on:Float=0)->Prop {Prop(at:p,turn:spin(turn),tint:tint,glow:V4(0,0,0,on))}

        // A number between -1 and 1 for every note: the same when it is played
        // live, and when the song comes round.
        func chance(_ n:Played,_ k:Double=0)->Float {
            var x=c.clock-n.age+1e-6
            if let lap=c.lap {x=(x.truncatingRemainder(dividingBy:lap)+lap).truncatingRemainder(dividingBy:lap)}
            return Float(sin((x-1e-6)*(2.39996+k*0.777)+Double(n.pitch)*1.7+k*2.1))
        }
        // Between beats the small cymbal is hit, on them the large one.
        func small(_ n:Played)->Bool {let x=c.clock-n.age;return abs(x-x.rounded())>0.13}
        // What is left of a blow on something that swings: all of it at once, then less and less.
        func swing(_ list:[Played],_ fade:Float,_ pace:Float)->Float {
            clamp(list.reduce(Float(0)){$0+$1.v*exp(-Float($1.age)*fade)*cos(Float($1.age)*pace)}*force,-1,1)
        }
        // How much light a note gives: most on the blow, some while it is held.
        func lit(_ n:Played,_ held:Float,_ fall:Float)->Float {
            n.v*(held+(1-held)*exp(-Float(n.age)/0.30))*exp(-Float(n.after)/fall)*(1-smooth(2.8,4,Float(n.after)))
        }
        func lit(_ list:[Played],_ held:Float,_ fall:Float)->Float {list.reduce(Float(0)){max($0,lit($1,held,fall))}*shine}
        let held:[Float]=[0.4,0.5,0.5,0.5,0.55,0.55,0.55,0.6,0.7,0.6,0.8,0.8],fall:[Float]=[0.35,0.35,0.8,0.35,0.7,0.7,0.7,1,1.5,0.8,0.5,0.8]
        let on=(0..<12).map{lit(c.of($0),held[$0],fall[$0])}

        // Where we stand: before the stage, drifting slowly from side to side. We
        // lean over to whoever plays. Several at once pull in different
        // directions, and then we stay back to see all of them.
        let far=blend(0.62,1.0,clamp(c.spread,0,1.6))
        let home=V3(0.04*sin(c.turn(64)),1.30,0),away=V3(1.05*sin(c.turn(64)),1.75+0.14*sin(c.turn(48,0.2)),8.1)
        var aim=V3.zero,from=V3.zero,sharp=V3(0,1.2,0.35)*0.35,all:Float=0.35
        for (pad,p) in solos.enumerated() {
            let w=c.hold(pad,rise:1,fall:1.6)
            aim+=(p.aim-home)*w;from+=(p.from-away)*w;sharp+=p.at*w;all+=w
        }
        let several=max(1,all-0.35),near=(1-0.8*smooth(1.3,2.8,several))/several
        s.aim=home+aim*near;s.eye=s.aim+(away+from*near)*far;s.angle=34
        s.focus=simd_length(s.eye-sharp/all);s.aperture=0.042
        // The light goes ahead with the ball and is there when it lands. The
        // others step back into the dark, and return a beat after the note.
        var share:Float=0,spot=V3.zero,wide:Float=0,hush:Float=0,apart:Float=0,weights=[Float](repeating:0,count:12)
        for (pad,p) in solos.enumerated() {
            var k:Float=0
            for n in c.strikes where n.pad==pad {k=max(k,p.hush*(0.55+0.45*n.v)*smooth(-0.6,0,Float(n.age))*(1-smooth(0.1,1.4,Float(n.after))))}
            let w=k*k*k
            weights[pad]=w;share+=w;spot+=p.at*w;wide+=p.wide*w;hush=max(hush,k)
        }
        if share>0 {
            spot/=share;wide/=share
            for (pad,p) in solos.enumerated() {apart+=weights[pad]/share*simd_length_squared(p.at-spot)}
            apart=apart.squareRoot();wide+=0.9*apart;hush*=1-0.75*smooth(0.7,1.4,apart)
        }
        let quiet=1-0.70*hush
        s.beat=Float(c.beat);s.seconds=Float(c.beat*60/c.tempo)

        // Light. Every look has one strong lamp that throws the shadows, cards of
        // light that brass can mirror, and its own night behind the stage.
        // Lamps cost the most, so one that hardly shines goes out, softly.
        func lamp(_ at:V3,_ reach:Float,_ color:V3,_ size:Float=0.1) {
            let b=simd_reduce_max(color)-0.02
            if b>0 {s.lamps.append(Lamp(at:at,reach:reach,color:color*(b/(b+0.02)),size:size))}
        }
        func card(_ way:V3,_ wide:Float,_ tall:Float,_ color:V3,_ soft:Float=0.15,up:V3=V3(0,1,0)) {s.cards.append(Card(way:way,up:up,half:SIMD2(wide,tall),color:color*quiet,soft:soft))}
        s.floor=deck;s.mirror=4.5;s.ground=V3(0,0,0);s.groundRough=0.10;s.rim=1.95
        s.middle=V3(0,1.0,-0.1);s.reach=2.95;s.bloom=0.8;s.vignette=0.35;s.grain=0.3
        switch c.look {
        case 0:
            // A lamp up on the left lights the stage. The moon stands outside.
            s.key=simd_normalize(V3(-0.62,0.80,0.62));s.sun=light(0xfff0dc,4.6);s.softness=0.10;s.pool=2.9;s.poolSoft=0.35;s.exposure=1.05
            s.top=light(0x0e1220);s.horizon=light(0x0a0c14);s.bottom=light(0x120a08);s.haze=light(0x0a1024);s.thick=0.03;s.clear=9
            card(V3(-0.55,0.70,0.60),0.45,0.34,light(0xffecd4,3.0))
            card(V3(-1,0.05,0.25),0.20,0.95,light(0xffecd4,1.8),0.10)
            card(V3(0.95,0.10,-0.35),0.16,0.95,light(0x6f9cff,2.2),0.08)
            card(V3(-0.35,0.87,-0.49),0.42,0.24,light(0xffecd4,1.9),0.32,up:V3(0,0.49,0.87))
            card(V3(-0.34,-0.05,1),0.13,0.62,light(0xffecd4,2.4),0.12)
            card(V3(0.48,0,1),0.10,0.62,light(0x9cb8ff,1.0),0.12)
            card(V3(0.35,0.0,1),0.75,0.55,light(0xffb070,0.25),0.5)
            s.add("cthall",[Prop(at:V3(0,0,-7.2),glow:V4(light(0x4a78d8,0.45*(1-0.4*hush)),0))],shadow:false)
            lamp(V3(1.7,3.2,-5.2),7,light(0x6f9cff,9),0.3);lamp(V3(-2.6,3.0,-4.6),7,light(0x6f9cff,9*0.6),0.3)
            for (i,p) in [V3(-3.3,3.55,-4.6),V3(-1.95,4.15,-5.6),V3(2.15,3.95,-5.0),V3(3.55,3.3,-3.6),V3(1.2,4.6,-6.2)].enumerated() {
                let b:Float=0.9+0.1*sin(c.turn(8,Double(i)*0.3))
                s.add("ctlamp",[Prop(at:p+V3(0.03*sin(c.turn(32,Double(i)*0.21)),0,0),glow:V4(m.bulb*0.5*b,b))],shadow:false)
                s.spark(p,0.34,m.bulb*0.10*b);if i==0 || i==2 {lamp(p,3.8,m.bulb*2.2*b)}
            }
            s.add("ctlamp",[Prop(at:V3(-1.22,3.12,3.2)+V3(0.02*sin(c.turn(16)),0,0),glow:V4(m.bulb*0.5,0.9))],shadow:false)
            s.spark(V3(-1.22,3.12,3.2),0.20,m.bulb*0.12)
            for (x,far) in [(Float(-2.9),Float(-6.2)),(0,-7.0),(2.9,-6.2)] {
                for i in 0..<2 {let y=2.0+1.3*Float(i);s.beam(V3(x,y+0.6,far),V3(x*0.72-1.5,y-2.6,far+4.6),0.42,0.75,light(0x5f8ce8,0.030),fade:1.1)}
            }
        case 1:
            s.middle=V3(0,1.4,-0.4);s.reach=3.2;s.key=simd_normalize(V3(0.42,0.24,0.88));s.sun=light(0xe6eeff,4.2);s.softness=0.05;s.pool=2.75;s.poolSoft=0.05;s.exposure=1.05
            s.top=light(0x07080d);s.horizon=light(0x050609);s.bottom=light(0x07060a);s.haze=light(0x05060c);s.thick=0.03;s.clear=8
            card(V3(0.55,0.75,0.55),0.30,0.30,light(0xe4eeff,4.0),0.08)
            card(V3(-1,0.05,-0.10),0.14,0.95,light(0x7ea2ff,2.0),0.08)
            card(V3(1,0.05,-0.25),0.12,0.95,light(0xcfe0ff,2.0),0.08)
            card(V3(0.05,0.87,-0.49),0.60,0.20,light(0xdfe8ff,1.2),0.20,up:V3(0,0.49,0.87))
            card(V3(-0.2,0.0,1),0.60,0.45,light(0xffc890,0.20),0.5)
            s.add("ctdrape",[Prop(at:V3(0,0,-3.0),tint:V4(1,1,1,1)*0.8)],shadow:false)
        default:
            s.key=simd_normalize(V3(0.72,0.62,0.42));s.sun=light(0xffb8a4,4.0);s.softness=0.16;s.pool=3.4;s.poolSoft=0.6;s.exposure=1.05
            s.top=light(0x3a2446);s.horizon=light(0x3a1c34);s.bottom=light(0x1c0e1a);s.haze=light(0x6a3a62,0.6);s.thick=0.14;s.clear=7;s.settle=0.35
            card(V3(0.60,0.65,0.55),0.45,0.34,light(0xffd0c0,2.6))
            card(V3(1,0.05,0.2),0.22,0.95,light(0xffa8b8,1.7),0.10)
            card(V3(-0.95,0.10,-0.30),0.18,0.95,light(0xb088ff,1.8),0.08)
            card(V3(0.05,0.87,-0.49),0.75,0.26,light(0xffd8e4,1.3),0.20,up:V3(0,0.49,0.87))
            card(V3(0.34,-0.05,1),0.13,0.62,light(0xffd0c8,2.0),0.12)
            card(V3(-0.48,0,1),0.10,0.62,light(0xc0a0ff,1.0),0.12)
            card(V3(-0.35,0.0,1),0.75,0.55,light(0xff9ab0,0.25),0.5)
            s.add("cthall",[Prop(at:V3(0,0,-7.2),tint:V4(1.5,1.2,1.7,1),glow:V4(light(0xff8fb4,2.6*(1-0.45*hush)),0))],shadow:false)
            lamp(V3(1.7,3.2,-5.2),7,light(0xff8fc0,8),0.3);lamp(V3(-2.6,3.0,-4.6),7,light(0xb088ff,7),0.3)
            // Behind the gong the sun has just gone. Its glow stays clear of the walls.
            s.spark(V3(0,2.6,-4.6),1.5,light(0xffa070,0.55))
        }
        s.pool=blend(s.pool,wide,hush);s.middle=blend(s.middle,spot,hush)
        s.top*=quiet;s.horizon*=quiet;s.bottom*=quiet
        lamp(spot+s.key*0.8+V3(0,0.1,0.2),1.9,s.sun*0.35*hush,0.15);s.sun*=1+0.6*hush
        s.add("ctroom",[upright(V3(0,0,0),0,m.wood*0.55)],shadow:false)

        // The stage and what stands on it.
        s.add("ctstage",[upright(V3(0,0,0),0,m.wood)]);s.add("ctfloor",[upright(V3(0,deck+0.0015,0),0,m.wood)],shadow:false)
        s.add("ctbody",[upright(machine,0,m.metal)]);s.add("ctgutter",[upright(V3(0,0,0),0,m.metal)])
        s.add("ctarms",[upright(V3(-1.72,deck,0.02),0,m.metal)]);s.add("ctrack",[upright(V3(0,deck,0),0,m.metal)])
        s.add("ctcrook",[upright(V3(1.70,deck,-0.45),0,m.metal)]);s.add("ctmeridian",[upright(gongAt,0,m.metal)])
        s.add("ctharp",[upright(lyre,0.32,m.metal)]);s.add("ctchest",[upright(chest,-0.28,m.metal,on[10])])

        // Wheels that mesh. All look the same after 8 teeth, so a note may add any
        // number of eights, and nothing jumps when it is over.
        func turned(_ n:Played,_ back:Float=0)->Float {
            let pace=11*(0.55+0.45*n.v)*force,long=Float(n.long),a=max(0,Float(n.age)-back)
            if a<=long {return pace*a}
            let left=8*((pace*long+2)/8).rounded(.up)-pace*long,stop=2*left/pace,b=min(a-long,stop)
            return pace*long+pace*b-pace*b*b/(2*stop)
        }
        let driven=c.of(11),teeth=8*c.turn(16)/Float(tau)+driven.reduce(Float(0)){$0+turned($1)}
        // How many teeth ago each piece of the light behind a pin was made.
        let trail=on[11]<0.01 ? []:(0...9).map{k in driven.reduce(Float(0)){$0+turned($1)-turned($1,Float(k)*0.035)}}
        var angles=[Float](),placed=[String:[Prop]](),pins=[Prop](),ways=[Float]()
        for w in wheels {
            // Teeth of one meet the gaps of the other on the line between their middles.
            let first=wheels[w.from],a=angles.isEmpty ? -teeth*Float(tau)/40:w.way+Float.pi-Float.pi/w.teeth+(w.way-angles[w.from])*first.teeth/w.teeth
            angles.append(a);placed[w.name,default:[]].append(Prop(at:w.at,turn:spin(a,V3(0,0,1)),tint:m.metal))
            // A bright pin on one spoke shows how it turns.
            ways.append(ways.isEmpty ? -1:-ways[w.from])
            let r=w.teeth*0.0225/2*0.64,large:Float=w.teeth>30 ? 0.034:0.026,way=ways.last!*Float(tau)/w.teeth
            func pin(_ a:Float)->V3 {w.at+V3(r*cos(a),r*sin(a),0.046)}
            pins.append(Prop(at:pin(a),size:large,tint:V4(m.pads[11]*0.8,1),glow:V4(m.pads[11]*(0.35+5*on[11]),0)))
            if on[11]>0.01 {s.spark(pin(a),large*3.2,m.pads[11]*1.1*on[11])}
            for k in 1..<max(1,trail.count) {
                let fade=1-Float(k)/Float(trail.count)
                s.beam(pin(a-way*trail[k-1]),pin(a-way*trail[k]),large*0.5*fade+0.002,large*0.5*fade,m.pads[11]*2.6*on[11]*fade*fade)
            }
        }
        for (name,list) in placed.sorted(by:{$0.key<$1.key}) {s.add(name,list)}

        // Every ball.
        let lean=spin(0.16,V3(1,0,0)),muzzle=mouth+lean.act(V3(0,0.10,0))
        func thrown(_ n:Played)->Throw {
            let k=chance(n),j=chance(n,1),l=chance(n,2)
            // Where it goes, how long that takes, on what side of the stage it
            // drops into the channel, and how long that takes.
            var to=V3.zero,fly:Float=1.4,land:Float=1,drop:Float=1.3
            switch n.pad {
            case 0,1,3:
                let d=drums[n.pad]!
                to=d.top+d.turn.act(V3(0.22*k*d.wide,0.03*d.wide-0.20*d.wide*n.v*force+bead,0.16*j*d.wide))
                (fly,land,drop)=n.pad==0 ? (1.72,-0.72+0.12*k,1.35):n.pad==1 ? (1.66,0.72+0.12*k,1.30):(1.60,1.30+0.1*k,1.25)
            case 2:
                let y=small(n) ? 1:0,q=cymbals[y]
                to=q.at+q.rest.act(V3(0.46+0.1*k,0.05,0.42)*q.wide)+V3(0,bead,0);(fly,land,drop)=y==0 ? (1.70,-1.15+0.08*j,1.30):(1.46,-1.95,1.30)
            case 4,5,6:
                let b=bars[n.pad-4],q=spin(b.turn)*spin(0.4189,V3(1,0,0))
                to=V3(1.27*sin(b.turn),deck+0.352,1.27*cos(b.turn))+q.act(V3(0.04*k,0.052+bead-0.05*n.v*force,0.05*j));fly=1.62
                land=n.pad==4 ? -0.42+0.08*k:n.pad==6 ? 0.42+0.08*k:(k<0 ? -0.16:0.16)+0.06*k;drop=1.12
            case 7:
                let w=simd_normalize(V3(-0.70,0.30,0.65));to=bellAt+V3(0,-0.27,0)+w*(0.17+bead);fly=1.50;land=1.02+0.05*k
            case 8: to=gongAt+V3(0.03*k,0.03*j,0.075+bead);fly=1.55;land=k<0 ? -0.55:0.95;drop=1.70
            case 9: to=lyre+spin(0.32).act(V3(0.03*k,1.27+0.06*j,0.03));fly=1.55;land = -1.95;drop=1.10
            case 10: to=chest+V3(0,1.70+bead*0.6,0);fly=1.68
            default: to=funnel+dish.act(V3(0.125*cos(0.4+0.4*k),-0.01,-0.125*sin(0.4+0.4*k)));fly=1.36
            }
            return Throw(from:muzzle,to:to,fly:fly*(1.10-0.18*n.v)*(1+0.05*l),land:land,drop:drop*(0.80+0.17*force+0.05*n.v))
        }
        var steel=[Prop](),recoil=V3.zero,flash:Float=0,fed:Float=0
        for n in c.strikes {
            let path=thrown(n),t=Float(n.age),u=t+path.fly,way=simd_normalize(path.start)
            // Notes are known two beats ahead, so the horn has that long to get ready.
            let wait=max(0.05,2-path.fly);fed+=smooth(-min(wait,0.3),0,u)
            if u<0 {flash=max(flash,0.5*n.v*smooth(-wait,0,u));continue}
            // The horn is pushed back and rings on its spring.
            recoil-=way*n.v*exp(-5*u)*cos(15*u);flash=max(flash,n.v*exp(-u*4.5))
            var at=path.at(t),size=t<Throw.home ? bead*smooth(-0.02,0.07,u):0
            if n.pad==10,t>0 {
                // It dances on the steam, and falls into the pipe when that ends.
                let up=0.40*(1-exp(-t*7))*n.v*(1+0.08*sin(t*9)),b=Float(n.after)
                at=path.to+V3(0.025*sin(t*7),up-1.6*b*b,0.025*cos(t*5.3)-0.025);if at.y<path.to.y-0.12 {size=0}
            }else if n.pad==11,t>0 {
                // Round and round in the funnel, and gone.
                let v=0.80*(1-pow(min(1,t/1.3),1.4)),a=0.4+0.4*chance(n)+t*(5+5*t),r=0.006+0.133*pow(v,1.7)
                at=funnel+dish.act(V3(r*cos(a),-0.16*pow(1-v,1.25)+0.055-0.5*max(0,t-1.3),-r*sin(a)));size=t<1.55 ? bead:0
            }
            if size>0 {steel.append(Prop(at:at,size:size,tint:V4(1,1,1,1)))}
            // A fine trace of light behind it.
            let k=n.v*shine*(1-0.45*smooth(path.drop,path.drop+0.5,t))*(1-smooth(3.2,3.8,t))*(n.pad>=10 && t>0 ? exp(-t*5):1)
            if k>0.01 {
                var a=at;let trace=blend(m.pads[n.pad],light(0xffe2b0),0.5)*3
                for i in 1...14 {
                    let back=Float(i)*0.042
                    if back>u {break}
                    let b=n.pad>=10 && t>0 ? path.at(min(0,t-back)):path.at(t-back),fade=1-Float(i)/14
                    s.beam(a,b,0.010*fade+0.003,0.010*fade+0.001,trace*k*fade*fade);a=b
                }
            }
            // On its way home it carries a little light, so that it can be followed.
            let rolls=n.pad<10 ? smooth(path.drop-0.1,path.drop+0.2,t)*(1-smooth(3.3,3.8,t)):0
            if rolls>0 {s.spark(at,0.13,blend(m.pads[n.pad],light(0xffe2b0),0.5)*0.9*n.v*shine*rolls)}
            // Its blow.
            if t>=0,t<1.2 {
                let q=m.pads[n.pad]*n.v*shine
                s.spark(path.to,0.13,q*1.6*exp(-t*9))
                for i in 0..<(n.pad==10 ? 0:12) {
                    let a=(Float(i)+0.8*Played.luck(Double(i)*3.7,n.pad))*2.39996+chance(n,3)*3,h=0.3+0.7*Played.luck(Double(i)*1.9,n.pad+1),up=0.5+1.3*Played.luck(Double(i)*5.3,n.pad+2)
                    func bit(_ t:Float)->V3 {path.to+V3(cos(a)*t*1.1*h,up*t-2*t*t,sin(a)*t*1.1*h)}
                    s.beam(bit(t),bit(max(0,t-0.03-0.03*h)),0.0045,0.0015,q*7*exp(-t*(2.8+2*h)))
                }
            }
        }
        s.add("ctball",steel+(0..<30).map{i in
            // The ones that wait move up by one with every shot.
            let a=(Float(i)+fed.truncatingRemainder(dividingBy:1))*Float(tau)/30
            return Prop(at:machine+V3(0.656*sin(a),0.62+0.656*cos(a),-0.17),size:0.050)
        })
        let kick=recoil*0.075*force,tilt=lean*spin(-0.22*recoil.z*force,V3(1,0,0))*spin(0.22*recoil.x*force,V3(0,0,1))
        s.add("cthorn",[Prop(at:mouth+V3(0,kick.y,0),turn:tilt,tint:m.metal,glow:V4(warm*2.2*flash*shine,0))])
        s.add("ctspring",[Prop(at:machine+V3(0,1.381,-0.17),sizes:V3(1,max(0.02,0.077+kick.y),1),tint:m.metal)])
        lamp(mouth+V3(0,0.36,0.10),2.4,warm*0.6*flash*shine);s.spark(mouth+tilt.act(V3(0,0.24,0)),0.16,warm*0.8*flash*shine)

        // Drums: the skin gives way and lights up from inside.
        for (i,d) in drums {
            let blow=swing(c.of(i),4.5,17),q=d.turn
            s.add(d.name,[upright(d.base-V3(0,0.012*blow,0),d.yaw,m.metal)])
            var p=Prop(at:d.top-V3(0,0.012*blow,0),size:d.wide,turn:q*spin(Float(i)*2.2));p.move.x=blow>=0 ? blow/3:1+blow/3
            p.glow=V4(m.pads[i]*1.3*on[i],0)
            // Light runs from the blow to the rim.
            if let n=c.of(i).last {p.run=V4(0.35+Float(n.age)*4,0.22,1.0*exp(-Float(n.age)*5),0)}
            s.add("ctskin",[p])
            lamp(d.top+d.way*0.45+V3(0,0,0.1),2.4,m.pads[i]*(i==0 ? 0.5:i==1 ? 0.6:0.75)*on[i],0.2)
        }
        // Cymbals rock on their pins.
        let both=c.of(2)
        var plates=[Prop](),caps=[Prop]()
        for (i,q) in cymbals.enumerated() {
            let mine=both.filter{small($0)==(i==1)},rock=swing(mine,1.5,10),glow=lit(mine,0.5,0.8)
            let turn=q.rest*spin(-0.34*rock,simd_normalize(V3(-0.42,0,0.46)))*spin(0.10*swing(mine,1.2,7.3),V3(1,0,0))
            var p=Prop(at:q.at,size:q.wide,turn:turn,tint:m.metal,glow:V4(m.pads[2]*0.9*glow,0))
            if let n=mine.last {p.run=V4(Float(n.age)*2.6,0.22,1.4*exp(-Float(n.age)*1.6),0)}
            plates.append(p);caps.append(Prop(at:q.at+turn.act(V3(0,0.160*q.wide,0)),turn:turn,tint:m.metal))
            lamp(q.at+V3(0.1,0.22,0.25),1.8,m.pads[2]*0.6*glow)
        }
        s.add("ctcymbal",plates);s.add("ctcap",caps)
        // Bars are thrown up on their hinges. The higher they sound, the faster
        // and the less.
        s.add("ctbar",bars.enumerated().map{i,b in
            let notes=c.of(4+i),age=Float(notes.last?.age ?? 9),blow=swing(notes,[2.0,2.8,4.0][i],[10,15,23][i]),glow=on[4+i]
            let q=spin(b.turn)*spin(0.4189,V3(1,0,0)),tilted=q*spin([0.165,0.125,0.09][i]*blow,V3(1,0,0)),hinge=V3(0,0.028,-0.292*b.size)
            let at=V3(1.27*sin(b.turn),deck+0.352,1.27*cos(b.turn))+q.act(hinge)-tilted.act(hinge)
            var p=Prop(at:at,sizes:V3(1,1,b.size),turn:tilted,tint:m.metal*[V4(0.88,0.60,0.48,1),V4(0.80,0.80,0.80,1),V4(0.84,0.98,1.30,1)][i],glow:V4(m.pads[4+i]*[0.95,2.4,2.0][i]*glow,0))
            p.run=V4(0.12+age*3.2,0.14,0.8*exp(-age*3),0)
            lamp(at+V3(0,0.30,0.10),2.0,m.pads[4+i]*[0.45,0.8,0.8][i]*glow)
            return p
        })
        // The bell swings.
        let toll=swing(c.of(7),0.9,6.5)
        s.add("ctbell",[Prop(at:bellAt,turn:spin(0.42*toll,simd_normalize(V3(-0.65,0,-0.70)))*spin(0.4,V3(0,1,0)),tint:m.metal,glow:V4(m.pads[7]*4.5*on[7],0.25))])
        lamp(bellAt+V3(-0.12,-0.34,0.36),2.6,m.pads[7]*1.6*on[7])
        // The gong is the only one in this color.
        let sway=swing(c.of(8),0.65,4.6),hang=gongAt+V3(0,0.745,0),back=spin(0.24*sway,V3(1,0,0))
        do {
            var p=Prop(at:hang+back.act(gongAt-hang),size:0.62,turn:back,tint:m.metal,glow:V4(m.pads[8]*1.6*on[8],0))
            if let n=c.of(8).last {p.run=V4(0.10+Float(n.age)*1.5,0.16,1.6*exp(-Float(n.age)*0.9),0)}
            s.add("ctgong",[p])
            lamp(gongAt+V3(0,0.1,0.65),4.2,m.pads[8]*2.2*on[8],0.4);lamp(gongAt+V3(0,0.3,-0.9),7,m.pads[8]*3.0*on[8],0.4)
        }
        // The strings swing one after another.
        s.add("ctstring",(0..<7).map{i in
            let x=Float(i-3)*0.056,a=V3(x*0.95,0.825,0.055),b=V3(x*1.10,1.675,0.02),q=spin(0.32),late=0.028*Double(abs(i-3))
            let list=c.of(9).filter{$0.age>=late},pace=21+2.3*Float(i)
            var bend:Float=0;for n in list {let t=Float(n.age-late);bend+=n.v*force*exp(-t*1.1)*cos(t*pace)}
            bend=clamp(bend,-1,1)*(i%2==0 ? 1:-1)
            var p=Prop(at:lyre+q.act(a),sizes:V3(1,simd_length(b-a),1),turn:q*simd_quatf(from:V3(0,1,0),to:simd_normalize(b-a)),tint:V4(0.55,0.5,0.45,1),glow:V4(m.pads[9]*2.4*lit(list,0.6,0.8),0))
            p.move.x=bend>=0 ? bend/3:1+bend/3
            return p
        })
        lamp(lyre+V3(0.1,1.25,0.4),2.4,m.pads[9]*0.9*on[9])
        // Whistles, and their steam in the light.
        for (i,name) in ["ctpipe3","ctpipe2","ctpipe1"].enumerated() {
            s.add(name,(i==2 ? [2]:[i,4-i]).map{k in
                let p=chest+spin(-0.28).act(V3(pipes[k],0.40+0.02*swing(c.of(10),5,22)*(k==2 ? 1:0.5),0))
                return Prop(at:p,turn:spin(-0.28),tint:m.metal,glow:V4(m.pads[10]*3*on[10],0))
            })
        }
        for n in c.of(10) {
            for k in 0..<5 {
                // Puff after puff leaves a pipe for as long as the note is held.
                let tall:Float=[0.84,1.06,1.30,1.06,0.84][k],top=chest+spin(-0.28).act(V3(pipes[k],0.40+tall,0)),main=k==2,wait:Float=main ? 0:0.05+0.03*Float(abs(k-2)),gap:Float=main ? 0.035:0.045
                let count=min(main ? 70:56,Int((Float(max(0.25,n.long))-wait)/gap))
                for i in 0..<max(0,count) {
                    let t=Float(n.age)-wait-Float(i)*gap
                    if t<0 {break}
                    if t>3.2 {continue}
                    let l=Played.luck(Double(i)*1.31+Double(k)*7.7),h=Played.luck(Double(i)*2.17+Double(k)*3.3,1)
                    let rise=0.66*(1-exp(-t*2.6))*(0.85+0.3*l)+0.13*t,side=(l-0.5)*0.42*t+0.06*t*sin(t*2.2+h*6),wide=(main ? 0.028:0.036)+0.21*(1-exp(-t*1.7))
                    let thick=n.v*shine*smooth(0,0.04,t)*exp(-t*1.7)*(main ? 0.30:0.13)
                    s.spark(top+V3(side,rise,(h-0.5)*0.35*t),wide,m.pads[10]*thick)
                }
            }
        }
        lamp(chest+V3(0,1.95,0.35),2.8,m.pads[10]*1.3*on[10])
        // The funnel, and the lamps around the stage, which light one after another.
        s.add("ctfunnel",[Prop(at:funnel,turn:dish,tint:m.metal,glow:V4(m.pads[11]*1.6*on[11],0))])
        var ring=[Float](repeating:0,count:40)
        for n in c.of(11) {
            for i in 0..<40 {
                let k=Float(i<=20 ? i:40-i),come=smooth(k-0.6,k+0.4,Float(n.age)*7+0.5)*(Double(k/7)<=n.long+0.05 ? 1:0),gone=1-smooth(k-1,k+2,Float(n.after)*12-3)
                ring[i]=max(ring[i],n.v*come*gone)
            }
        }
        let wink=0.5+0.5*sin(c.turn(2)+2*sin(c.turn(1)))*sin(c.turn(4,0.3))
        s.add("ctbulb",(0..<40).map{i in
            let a=Float(i)*Float.pi/20,b=ring[i]*shine,rest=i==36 ? 0.20+0.4*wink:0.30,at=V3(1.975*sin(a),0.181,1.975*cos(a))
            if b>0.02 || i==36 {s.spark(at+V3(sin(a),0,cos(a))*0.05,0.10,warm*(0.8*b+(i==36 ? 0.10*wink:0)))}
            return Prop(at:at,size:1.5,turn:spin(a),glow:V4(warm*2.6*b,rest+b))
        })
        for k in 0..<5 {
            let a=Float(k-2)*0.60,first=38+(k-2)*4
            var b:Float=0;for i in 0..<5 {b+=ring[(first+i)%40]*0.2*shine}
            lamp(V3(2.16*sin(a),0.20,2.16*cos(a)),2.1,warm*(0.05+0.30*b),0.12)
        }
        // A stone on the dial for each pad.
        s.add("ctjewel",(0..<12).map{i in
            let a=Float(i)*Float.pi/6
            return Prop(at:machine+V3(0.5455*sin(a),0.62+0.5455*cos(a),0.072),size:0.028,tint:V4(blend(m.pads[i],V3(1,1,1),0.1)*0.7,1),glow:V4(m.pads[i]*(0.12+3*on[i]),0))
        })
        // Dust in the light.
        for i in 0..<70 {
            let l=(0..<6).map{Played.luck(Double(i)*1.37,$0)},a=c.turn(64)
            let p=V3((l[0]-0.5)*4.6+0.25*sin(a*Float(1+i%3)+l[3]*6.3),0.6+2.8*l[1]+0.15*sin(a*Float(1+i%2)+l[4]*6.3),(l[2]-0.5)*4+0.25*cos(a*Float(1+i%3)+l[5]*6.3))
            s.spark(p,0.006,light(0xffd8a8,0.5)*(0.3+0.7*l[3]))
        }
        return s
    }
}
extension Project {
    // Each thing on the stage by itself, then all of it together.
    static func contraptionDemo()->Project {
        var n=[(Int,Double,Double,Double)]()
        func at(_ bar:Double,_ list:[(Int,Double,Double,Double)]) {for x in list {n.append((x.0,bar*4+x.1,x.2,x.3))}}
        at(0,[(0,1,0.4,1),(0,3,0.4,0.8)]);at(1,[(0,0,0.4,1),(1,1,0.3,0.9),(0,2,0.4,0.8),(1,3,0.3,1),(3,3.5,0.3,0.8)])
        at(2,[(4,0,1,1),(5,1,1,0.9),(6,2,1,0.9),(7,3,1.5,1)]);at(3,[(2,0,1,1),(2,0.5,0.3,0.6),(2,1,1,0.8),(2,1.5,0.3,0.6),(9,2,2,1)])
        at(4,[(11,0,3.5,1),(0,0,0.4,1),(4,1,0.5,0.8),(5,1.5,0.5,0.8),(6,2,0.5,0.9),(1,3,0.3,1)]);at(5,[(10,0,1.5,1),(0,0,0.4,0.9),(3,1,0.3,0.8),(1,1.5,0.3,0.7),(7,2,1.5,1),(10,3,0.8,0.8)])
        at(6,[(8,0,4,1),(0,0,0.4,1),(1,1,0.3,0.9),(0,2,0.4,0.9),(1,3,0.3,0.9)]);at(7,[(0,0,0.4,1),(4,0.5,0.4,0.8),(5,1,0.4,0.8),(6,1.5,0.4,0.9),(1,1,0.3,1),(2,2,1.5,1),(3,2.5,0.3,0.9),(9,2,1.5,0.9),(1,3,0.3,1),(7,3,1,0.9),(3,3.5,0.3,0.8)])
        return staged(contraptionID,112,8,n)
    }
}

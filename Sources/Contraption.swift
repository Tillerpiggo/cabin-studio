import simd

// Contraption: a brass music machine on a small stage. It shoots steel balls
// that fly in arcs and land on drums, bars and bells exactly on their notes.
// Everything was modelled for it in Blender (art/models/contraption.py). A ball
// is nowhere kept: where it is follows from how long ago its note began.
extension Staging {
    static let contraption=Staging(id:contraptionID,name:"Contraption",family:"Metal · Brass machine",note:"Balls that hit the beat",
        pads:["Big drum","Snare","Cymbals","Tom","Low bar","Middle bar","High bar","Bell","Gong","Strings","Whistles","Gears","Off"],
        looks:["Workshop","Midnight show","Rose dream"],
        lookHints:["Lamplight on brass, and night in the windows","One cold spotlight and a dark curtain","Dusk in pink, with rose gold"],
        dials:["Force","Light","Clockwork","Distance"],
        hints:["How hard balls hit and how far they bounce","How much light everything gives off","How fast wheels turn while nothing plays","How far away you stand","Brightness"],
        color:1,tail:4,ahead:2,still:9.4,set:Diorama.contraption,demo:Project.contraptionDemo)
}

// Where things stand. The numbers are those of the models.
private let deck:Float=0.32,machine=V3(0,0.32,-0.10),axle=V3(0,0.94,0.03),throat=V3(0,1.86,-0.27)
private let gravity:Float=3.0
private struct Drum {
    let base:V3,yaw:Float,skin:V3,tilt:Float,wide:Float
    var turn:simd_quatf {spin(yaw)*spin(tilt,V3(1,0,0))}
    var top:V3 {base+spin(yaw).act(skin)}
    var way:V3 {turn.act(V3(0,1,0))}
}
private let drums=[Drum(base:V3(-1.22,deck,0.62),yaw:0.32,skin:V3(0,0.6263,0.1138),tilt:0.733,wide:0.43),
                   Drum(base:V3(1.10,deck,0.86),yaw:-0.22,skin:V3(0,0.5296,0.0488),tilt:0.611,wide:0.288),
                   Drum(base:V3(1.60,deck,0.12),yaw:-0.40,skin:V3(0,0.8434,0.0868),tilt:0.698,wide:0.228)]
private let bars:[(turn:Float,size:Float)]=[(-0.3927,1.0),(0,0.94),(0.3927,0.88)]
private func barAt(_ i:Int)->V3 {V3(1.27*sin(bars[i].turn),deck+0.352,1.27*cos(bars[i].turn))}
private let cymbals=[(at:V3(-1.72,deck+1.02,0.02),wide:Float(0.40)),(at:V3(-1.56,deck+1.60,-0.22),wide:Float(0.29))]
private let bellAt=V3(1.385,deck+1.63,-0.45),gongAt=V3(0,2.45,-1.45),lyre=V3(-0.92,deck,-0.95),chest=V3(0.90,deck,-0.95)

extension Diorama {
    static func contraption(_ c:Cue)->Diorama? {
        var s=Diorama()
        let shine=c.weight,force=c.size
        s.eye=V3(0.9*sin(c.turn(64)),3.1+0.12*sin(c.turn(48,0.2)),7.75);s.aim=V3(0,1.45,0);s.angle=34
        s.focus=simd_length(s.eye-V3(0,1.2,0.3));s.aperture=0.02
        s.beat=Float(c.beat);s.seconds=Float(c.beat*60/c.tempo)
        s.key=simd_normalize(V3(-0.55,0.85,0.50));s.sun=light(0xffd2a0,3.4);s.softness=0.10;s.middle=V3(0,1.1,0);s.reach=2.9
        s.top=light(0x20242e);s.horizon=light(0x14100e);s.bottom=light(0x1c0d06);s.haze=light(0x0b0a0c);s.thick=0.01
        s.cards=[Card(way:V3(-0.55,0.75,0.55),half:SIMD2(0.42,0.32),color:light(0xffd8a8,3.4),soft:0.12),
                 Card(way:V3(-1,0.15,0.15),half:SIMD2(0.10,0.9),color:light(0xffe2bc,2.2),soft:0.06),
                 Card(way:V3(0.9,0.25,-0.40),half:SIMD2(0.14,0.9),color:light(0x7fa6ff,2.6),soft:0.08),
                 Card(way:V3(0.10,1,-0.25),up:V3(0,0,1),half:SIMD2(0.8,0.18),color:light(0xffe8cc,1.6),soft:0.12),
                 Card(way:V3(0.25,0.30,1),half:SIMD2(0.9,0.35),color:light(0xffb878,0.55),soft:0.5)]
        s.floor=deck;s.mirror=2.2;s.ground=V3(0,0,0);s.groundRough=0.12;s.edge=2.0
        func plain(_ p:V3,_ turn:Float=0,_ on:Float=1)->Prop {var q=Prop(at:p,turn:spin(turn));q.glow=V4(0,0,0,on);return q}
        s.add("ctstage",[plain(V3(0,0,0))]);s.add("ctfloor",[plain(V3(0,deck+0.0015,0))],shadow:false)
        s.add("ctbody",[plain(machine)])
        s.add("cthorn",[plain(machine+V3(0,1.42,-0.17))]);s.add("ctspring",[Prop(at:machine+V3(0,1.34,-0.17),sizes:V3(1,0.09,1))])
        s.add("ctwheel",[plain(axle)])
        for (i,name) in ["ctkick","ctsnare","cttom"].enumerated() {s.add(name,[plain(drums[i].base,drums[i].yaw)])}
        s.add("ctskin",drums.map{var p=Prop(at:$0.top,size:$0.wide,turn:$0.turn);p.glow=V4(0,0,0,0);return p})
        s.add("ctarms",[plain(V3(-1.72,deck,0.02))])
        s.add("ctcymbal",cymbals.map{Prop(at:$0.at,size:$0.wide,turn:spin(0.35,V3(1,0,0))*spin(-0.12,V3(0,0,1)))})
        s.add("ctrack",[plain(V3(0,deck,0))])
        s.add("ctbar",(0..<3).map{i in Prop(at:barAt(i),sizes:V3(1,1,bars[i].size),turn:spin(bars[i].turn)*spin(0.4189,V3(1,0,0)),glow:V4(0,0,0,0))})
        s.add("ctcrook",[plain(V3(1.70,deck,-0.45))]);s.add("ctbell",[plain(bellAt)])
        s.add("ctmeridian",[plain(gongAt)]);s.add("ctgong",[Prop(at:gongAt,size:0.62,glow:V4(0,0,0,0))])
        s.add("ctharp",[plain(lyre,0.32)])
        s.add("ctchest",[plain(chest,-0.28)])
        for (k,x) in [Float(-0.29),-0.15,0,0.15,0.29].enumerated() {
            s.add(["ctpipe3","ctpipe2","ctpipe1","ctpipe2","ctpipe3"][k],[plain(chest+spin(-0.28).act(V3(x,0.40,0)),-0.28,0)])
        }
        s.add("ctbulb",(0..<40).map{i in let a=Float(i)*Float.pi/20;var p=Prop(at:V3(1.975*sin(a),0.181,1.975*cos(a)),turn:spin(a));p.glow=V4(0,0,0,1);return p})
        s.bloom=1;s.vignette=0.3;s.exposure=1
        _=shine;_=force
        return s
    }
}
extension Project {
    static func contraptionDemo()->Project {staged(contraptionID,120,8,[(0,0,1,1),(1,1,1,1)])}
}

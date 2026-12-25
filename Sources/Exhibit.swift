import AppKit
import simd

// Exhibit: any 3D model, one of the studio's or one from Blender, on a small
// set of its own. It stands there in calm light and the notes act on it. Every
// track brings its own model, and they stand side by side.
extension Staging {
    static let exhibit=Staging(id:exhibitID,name:"Exhibit",family:"Metal · Your 3D models",note:"Shows any 3D model",
        pads:["Pulse","Spin","Twist","Melt","Shatter","Ring","Crowd","Trail","Wire","Gold","Glass","Glow","Off"],
        looks:["Studio","Night","Neon"],
        lookHints:["Soft light from two sides","Moonlight and a wet floor","Two tubes of colored light in the dark"],
        dials:["Size","Force","Turning","Spread"],
        hints:["How large the model is","How hard notes act on it","How fast it turns on its own · At 0 it stands still","Room between copies and pieces","Brightness"],
        color:0,front:true,tail:3,
        presets:[("Display case",[0.9,0.8,0.5,1],0),("Moonlit",[1,1,0.6,1.1],1),("Night club",[1,1.3,1.6,1.1],2),("Monument",[1.35,1.1,0.25,1.2],1)],
        still:29.2,set:Diorama.exhibit,demo:Project.exhibitDemo)
}
extension Track {
    var modelID:String {model ?? Models.first}
}
extension Diorama {
    static func exhibit(_ c:Cue)->Diorama? {
        var s=Diorama()
        let n=c.tracks.count,wide=Float(max(0,n-1)),kick=c.any(0.16)
        // The camera answers as well: up and back for a crowd, down to what
        // melts, close to what glows, away from what bursts.
        func on(_ pad:Int,_ rise:Double=0.9)->Float {c.hold(pad,rise:rise,fall:1.4)}
        let crowd=on(6,1.1),melt=on(3,1.3),near=max(on(11,0.8),on(10,0.8)),burst=on(4,0.25),wire=on(8,1.2),trail=on(7,1.2),ring=on(5,0.9)
        let round=0.20*sin(c.turn(48))+0.55*wire-0.42*trail,back=4.7+1.55*wide+1.15*crowd-0.55*melt-0.85*near+0.75*burst+0.55*trail+0.45*ring-0.05*kick
        let up=1.02+0.06*sin(c.turn(36,0.2))+0.95*crowd-0.52*melt-0.30*wire+0.35*ring+0.35*trail
        s.aim=V3(0,0.86-0.12*crowd-0.24*melt,0);s.angle=34
        s.eye=V3(sin(round)*back,up,cos(round)*back)
        s.focus=simd_length(s.eye-s.aim);s.floor=0;s.middle=V3(0,0.8,0);s.reach=2.6+1.1*wide;s.edge=16;s.beat=Float(c.beat);s.seconds=Float(c.beat*60/c.tempo)
        s.vignette=0.35;s.grain=0.3
        let tone=c.tone,mate=c.partner
        switch c.look {
        case 1:
            s.key=simd_normalize(V3(-0.55,0.75,0.25));s.sun=light(0x9db4ff,1.7);s.softness=0.07
            s.top=light(0x060a1c);s.horizon=light(0x141a3a);s.bottom=light(0x020308);s.haze=light(0x10152e);s.thick=0.05;s.clear=3;s.settle=0.3
            s.stars=1;s.twinkle=c.turn(16);s.dust=0.7;s.low=mate;s.high=tone;s.moon=Moon(way:V3(-0.62,0.42,-1),size:0.075,color:light(0xe6ecff,1.5),halo:1)
            s.cards=[Card(way:V3(-0.8,0.75,-0.2),half:SIMD2(0.5,0.5),color:light(0xaebcff,1.5),soft:0.3),Card(way:V3(0.95,0.25,0.1),half:SIMD2(0.12,0.9),color:mate*0.9,soft:0.15)]
            s.ground=light(0x04060c);s.groundRough=0.08;s.mirror=0.85;s.ripple=0.10;s.drift=c.stroll(48,1.2);s.bloom=1.1
        case 2:
            s.key=simd_normalize(V3(0.2,0.9,0.35));s.sun=light(0xffffff,0.35);s.softness=0.2
            s.top=light(0x04040a);s.horizon=light(0x0a0814);s.bottom=light(0x010102);s.haze=blend(tone,mate,0.5)*0.045;s.thick=0.05;s.clear=3
            s.cards=[Card(way:V3(-0.95,0.15,0.12),half:SIMD2(0.055,1.3),color:tone*13,soft:0.03),Card(way:V3(0.95,0.15,-0.10),half:SIMD2(0.055,1.3),color:mate*13,soft:0.03)]
            let far=2.15+1.05*wide
            for (x,z,color) in [(-far,Float(-1.2),tone),(far,Float(-1.7),mate)] {
                s.beam(V3(x,0.05,z),V3(x,2.5,z),0.020,0.020,color*9);s.beam(V3(x,0.05,z),V3(x,2.5,z),0.12,0.12,color*0.30)
                for y in [Float(0.5),1.3,2.1] {s.lamps.append(Lamp(at:V3(x,y,z+0.1),reach:6,color:color*0.75,size:0.25))}
            }
            s.ground=light(0x050508);s.groundRough=0.14;s.mirror=0.8;s.ripple=0.035;s.bloom=1.35
        default:
            s.key=simd_normalize(V3(0.55,0.85,0.5));s.sun=light(0xffeedd,2.2);s.softness=0.16
            s.top=light(0x151a26);s.horizon=blend(light(0x10131c),mate,0.035);s.bottom=light(0x05060a);s.haze=s.horizon;s.thick=0.035;s.clear=5
            s.cards=[Card(way:V3(-0.85,0.45,0.5),half:SIMD2(0.42,0.8),color:light(0xbcd4ff,2.5),soft:0.12,floor:false),Card(way:V3(0.9,0.3,-0.5),half:SIMD2(0.16,1.0),color:blend(light(0xffd9b0),tone,0.4)*4,soft:0.08,floor:false),
                     Card(way:V3(0.05,1,-0.1),up:V3(0,0,1),half:SIMD2(0.8,0.5),color:light(0xe8f0ff,1.3),soft:0.2,floor:false)]
            s.ground=light(0x0a0b10);s.groundRough=0.25;s.mirror=0.6
            // A round lamp behind everything. It draws the outline and swells
            // a little on every note.
            let sun=blend(mate,light(0xffd2b8),0.35),far=V3(0,1.18,-3.1-0.6*wide),r=1.30+0.42*wide+0.05*kick
            s.spark(far,r,sun*(0.44+0.22*kick),.disc);s.spark(far+V3(0,0.42*r,0.01),r*0.55,sun*0.16);s.spark(far,r*1.25,sun*(0.10+0.10*kick))
            s.lamps.append(Lamp(at:far+V3(0,0,0.9),reach:4.6+wide,color:sun*(1.5+1.2*kick),size:0.8))
        }
        s.wire=blend(tone,V3(1,1,1),0.15)*1.5
        // Air between the rows of a crowd.
        s.thick+=0.10*crowd*(c.look==2 ? 0.6:1);s.clear-=0.6*crowd
        for k in 0..<n {s.stand(c.alone(k),V3((Float(k)-wide/2)*2.05,0,0))}
        return s
    }
    // One model and everything its own notes do to it.
    private mutating func stand(_ c:Cue,_ foot:V3) {
        let found=Models.find(c.tracks[0].modelID)
        guard let m=found ?? Models.find(Models.first) else{return}
        m.prepare()
        let size=c.size*0.92/max(0.001,max(m.extent.y,simd_length(SIMD2(m.extent.x,m.extent.z))*0.9)),force=c.weight,room=0.6+0.4*c.spread
        // A calm three-quarter view, one turn in 16 beats, and whole turns from notes.
        var turn=0.55+(c.speed>0.01 ? c.turn(16):0),leap:Float=0
        for h in c.of(1) {
            let u=min(1,Float(h.age/max(0.75,min(4,h.long)))),e=1-(1-u)*(1-u)*(1-u)
            turn+=(h.luck()<0.5 ? -1:1)*Float(tau)*e;leap=max(leap,h.v*4*u*(1-u))
        }
        let pulse=c.hit(0,0.24)*force,on=c.any(0.4)
        var p=Prop()
        let seconds=max(0.4,m.head.seconds>0 ? m.head.seconds:2),beats=pow(2,max(-1,min(4,(log2(seconds*c.tempo/60)).rounded())))
        p.move.x=m.head.poses>1 ? c.turn(beats)/Float(tau):0
        p.move.z=(1.7*c.hold(2,rise:0.10,fall:0.9)+0.5*c.hit(2,0.5)*sin(Float(c.of(2).last?.age ?? 0)*11))*force/max(0.001,m.extent.y)
        // Wax: soft and wet at once, then it falls faster and faster. It stands
        // up again when the note ends.
        var melt:Float=0,wet:Float=0
        for h in c.of(3) {
            let a=Float(h.age),fall=0.10*(1-exp(-a*9))+0.62*pow(smooth(0,2.1,a),1.25)+0.05*min(4,a),up=1-smooth(0,1,Float(h.after/0.9))
            melt=max(melt,h.v*fall*up);wet=max(wet,h.v*(1-exp(-a*14))*up)
        }
        p.move.w=min(1.15,melt*force)
        p.skin=V4(c.hold(9,rise:0.02,fall:0.7),c.hold(10,rise:0.02,fall:0.7),c.hold(8,rise:0.01,fall:0.5),wet)
        let shine=c.hold(11,rise:0.01,fall:1.1)
        p.glow=V4(c.tone*(2.6*shine*force+0.5*pulse),0.35+0.65*max(on,shine));p.run.w=1
        if found==nil {p.skin=V4(0,0,1,0)}
        // It cracks on the note, its shards fly out and hang there, and they
        // come back when it ends.
        var out:Float=0,crack:Float=0
        for h in c.of(4) {
            let a=Float(h.age),back=1-smooth(0,1,Float(h.after/1.1))
            out=max(out,h.v*(0.02+0.40*(1-exp(-max(0,a-0.06)*5))+0.06*min(4,a))*back)
            crack=max(crack,h.v*(0.35+1.5*exp(-a*2.2))*(1-smooth(0.55,1,Float(h.after/1.1))))
        }
        out*=force*room
        let style:Set.Style=out>0.003 && m.shards != nil ? .broken:p.skin.y>0.004 ? .glass:.whole
        if style == .broken {p.move=V4(0,out,crack,0);p.run=V4(blend(c.tone,V3(1,1,1),0.20)*4.2,1)}
        func placed(_ at:V3,_ k:Float,_ q:simd_quatf,_ tint:Float=1,_ pulse:Float)->Prop {
            var b=p
            let pop=V3(1+0.16*pulse,1+0.24*pulse,1+0.16*pulse)*size*k,mid=q.act(V3(m.center.x,0,m.center.z)*pop)
            let t=Prop(at:V3(at.x-mid.x,at.y-(m.center.y-m.extent.y)*pop.y,at.z-mid.z),sizes:pop,turn:q)
            b.x=t.x;b.y=t.y;b.z=t.z;b.tint=V4(tint,tint,tint,1)
            return b
        }
        let tall=m.extent.y*2*size,rest=0.03+0.02*sin(c.turn(8,0.3))
        // On a trail it glides round a wide curve, and its past stays behind.
        let trail=c.hold(7,rise:0.7,fall:1.3),lead=Float(c.of(7).last?.age ?? 0)*0.42+0.6
        func way(_ a:Float)->V3 {V3(1.05*sin(a),0.16*(1-cos(a*2)),-1.25+1.25*cos(a))*trail*room}
        // A ring lifts it, and small ones shoot out and race round it.
        let ring=c.hold(5,rise:0.16,fall:0.9),lift=0.30*ring+0.22*leap
        let mine=foot+way(lead)+V3(0,rest+lift*(1-min(1,p.move.w)),0)
        var crowd=[Prop](),main=[placed(mine,1-0.16*ring,spin(turn)*spin(0.16*ring,V3(0,0,1)),1,pulse)]
        if ring>0.004 {
            let round=c.turn(8)+Float(c.of(5).last?.age ?? 0)*0.55,tilt=spin(0.36,V3(1,0,0.35))
            for i in 0..<11 {
                let a=round+Float(i)/11*Float(tau),far=(1.72+0.10*sin(a*3))*room*ring
                let at=tilt.act(V3(sin(a)*far,0,cos(a)*far))+V3(0,tall*0.46,0)
                main.append(placed(foot+at-V3(0,tall*0.11,0),0.24*ring,spin(-a*1.0+turn),1,pulse))
            }
        }
        // An avenue of copies rises behind it, row after row into the haze. A
        // pulse runs through them from the front to the back.
        if !c.of(6).isEmpty {
            for row in 1...7 {
                for i in -(row/2+1)...(row/2+1) {
                    let odd=row%2==1,x=(Float(i)+(odd ? (i<0 ? 0.5: -0.5):0))*1.55*room,z = -Float(row)*1.55*room+0.25
                    if odd && i==0 {continue}
                    let late=Double(row)*0.10+abs(Double(x))*0.05,up=c.hold(6,rise:0.22,fall:0.8,late:late)
                    if up<0.004 {continue}
                    let beat=c.hit(0,0.24,late:late*1.2)*force
                    crowd.append(placed(foot+V3(x,rest-tall*(1-up)*1.1+0.30*beat,z),0.86,spin(turn+0.35*Float(i)-0.2*Float(row)),pow(0.86,Float(row)),beat))
                }
            }
        }
        if trail>0.004 {
            for k in 1...10 {
                let f=Float(k)
                crowd.append(placed(foot+way(lead-0.24*f)+V3(0,rest,0),1-0.05*f,spin(turn-0.20*f*trail),(1-0.075*f)*(0.35+0.65*trail),0))
            }
        }
        sets.append(Set(model:m,props:main,style:style))
        if !crowd.isEmpty {sets.append(Set(model:m,props:crowd,style:style))}
        // Lamps that came with the file light it, and move with it.
        let q=main[0]
        for mark in (m.head.marks ?? []).prefix(6) where mark.color.max() ?? 0>0 {
            let a=V4(mark.at[0],mark.at[1],mark.at[2],1),color=V3(mark.color[0],mark.color[1],mark.color[2])*size*size*0.010
            lamps.append(Lamp(at:V3(simd_dot(q.x,a),simd_dot(q.y,a),simd_dot(q.z,a)),reach:3.5,color:color*min(1,2.5/max(0.001,color.max()))*(0.35+0.65*on),size:0.08))
        }
        let heart=mine+V3(0,tall*0.5,0)
        if pulse+shine>0.01 {lamps.append(Lamp(at:heart+V3(0,0,0.9),reach:3,color:c.tone*(0.7*pulse+0.8*shine),size:0.4))}
        // A flash from inside when it bursts, then sparks between the shards.
        if style == .broken {
            lamps.append(Lamp(at:heart,reach:4.5,color:blend(c.tone,V3(1,1,1),0.3)*(1.5*crack),size:0.3))
            spark(heart,tall*0.30,blend(c.tone,V3(1,1,1),0.3)*(0.55*max(0,crack-0.35)))
            for h in c.of(4) {
                for i in 0..<60 {
                    let l=(0..<5).map{Played.luck(h.start*3.3+Double(i),$0)},a=Float(i)*2.39996,y=1-2*(Float(i)+0.5)/60,r=sqrt(1-y*y),age=Float(h.age)
                    let far=tall*(0.25+0.95*l[0])*(1-exp(-age*3.4))*force,fade=exp(-age*(0.7+l[1]))*(1-smooth(0,1,Float(h.after)))
                    spark(heart+V3(cos(a)*r,y,sin(a)*r)*far-V3(0,0.10*age*age*l[2],0),0.006+0.010*l[3],blend(c.tone,V3(1,0.95,0.85),l[4])*(4.5*h.v*fade))
                }
            }
        }
    }
}
extension Project {
    static func exhibitDemo()->Project {
        var n=[(Int,Double,Double,Double)]()
        func at(_ bar:Double,_ list:[(Int,Double,Double,Double)]) {for x in list {n.append((x.0,bar*4+x.1,x.2,x.3))}}
        at(0,[(0,0,0.5,1),(0,1,0.5,0.7),(0,2,0.5,1),(1,3,1,1)]);at(1,[(0,0,0.5,1),(2,0,1.5,1),(0,2,0.5,0.8),(2,2,0.5,0.8),(2,3,0.5,1)])
        at(2,[(11,0,1.5,1),(0,1,0.5,0.8),(5,2,2,1)]);at(3,[(0,0,0.5,1),(3,0,1.8,1),(4,2.5,1,1)])
        at(4,[(6,0,3.5,1),(0,0,0.5,1),(0,1,0.5,0.8),(1,2,1,0.9)]);at(5,[(8,0,1.8,1),(1,1,1,0.8),(9,2,2,1),(0,2,0.5,1),(0,3,0.5,0.8)])
        at(6,[(7,0,3.5,1),(0,0,0.5,1),(10,2,1.8,1),(0,2,0.5,0.9)]);at(7,[(5,0,2,1),(11,0,2,1),(1,1,1,1),(4,2.5,1.2,1),(0,2.5,0.5,1)])
        return staged(exhibitID,112,8,n)
    }
}
// A neutral set for looking at one model: a dark floor, two softboxes and a
// warm key light. The camera stands back far enough to see all of it.
extension Diorama {
    static func bench(_ m:Model,turn:Float=0,tilt:Float=0.28,pose:Float=0,light on:Float=1,shine:V3 = .zero,night:Bool=false,near:Float=1)->Diorama {
        var s=Diorama()
        let size=max(m.extent.y,simd_length(SIMD2(m.extent.x,m.extent.z))*0.9),base=m.center.y-m.extent.y,k=1/max(0.001,size)
        let q=spin(turn),c=q.act(V3(m.center.x,0,m.center.z))
        var p=Prop(at:V3(-c.x,-base,-c.z)*k,size:k,turn:q)
        p.glow=V4(shine,on);p.move.x=pose
        s.sets=[Set(model:m,props:[p])]
        let tall=m.extent.y*k
        s.aim=V3(0,tall*0.98,0);s.angle=30
        s.eye=s.aim+V3(0,sin(tilt),cos(tilt))*4.6/near
        s.floor=0;s.mirror=0.5;s.groundRough=0.22;s.ground=night ? light(0x05070c):light(0x101318);s.edge=9
        s.middle=V3(0,tall,0);s.reach=2.4;s.focus=simd_length(s.eye-s.aim)
        s.cards=[Card(way:V3(-0.8,0.5,0.5),half:SIMD2(0.45,0.8),color:light(0xbcd4ff,night ? 0.6:2.6),soft:0.12),Card(way:V3(0.9,0.25,-0.5),half:SIMD2(0.18,1.0),color:light(0xffd9b0,night ? 0.7:4),soft:0.08),
                 Card(way:V3(0.05,1,-0.1),up:V3(0,0,1),half:SIMD2(0.8,0.5),color:light(0xe8f0ff,night ? 0.25:1.4),soft:0.2)]
        if night {s.sun=light(0x7fa0ff,0.5);s.top=light(0x10182c);s.horizon=light(0x0c1220);s.bottom=light(0x04060a)}
        else{s.sun=light(0xfff0dd,2.3);s.top=light(0x39465c);s.horizon=light(0x222a36);s.bottom=light(0x0b0d11)}
        s.haze=s.horizon
        return s
    }
}
func still(_ s:Diorama,_ n:Int)->CGImage? {
    guard let engine=Backlot.engine else{return nil}
    return Take.still(n){engine.encode($0,s,nil,$1)}?.makeImage()
}

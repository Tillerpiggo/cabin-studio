import simd

// Glade: a garden at night on still water. Everything in it was modelled for
// this in Blender (art/models/glade.py) and gives off light of its own. It is
// nearly dark until it is played. A note wakes one kind of plant or creature,
// which moves as far as it can, and its light falls on its neighbors.
extension Staging {
    static let glade=Staging(id:gladeID,name:"Glade",family:"Metal · Night garden",note:"A garden that wakes up",
        pads:["Lanterns","Ferns","Mushrooms","Lotus","Reeds","Jellyfish","Manta","Fireflies","Rain","Eclipse","Aurora","Bubbles","Off"],
        looks:["Midnight","Ember","Abyss"],
        lookHints:["A blue night before an eclipse","The last light of a red evening","Deep green water with light from above"],
        dials:["Bloom","Glow","Breeze","Distance"],
        hints:["How far plants open and creatures jump","How much light everything gives off","How fast water, leaves and creatures move","How far away you stand","Brightness"],
        color:4,tail:5,ahead:0.6,
        presets:[("Campfire",[1.1,1.3,0.6,0.9],1),("Under water",[1.2,1,0.7,1.1],2),("Close up",[1,0.9,0.8,0.62],0),("Storm",[1.5,1.2,1.5,1.15],0)],
        still:9.4,set:Diorama.glade,demo:Project.gladeDemo)
}
private struct Mood {
    var lantern,fern,cap,lotus,reed,jelly,manta,fly,low,high:V3
    var top,horizon,bottom,haze,moon:V3
    var key:V3
}
private let moods=[
    Mood(lantern:light(0xff86cf),fern:light(0x6dffc4),cap:light(0xb45cff),lotus:light(0xffa8dc),reed:light(0xffb35a),jelly:light(0x74bcff),manta:light(0x2fc4ff),fly:light(0xffd35e),low:light(0x27f5a4),high:light(0x8a4dff),
         top:light(0x03060f),horizon:light(0x15324a),bottom:light(0x010206),haze:light(0x10263a),moon:light(0xffdcb0),key:light(0xffd2a6,1.0)),
    Mood(lantern:light(0xffa24e),fern:light(0xffd36b),cap:light(0xff4f58),lotus:light(0xffb07c),reed:light(0xff7b3d),jelly:light(0xff9a72),manta:light(0xff6a4a),fly:light(0xffd27a),low:light(0xff8a3c),high:light(0xd13a78),
         top:light(0x0c0716),horizon:light(0x5e1f22),bottom:light(0x050305),haze:light(0x3c1520),moon:light(0xffc9a0),key:light(0xff9a6a,1.0)),
    Mood(lantern:light(0x7dffd8),fern:light(0xa4ff8c),cap:light(0x35d6c4),lotus:light(0xc8fff0),reed:light(0x62ffb0),jelly:light(0x6af0ff),manta:light(0x35c8ff),fly:light(0xd8ffb0),low:light(0x2affc0),high:light(0x2a7bff),
         top:light(0x0a3f4c),horizon:light(0x052630),bottom:light(0x010608),haze:light(0x062a34),moon:light(0xb8fff0),key:light(0x86f0e8,1.1))]

extension Diorama {
    static func glade(_ c:Cue)->Diorama? {
        var s=Diorama()
        let m=moods[c.look],shine=c.weight,grow=c.size
        // The voice color is the one that lanterns have.
        let lamp=blend(m.lantern,c.tone*1.1,0.35)
        func sway(_ x:Float,_ z:Float)->Float {0.07*sin(c.turn(8)+x*1.3+z)+0.035*sin(c.turn(5,0.3)+x*2.9)}
        let gust=c.hit(4,1.2)*0.35+c.hold(8,rise:0.3)*0.05

        // Where we stand: close to the water, on a slow crane. The camera leans
        // over to whoever is playing, and looks sharply at them.
        let kick=c.any(0.22),far=blend(0.55,1.0,clamp(c.spread,0,1.5)),crane=c.turn(64)
        let rise=c.hold(9,rise:1.9,fall:3.2),dawn=c.hold(9,rise:0.9,fall:3)*shine
        var lean=V3.zero,look=V3.zero,sharp=V3(0,0.4,-0.1)*0.35,all:Float=0.35
        for (pad,eye,aim,at) in [(0,V3(0.45,0.10,-1.0),V3(0.55,0.10,0),V3(1.2,1.2,-0.9)),(1,V3(-0.25,-0.22,-1.5),V3(-0.10,-0.42,0),V3(-0.6,0.6,-0.7)),
                                 (2,V3(-0.95,-0.20,-1.7),V3(-0.95,-0.38,0),V3(-1.6,0.8,-0.6)),(3,V3(0.05,-0.20,-1.75),V3(0.05,-0.80,0),V3(0.1,0.2,1.18)),
                                 (4,V3(-0.60,-0.10,-0.7),V3(-0.75,0.05,0),V3(-2.2,1.2,-1.1)),(5,V3(0.10,-0.35,-0.9),V3(0,0.62,0),V3(0,2,-1)),
                                 (6,V3(0.10,0,0),V3(0,0.45,0),V3(0,2.2,-3)),(7,V3(0,0.10,-0.6),V3(0,-0.12,0),V3(0,0.7,0)),(8,V3(-0.10,0.55,0.2),V3(0,-0.32,0),V3(0,0,1)),
                                 (9,V3(0,0.05,0.35),V3(0.12,0.38,0),V3(0.8,3,-9)),(10,V3(0,-0.15,0.3),V3(0,0.75,0),V3(0,2,-3)),(11,V3(0.15,0,-0.3),V3(0,0.15,0),V3(0,0.8,0))] {
            let w=c.hold(pad,rise:1.1,fall:2.0)
            lean+=eye*w;look+=aim*w;sharp+=at*w;all+=w
        }
        // Several at once pull it in different directions.
        let several=max(1,all-0.35)
        lean/=several;look/=several;lean.z+=0.75*min(1.4,several-1)
        s.eye=V3(0.70*sin(crane),0.74+0.26*sin(crane+1.1),(5.0-0.35*cos(crane*2))*far-0.06*kick)+lean
        s.aim=V3(0.10*sin(crane),0.28+0.80*far,0)+look;s.angle=41
        s.lean=0.014*sin(c.turn(40,0.1))
        s.focus=simd_length(s.eye-sharp/all);s.aperture=0.013
        s.beat=Float(c.beat);s.seconds=Float(c.beat*60/c.tempo)
        // The moon is under the water. A note lifts it out, and its light comes
        // over the garden from behind.
        let moon=V3(1.45-0.65*rise,-2.0+6.4*rise,-13),size:Float=1.55
        let from=simd_normalize(moon+V3(0.6,2.2,3))
        s.key=c.look==2 ? simd_normalize(V3(0.55,0.62,-0.52)):from
        s.sun=m.key*(0.22+3.6*dawn);s.glare=c.look==2 ? 0.6:0.05;s.softness=0.09;s.middle=V3(0,0.4,0);s.reach=4.2
        s.top=m.top;s.horizon=m.horizon*(0.55+0.65*dawn);s.bottom=m.bottom;s.haze=m.haze*(0.55+0.95*dawn);s.thick=c.look==2 ? 0.075:0.036;s.clear=3.4;s.settle=0.42
        s.cards=[Card(way:from,half:SIMD2(0.8,0.5),color:m.key*(0.14+1.3*dawn),soft:1.1,floor:false),Card(way:V3(-0.9,0.45,0.35),half:SIMD2(0.5,0.7),color:blend(m.high,m.horizon,0.6)*0.30,soft:0.4)]
        s.floor=0;s.ground=m.bottom*0.35;s.groundRough=0.10;s.mirror=0.85;s.ripple=0.20;s.edge=60
        s.drift=c.stroll(48,1.6)
        s.stars=c.look==2 ? 0:1.0-0.55*dawn;s.twinkle=c.turn(16);s.dust=c.look==1 ? 0.35:0.45
        s.low=m.low;s.high=m.high;s.wave=c.turn(32);s.aurora=1.55*c.hold(10,rise:0.10,fall:3)*shine
        s.bloom=1.15;s.vignette=0.30;s.grain=0.25;s.exposure=1.08

        if c.look != 2 {
            // A dark world in front of its sun, in a ring that has come apart.
            // While it is held up, the pieces find their places and light runs round.
            var p=Prop(at:moon,size:size,turn:spin(c.turn(128)))
            p.tint=V4(m.top*2+V3(0.03,0.03,0.04),1)
            s.add("moon",[p],shadow:false)
            // The sun stands right behind it from where we are, and only its rim
            // shows: a crescent at first, all of it once it is up.
            let glow=m.moon*(0.10+1.15*dawn),ray=simd_normalize(moon-s.eye),back=moon+ray*1.6,grown=size*(1+1.6/simd_length(moon-s.eye))
            s.spark(back+V3(-0.05,0.06,0)*(1-rise),grown*(1.018+0.012*dawn),m.moon*(0.8+5*dawn),.disc)
            s.spark(back+ray*0.1,size*(1.20+0.10*dawn),glow*0.9);s.spark(back+ray*0.2,size*(2.0+0.9*dawn),glow*0.22)
            // The corona: long and short rays that stream away from it.
            for i in 0..<44 where dawn>0.004 {
                let l=(0..<3).map{Played.luck(Double(i)*2.17,$0)},a=(Float(i)+0.5*l[0])/44*Float(tau),long=size*(1.25+(0.35+1.0*l[1]*l[1])*(0.8+0.2*sin(c.turn(8)*Float(1+i%3)+l[2]*6)))
                let way=V3(cos(a),sin(a),0),root=back
                s.beam(root+way*size*0.97,root+way*long*(0.75+0.45*dawn),0.10,0.03,m.moon*(0.34*dawn),fade:2.4)
            }
            // The ring lies in the water in pieces.
            let since=Float(c.of(9).last?.age ?? 0),down=spin(-1.50,V3(1,0,0)),tilt=spin(0.42,V3(1,0,0))*spin(-0.30,V3(0,1,0))
            var pieces=[Prop]()
            for k in 0..<3 {
                let r=size*(1.42+0.36*Float(k)),way:Float=k%2==0 ? 1:-1,round=way*(c.turn(k==1 ? 96:64,Double(k)*0.21)+since*0.16*rise)
                for i in 0..<10 {
                    let l=(0..<5).map{Played.luck(Double(k*17+i)*1.71,$0)},a=Float(i)/10*Float(tau)+round
                    // One after the other they stand up and close the gaps.
                    let own=c.hold(9,rise:1.1,fall:2.2,late:Double(0.12*Float(k)+0.5*l[0])),loose=1-own
                    let plane=simd_slerp(down,tilt,own),body=plane*spin(-a,V3(0,0,1))*spin(loose*(0.10*sin(c.turn(12)+l[1]*6)+0.5*(l[2]-0.5)*4*own),V3(1,0,0))
                    let middle=blend(V3(moon.x,-0.45,moon.z),moon,own)
                    // The model turns around the middle of its ring.
                    let out=body.act(V3(0,r*(1+0.10*loose*(0.4+l[4])),0))
                    var x=Prop(at:middle+out-body.act(V3(0,r,0)),size:r,turn:body)
                    let run=(a/Float(tau)-c.turn(8)/Float(tau)*way*2).truncatingRemainder(dividingBy:1),pulse=pow(0.5+0.5*cos(Float(tau)*run),6)
                    x.tint=V4(blend(V3(1,1,1),m.moon,0.4)*1.2,1);x.glow=V4(m.moon*(0.16+0.10*pulse+own*dawn*(1.5+3.5*pulse)),0.4)
                    pieces.append(x)
                }
            }
            s.add("arc",pieces,shadow:false)
            s.lamps.append(Lamp(at:V3(0.6,3.9,-5.6),reach:6.5,color:m.moon*(0.3+7*dawn),size:0.6))
        }else{
            // Shafts of light from the surface.
            for i in 0..<7 {
                let x=Float(i)*0.9-2.9+0.25*sin(c.turn(24)+Float(i)),k=0.5+0.5*sin(c.turn(12)*Float(1+i%3)+Float(i)*2.1)
                s.beam(V3(x+1.4,5.2,-3.4),V3(x-0.5,-0.2,-2.0),0.10,0.42,m.moon*(0.012+0.085*dawn+0.014*k),fade:1.6)
            }
        }

        // Ground: stones with moss, lily pads, and reeds that frame the picture.
        func plain(_ p:V3,_ size:Float,_ turn:Float,_ on:Float=0.4)->Prop {var q=Prop(at:p,size:size,turn:spin(turn));q.glow=V4(0,0,0,on);return q}
        s.add("stone",[plain(V3(-1.55,-0.06,-0.55),0.95,0.4),plain(V3(1.62,-0.10,-0.95),1.05,2.3),plain(V3(0.35,-0.12,-3.1),0.8,4.0),plain(V3(-2.5,-0.10,-2.9),1.1,1.2),plain(V3(3.1,-0.12,-3.2),1.2,5.1)])
        s.add("pads",[plain(V3(0.10,0.004,1.15),0.72,0.2),plain(V3(-0.95,0.004,0.75),0.42,2.6),plain(V3(1.05,0.004,0.35),0.36,4.2),plain(V3(-0.2,0.004,-1.5),0.6,1.1)].map{
            var q=$0;q.glow=V4(m.fern*(0.03+0.30*c.hold(3)),0.3);return q})

        // Reeds. Their seeds light up and some fly off.
        let seed=c.hold(4,rise:0.05,fall:1.5)*shine
        s.add("reeds",[(V3(-2.45,-0.05,-1.1),1.0,0.3),(V3(2.55,-0.05,-1.5),1.1,1.7),(V3(2.05,-0.10,2.1),0.95,3.0),(V3(-1.95,-0.12,2.3),0.80,4.4),(V3(-0.75,-0.05,-3.6),1.0,5.2),(V3(1.2,-0.05,-4.2),1.15,0.9)].enumerated().map{i,r in
            var p=Prop(at:r.0,size:Float(r.1),turn:spin(Float(r.2)))
            p.move.y=sway(r.0.x,r.0.z)*1.5+gust*(1.1+0.5*Played.luck(Double(i)));p.glow=V4(m.reed*3.2*seed,0.08+0.95*seed)
            // Light shoots up from the roots and sets the seeds alight.
            if let n=c.of(4).last {let a=Float(max(0,n.age-0.06*Double(i))),lit:Float=9*exp(-a*1.3);p.run=V4(a*2.6,0.06,lit,0)}
            return p})
        for n in c.of(4) where n.after<4 {
            for i in 0..<34 {
                let l=(0..<5).map{Played.luck(n.start*3.1+Double(i),$0)},age=Float(n.age),root=[V3(-2.45,1.2,-1.1),V3(2.55,1.3,-1.5),V3(-0.75,1.2,-3.6),V3(2.05,1.0,2.1)][i%4]
                let go=max(0,age-0.35)*(0.35+0.5*l[0]),up=root+V3((l[1]-0.5)*0.3+go*(0.8+0.5*sin(age*2+l[2]*6)),(l[3]-0.5)*0.5+0.30*go*(0.4+l[4])+0.06*sin(age*5+l[0]*9),(l[2]-0.5)*0.3+0.25*go)
                let seen:Float=smooth(0.35,0.42,age),fade:Float=exp(-max(0,age-0.35)*0.75)
                let glow:V3=m.reed*3.2*n.v*shine
                s.spark(up,0.014+0.012*l[4],glow*seen*fade)
            }
        }

        // Mushrooms on the left stone. They shoot up to twice their height and
        // puff out spores.
        let cap=c.hold(2,rise:0.02,fall:1.6)*shine,up=c.hold(2,rise:0.13,fall:2.2)*grow
        let since=Float(c.of(2).last?.age ?? 99),spring=0.20*exp(-since*3.2)*sin(since*13)*min(1,up*2)
        for (i,(p,size,turn)) in [(V3(-1.60,0.24,-0.62),Float(0.80),Float(0.2)),(V3(1.98,0.22,-0.62),0.46,2.2),(V3(-2.55,0.24,-2.95),0.9,4.0)].enumerated() {
            let wide=size*(0.62+0.55*up-0.5*spring),high=size*(0.60+0.85*up+spring)
            var q=Prop(at:p,sizes:V3(wide,high,wide),turn:spin(turn))
            q.glow=V4(blend(m.cap,V3(1,0.75,1),0.12)*1.45*cap,0.10+0.9*cap);q.move.y=sway(p.x,p.z)*0.12
            s.add("caps",[q])
            if cap>0.01,i<2 {s.lamps.append(Lamp(at:p+V3(0.02,0.62*high,0.42*wide),reach:3.0,color:m.cap*0.95*cap,size:0.12))}
        }
        for n in c.of(2) {
            for i in 0..<46 {
                let l=(0..<5).map{Played.luck(n.start*5.7+Double(i),$0)},a=Float(i)*2.39996,age=Float(n.age),first=i%4 != 3
                let root=first ? V3(-1.58,0.30+0.84*(0.60+0.85*up),-0.60):V3(1.98,0.24+0.46*(0.60+0.85*up),-0.62),wide=(first ? 0.34:0.20)*(0.7+0.5*l[0]),out=wide+0.55*(1-exp(-age*1.6))*(0.3+l[1])
                let p=root+V3(cos(a)*out,-0.10+0.9*l[2]*age*0.5-0.05*age*age+0.05*sin(age*3+l[3]*6),sin(a)*out)
                let cap:V3=blend(m.cap,V3(1,0.9,1),0.35),fade:Float=exp(-age*1.0),seen:Float=smooth(0,0.06,age)
                let glow:V3=cap*3.0*n.v*shine
                s.spark(p,0.009+0.010*l[4],glow*fade*seen)
            }
        }

        // Ferns uncurl, and beads of light run up them.
        for (i,(p,size,turn)) in [(V3(-0.82,0.10,-0.75),Float(1.02),Float(0.5)),(V3(1.02,0.10,-0.62),0.82,2.6),(V3(-2.1,0.14,-0.35),0.70,1.8),(V3(0.42,0.12,-3.0),1.0,0.4)].enumerated() {
            let late=Double(i)*0.10,open=min(1,c.hold(1,rise:0.42,fall:2.6,late:late)*(0.6+0.45*grow)),on=c.hold(1,rise:0.05,fall:2,late:late)*shine
            var q=Prop(at:p,size:size*(0.74+0.50*open),turn:spin(turn))
            q.move=V4(0.5*(0.06+0.94*open),sway(p.x,p.z)*0.6+0.10*open,0,0)
            q.glow=V4(m.fern*2.6*on,0.09+0.75*on)
            if let n=c.of(1).last {let a:Double=max(0,n.age-late),lit:Float=1.8*Float(exp(-a*0.9));q.run=V4(Float(a)*2.0,0.10,lit,0)}
            s.add("fern",[q])
            if on>0.02,i<2 {s.lamps.append(Lamp(at:p+V3(0.10,0.85*size,0.20),reach:2.4,color:m.fern*0.42*on,size:0.15))}
        }

        // Lanterns: each lights its five flames in a row, from the stem out.
        let bulbs=[V3(0.42,1.33,0.10),V3(0.57,1.33,-0.10),V3(0.72,1.25,0.10),V3(0.86,1.13,-0.10),V3(0.94,1.10,0)]
        for (i,(p,size,turn)) in [(V3(1.78,0.18,-1.05),Float(1.16),Float.pi+0.25),(V3(-2.75,0.20,-2.6),1.25,Float(0.15)),(V3(3.2,0.20,-3.3),1.3,Float.pi-0.3)].enumerated() {
            let late=Double(i)*0.07,on=c.hold(0,rise:0.02,fall:1.8,late:late)*shine,age=Float((c.of(0).last?.age ?? 99)-late),q=spin(turn)
            // They hang their heads until they are lit.
            let bend=sway(p.x,p.z)*0.5+0.20*(1-min(1,on*1.4))+0.13*grow*c.hit(0,0.7,late:late)*sin(age*9)
            var a=Prop(at:p,size:size,turn:q)
            a.move.y=bend;a.glow=V4(lamp*2.3*on,0.05+0.95*on);a.run=V4(age*7-0.02,0.14,1.4*exp(-max(0,age)*2.5),0)
            s.add("lantern",[a])
            if i<2 {
                for (k,b) in bulbs.enumerated() where k%2==0 || i==0 {
                    let come=smooth(Float(k)/4-0.14,Float(k)/4+0.10,age*7),rest:Float=0.010
                    let h=b.y,at=V3(b.x+bend*h*h*0.5,b.y,b.z)
                    s.lamps.append(Lamp(at:p+q.act(at*size),reach:3.2,color:lamp*(rest+0.72*on*come)*(k==4 ? 1.5:1),size:0.08))
                }
            }
        }

        // The lotus opens on the water in front, with gold inside.
        for (i,(p,size,turn)) in [(V3(0.10,0.015,1.18),Float(0.60),Float(0.2)),(V3(-0.93,0.010,0.78),0.36,1.4),(V3(1.03,0.010,0.38),0.30,2.8)].enumerated() {
            // It keeps opening for as long as the note lasts, and folds after it.
            let late=Double(i)*0.12,quick=c.hold(3,rise:0.5,fall:2.0,late:late),slow=c.hold(3,rise:3.0,fall:1.6,late:late)
            let open=min(1,(0.36*quick+0.64*slow)*(0.55+0.5*grow)),on=c.hold(3,rise:0.04,fall:2.0,late:late)*shine
            var q=Prop(at:p+V3(0,0.006*sin(c.turn(6)+Float(i)*2),0),size:size*(0.82+0.62*open),turn:spin(turn+0.05*sin(c.turn(16)+Float(i))))
            q.move.x=0.5*(0.10+0.90*open);q.glow=V4(blend(m.lotus,V3(1,0.55,0.35),0.25)*0.55*on*(0.75+0.6*slow),0.07+1.5*on)
            s.add("lotus",[q])
            if on>0.02 || i==0 {s.lamps.append(Lamp(at:p+V3(0,0.30*size,0.05),reach:1.9,color:blend(m.lotus,V3(1,0.58,0.18),0.75)*(0.006+0.42*on)*size*1.6,size:0.10))}
            for n in c.of(3) where n.age>=late {s.ring(p.x,p.z,Float(n.age-late),0.34*n.v*size)}
        }
        for n in c.of(3) {
            for i in 0..<26 {
                let l=(0..<4).map{Played.luck(n.start*2.3+Double(i),$0)},age=Float(n.age)-0.10-0.5*l[3],a=Float(i)*2.39996
                if age>0 {s.spark(V3(0.10+cos(a+age)*(0.05+0.16*age*l[0]),0.16+0.42*age*(0.5+l[1])*exp(-age*0.2),1.18+sin(a+age)*(0.05+0.16*age*l[2])),0.007+0.007*l[0],light(0xffcf6a,3.4)*n.v*shine*smooth(0,0.15,age)*exp(-age*0.8))}
            }
        }

        // Jellyfish swim in the air. One squeeze of the bell for every hit.
        func swim(_ at:Double)->Float {Float(at<0 ? 0:1-exp(-at*1.5)*(1+at*0.9))}
        for (i,(p,size,late)) in [(V3(0.02,1.92,-1.0),Float(0.66),0.0),(V3(-1.75,2.55,-3.3),0.52,0.14),(V3(1.35,2.95,-4.6),0.50,0.26)].enumerated() {
            let on=c.hold(5,rise:0.03,fall:1.8,late:late)*shine,k=Float(i)
            // Every hit adds one whole squeeze, so it ends where it began.
            let extra=c.of(5).reduce(Float(0)){$0+swim($1.age-late)},rise=c.of(5).reduce(Float(0)){let a=Float(max(0,$1.age-late));return $0+$1.v*a*exp(-a*0.85)}
            let lift=0.85*grow*min(1.5,rise)*size
            // They make room for the moon.
            var q=Prop(at:p+V3((i==2 ? 0.9:-1.15)*rise+0.12*sin(c.turn(32,0.2)+k*2),0.10*sin(c.turn(8,0.1)+k*1.7)+lift,0.1*cos(c.turn(24)+k)),size:size*(0.86+0.26*on),turn:spin(c.turn(64)+k,V3(0,1,0))*spin(0.16*sin(c.turn(16)+k),V3(0,0,1)))
            q.move.x=(c.turn(8,Double(k)*0.31)/Float(tau)+extra).truncatingRemainder(dividingBy:1)
            q.glow=V4(blend(m.jelly,c.partner,i==1 ? 0.7:0.15)*(0.025+1.9*on),0.10+1.15*on);q.tint=V4(1,1,1,0.40+0.60*on)
            s.add("jelly",[q],shadow:false)
            if i==0 {s.lamps.append(Lamp(at:q.place+V3(0,-0.15,0),reach:4,color:m.jelly*(0.02+1.35*on),size:0.35))}
        }

        // Mantas: one far away at rest, and one for each note that sweeps past.
        var rays=[Prop]()
        do {
            let a=c.turn(64,0.1)
            var q=Prop(at:V3(3.2*cos(a)-0.8,3.9+0.3*sin(c.turn(32)),-8+2.0*sin(a)),size:0.62,turn:spin(-a,V3(0,1,0))*spin(0.35,V3(0,0,1)))
            q.move.x=c.turn(6)/Float(tau);q.glow=V4(m.manta*0.22,0.3);rays.append(q)
        }
        for n in c.of(6).suffix(5) {
            let age=Float(n.age),u=age/5.5
            if u>=1 {continue}
            // Out of the haze on one side, banked in front of the moon so that all
            // of it can be seen, and close by overhead on the other.
            let side:Float=n.luck()<0.5 ? -1:1,v=1-(1-u)*(1-u)*0.55-(1-u)*0.45
            func path(_ v:Float)->V3 {V3(side*(3.3-6.6*v)+0.45,1.35+1.45*sin(v*2.6)+0.2*(n.luck(1)-0.5),-5.2+7.4*v-0.6*v*v)}
            let at=path(v),way=simd_normalize(path(v+0.02)-at),turn=(v-0.48)/0.24,bank=side*(0.15+1.05*exp(-turn*turn))
            let q0=simd_quatf(from:V3(0,0,-1),to:way)
            var q=Prop(at:at,size:1.25*(0.8+0.25*grow),turn:q0*spin(bank,V3(0,0,1)))
            let left:Float=1-smooth(0.8,1,u)
            q.move.x=(age*0.55).truncatingRemainder(dividingBy:1);q.glow=V4(m.manta*2.8*n.v*shine*left,1)
            rays.append(q)
            let come:Float=smooth(0,0.1,u),go:Float=1-smooth(0.75,1,u)
            let below:V3=at+V3(0,-0.1,0),glow:V3=m.manta*0.9*n.v*shine
            s.lamps.append(Lamp(at:below,reach:3,color:glow*come*go,size:0.4))
            for i in 0..<40 {
                let back=Float(i)*0.012,l=Played.luck(n.start+Double(i),3),w=v-back
                if w>0 {
                    let off=V3((l-0.5)*1.3,(Played.luck(n.start+Double(i),4)-0.5)*0.25,0.2),fade:Float=exp(-Float(i)*0.07)
                    let glow:V3=m.manta*2.2*n.v*shine
                    s.spark(path(w)+off,0.010+0.012*l,glow*fade*(1-u))
                }
            }
        }
        s.add("ray",rays)

        // Fireflies: a few at rest, a swarm on the note.
        for i in 0..<20 {
            let l=(0..<8).map{Played.luck(Double(i)*1.37,$0)},a=c.turn(32)
            func h(_ k:Int)->Float {Float(1+Int(l[k]*3.99))}
            let p=V3((l[0]-0.5)*5.4+0.35*sin(h(3)*a+l[5]*6.3),0.15+1.5*l[1]+0.18*sin(h(4)*a+l[6]*6.3),(l[2]-0.62)*4.6+0.35*cos(h(5)*a+l[7]*6.3))
            let blink=pow(max(0,sin(c.turn(8)*h(6)+l[3]*6.3)),3)
            s.spark(p,0.010,m.fly*(0.06+1.5*blink)*(0.55+0.45*shine))
        }
        // They fly as one ribbon that curls up over the water, each with a short
        // trail, and scatter in the end.
        for n in c.of(7) {
            let side:Float=n.luck()<0.5 ? -1:1,age=Float(n.age),lead=age*1.15+0.55,lift=0.30+0.30*n.luck(1),wide=1.45*(0.75+0.3*grow)
            func way(_ t:Float)->V3 {
                let a=t*1.55
                return V3(side*wide*cos(a)*(1-0.10*t),lift+0.34*t+0.14*sin(a*1.7),0.35-0.95*sin(a))
            }
            let gone=1-smooth(3,5,Float(n.after)),many=64
            for i in 0..<many {
                let l=(0..<5).map{Played.luck(n.start*1.9+Double(i),$0+5)},u=Float(i)/Float(many),lag=1.55*pow(u,1.25)
                if lead-lag<0 {continue}
                // Two streams wind around each other. They swing apart between
                // the beats and snap together on them.
                let far=Float(n.start+n.age).truncatingRemainder(dividingBy:1),apart=(1-exp(-far*7))*(1-smooth(0.72,1,far))
                let loose=0.018+0.035*l[0]+0.05*max(0,lag-0.7)+0.05*max(0,age-2)*l[4]
                let shimmer=0.70+0.30*sin(age*(7+5*l[1])+l[2]*6.3)
                for k in 0..<5 {
                    let back=Float(k)*0.045,t=lead-lag-back,b=t*6.5+Float(i%2)*Float.pi,ring=0.03+0.17*apart
                    if t<0 || age<back*0.6 && lag>0.55 {continue}
                    let round=V3(cos(b)*ring,sin(b)*ring,sin(b)*ring*0.6),off:V3=V3(l[1],l[2],l[4])-0.5,p=way(t)+round+off*2*loose
                    s.spark(V3(p.x,max(0.03,p.y),p.z),(0.013+0.010*l[3])*(1-0.15*Float(k)),blend(m.fly,V3(1,0.42,0.12),Float(k)*0.2)*(4.6*n.v*shine*shimmer*gone*exp(-age*0.30)*pow(0.55,Float(k))))
                }
            }
            let heart=way(lead-0.12)
            let quick:Float=exp(-age*2.4),slow:Float=exp(-age*0.75)
            let near:V3=m.fly*1.5*n.v*shine,broad:V3=m.fly*1.0*n.v*shine
            s.spark(heart,0.11,near*quick)
            s.lamps.append(Lamp(at:heart,reach:3.2,color:broad*slow*gone,size:0.3))
        }

        // Rain: the first drop of every note lands exactly on it, and a slanting
        // shower follows for as long as it lasts.
        for n in c.strikes where n.pad==8 {
            let cool=V3(0.65,0.88,1)*shine,long=Float(min(6,n.long)),many=170+Int(long*70)
            for i in 0..<many {
                let l=(0..<4).map{Played.luck(n.start*4.3+Double(i),$0+11)},first=i==0
                let z=first ? 0.6+0.6*l[1]:2.3-8.5*l[1]*l[1],x=first ? (l[0]-0.5)*1.6:(l[0]-0.5)*(2.2+0.95*(4.6-z))
                let age=Float(n.age)-(first ? 0:Float(i)/Float(many)*(long+0.45)+0.10*l[2])
                if age<0 {
                    let y = -age*7.5,tall:Float=first ? 0.46:0.20+0.22*l[3]
                    if y<4.8 {s.beam(V3(x+0.20*y,y,z),V3(x+0.20*(y+tall),y+tall,z),first ? 0.0052:0.0026,0.0012,cool*(first ? 2.4:0.9+0.9*l[3])*n.v,fade:1.6)}
                    continue
                }
                if first || i%14==0 {s.ring(x,z,age,(first ? 0.46:0.22)*n.v,speed:0.62,fade:1.1)}
                if age>1.4 {continue}
                // A crown jumps up where it hits, and a ring of light goes out.
                if age<0.42 {
                    for k in 0..<(first ? 6:2) {
                        let a=Float(k)*(first ? 1.047:3.1)+l[0]*6,h=(first ? 0.95:0.62)*age-2.6*age*age
                        if h>0 {s.spark(V3(x+cos(a)*age*0.35,h,z+sin(a)*age*0.35),first ? 0.010:0.006,cool*(first ? 2.6:1.5)*n.v*(1-age/0.42))}
                    }
                    s.spark(V3(x,0.02,z),first ? 0.16:0.035,cool*(first ? 2.0:1.6)*n.v*exp(-age*(first ? 5:9)))
                }
                if first {
                    s.circle(V3(x,0.012,z),0.03+0.62*age,0.0045,cool*2.2*n.v*exp(-age*1.9),64)
                    s.circle(V3(x,0.012,z),0.02+0.40*age,0.0030,cool*1.0*n.v*exp(-age*2.4),48)
                }else if z>0 && i%2==0 {s.circle(V3(x,0.010,z),0.02+0.30*age,0.0022,cool*0.9*n.v*exp(-age*3.2),20)}
                if first {s.lamps.append(Lamp(at:V3(x,0.25,z),reach:2.2,color:V3(0.7,0.85,1)*0.5*n.v*exp(-age*4),size:0.2))}
            }
        }

        // Bubbles rise off the water, shine like soap and burst.
        var soap=[Prop]()
        for n in c.of(11) {
            for i in 0..<14 {
                let l=(0..<6).map{Played.luck(n.start*6.1+Double(i),$0+17)},age=Float(n.age)-(i<3 ? 0:0.9*l[5]),life=2.2+2.4*l[0]
                if age<0 {continue}
                let x=(l[1]-0.5)*3.4,z=1.3-3.0*l[2],size=(0.12+0.34*l[3]*l[3])*(0.75+0.45*grow)
                let at=V3(x+0.10*sin(age*2.2+l[4]*6),0.02+0.62*age*(0.7+0.5*l[4]),z)
                if age<life {
                    let pop=smooth(0,0.18,age),wob=0.07*exp(-age*1.5)*sin(age*17)
                    var q=Prop(at:at,sizes:V3(size*(1+wob),size*(1-wob),size*(1+wob))*pop,turn:spin(age+l[1]*6))
                    q.tint=V4(blend(m.jelly,V3(1,1,1),0.6)*2.6*shine,1);q.glow=V4(0,0,0,1);soap.append(q)
                    if i<5 {s.lamps.append(Lamp(at:at,reach:1.8,color:blend(m.jelly,V3(1,0.85,1),0.6)*0.10*n.v*shine,size:0.2))}
                    s.ring(x,z,age,0.20*n.v*size*4)
                }else if age-life<0.35 {
                    let b=age-life
                    for k in 0..<9 {let a=Float(k)*0.698;s.spark(at+V3(cos(a),sin(a),0)*(size*0.5+b*0.35)-V3(0,b*b*0.9,0),0.007,V3(1,1,1)*2.4*(1-b/0.35))}
                }
            }
        }
        s.add("bubble",soap,shadow:false)
        s.lamps=s.lamps.filter{simd_reduce_max($0.color)>0.004}
        return s
    }
}
extension Prop {var place:V3 {V3(x.w,y.w,z.w)}}

extension Project {
    // One silent visual track over muted drums, as the other demos have it.
    static func staged(_ id:Int,_ tempo:Double,_ bars:Int,_ notes:[(Int,Double,Double,Double)],_ change:(inout Track)->Void={_ in})->Project {
        var p=Project(),lane=Track.visual(id)
        p.name=instruments[id];p.tempo=tempo;p.bars=bars;p.version=2
        for r in 0..<3 {p.tracks[r].mute=true}
        lane.midi=Part(notes:notes.sorted{$0.1<$1.1}.map{Pitch(pitch:60+$0.0,start:$0.1,duration:$0.2,velocity:$0.3)},sound:-1)
        change(&lane);p.tracks.append(lane)
        p.makeStack([.lane(0),.lane(1),.lane(2)],name:"Drum kit")
        p.place(.lane(3),in:nil,at:0)
        return p
    }
    // The garden wakes plant by plant, the moon comes up, then all of it plays.
    static func gladeDemo()->Project {
        var n=[(Int,Double,Double,Double)]()
        func at(_ bar:Double,_ list:[(Int,Double,Double,Double)]) {for x in list {n.append((x.0,bar*4+x.1,x.2,x.3))}}
        at(0,[(0,0,1.2,1),(0,2,0.4,0.6),(0,2.5,0.8,0.9)]);at(1,[(1,0,2.2,1),(8,2,1.8,1)])
        at(2,[(2,0,0.4,1),(2,0.75,0.4,0.8),(5,1.5,1,1),(2,2.5,0.4,1),(5,3,0.8,0.9)]);at(3,[(3,0,2.8,1),(7,1,2,1),(4,2.5,1.2,1)])
        at(4,[(9,0,7,1),(6,1,2,1),(0,2.5,0.5,0.7)]);at(5,[(1,0,1.5,0.9),(8,1.5,1.2,0.8),(5,2,1,1),(2,3,0.4,0.9)])
        at(6,[(11,0,2,1),(10,0,6,1),(4,1.5,1,1),(6,2.5,2,1)]);at(7,[(3,0,2.4,1),(2,0.5,0.4,0.9),(7,1,2,1),(2,1.5,0.4,1),(5,2,1,1),(0,2.5,0.5,0.8),(0,3,0.7,1)])
        return staged(gladeID,96,8,n)
    }
}

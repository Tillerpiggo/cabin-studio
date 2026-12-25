import simd

// Glade: a garden at night on still water. Everything in it was modelled for
// this in Blender (art/models/glade.py) and gives off light of its own. A note
// wakes one kind of plant or creature, whose light falls on its neighbors.
extension Staging {
    static let glade=Staging(id:gladeID,name:"Glade",family:"Metal · Night garden",note:"A garden that wakes to notes",
        pads:["Lanterns","Ferns","Mushrooms","Lotus","Reeds","Jellyfish","Manta","Fireflies","Rain","Planet","Aurora","Bubbles","Off"],
        looks:["Midnight","Ember","Abyss"],
        lookHints:["Violet and blue under a ringed planet","The last light of a red evening","Deep green water with light from above"],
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
    Mood(lantern:light(0xff86cf),fern:light(0x6dffc4),cap:light(0xb45cff),lotus:light(0xffa8dc),reed:light(0xffb35a),jelly:light(0x74bcff),manta:light(0x48b0ff),fly:light(0xffe07a),low:light(0x27f5a4),high:light(0x8a4dff),
         top:light(0x080a26),horizon:light(0x3a2468),bottom:light(0x030409),haze:light(0x33205f),moon:light(0xcdb8ff),key:light(0x9d9bff,1.0)),
    Mood(lantern:light(0xffa24e),fern:light(0xffd36b),cap:light(0xff4f58),lotus:light(0xffb07c),reed:light(0xff7b3d),jelly:light(0xff9a72),manta:light(0xff6a4a),fly:light(0xffd27a),low:light(0xff8a3c),high:light(0xd13a78),
         top:light(0x1b0d2c),horizon:light(0x7a2a2c),bottom:light(0x0a0508),haze:light(0x5a2030),moon:light(0xffc9a0),key:light(0xff9a6a,1.0)),
    Mood(lantern:light(0x7dffd8),fern:light(0xa4ff8c),cap:light(0x35d6c4),lotus:light(0xc8fff0),reed:light(0x62ffb0),jelly:light(0x6af0ff),manta:light(0x35c8ff),fly:light(0xd8ffb0),low:light(0x2affc0),high:light(0x2a7bff),
         top:light(0x0b4a58),horizon:light(0x06303c),bottom:light(0x01090c),haze:light(0x07343f),moon:light(0xb8fff0),key:light(0x86f0e8,1.1))]

extension Diorama {
    static func glade(_ c:Cue)->Diorama? {
        var s=Diorama()
        let m=moods[c.look],shine=c.weight,grow=c.size
        // The voice color is the one that lanterns have.
        let lamp=blend(m.lantern,c.tone*1.1,c.look==0 ? 0.72:0.35)
        func sway(_ x:Float,_ z:Float)->Float {0.07*sin(c.turn(8)+x*1.3+z)+0.035*sin(c.turn(5,0.3)+x*2.9)}
        let gust=c.hit(4,1.2)*0.35+c.hold(8,rise:0.3)*0.05

        // Where we stand: close to the water, drifting a little from side to side.
        let kick=c.any(0.22),far=blend(0.55,1.0,clamp(c.spread,0,1.5))
        s.eye=V3(0.42*sin(c.turn(64)),0.66+0.10*sin(c.turn(48,0.2)),5.0*far-0.06*kick)
        s.aim=V3(0.05*sin(c.turn(64)),0.30+0.78*far,0);s.angle=41
        s.lean=0.010*sin(c.turn(40,0.1))
        s.focus=simd_length(s.eye-V3(0,0.4,-0.1));s.aperture=0.012
        s.beat=Float(c.beat);s.seconds=Float(c.beat*60/c.tempo)
        // Light from the planet, behind and to the right.
        let dawn=c.hold(9,rise:0.12,fall:2)
        s.key=simd_normalize(V3(0.55,0.62,-0.52));s.sun=m.key*(1.1+2.6*dawn);s.softness=0.09;s.middle=V3(0,0.4,0);s.reach=4.2
        s.top=m.top;s.horizon=m.horizon;s.bottom=m.bottom;s.haze=m.haze*(1+0.6*dawn);s.thick=c.look==2 ? 0.075:0.038;s.clear=3.4;s.settle=0.42
        s.cards=[Card(way:V3(0.75,0.7,-0.6),half:SIMD2(0.8,0.6),color:m.key*(0.55+1.1*dawn),soft:1.1),Card(way:V3(-0.9,0.35,0.35),half:SIMD2(0.5,0.7),color:m.high*0.32,soft:0.4)]
        s.floor=0;s.ground=m.bottom*0.35;s.groundRough=0.10;s.mirror=0.82;s.ripple=0.20;s.edge=60
        s.drift=c.stroll(48,1.6)
        s.stars=c.look==2 ? 0:1.0;s.twinkle=c.turn(16);s.dust=c.look==1 ? 0.6:0.9
        s.low=m.low;s.high=m.high;s.wave=c.turn(32);s.aurora=(c.look==2 ? 0:0.025)+1.25*c.hold(10,rise:0.10,fall:3)*shine
        s.bloom=1.15;s.vignette=0.30;s.grain=0.25;s.exposure=1.05

        // The planet and its ring, far away.
        if c.look != 2 {
            // It turns under its ring, which stays tilted towards us.
            let axis=simd_normalize(V3(0.27,0.872,0.408)),tilt=simd_quatf(from:axis,to:simd_normalize(V3(0.44,0.70,0.56)))
            var p=Prop(at:V3(4.0,5.7,-13.5),size:1.42,turn:tilt*spin(c.turn(128),axis))
            p.tint=V4(blend(V3(1,1,1),m.moon,0.5)*1.3,1)
            s.sets=[];s.add("planet",[p],shadow:false)
            s.lamps.append(Lamp(at:V3(1.0,8.2,-10.5),reach:9,color:m.moon*(16+34*dawn),size:0.6))
            s.spark(V3(4.0,5.7,-14.5),2.1,m.moon*(0.05+0.55*dawn))
        }else{
            // Shafts of light from the surface.
            for i in 0..<7 {
                let x=Float(i)*0.9-2.9+0.25*sin(c.turn(24)+Float(i)),k=0.5+0.5*sin(c.turn(12)*Float(1+i%3)+Float(i)*2.1)
                s.beam(V3(x+1.4,5.2,-3.4),V3(x-0.5,-0.2,-2.0),0.10,0.42,m.moon*(0.020+0.055*dawn+0.02*k),fade:1.6)
            }
        }

        // Ground: stones with moss, lily pads, and reeds that frame the picture.
        func plain(_ p:V3,_ size:Float,_ turn:Float,_ on:Float=0.4)->Prop {var q=Prop(at:p,size:size,turn:spin(turn));q.glow=V4(0,0,0,on);return q}
        s.add("stone",[plain(V3(-1.55,-0.06,-0.55),0.95,0.4),plain(V3(1.62,-0.10,-0.95),1.05,2.3),plain(V3(0.35,-0.12,-3.1),0.8,4.0),plain(V3(-2.5,-0.10,-2.9),1.1,1.2),plain(V3(3.1,-0.12,-3.2),1.2,5.1)])
        s.add("pads",[plain(V3(0.10,0.004,1.15),0.72,0.2),plain(V3(-0.95,0.004,0.75),0.42,2.6),plain(V3(1.05,0.004,0.35),0.36,4.2),plain(V3(-0.2,0.004,-1.5),0.6,1.1)].map{
            var q=$0;q.glow=V4(m.fern*0.10*(1+2*c.hold(3)),0.3);return q})

        // Reeds. Their seeds light up and some fly off.
        let seed=c.hold(4,rise:0.05,fall:1.5)*shine
        s.add("reeds",[(V3(-2.45,-0.05,-1.1),1.0,0.3),(V3(2.55,-0.05,-1.5),1.1,1.7),(V3(2.05,-0.10,2.1),0.95,3.0),(V3(-1.95,-0.12,2.3),0.80,4.4),(V3(-0.75,-0.05,-3.6),1.0,5.2),(V3(1.2,-0.05,-4.2),1.15,0.9)].enumerated().map{i,r in
            var p=Prop(at:r.0,size:Float(r.1),turn:spin(Float(r.2)))
            p.move.y=sway(r.0.x,r.0.z)*1.5+gust*(0.7+0.3*Played.luck(Double(i)));p.glow=V4(m.reed*2.6*seed,0.25+0.8*seed)
            return p})
        for n in c.of(4) where n.after<4 {
            for i in 0..<34 {
                let l=(0..<5).map{Played.luck(n.start*3.1+Double(i),$0)},age=Float(n.age),root=[V3(-2.45,1.2,-1.1),V3(2.55,1.3,-1.5),V3(-0.75,1.2,-3.6),V3(2.05,1.0,2.1)][i%4]
                let go=age*(0.35+0.5*l[0]),up=root+V3((l[1]-0.5)*0.3+go*(0.8+0.5*sin(age*2+l[2]*6)),(l[3]-0.5)*0.5+0.30*go*(0.4+l[4])+0.06*sin(age*5+l[0]*9),(l[2]-0.5)*0.3+0.25*go)
                s.spark(up,0.014+0.012*l[4],m.reed*3.2*n.v*shine*smooth(0,0.05,age)*exp(-age*0.75))
            }
        }

        // Mushrooms on the left stone. They jump and puff out spores.
        let cap=c.hold(2,rise:0.02,fall:1.6)*shine,puff=c.hit(2,0.16)*grow
        for (i,(p,size,turn)) in [(V3(-1.60,0.24,-0.62),Float(0.80),Float(0.2)),(V3(1.98,0.22,-0.62),0.46,2.2),(V3(-2.55,0.24,-2.95),0.9,4.0)].enumerated() {
            var q=Prop(at:p,sizes:V3(size*(1+0.10*puff),size*(1-0.12*puff),size*(1+0.10*puff)),turn:spin(turn))
            q.glow=V4(blend(m.cap,V3(1,0.75,1),0.12)*1.35*cap,0.30+0.7*cap);q.move.y=sway(p.x,p.z)*0.12
            s.add("caps",[q])
            if cap>0.01,i<2 {s.lamps.append(Lamp(at:p+V3(0.02,0.62*size,0.30*size),reach:2.6,color:m.cap*0.85*cap,size:0.12))}
        }
        for n in c.of(2) {
            for i in 0..<46 {
                let l=(0..<5).map{Played.luck(n.start*5.7+Double(i),$0)},a=Float(i)*2.39996,age=Float(n.age),first=i%4 != 3
                let root=first ? V3(-1.58,0.90,-0.60):V3(1.98,0.58,-0.62),wide=(first ? 0.30:0.18)*(0.7+0.5*l[0]),out=wide+0.55*(1-exp(-age*1.6))*(0.3+l[1])
                let p=root+V3(cos(a)*out,-0.10+0.9*l[2]*age*0.5-0.05*age*age+0.05*sin(age*3+l[3]*6),sin(a)*out)
                s.spark(p,0.009+0.010*l[4],blend(m.cap,V3(1,0.9,1),0.35)*3.0*n.v*shine*exp(-age*1.0)*smooth(0,0.06,age))
            }
        }

        // Ferns uncurl, and beads of light run up them.
        for (i,(p,size,turn)) in [(V3(-0.82,0.10,-0.75),Float(1.02),Float(0.5)),(V3(1.02,0.10,-0.62),0.82,2.6),(V3(-2.1,0.14,-0.35),0.70,1.8),(V3(0.42,0.12,-3.0),1.0,0.4)].enumerated() {
            let late=Double(i)*0.10,open=min(1,c.hold(1,rise:0.42,fall:2.6,late:late)*(0.6+0.45*grow)),on=c.hold(1,rise:0.05,fall:2,late:late)*shine
            var q=Prop(at:p,size:size*(0.92+0.10*open),turn:spin(turn))
            q.move=V4(0.5*(0.10+0.90*open),sway(p.x,p.z)*0.6+0.10*open,0,0)
            q.glow=V4(m.fern*2.4*on,0.30+0.5*on)
            if let n=c.of(1).last {q.run=V4(Float(max(0,n.age-late))*2.0,0.10,1.8*Float(exp(-max(0,n.age-late)*0.9)),0)}
            s.add("fern",[q])
            if on>0.02,i<2 {s.lamps.append(Lamp(at:p+V3(0.10,0.75*size,0.20),reach:2.0,color:m.fern*0.30*on,size:0.15))}
        }

        // Lanterns: each lights its five flames in a row, from the stem out.
        let bulbs=[V3(0.42,1.33,0.10),V3(0.57,1.33,-0.10),V3(0.72,1.25,0.10),V3(0.86,1.13,-0.10),V3(0.94,1.10,0)]
        for (i,(p,size,turn)) in [(V3(1.78,0.18,-1.05),Float(1.16),Float.pi+0.25),(V3(-2.75,0.20,-2.6),1.25,Float(0.15)),(V3(3.2,0.20,-3.3),1.3,Float.pi-0.3)].enumerated() {
            let late=Double(i)*0.07,on=c.hold(0,rise:0.02,fall:1.8,late:late)*shine,age=Float((c.of(0).last?.age ?? 99)-late),q=spin(turn)
            let bend=sway(p.x,p.z)*0.5+0.10*grow*c.hit(0,0.7,late:late)*sin(age*9)
            var a=Prop(at:p,size:size,turn:q)
            a.move.y=bend;a.glow=V4(lamp*2.1*on,0.14+0.86*on);a.run=V4(age*7-0.02,0.14,1.4*exp(-max(0,age)*2.5),0)
            s.add("lantern",[a])
            if i<2 {
                for (k,b) in bulbs.enumerated() where k%2==0 || i==0 {
                    let come=smooth(Float(k)/4-0.14,Float(k)/4+0.10,age*7),rest:Float=0.03
                    let h=b.y,at=V3(b.x+bend*h*h*0.5,b.y,b.z)
                    s.lamps.append(Lamp(at:p+q.act(at*size),reach:3.2,color:lamp*(rest+0.62*on*come)*(k==4 ? 1.5:1),size:0.08))
                }
            }
        }

        // The lotus opens on the water in front, with gold inside.
        for (i,(p,size,turn)) in [(V3(0.10,0.015,1.18),Float(0.60),Float(0.2)),(V3(-0.93,0.010,0.78),0.36,1.4),(V3(1.03,0.010,0.38),0.30,2.8)].enumerated() {
            let late=Double(i)*0.12,open=min(1,c.hold(3,rise:0.35,fall:3,late:late)*(0.55+0.5*grow)),on=c.hold(3,rise:0.04,fall:2.4,late:late)*shine
            var q=Prop(at:p+V3(0,0.006*sin(c.turn(6)+Float(i)*2),0),size:size*(0.9+0.12*open),turn:spin(turn+0.05*sin(c.turn(16)+Float(i))))
            q.move.x=0.5*(0.14+0.86*open);q.glow=V4(blend(m.lotus,V3(1,0.70,0.30),0.45)*1.3*on,0.25+1.6*on)
            s.add("lotus",[q])
            if on>0.02 || i==0 {s.lamps.append(Lamp(at:p+V3(0,0.30*size,0.05),reach:1.9,color:blend(m.lotus,V3(1,0.62,0.22),0.7)*(0.02+0.17*on)*size*1.6,size:0.10))}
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
            let lift=0.42*grow*min(1.4,rise)*size
            var q=Prop(at:p+V3(0.12*sin(c.turn(32,0.2)+k*2),0.10*sin(c.turn(8,0.1)+k*1.7)+lift,0.1*cos(c.turn(24)+k)),size:size,turn:spin(c.turn(64)+k,V3(0,1,0))*spin(0.16*sin(c.turn(16)+k),V3(0,0,1)))
            q.move.x=(c.turn(8,Double(k)*0.31)/Float(tau)+extra).truncatingRemainder(dividingBy:1)
            q.glow=V4(blend(m.jelly,c.partner,i==1 ? 0.7:0.15)*(0.10+1.75*on),0.55+0.7*on);q.tint=V4(1,1,1,1)
            s.add("jelly",[q],shadow:false)
            if i==0 {s.lamps.append(Lamp(at:q.place+V3(0,-0.15,0),reach:4,color:m.jelly*(0.10+1.05*on),size:0.35))}
        }

        // Mantas: one far away at rest, and one for each note that sweeps past.
        var rays=[Prop]()
        do {
            let a=c.turn(64,0.1)
            var q=Prop(at:V3(3.2*cos(a)-0.8,3.9+0.3*sin(c.turn(32)),-8+2.0*sin(a)),size:0.62,turn:spin(-a,V3(0,1,0))*spin(0.35,V3(0,0,1)))
            q.move.x=c.turn(6)/Float(tau);q.glow=V4(m.manta*0.8,0.8);rays.append(q)
        }
        for n in c.of(6).suffix(5) {
            let age=Float(n.age),u=age/5.5
            if u>=1 {continue}
            // From the back on one side, low over the water, out on the other.
            let side:Float=n.luck()<0.5 ? -1:1,v=1-(1-u)*(1-u)*0.55-(1-u)*0.45
            func path(_ v:Float)->V3 {V3(side*(3.4-6.6*v),1.05+2.1*pow(abs(v-0.42)*1.45,1.8)+0.25*n.luck(1),-4.6+6.6*v-0.8*v*v)}
            let at=path(v),way=simd_normalize(path(v+0.02)-at),bank=side*(0.55-0.75*v)
            let q0=simd_quatf(from:V3(0,0,-1),to:way)
            var q=Prop(at:at,size:0.95*(0.8+0.25*grow),turn:q0*spin(bank,V3(0,0,1)))
            q.move.x=(age*0.55).truncatingRemainder(dividingBy:1);q.glow=V4(m.manta*2.8*n.v*shine*(1-smooth(0.8,1,u)),1)
            rays.append(q)
            s.lamps.append(Lamp(at:at+V3(0,-0.1,0),reach:3,color:m.manta*0.9*n.v*shine*smooth(0,0.1,u)*(1-smooth(0.75,1,u)),size:0.4))
            for i in 0..<40 {
                let back=Float(i)*0.012,l=Played.luck(n.start+Double(i),3),w=v-back
                if w>0 {s.spark(path(w)+V3((l-0.5)*1.3,(Played.luck(n.start+Double(i),4)-0.5)*0.25,0.2),0.010+0.012*l,m.manta*2.2*n.v*shine*exp(-Float(i)*0.07)*(1-u))}
            }
        }
        s.add("ray",rays)

        // Fireflies: a few at rest, a swarm on the note.
        for i in 0..<34 {
            let l=(0..<8).map{Played.luck(Double(i)*1.37,$0)},a=c.turn(32)
            func h(_ k:Int)->Float {Float(1+Int(l[k]*3.99))}
            let p=V3((l[0]-0.5)*5.4+0.35*sin(h(3)*a+l[5]*6.3),0.15+1.5*l[1]+0.18*sin(h(4)*a+l[6]*6.3),(l[2]-0.62)*4.6+0.35*cos(h(5)*a+l[7]*6.3))
            let blink=pow(max(0,sin(c.turn(8)*h(6)+l[3]*6.3)),3)
            s.spark(p,0.011,m.fly*(0.25+2.2*blink)*(0.55+0.45*shine))
        }
        for n in c.of(7) {
            let side=(n.luck()-0.5)*2.4,age=Float(n.age),heart=V3(side,0.95+0.5*n.luck(1),0.1-0.8*n.luck(2)),many=90
            for i in 0..<many {
                let l=(0..<5).map{Played.luck(n.start*1.9+Double(i),$0+5)},a=Float(i)*2.39996,y=1-2*(Float(i)+0.5)/Float(many),r=sqrt(1-y*y)
                let out=(0.25+1.15*l[0])*(1-exp(-age*2.6))*(0.6+0.6*grow)*(0.75+0.25*n.v),turn=a+age*(0.35+0.5*l[1])*(l[2]<0.5 ? 1:-1)
                let loose=1-exp(-age*3),p=heart+V3(cos(turn)*r*out+0.07*loose*sin(age*4+l[3]*6),y*out*0.62+0.06*loose*sin(age*5+l[4]*6)+0.05*age,sin(turn)*r*out)
                let blink=0.55+0.45*sin(age*(5+4*l[1])+l[2]*6.3)
                s.spark(V3(p.x,max(0.03,p.y),p.z),0.010+0.010*l[3],m.fly*(3.6*n.v*shine*blink*exp(-age*0.62))*(1-smooth(4,5,Float(n.after))))
            }
            s.spark(heart,0.10,m.fly*2.2*n.v*shine*exp(-age*7))
            s.lamps.append(Lamp(at:heart,reach:2.8,color:m.fly*0.65*n.v*shine*exp(-age*1.4),size:0.4))
        }

        // Rain: the first drop of every note lands exactly on it.
        for n in c.strikes where n.pad==8 {
            for i in 0..<16 {
                let l=(0..<3).map{Played.luck(n.start*4.3+Double(i),$0+11)},delay=i==0 ? 0:Float(i)*0.045+0.2*l[2]
                let x=i==0 ? (l[0]-0.5)*1.6:(l[0]-0.5)*5,z=i==0 ? 0.6+0.6*l[1]:2.0-5.0*l[1],age=Float(n.age)-delay
                if age<0 {
                    let y = -age*6.5
                    if y<4.4 {s.beam(V3(x,y,z),V3(x,y+0.34,z),0.0042,0.0022,m.moon*(1.5*n.v),fade:1.6)}
                }else{
                    s.ring(x,z,age,(i==0 ? 0.46:0.26)*n.v,speed:0.62,fade:1.1)
                    if age<0.5 {
                        for k in 0..<5 {
                            let a=Float(k)*1.2566+l[0]*6,h=0.95*age-2.6*age*age
                            if h>0 {s.spark(V3(x+cos(a)*age*0.35,h,z+sin(a)*age*0.35),0.009,m.moon*2.4*n.v*(1-age*2))}
                        }
                        s.spark(V3(x,0.02,z),0.07,m.moon*0.9*n.v*exp(-age*9))
                    }
                }
            }
        }

        // Bubbles rise off the water, shine like soap and burst.
        var soap=[Prop]()
        for n in c.of(11) {
            for i in 0..<14 {
                let l=(0..<6).map{Played.luck(n.start*6.1+Double(i),$0+17)},age=Float(n.age)-(i<3 ? 0:0.9*l[5]),life=2.2+2.4*l[0]
                if age<0 {continue}
                let x=(l[1]-0.5)*3.4,z=1.3-3.0*l[2],size=(0.10+0.20*l[3])*(0.75+0.35*grow)
                let at=V3(x+0.10*sin(age*2.2+l[4]*6),0.02+0.62*age*(0.7+0.5*l[4]),z)
                if age<life {
                    let pop=smooth(0,0.18,age),wob=0.07*exp(-age*1.5)*sin(age*17)
                    var q=Prop(at:at,sizes:V3(size*(1+wob),size*(1-wob),size*(1+wob))*pop,turn:spin(age+l[1]*6))
                    q.tint=V4(1.5,1.5,1.5,0.95);q.glow=V4(0,0,0,1);soap.append(q)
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
    // The garden wakes plant by plant, then all of it plays together.
    static func gladeDemo()->Project {
        var n=[(Int,Double,Double,Double)]()
        func at(_ bar:Double,_ list:[(Int,Double,Double,Double)]) {for x in list {n.append((x.0,bar*4+x.1,x.2,x.3))}}
        at(0,[(0,0,1.5,1),(0,2.5,0.5,0.6),(7,3,0.5,0.7)]);at(1,[(1,0,2.5,1),(8,2,0.3,0.7),(8,3,0.3,0.9)])
        at(2,[(5,0,1,1),(0,1,0.5,0.7),(5,2,1,0.9),(2,2,0.5,1),(2,3,0.5,0.8)]);at(3,[(3,0,3,1),(7,1.5,0.5,0.8),(4,2,1.5,0.9)])
        at(4,[(10,0,6,1),(6,0,2,1),(0,2,0.8,0.9),(0,3,0.8,0.7)]);at(5,[(2,0,0.5,1),(8,0.5,0.3,0.7),(2,1,0.5,0.8),(8,1.5,0.3,0.8),(11,2,2,1)])
        at(6,[(9,0,4,1),(5,0,1,1),(1,0,3,0.9),(0,1,0.5,0.8),(5,2,1,1),(0,3,0.5,0.8)]);at(7,[(3,0,2.5,1),(7,0,1,1),(4,1,2,1),(6,1.5,2,0.9),(2,2,0.5,0.9),(2,2.5,0.5,0.9),(7,3,0.5,1)])
        return staged(gladeID,96,8,n)
    }
}

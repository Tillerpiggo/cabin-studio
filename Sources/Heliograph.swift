import simd

// Heliograph: a very large dark hall full of thin haze, with pearls, mirrors and
// a few machines that aim light at them (art/models/heliograph.py). Beams run
// in straight lines, leave a mirror as they came, and end on what they meet.
extension Staging {
    static let heliograph=Staging(id:heliographID,name:"Heliograph",family:"Metal · Mirrors and beams",note:"Mirrors that catch light",
        pads:["Beam","Path","Fan","Cage","Wave","Sphere","Helix","Vault","Scatter","Flip","Chase","Bloom","Off"],
        looks:["Polar","Sodium","Duel"],
        lookHints:["Cold white light in thin air","One amber, like street lamps in fog","Red beams and blue pearls that never mix"],
        dials:["Reach","Light","Drift","Haze"],
        hints:["How far pearls fly and how wide their shapes are","How bright beams and pearls shine","How fast everything moves by itself","How thick the air is · At 0 beams only show where they land","Brightness"],
        color:6,tail:4,ahead:0.5,
        presets:[("Cathedral",[1.25,0.9,0.5,1.2],0),("Street lamps",[1,1.1,0.6,1.5],1),("Red wire",[1,1.2,1,0.8],2),("Vacuum",[1.1,1.1,0.8,0.15],0)],
        still:18.3,set:Diorama.heliograph,demo:Project.heliographDemo)
}

// Where everything stands. The models are made to the same measures.
private let hub=V3(0,4.0,0),ringAt:Float=8.0,ringWide:Float=5.4,cageWide:Float=3.55,stageWide:Float=11.0,mirrors=12,mirrorSize:Float=0.70
private let ball:Float=0.15,golden:Float=2.3999632,pure=V3(1,1,1)
private typealias Card=Diorama.Card
private typealias Lamp=Diorama.Lamp
private let stands=[V3(-3.05,0,7.0),V3(3.05,0,7.0),V3(-6.9,0,-2.6),V3(6.9,0,-2.6)],headSize:Float=1.25
private func pivot(_ j:Int)->V3 {stands[j]+V3(0,0.52*headSize,0)}

// The shapes that the pearls take. Each has one place for every pearl, handed
// out so that all of the ways there together are as short as can be: then no
// two of them cross.
private enum Shapes {
    // At rest they hang in rings under a wide flat dome. Behind the stage the
    // rings are open and go on into the dark.
    static let rings:[(wide:Float,count:Int,span:Float)]=[(2.2,8,1),(4.1,14,1),(6.0,20,1),(7.9,26,1),(9.8,32,1),(11.7,38,1),(14.4,15,0.46),(17.8,17,0.44),(21.8,19,0.42)]
    static let ring:[Int]=rings.indices.flatMap{Array(repeating:$0,count:rings[$0].count)}
    static let far:[Float]=ring.map{rings[$0].wide}
    static let home:[V3]=rings.flatMap{r in
        (0..<r.count).map{i in
            let part:Float=(Float(i)+0.5)/Float(r.count)-0.5,p=around(part*Float(tau)*r.span-Float.pi/2,r.wide,0),back:Float=p.z<0 ? 0.42:1
            return V3(p.x,6.3-0.0172*(p.x*p.x+p.z*p.z*back),p.z)
        }
    }
    static let count=home.count
    static let sphere:[V3]=matched((0..<count).map{i in
        let y:Float=1-2*(Float(i)+0.5)/Float(count)
        return hub+around(Float(i)*golden,sqrt(1-y*y),y)*2.75
    })
    // Three strands wind up from the floor and open like a flower.
    static let helix:[V3]=matched((0..<3).flatMap{k in
        spaced(count/3){u in around(Float(k)*Float(tau)/3+u*Float(tau)*1.85,0.55+2.55*pow(u,1.5),0.35+8.0*u)}
    })
    // Seven pointed arches, one behind the other, like the nave of a church.
    static let vault:[V3]=matched((0..<7).flatMap{k in
        spaced(count/7){u in
            let side:Float=u<0.5 ? -1:1,a:Float=(1-abs(2*u-1))*1.119
            return V3(side*(4.3-7.61*(1-cos(a))),0.35+7.61*sin(a),3.6-Float(k)*4.2)
        }
    })
    private static func around(_ angle:Float,_ r:Float,_ y:Float)->V3 {V3(cos(angle)*r,y,sin(angle)*r)}
    // Places along a line, each as far from the next.
    private static func spaced(_ n:Int,_ line:(Float)->V3)->[V3] {
        let p=(0...600).map{line(Float($0)/600)}
        var long:[Float]=[0],j=0
        for i in 1...600 {long.append(long[i-1]+simd_length(p[i]-p[i-1]))}
        return (0..<n).map{i in
            let want=(Float(i)+0.5)/Float(n)*long[600]
            while long[j+1]<want {j+=1}
            return blend(p[j],p[j+1],(want-long[j])/max(1e-6,long[j+1]-long[j]))
        }
    }
    // The best way to share out places (Jonker and Volgenant, 1987).
    private static func matched(_ to:[V3])->[V3] {
        let n=to.count,cost=home.map{a in to.map{b in simd_length_squared(a-b)}}
        var u=[Float](repeating:0,count:n+1),v=u,at=[Int](repeating:0,count:n+1),way=at
        for i in 1...n {
            var least=[Float](repeating:.infinity,count:n+1),used=[Bool](repeating:false,count:n+1),j=0
            at[0]=i
            repeat {
                used[j]=true
                var next=0,step=Float.infinity
                for k in 1...n where !used[k] {
                    let d=cost[at[j]-1][k-1]-u[at[j]]-v[k]
                    if d<least[k] {least[k]=d;way[k]=j}
                    if least[k]<step {step=least[k];next=k}
                }
                for k in 0...n {if used[k] {u[at[k]]+=step;v[k]-=step}else{least[k]-=step}}
                j=next
            } while at[j] != 0
            repeat {let k=way[j];at[j]=at[k];j=k} while j != 0
        }
        var out=to
        for k in 1...n {out[at[k]-1]=to[k-1]}
        return out
    }
}

private struct Light {
    // Beams and what the air makes of them, pearls and the glow around them, and what is there without a note.
    var beam,air,pearl,halo,rest:V3
    // What draws the edges of glass and metal, and the lamps above.
    var edge,above:V3
    var haze:V3,thick:Float,mirror:Float,rough:Float
    // How much the hall behind glows, and how wide the air spreads light.
    var glow:Float,soft:Float
    // How white the heart of a beam is.
    var hot:Float
    static func of(_ look:Int,_ tone:V3)->Light {
        switch look {
        case 1:return Light(beam:light(0xffd048),air:light(0xff8e10),pearl:light(0xffc844),halo:light(0xff820a),rest:light(0xd4821e),edge:light(0xffa040,0.9),above:light(0xffb860,0.8),
                            haze:light(0x0c0501),thick:0.040,mirror:0.75,rough:0.13,glow:0.030,soft:1.7,hot:0.06)
        case 2:return Light(beam:light(0xff2226),air:light(0xff0810),pearl:light(0x4a86ff),halo:light(0x0f3cff),rest:light(0x2a56d8),edge:light(0x3a6aff,0.9),above:light(0x5a80ff,0.8),
                            haze:light(0x010207),thick:0.018,mirror:1.0,rough:0.03,glow:0.012,soft:0.9,hot:0.08)
        default:return Light(beam:blend(light(0xe6f1ff),tone,0.7),air:blend(light(0x3d8bff),tone*tone,0.35),pearl:blend(light(0xd6e6ff),tone,0.7),halo:blend(light(0x2f74ff),tone*tone,0.35),rest:light(0x5f93e6),
                             edge:light(0x9fc4ff,1.0),above:light(0xbfd8ff,0.9),haze:light(0x02050c),thick:0.022,mirror:0.95,rough:0.05,glow:0.020,soft:1,hot:0.35)
        }
    }
}

private struct Rig {
    let c:Cue,l:Light,power:Float,reach:Float,wide:Float
    // What the haze shows: nothing in clear air.
    let core:Float,mist:Float
    var s=Diorama()
    // Where every pearl is and was, the light that falls on it with its glow, and its own.
    var at=[V3](),was=[V3](),struck=[V3](repeating:.zero,count:Shapes.count),lit=[V3](repeating:.zero,count:Shapes.count),own=[Float](repeating:0,count:Shapes.count)
    // The mirrors: where they hang, which way they look, and the light on them.
    var places=[V3](),normal=[V3](),faces=[V3](),flip=[Float](repeating:0,count:mirrors),spots=[Float](repeating:0,count:mirrors),rims=V3.zero
    var courses=[Course]()
    // The projectors: what they look at and how bright they are.
    var looks=stands.map{_ in hub},firing=[Float](repeating:0,count:stands.count)
    var cups=[Float](repeating:0,count:24),lamps=[Float](repeating:0,count:24),heart=V3.zero,fires:Float=0
    struct Course {let note:Played,from:Int,stops:[Int]}

    init(_ c:Cue) {
        self.c=c;l=Light.of(c.look,c.tone);power=c.weight;reach=c.size;wide=0.72+0.28*c.size
        core=min(1.15,pow(max(0,c.spread),0.6));mist=max(0,c.spread)+1.6*max(0,c.spread-1)
    }

    // MARK: Light in the air
    // Haze drifts through every beam: thicker here, thinner there.
    func smoke(_ p:V3)->Float {
        let d1=c.turn(24),d2=c.turn(32,0.3),d3=c.turn(20,0.7)
        let a=sin(p.x*0.9+p.y*0.5+d1)+sin(p.y*1.1-p.z*0.8+d2)+sin(p.z*1.3+p.x*0.6-d3),b=sin(p.x*3.1-p.z*1.7+d3*2)*sin(p.y*2.7+p.z*2.3-d1*2)
        return max(0.12,0.70+0.17*a+0.22*b)
    }
    // It throws more light on than back, so a beam that comes at us is brighter.
    func toward(_ p:V3,_ way:V3)->Float {pow(1.09-0.6*simd_dot(way,simd_normalize(s.eye-p)),-1.5)*1.138}
    // A beam: a hot thin core, the haze close to it, and a glow in the air around.
    mutating func ray(_ a:V3,_ b:V3,_ k:Float,step:Float=0.8,thin:Float=1,halo:Float=1,fade:Float=0) {
        let v=b-a,long=simd_length(v),hot=blend(l.beam,pure*simd_reduce_max(l.beam),l.hot)
        guard long>0.01,k>0.002,core>0 else{return}
        let way=v/long,n=min(28,max(1,Int(long/step))),wide=halo*l.soft
        var p=a,was=smoke(a)*toward(a,way)
        let whole=was
        for i in 1...n {
            let u=Float(i)/Float(n),q=a+v*u,now=smoke(q)*toward(q,way)*exp(-fade*long*u),f=log(was/max(1e-5,now))
            s.beam(p,q,0.0075*thin,0.0075*thin,hot*(5.0*k*was*core),fade:f)
            s.beam(p,q,0.050*wide,0.050*wide,l.air*(0.60*k*was*mist),fade:f)
            p=q;was=now
        }
        // The glow in the air begins softly, or all those of a ring of beams would end in one hard edge on the floor.
        let round=l.air*(0.026*k*whole*mist),soon=min(0.9,long*0.4)
        s.beam(a,a+way*soon,0.30*wide,0.30*wide,round*0.10,fade:-2.3);s.beam(a+way*soon,b,0.30*wide,0.30*wide,round,fade:log(whole/max(1e-5,was)))
    }
    // A circle of light on the floor. Lines this flat would break up if they were part of a model.
    mutating func circle(_ r:Float,_ width:Float,_ color:V3) {
        let n=max(28,Int(r*9))
        guard simd_reduce_max(color)>0.002 else{return}
        func at(_ i:Int)->V3 {let a=Float(i)*Float(tau)/Float(n);return V3(cos(a)*r,0.012,sin(a)*r)}
        for i in 0..<n {s.beam(at(i),at(i+1),width,width,color)}
    }
    mutating func strike(_ i:Int,_ color:V3,_ glow:V3,_ k:Float) {struck[i]=max(struck[i],color*k);lit[i]=max(lit[i],glow*k)}
    // The first pearl that a line meets, and how far away it is.
    func meet(_ a:V3,_ way:V3,_ long:Float)->(pearl:Int,far:Float)? {
        var best:(Int,Float)?,least=long
        for i in at.indices {
            let o=at[i]-a,t=simd_dot(o,way)
            if t>0.3,t<least,simd_length_squared(o-way*t)<ball*ball*1.4 {least=t;best=(i,t-ball*0.4)}
        }
        return best
    }

    // MARK: The hall
    mutating func room() {
        // We stand low and look up, on a slow arc.
        let arc=0.085*sin(c.turn(64)),kick=c.any(0.18)
        s.eye=V3(14.6*sin(arc),1.45+0.20*sin(c.turn(48,0.2)),14.6*cos(arc)-0.10*kick)
        s.aim=V3(0.15*sin(c.turn(64,0.3)),4.05,0);s.angle=48;s.lean=0.006*sin(c.turn(40,0.1))
        // Everything far is sharp, as in a very large place. Only what is close to us is not.
        s.focus=19;s.aperture=0.034
        s.beat=Float(c.beat);s.seconds=Float(c.beat*60/c.tempo)
        s.key=simd_normalize(V3(0.12,1,-0.30));s.sun=l.above*0.30;s.softness=0.10;s.middle=V3(0,2.4,0);s.reach=8.5
        s.top=l.haze*0.25;s.horizon=l.haze*0.8;s.bottom=l.haze*0.15
        s.haze=l.haze*(0.3+0.7*mist);s.thick=l.thick*(0.25+0.75*mist);s.clear=6
        // Light from just outside of the picture: glass and metal show their edges, and what is behind them stays black.
        // The floor would give these away.
        s.cards=[Card(-0.85,0.22,-1,0.10,0.80,l.edge*1.9),Card(0.85,0.30,-1,0.07,0.80,l.edge*1.2),Card(0.05,1.05,-1,0.75,0.07,l.edge*1.3),
                 Card(way:V3(-0.30,1,-0.25),up:V3(0,0,1),half:SIMD2(0.14,0.45),color:l.above*0.8,soft:0.06,floor:false),Card(way:V3(0.70,1,0.30),up:V3(0,0,1),half:SIMD2(0.05,0.35),color:l.above*0.6,soft:0.04,floor:false),
                 Card(-1,0.35,0.35,0.06,0.70,l.edge*0.7),Card(1,0.30,0.15,0.04,0.70,l.edge*0.5)]
        s.floor=0;s.ground=l.haze*0.25;s.groundRough=l.rough;s.mirror=l.mirror;s.edge=90
        s.bloom=1;s.vignette=0.35;s.grain=0.05;s.exposure=1;s.corners=0.6
        // The haze glows a little far behind the stage.
        let air=0.3+0.7*mist
        s.spark(V3(0,3.5,-27),17,l.rest*l.glow*air);s.spark(V3(0,1.5,-24),8,l.rest*l.glow*air)
        // One line of light falls through the middle, always.
        let k=0.8+0.2*sin(c.turn(16))
        s.beam(V3(0,33,0),hub+V3(0,0.5,0),0.010,0.006,l.rest*(0.30*k*core),fade:-0.8);s.beam(V3(0,33,0),hub+V3(0,0.5,0),0.10,0.05,l.rest*(0.020*k*mist),fade:-0.8)
        s.beam(hub-V3(0,0.5,0),V3(0,0,0),0.008,0.008,l.rest*(0.12*k*core),fade:0.5);s.spark(V3(0,0.03,0),0.40,l.rest*(0.06*k))
        for k in 0..<40 {
            let a=(Float(k)+0.5)*Float(tau)/40
            s.spark(V3(cos(a)*29.4,2.9,sin(a)*29.4),0.16*l.soft*l.soft,l.rest*(0.55*l.soft*l.soft*air))
        }
        var room=Prop(at:.zero);room.glow=V4(l.rest*0.75,1);room.tint=V4(l.rest*0.6+0.15,1)
        s.add("heliohall",[room],shadow:false)
        s.add("heliotruss",[Prop(at:V3(0,ringAt,0))])
        s.lamps.append(Lamp(at:hub+V3(0,1.5,0.9),reach:5,color:l.above*0.8,size:0.25))
    }

    // MARK: Pearls
    func stand(_ i:Int,_ back:Double,_ moving:[Played],_ swell:(Float,Float))->V3 {
        let h=Shapes.home[i],r=Shapes.far[i]
        var p=h
        // The dome is flat with little reach, and deep with much.
        p.y=6.3-(6.3-h.y)*(0.6+0.4*reach)
        p.y+=0.22*sin(swell.0-r*0.62)+0.10*sin(swell.1+h.x*0.6)
        for n in moving {
            let age=n.age-back,after=max(0,age-n.long),t=Float(max(0,age))
            switch n.pad {
            case 4:
                if age<0 {continue}
                // One ring after the other goes up, a quarter of a beat apart.
                let x=(r-2.2-t*7.6)/1.7
                p.y+=1.7*reach*n.v*exp(-x*x)*exp(-t*0.25)-0.45*reach*n.v*exp(-(x+1.9)*(x+1.9)*0.8)*exp(-t*0.4)
            case 5,6,7:
                // They gather early, those in the middle first, and hang back. The last third of the way they all snap shut together, on the note.
                let late=min(12,r)*0.011,x=Float(age),near=smooth(-0.5+late,-0.24+late*0.6,x),shut=clamp((x+0.12)/0.12,0,1)
                if near<=0 {continue}
                let come=blend(0.61*near+0.06*smooth(-0.30,-0.12,x),1,shut*shut),go=1-smooth(0,1,(Float(after)-late*2)/2.2)
                p=blend(p,place(n.pad,i,t),come*go)
            case 8:
                let luck=V3(n.luck(i,1),n.luck(i,2),n.luck(i,3))-0.5
                if age<0 {p=blend(p,hub,0.10*smooth(-0.35,0,Float(age)));continue}
                let out=(1-0.45*exp(-t*18))*(1+0.10*min(t,8))*(1-smooth(0,1,Float(after/2.6)))
                let away:V3=simd_normalize(p-hub+V3(0,0.2,0)+luck*1.4),far:Float=out*3.0*reach*n.v*(0.55+0.9*n.luck(i,4))
                p+=away*far;p.y=max(0.3,p.y)
            default:break
            }
        }
        return p
    }
    func place(_ pad:Int,_ i:Int,_ t:Float)->V3 {
        if pad==5 {return hub+spin(t*0.30).act(Shapes.sphere[i]-hub)*(wide*(1+0.07*exp(-t*3)*cos(t*11)))}
        if pad==6 {let q=Shapes.helix[i];return spin(t*0.42).act(V3(q.x*wide,q.y,q.z*wide))}
        let q=Shapes.vault[i]
        return V3(q.x*wide,q.y*(0.6+0.4*wide),q.z)
    }
    mutating func pearls() {
        let moving=c.strikes.filter{(4...8).contains($0.pad)},swell=(c.turn(16),c.turn(24,0.4))
        at=(0..<Shapes.count).map{stand($0,0,moving,swell)};was=(0..<Shapes.count).map{stand($0,0.09,moving,swell)}
        // Waves and shapes light them, in rings or all together.
        for n in moving where n.age>=0 || (5...7).contains(n.pad) {
            let k=n.v*power,t=Float(n.age)
            switch n.pad {
            case 4:for i in own.indices {let x=(Shapes.far[i]-2.2-t*7.6)/1.3;own[i]=max(own[i],1.3*k*exp(-x*x)*exp(-t*0.2))}
            case 8:for i in own.indices {own[i]=max(own[i],1.5*k*exp(-t*1.1))}
            default:
                let near=smooth(-0.5,0,t),go=1-smooth(0,1,Float(n.after/2.0)),hit=t>=0 ? exp(-t*2.4):0
                for i in own.indices {own[i]=max(own[i],k*(0.42*near+1.1*hit)*go)}
            }
        }
    }
    mutating func drawPearls() {
        var cores=[Prop](),bulbs=[Prop]()
        for i in at.indices {
            let p=at[i],beam=simd_reduce_max(struck[i]),alone=1-smooth(0,0.035,beam),mine=own[i]*alone,shine=max(beam,mine)
            // Without a note there is a point of light in the glass, which breathes.
            let calm=(0.6+0.4*sin(c.turn(16)+Float(i)*golden))*alone,glow=struck[i]+l.pearl*mine,halo=lit[i]+l.halo*mine
            // Each turns slowly on its line, so that hoops glint one after another.
            let turn=spin(Float(i)*golden+c.turn(32)*(i%2==0 ? 1:-1))
            let hue=blend(pure,struck[i]/max(1e-4,beam),1-alone)
            var q=Prop(at:p,size:ball*2,turn:turn,tint:V4(hue,1));q.glow=V4(glow*2.6+l.rest*(0.05*calm),1);cores.append(q)
            q.glow=V4(halo*0.75+l.rest*(0.030*alone),1);q.run.w=1;bulbs.append(q)
            s.spark(p+simd_normalize(s.eye-p)*ball*0.4,0.026,l.pearl*(0.9*calm)+glow*2)
            if shine>0.004 {s.spark(p,ball*0.75,blend(halo,glow,0.35)*0.85);s.spark(p,0.27*l.soft,halo*(0.085/l.soft))}
            let gone=simd_length(p-was[i])
            if gone>0.05 {
                let trail:V3=halo*0.9+l.halo*0.10
                s.beam(p,was[i],ball*0.30,0.006,trail*min(1,gone*1.4),fade:1.6)
            }
            // The line it hangs on, which only shows near the light.
            s.beam(p+V3(0,ball*1.2,0),p+V3(0,ball*1.2+2.2,0),0.0022,0.0022,l.rest*0.08+halo*0.20,fade:3.0)
        }
        // Two hang right before the lens, so far out of focus that they are discs of light. When the others take a shape they leave the picture too.
        let gone=c.strikes.filter{(5...8).contains($0.pad) || $0.pad==11}.map{smooth(-0.45,0,Float($0.age))*(1-smooth(0,1,Float($0.after/2.4)))}.max() ?? 0
        let look=simd_normalize(s.aim-s.eye),right=simd_normalize(simd_cross(look,V3(0,1,0))),up=simd_cross(right,look)
        for (i,q) in [V3(-0.56,0.12,1.25),V3(0.50,0.56,1.35)].enumerated() where gone<1 {
            let p=s.eye+look*q.z+right*(q.x*(1+0.5*gone)-0.05*sin(c.turn(64)))+up*(q.y+0.02*sin(c.turn(16)+Float(i)*2)),calm=0.7+0.3*sin(c.turn(16)+Float(i)*golden)
            s.spark(p,0.085,l.rest*0.030,.disc);s.spark(p+up*0.004,0.034,l.rest*(0.10*calm),.disc)
        }
        s.add("heliopearl",cores);s.add("heliobulb",bulbs,shadow:false)
    }

    // MARK: Mirrors
    func between(_ a:V3,_ m:V3,_ b:V3)->V3 {simd_normalize(simd_normalize(a-m)+simd_normalize(b-m))}
    mutating func hang() {
        places=(0..<mirrors).map{k in
            let a=Float(k)*Float(tau)/Float(mirrors)
            return V3(cos(a)*ringWide,(k==3 ? 9.4:k==9 ? 7.05:k%2==0 ? 2.7:5.85)+0.10*sin(c.turn(32)+Float(k)*2.1),sin(a)*ringWide)
        }
        courses=c.strikes.filter{$0.pad==1 && $0.after<0.7}.map{n in
            let first=Int(n.luck(1)*11.99),step=n.luck(2)<0.5 ? 5:7,stops=(0..<12).map{(first+$0*step)%12}
            // The projector whose light turns least sharply on the first mirror.
            let a=places[stops[0]],out=simd_normalize(places[stops[1]]-a)
            func straight(_ j:Int)->Float {simd_dot(simd_normalize(pivot(j)-a),out)}
            return Course(note:n,from:stands.indices.max{straight($0)<straight($1)}!,stops:stops)
        }
        // At rest a mirror passes light on from the fifth before it to the fifth after.
        normal=(0..<mirrors).map{between(places[($0+7)%12],places[$0],places[($0+5)%12])}
        for x in courses {
            let turn=smooth(-0.4,0,Float(x.note.age))*(1-smooth(0.35,0.7,Float(x.note.after)))
            for (j,k) in x.stops.enumerated() {
                let want=between(j==0 ? pivot(x.from):places[x.stops[j-1]],places[k],j==11 ? hub:places[x.stops[j+1]])
                normal[k]=turn>=1 ? want:simd_normalize(blend(normal[k],want,turn))
            }
        }
        for n in c.of(9) {
            for j in 0..<mirrors {
                let age=Float(n.age)-Float(j)/12
                if age>=0 {flip[(first(n)+j)%mirrors]+=Float(tau)*(1-exp(-age*2.6)*(1+age*1.2))}
            }
        }
        faces=(0..<mirrors).map{k in turned(k).act(V3(0,0,1))}
    }
    func first(_ n:Played)->Int {Int(n.luck(3)*11.99)}
    // A mirror turns round the line it hangs on, then up or down.
    func fork(_ k:Int)->simd_quatf {spin(atan2(normal[k].x,normal[k].z))}
    func turned(_ k:Int)->simd_quatf {fork(k)*spin(flip[k]-asin(clamp(normal[k].y,-1,1)),V3(1,0,0))}
    mutating func drawMirrors() {
        s.add("heliomirror",(0..<mirrors).map{k in
            var q=Prop(at:places[k],size:mirrorSize,turn:turned(k))
            q.glow=V4(l.rest*(0.16*max(0,1-6*max(spots[k],rims.x)))+l.beam*1.5*spots[k]+rims,1);return q
        })
        s.add("helioyoke",(0..<mirrors).map{Prop(at:places[$0],size:mirrorSize,turn:fork($0))})
        for k in 0..<mirrors {
            let m=places[k]
            let rod:V3=l.rest*0.10+l.air*0.10*spots[k]
            s.beam(m+V3(0,0.80*mirrorSize,0),V3(m.x,max(ringAt-0.1,m.y+4),m.z),0.004,0.004,rod,fade:0.4)
            if spots[k]>0.01 {
                s.spark(m+faces[k]*0.03,0.075,l.beam*2.6*spots[k]);s.spark(m+faces[k]*0.03,0.34*l.soft,l.air*0.20*spots[k])
                s.lamps.append(Lamp(at:m-V3(0,0.75,0),reach:3,color:l.air*0.5*spots[k],size:0.15))
            }
        }
    }

    // MARK: Projectors
    func lens(_ j:Int,_ to:V3)->V3 {pivot(j)+simd_normalize(to-pivot(j))*0.28*headSize}
    // The projector and the pearl of a note on Beam: one that hangs well in the picture.
    func shot(_ n:Played)->(from:Int,to:Int) {
        let left=n.luck(2)<0.5,near=n.luck(3)<0.7
        return (near ? (left ? 0:1):(left ? 2:3),Rig.seen[Int(n.luck(1)*Float(Rig.seen.count)*0.9999)])
    }
    static let seen:[Int]=Shapes.home.indices.filter{i in
        let p=Shapes.home[i]-V3(0,1.45,14.6),x=p.x / -p.z,y=p.y / -p.z
        return p.z < -7 && p.z > -25 && abs(x)<0.33 && y<0.50 && Shapes.ring[i]>0
    }
    // A head turns to its target before the note where it can, and back to the middle long after it.
    mutating func aim(_ j:Int,_ to:V3,_ n:Played,_ on:Float) {
        let k=n.age<0 ? smooth(-0.35,0,Float(n.age))*(1-min(1,firing[j]*4)):1-smooth(0.6,3.2,Float(n.after))
        looks[j]=blend(looks[j],to,k);firing[j]=max(firing[j],n.age<0 ? 0:on)
    }
    mutating func drawHeads() {
        for j in 0..<2 {let a=pivot(j);s.lamps.append(Lamp(at:a+V3(a.x>0 ? -0.5:0.5,1.0,-0.9),reach:2.6,color:l.above*1.1,size:0.12))}
        for j in stands.indices {
            let d=simd_normalize(looks[j]-pivot(j)),yaw=atan2(d.x,d.z)
            s.add("heliobase",[Prop(at:stands[j],size:headSize,turn:spin(yaw))])
            var q=Prop(at:pivot(j),size:headSize,turn:spin(yaw)*spin(-asin(d.y),V3(1,0,0)));q.glow=V4(l.beam*(0.05+5*firing[j]),1)
            s.add("heliohead",[q])
            if firing[j]>0.01 {
                let a=pivot(j)+d*0.36*headSize,see=pow(max(0,simd_dot(d,simd_normalize(s.eye-a))),6)
                s.spark(a,0.16,l.beam*firing[j]*(0.8+3*see));s.spark(a,0.5*l.soft,l.air*firing[j]*(0.12+0.6*see))
                s.lamps.append(Lamp(at:a+d*0.25,reach:3.2,color:l.beam*1.4*firing[j],size:0.1))
            }
        }
    }

    // MARK: One beam, one pearl
    mutating func beam() {
        for n in c.strikes where n.pad==0 {
            let (from,pick)=shot(n),to=at[pick],a=lens(from,to),way=simd_normalize(to-a)
            let on=n.age<0 ? 0:n.v*power*(1-smooth(0,1,Float(n.after/0.35))),left=n.age<0 ? 0:n.v*power*(0.30+0.70*exp(-Float(n.age)*1.4))*(1-smooth(0,1,Float(n.after/2.6)))
            aim(from,to,n,on)
            if n.age<0 {continue}
            if on>0 {
                ray(a,to-way*ball*0.5,on*(1+0.9*exp(-Float(n.age)*8)))
                // The glass gathers the light behind it and lets it go again. Many short pieces of even width keep this straight.
                for i in 0..<16 {
                    let u=Float(i)/16,r=0.035+0.24*u,k=0.55*on*mist*pow(0.035/r,0.55)*pow(1-u,1.6)
                    s.beam(to+way*(ball+3.2*u),to+way*(ball+3.2*(u+1/16)),r,r,l.air*k)
                }
            }
            strike(pick,l.beam,l.air,1.5*left)
            // Its light falls on those around it.
            for i in at.indices where i != pick {
                let k=0.60*left/(0.6+simd_length_squared(at[i]-to))-0.055
                if k>0 {strike(i,l.beam,l.air,k)}
            }
            s.spark(to,0.60*l.soft,l.air*0.40*left);s.spark(to,0.30,l.beam*(1.6*n.v*power*exp(-Float(n.age)*5)),.star)
            s.lamps.append(Lamp(at:to,reach:5.5,color:l.beam*2.2*left,size:0.18))
        }
    }

    // MARK: From mirror to mirror
    mutating func path() {
        for n in c.strikes where n.pad==1 {
            guard let x=courses.first(where:{$0.note.start==n.start && $0.note.pitch==n.pitch && $0.note.lane==n.lane}) else{continue}
            let t=Float(n.age),dim=n.age<0 ? 0:n.v*power*(1-smooth(0,1,Float(n.after/0.4)))
            aim(x.from,places[x.stops[0]],n,dim)
            if dim<=0 {continue}
            heart=max(heart,l.beam*(0.09*dim))
            var k=x.stops[0],a=lens(x.from,places[k]),b=places[k]
            // For as long as the note lasts, light reaches another mirror on every quarter of a beat. It runs there just before.
            let run:Float=0.10,lit:Float=min(t,Float(n.long))+run,legs=min(13,1+Int(lit*4))
            for j in 0..<legs {
                let left=t-Float(j)*0.25,fresh=max(0,left),far=j==0 ? 1:min(1,(left+run)/run)
                ray(a,a+(b-a)*far,dim*pow(0.965,Float(j))*(0.80+1.0*exp(-fresh*7)))
                if far<1 {s.spark(a+(b-a)*far,0.10,l.beam*(1.6*dim))}
                if j==12 || far<1 {break}
                spots[k]=max(spots[k],dim*(0.6+1.6*exp(-fresh*5)))
                let way=simd_normalize(b-a)
                if simd_dot(way,faces[k])>=0 {break}
                let out=simd_reflect(way,faces[k]),next=j==11 ? hub:places[x.stops[j+1]]
                a=b
                if simd_dot(out,simd_normalize(next-b))<0.9998 {
                    // This mirror looks somewhere else by now, and so does the light.
                    if j+1<legs {ray(a,a+out*26,dim*0.8,fade:0.05)}
                    break
                }
                b=next;if j<11 {k=x.stops[j+1]}
            }
        }
    }

    // MARK: A sheet of beams
    mutating func fan() {
        for n in c.strikes where n.pad==2 {
            let on=n.age<0 ? 0:n.v*power*(1-smooth(0,1,Float(n.after/0.4))),t=Float(max(0,n.age)),from=Int(n.luck(1)*3.99),many=22,a0=pivot(from)
            let mid=simd_normalize(hub+V3(0,0.6,0)-a0),flat=simd_normalize(simd_cross(mid,V3(0,1,0))),up=simd_cross(flat,mid),level=n.luck(2)<0.6,u=level ? flat:up,v=level ? up:flat
            let open=(1-0.40*exp(-t*4))*0.62*wide,sweep=0.34*sin(t*0.8+(n.luck(3)<0.5 ? 0:Float.pi)),look=simd_normalize(mid+v*sweep)
            aim(from,a0+look*8,n,on)
            if on<=0 {continue}
            let a=a0+look*0.28*headSize
            for i in 0..<many {
                let x=(Float(i)/Float(many-1)*2-1)*open,way=simd_normalize(look*cos(x)+u*sin(x)),hit=meet(a,way,24)
                ray(a,a+way*(hit?.far ?? 24),on*(0.62+0.4*exp(-t*6)),step:1.6,thin:0.8,halo:0.7,fade:0.045)
                if let hit {strike(hit.pearl,l.beam,l.air,1.1*on)}
            }
        }
    }

    // MARK: Beams that stand
    func foot(_ k:Int)->V3 {let a=(Float(k)+0.5)*Float(tau)/24;return V3(cos(a)*cageWide,0.02,sin(a)*cageWide)}
    mutating func cage() {
        for n in c.of(3) {
            let t=Float(n.age),way:Float=n.luck(1)<0.5 ? -1.5:1.5,slow:Float=exp(-max(0,t-0.6)*0.22),twist=way*(1-slow)
            heart=max(heart,l.beam*(0.09*n.v*power*(1-smooth(0,1,Float(n.after/0.6)))))
            for k in 0..<24 {
                let since=t-Float(k%6)*0.125
                if since<0 {continue}
                let on=n.v*power*(1-smooth(0,1,Float((n.after-Double(k%6)*0.05)/0.3)))*(0.75+0.9*exp(-since*6))
                if on<=0 {continue}
                let a=foot(k),way=simd_normalize(spin(twist).act(V3(a.x,2*hub.y,a.z))-a)
                ray(a,a+way*17,on*0.8,step:1.2,halo:0.55,fade:0.09);cups[k]=max(cups[k],on)
                s.spark(a+V3(0,0.05,0),0.10,l.beam*1.4*on);s.spark(a+V3(0,0.05,0),0.24*l.soft,l.air*0.16*on)
            }
        }
        s.add("heliocup",(0..<24).map{k in var q=Prop(at:foot(k),size:1.2);q.glow=V4(l.rest*0.06+l.beam*3*cups[k],1);return q},shadow:false)
    }

    // MARK: Mirrors that turn over
    mutating func flips() {
        for n in c.of(9) {
            let t=Float(n.age),on=n.v*power*(1-smooth(0,1,Float(n.after/1.0))),wheel=on*(0.35+0.65*exp(-t*3))*exp(-t*0.5)
            if on<=0 {continue}
            for j in 0..<mirrors {
                // The crystal throws light at all of them, and each throws it on as it turns.
                let k=(first(n)+j)%mirrors,age=t-Float(j)/12,m=places[k],way=simd_normalize(m-hub)
                ray(hub+way*0.5,m,wheel*0.8,halo:0.8);spots[k]=max(spots[k],wheel*0.5)
                if age<0 {continue}
                let kept=on*exp(-age*1.1)
                spots[k]=max(spots[k],on*(0.3+1.5*exp(-age*4)))
                s.spark(m+faces[k]*0.03,0.26,l.beam*(3.0*on*exp(-age*7)),.star)
                if simd_dot(way,faces[k])<0,kept>0.01 {
                    let out=simd_reflect(way,faces[k]),hit=meet(m,out,20)
                    ray(m,m+out*(hit?.far ?? 20),kept*1.2,fade:0.05)
                    if let hit {strike(hit.pearl,l.beam,l.air,1.1*kept)}
                }
            }
            heart=max(heart,l.beam*(on*0.8*exp(-t*1.2)))
        }
    }

    // MARK: Light that runs round
    func above(_ k:Int)->V3 {let a=Float(k)*Float(tau)/24;return V3(cos(a)*ringWide,ringAt-0.16,sin(a)*ringWide)}
    mutating func chase() {
        for n in c.of(10) {
            let first=Int(n.luck(1)*23.99),way=n.luck(2)<0.5 ? 1:-1,t=Float(n.age),on=n.v*power,rounds=Int(min(t,Float(n.long))/0.0625)
            // The whole ring answers for a moment, then two lights run round it, across from each other.
            for k in 0..<24 {lamps[k]=max(lamps[k],on*0.7*exp(-t*6))}
            for j in max(0,rounds-30)...max(0,rounds) {
                for side in [0,12] {
                    let since=t-Float(j)*0.0625,k=((first+side+way*j)%24+24)%24
                    if since<0 {continue}
                    lamps[k]=max(lamps[k],on*1.6*exp(-since*3.2))
                    // A length of light falls down from it.
                    let top=above(k),ground:Float=0.02,head=top.y-0.55-since*9,tail=min(top.y-0.25,head+2.6)
                    if tail>ground {ray(V3(top.x,tail,top.z),V3(top.x,max(ground,head),top.z),on*0.9*exp(-since*0.8),halo:0.8)}
                    if head<ground,head>ground-4 {s.spark(V3(top.x,0.03,top.z),0.22,l.beam*(0.9*on*exp((head-ground)*0.9)))}
                }
            }
        }
        s.add("heliolamp",(0..<24).map{k in var q=Prop(at:above(k),size:1.5,turn:spin(-Float(k)*Float(tau)/24));q.glow=V4(l.rest*0.02+l.beam*3*lamps[k],1);return q})
        for k in 0..<24 where lamps[k]>0.06 {
            let p=above(k)-V3(0,0.36,0)
            s.spark(p,0.12,l.beam*lamps[k]*1.8);s.spark(p,0.5*l.soft,l.air*lamps[k]*0.12);s.lamps.append(Lamp(at:p-V3(0,0.15,0),reach:2.6,color:l.beam*0.8*lamps[k],size:0.1))
        }
    }

    // MARK: The crystal
    // The blades of color that it lets out, no two alike: which way, how steep, how long, how far they open and how bright.
    // The white light comes from above, so most of them leave below.
    static let blades:[(yaw:Float,rise:Float,long:Float,open:Float,bright:Float)]=[
        (2.95,-0.62,17,0.20,1.00),(-0.28,0.17,17,0.15,0.95),(0.42,-0.88,13,0.12,0.90),(3.62,0.58,14,0.10,0.65),(3.28,-0.07,9,0.07,0.60),(4.40,-1.05,9,0.09,0.60),
        (5.55,-0.52,10,0.06,0.55),(-0.75,0.95,7,0.05,0.45),(1.20,-1.18,7,0.05,0.45),(0.10,-0.25,5.5,0.04,0.50),(3.30,0.27,5,0.035,0.45)]
    mutating func bloom() {
        for n in c.of(11) {
            let on=n.v*power*(1-smooth(0,1,Float(n.after/0.9))),t=Float(n.age)
            if on<=0 {continue}
            // It steps back at once for each note that comes after it, so that the eye can go there. A chord played by hand is still one hit.
            let other=c.strikes.filter{$0.pad != 11 && $0.age>=0 && $0.age<n.age-0.12}.map{1-smooth(0.2,1.6,Float($0.after))}.max() ?? 0,quiet=1-0.67*other
            // White light hits. The blades shoot out, stay for a moment, and fall back to short dim ones.
            let out=1-pow(1-min(1,t/0.15),3),back=smooth(0.28,1.0,t),k=on*quiet*(1-0.75*back)
            heart=max(heart,pure*(k*1.5));fires=max(fires,k)
            for (r,x) in [(Float(0.016),Float(9)),(0.09,1.0),(0.5,0.05)] {s.beam(V3(0,26,0),hub,r,r,pure*(x*k*(r>0.05 ? mist:core)),fade:-0.6)}
            rims=max(rims,pure*(0.35*k))
            // They turn with the sphere, so a pearl keeps the color that hit it.
            let turn=spin((n.luck(1)-0.5)*0.7+t*0.30),flip:Float=n.luck(2)<0.5 ? -1:1
            for b in Rig.blades {
                let way=turn.act(V3(flip*cos(b.yaw)*cos(b.rise),sin(b.rise),sin(b.yaw)*cos(b.rise))),side=simd_normalize(simd_cross(way,V3(0,1,0))),up=simd_cross(side,way)
                let most=b.long*(0.15+0.85*out),far=blend(most,2.7+0.08*b.long,back),open=b.open*(0.3+0.7*out)*(1-0.35*back),glare=1-smooth(0.90,0.985,simd_dot(way,simd_normalize(s.eye-hub)))
                // Only the wide ones are still there after that.
                let bright=b.bright*glare*k*(1-back*(1-smooth(0.05,0.10,b.open)))
                var last:(V3,V3)?
                for i in 0..<9 {
                    let u=Float(i)/8,a=(u-0.4)*open,w=way*cos(a)+up*sin(a),down=w.y<0 ? hub.y / -w.y:1000,hue=spectrum(u)*bright
                    streak(w,far,min(far,down),open/8,hue*1.7)
                    if down>=far {last=nil;continue}
                    // On the floor its colors lie side by side.
                    let p=hub+w*down+V3(0,0.02,0),lies=hue*((1-smooth(0.45,1,down/far))*exp(-0.08*down))
                    if let last {s.beam(last.0,p,0.045,0.045,(last.1+lies)*0.9)}
                    s.spark(p,max(0.13,1.3*open/8*down/max(0.2,-w.y)),lies*0.45);last=(p,lies)
                }
                // The pearls it strikes go on sparkling, each in the color of its place in the blade.
                for i in at.indices {
                    let d=at[i]-hub,long=simd_length(d),q=d/max(0.1,long)
                    if simd_dot(q,way)<0.85 {continue}
                    let u=0.4+simd_dot(q,up)/max(0.22,b.open),past=max(0,abs(u-0.5)-0.5)*0.22,off=simd_dot(q,side),hit=smooth(0.25,0.6,exp(-(off*off+past*past)*40))*smooth(most+0.4,most-0.4,long)
                    if hit<=0 {continue}
                    let hue=spectrum(u),wink=0.5+0.5*sin(t*(5+4*n.luck(i,1))+6.28*n.luck(i,2)),kept=on*(0.5+0.5*quiet)*(0.6+0.8*exp(-t))*(0.45+0.85*wink)
                    strike(i,blend(l.pearl*own[i],blend(hue,pure,0.30)*kept,hit),blend(l.halo*own[i],hue*kept,hit),1)
                    s.spark(at[i]+simd_normalize(s.eye-at[i])*ball,0.20,blend(hue,pure,0.25)*(2.2*kept*hit*pow(wink,6)),.star)
                }
            }
            s.lamps.append(Lamp(at:hub+V3(0,-0.2,0.3),reach:9,color:pure*2.4*k,size:0.5))
            let front=hub+simd_normalize(s.eye-hub)*0.56
            s.spark(front,0.13,pure*4*k);s.spark(front,0.42,pure*0.35*k)
        }
        let lit=simd_reduce_max(heart),k=smooth(0,0.10,lit)
        var stone=Prop(at:hub,size:1.0,turn:spin(c.turn(32)),tint:V4(blend(pure,heart/max(1e-4,lit),k),1));stone.glow=V4(l.rest*(0.06*(1-k))+heart,fires)
        s.add("heliogem",[stone],shadow:false)
        rings()
    }
    // One color of a blade. It opens on its way, haze drifts through it, and it ends in nothing or on the floor.
    mutating func streak(_ way:V3,_ far:Float,_ stop:Float,_ open:Float,_ color:V3) {
        let first:Float=0.42,grow=max(1e-4,0.75*open),n=7
        guard stop>first+0.05,simd_reduce_max(color)*mist>0.002 else{return}
        func wide(_ x:Float)->Float {0.014+grow*x}
        func shine(_ x:Float)->Float {max(0.002,pow(wide(first)/wide(x),0.6)*(1-smooth(0.45,1,x/far))*exp(-0.05*x)*smoke(hub+way*x))}
        // In pieces that each open by the same share, or the two triangles of a line would bend it.
        var x=first,k=shine(x)
        for i in 1...n {
            let y=(wide(first)*pow(wide(stop)/wide(first),Float(i)/Float(n))-0.014)/grow,now=shine(y)
            s.beam(hub+way*x,hub+way*y,wide(x),wide(y),color*(k*mist),fade:log(k/now));x=y;k=now
        }
    }
    // The rings round the crystal. Each has a thin silver line on its edge, brightest where it runs across the light above,
    // and that place glides along as the ring turns. Light in the crystal falls on the inside of its far half.
    mutating func rings() {
        let outer=spin(c.turn(48)),middle=outer*spin(0.35+c.turn(40),V3(1,0,0)),inner=middle*spin(Float.pi/2)*spin(0.9+c.turn(28),V3(1,0,0)),upright=spin(Float.pi/2,V3(1,0,0))
        let see=simd_normalize(s.eye-hub),half=simd_normalize(see+simd_normalize(V3(-0.45,1,-0.30))),n=60
        s.add("helioring",[(Float(1.12),outer*spin(Float.pi/2,V3(0,0,1))*upright),(0.97,middle*upright),(0.82,inner*upright)].map{size,turn in
            func at(_ i:Int)->(V3,V3) {
                let a=Float(i)*Float(tau)/Float(n),out=turn.act(V3(cos(a),0,sin(a))),across=simd_dot(turn.act(V3(-sin(a),0,cos(a))),half)
                return (hub+out*size+see*0.04,l.above*(0.20+2.6*pow(max(0,1-across*across),36))+heart*(0.25+0.9*max(0,-simd_dot(out,see))))
            }
            var last=at(0)
            for i in 1...n {let next=at(i);s.beam(last.0,next.0,0.008,0.008,(last.1+next.1)*0.5);last=next}
            return Prop(at:hub,size:size,turn:turn)
        })
    }

    // Two people stand at the far side and look up. Beside them everything is as large as it is.
    // The strongest light in the room draws the edges of their coats, never two at once.
    mutating func people() {
        let shape=own.reduce(0,+)/Float(own.count),lines=max(cups.max()!,firing.max()!*0.4)
        let lights:[V3]=[l.pearl*(0.026*shape),l.beam*(0.014*lines),heart*0.020],some=lights.max{simd_reduce_max($0)<simd_reduce_max($1)}!
        let calm=simd_reduce_max(l.rest)*0.012,bright=simd_reduce_max(some),edge=bright>calm ? some:l.rest*0.012,cloth=blend(pure*0.8,some*(0.8/max(1e-5,bright)),smooth(calm,calm*3,bright))
        s.add("helioguest",[(V3(-2.5,0,-6.4),Float(1),Float(0.90)),(V3(-1.9,0,-6.7),0.94,1.12)].map{at,size,way in
            var q=Prop(at:at,size:size,turn:spin(Float.pi*way),tint:V4(cloth,1));q.glow=V4(edge,1);q.run.w=0.8;return q
        })
    }

    // MARK: The floor
    mutating func floor() {
        for n in c.of(4) {
            let t=Float(n.age),k=n.v*power,r=2.2+t*7.6
            if r<stageWide {circle(r,0.020,l.pearl*(1.3*k*exp(-t*0.9)));circle(r,0.16,l.halo*(0.05*k*exp(-t*0.9)))}
            for (j,x) in Shapes.rings.prefix(5).enumerated() {
                let since=t-Float(j)*0.25
                if since>0 {circle(x.wide,0.016,l.halo*(0.9*k*exp(-since*2.4)))}
            }
        }
        s.add("heliodial",[Prop(at:.zero)],shadow:false)
    }
    // Only 24 lamps shine on models. The weakest fade out before they would be left out.
    mutating func settle() {
        func strong(_ x:Lamp)->Float {simd_length_squared(x.color)*x.reach}
        var all=s.lamps.filter{strong($0)>1e-5}.sorted{strong($0)>strong($1)}
        if all.count>24 {let least=strong(all[24]);for i in 0..<24 {all[i].color*=sqrt(max(0,1-least/strong(all[i])))}}
        s.lamps=Array(all.prefix(24))
    }
}
private extension Card {
    init(_ x:Float,_ y:Float,_ z:Float,_ w:Float,_ h:Float,_ color:V3) {self.init(way:V3(x,y,z),half:SIMD2(w,h),color:color,soft:0.05,floor:false)}
}
private extension Played {
    func luck(_ i:Int,_ k:Int)->Float {Played.luck(start*3.7+Double(i)*1.31,k)}
}
// The colors of white light in order, evenly bright.
private func spectrum(_ u:Float)->V3 {
    let stops:[V3]=[light(0xff1020),light(0xff5a10),light(0xffc818),light(0x48ff38),light(0x18e8ff),light(0x2860ff),light(0x8a28ff)],x=clamp(u,0,0.9999)*6,i=Int(x)
    return blend(stops[i],stops[i+1],x-Float(i))
}

extension Diorama {
    static func heliograph(_ c:Cue)->Diorama? {
        var r=Rig(c)
        r.room();r.pearls();r.hang()
        r.beam();r.path();r.fan();r.cage();r.flips();r.chase();r.bloom()
        r.drawPearls();r.drawMirrors();r.drawHeads();r.people();r.floor();r.settle()
        return r.s
    }
}

extension Project {
    static func heliographDemo()->Project {
        // Single beams in the dark, then mirrors, then the pearls take their shapes, and in the end white light comes apart.
        let beams:[(Double,Double,Double)]=[(0,0.9,1),(1,0.45,0.6),(1.5,0.45,0.7),(2,0.9,0.95),(3,0.45,0.6),(3.5,0.45,0.8),(5,0.4,0.6),(5.5,0.4,0.75),(6,0.9,1),(7,0.25,0.6),(7.25,0.25,0.7),(7.5,0.25,0.8),(7.75,0.25,0.95),
            (17,0.4,0.7),(17.5,0.4,0.8),(18,0.9,1),(21.5,0.4,0.7),(22,0.4,0.8),(22.5,0.4,0.9),(25,0.4,0.7),(25.5,0.4,0.8),(26,0.9,0.9)]
        let rest:[(Int,Double,Double,Double)]=[(4,4,2,1),(1,8,3.4,1),(2,12,1.9,1),(10,14,1.9,1),(5,16,2.75,1),(8,19,0.8,1),(6,20,2.75,1),(9,23,0.9,1),(7,24,3.5,1),(3,26,1.75,0.9),(5,28,2.75,1),(11,28,2.75,1),(10,30,1.25,0.8),(4,30,1,0.8),(8,31,0.8,0.9)]
        return staged(heliographID,120,8,rest+beams.map{(0,$0.0,$0.1,$0.2)})
    }
}

import simd

// Carapace: a beetle of polished metal races along a road of black glass
// through the dark. Everything it meets was modelled in Blender
// (art/models/carapace.py). A place on the road is a beat, so what a note
// builds there comes closer and meets the beetle exactly on the note.
extension Staging {
    static let carapace=Staging(id:carapaceID,name:"Carapace",family:"Metal · Night road",note:"A beetle racing on light",
        pads:["Thump","Barrier","Left","Right","Jump","Hoop","Spikes","Pillars","Arms","Flare","Shift","Blossom","Off"],
        looks:["Abyss","Furnace","Ice Dawn"],
        lookHints:["Violet darkness and rails of light","Black iron before an orange sun","A pale morning on ice, with a black beetle"],
        dials:["Impact","Glow","Speed","Distance"],
        hints:["How hard the beetle lands, leaps and leans","How much light everything gives off","How fast the road comes","How far behind the beetle you fly","Brightness"],
        color:0,tail:4,ahead:7,
        presets:[("Close up",[0.9,1,0.8,0.45],0),("Blast furnace",[1.5,1.3,1.2,1.1],1),("First light",[0.8,0.9,0.7,1.2],2),("Overdrive",[1.7,1.3,1.5,1.3],0)],
        still:28.7,set:Diorama.carapace,demo:Project.carapaceDemo)
}

// The colors of one world. Only the blossom has the color `fire`. `sun` stands
// behind it, `deep` lies far below the road, `glass` and `shell` tint the road
// and the beetle.
private struct Night {
    enum Ink:Int,CaseIterable {case rail,bar,fin,hoop,spike,pillar,arm,star,fire,top,horizon,bottom,haze,sun,deep,key,over,back,glass,shell}
    var c:[V3]
    subscript(_ i:Ink)->V3 {c[i.rawValue]}
    func towards(_ o:Night,_ k:Float)->Night {
        var n=self
        if k>0 {n.c=zip(c,o.c).map{blend($0,$1,k)}}
        return n
    }
    init(_ inks:[Ink:(Int,Float)]) {c=Ink.allCases.map{i in inks[i].map{light($0.0,$0.1)} ?? V3(1,1,1)}}
}
// Every look, and the world that Shift opens in it.
private let nights:[(own:Night,other:Night)]=[
    (Night([.rail:(0x35e0ff,1),.bar:(0xff3fa4,1),.fin:(0xffdc9a,1),.hoop:(0x9b7bff,1),.spike:(0xc06bff,1),.pillar:(0x5f8dff,1),.arm:(0x5dffc0,1),.star:(0xf4f8ff,1),.fire:(0xff3a1e,1),
            .top:(0x06041a,0.22),.horizon:(0x31186a,0.20),.bottom:(0x010106,1),.haze:(0x28125a,0.30),.sun:(0x8a3ae0,0.34),.deep:(0x3a2ad0,0.16),.key:(0xb9b4ff,0.9),.over:(0xcfd6ff,2.0),.back:(0x6a5cff,0.22)]),
     Night([.rail:(0xc8ff3a,1),.bar:(0xffe04a,1),.fin:(0xffffff,1),.hoop:(0x4affa0,1),.spike:(0x9dff5a,1),.pillar:(0x3affd0,1),.arm:(0xffe98a,1),.star:(0xf8fff0,1),.fire:(0xff3a1e,1),
            .top:(0x010c10,0.25),.horizon:(0x0b4a3c,0.20),.bottom:(0x000302,1),.haze:(0x083a34,0.30),.sun:(0x2ad08a,0.30),.deep:(0x0a8a6a,0.14),.key:(0xc8ffd0,0.9),.over:(0xe8ffd6,2.0),.back:(0x2aff90,0.18)])),
    (Night([.rail:(0xff7a18,1.1),.bar:(0xffd05a,1),.fin:(0xfff0c0,1),.hoop:(0xffae3a,1),.spike:(0xff4a22,1),.pillar:(0xff9634,1),.arm:(0xff3f5e,1),.star:(0xfff4e0,1),.fire:(0x2affe0,1),
            .top:(0x080302,0.3),.horizon:(0x6a1c04,0.16),.bottom:(0xff4a08,0.035),.haze:(0x561604,0.22),.sun:(0xff6a14,0.42),.deep:(0xff5a0c,0.55),.key:(0xffb070,0.9),.over:(0xffdcb4,1.8),.back:(0xff5a1a,0.30)]),
     Night([.rail:(0xff4fd8,1),.bar:(0xff9ae8,1),.fin:(0xffffff,1),.hoop:(0xb06bff,1),.spike:(0xff6bd0,1),.pillar:(0x9a7bff,1),.arm:(0xffb0f0,1),.star:(0xfff0ff,1),.fire:(0x2affe0,1),
            .top:(0x0a0216,0.3),.horizon:(0x4a0c5c,0.20),.bottom:(0x12031c,0.4),.haze:(0x3c0a4c,0.28),.sun:(0xc030ff,0.36),.deep:(0xa020d0,0.24),.key:(0xffb0f0,0.9),.over:(0xffe0fa,1.9),.back:(0xc040ff,0.25)])),
    (Night([.rail:(0x18a0ff,1),.bar:(0x4a4cff,1),.fin:(0xffffff,1),.hoop:(0x3ad0ff,1),.spike:(0x9af0ff,1),.pillar:(0x4aa0f0,1),.arm:(0x3ad8e8,1),.star:(0xffffff,1),.fire:(0xff1230,1),
            .top:(0x0a5cb0,0.50),.horizon:(0xb4dcff,0.56),.bottom:(0x063a6c,0.8),.haze:(0x86b4e4,0.50),.sun:(0xffa468,0.95),.deep:(0x2a6a90,0.0),.key:(0xffc890,3.4),.over:(0xffffff,1.3),.back:(0x9cc8e8,0.5),.glass:(0xffffff,26),.shell:(0x4a5058,1)]),
     Night([.rail:(0xffb83a,1),.bar:(0xffe08a,1),.fin:(0xffffff,1),.hoop:(0xffd98a,1),.spike:(0xffe8b0,1),.pillar:(0xffb84a,1),.arm:(0xfff0c8,1),.star:(0xffffff,1),.fire:(0xff1230,1),
            .top:(0x050a26,0.45),.horizon:(0x1c2c78,0.34),.bottom:(0x01030c,1),.haze:(0x16225c,0.45),.sun:(0x5a7aff,0.30),.deep:(0x2a4ad0,0.20),.key:(0xffe0b0,1.0),.over:(0xfff0d8,2.0),.back:(0x4a6aff,0.35)]))]

// The way ahead as the beetle sees it: a line on flat ground that the turns
// bend. A place on it is so many units ahead of the beetle, or behind it.
private struct Road {
    static let back:Float=9,front:Float=66,step:Float=0.5
    // A part of the speed does not follow the dial, so the road never stands still.
    static let least=3.5,most=6.5
    let pace:Float
    private let c:Cue
    private var spots=[V3](),turns=[Float]()
    init(_ c:Cue) {
        self.c=c;pace=Float(Road.least+Road.most*Double(c.speed))
        let pace=pace
        // Slow bends of its own. A loop holds whole ones.
        let waves=[(22.0,Float(0.16)),(9.0,Float(0.055))].map{w->(at:Float,rate:Float,size:Float) in
            let n=c.lap.map{max(1,($0/w.0).rounded())/$0} ?? 1/w.0
            return (Float((c.clock*n).truncatingRemainder(dividingBy:1)*tau),Float(n*tau),w.1*Float(min(1,1/(n*w.0))))
        }
        let bends=c.strikes.filter{$0.pad==2 || $0.pad==3}.map{(age:Float($0.age),long:Float($0.long),sweep:($0.pad==2 ? -1:1)*(0.34+0.38*$0.v))}
        func heading(_ d:Float)->Float {
            let x=d/pace
            var h=waves.reduce(Float(0)){$0+$1.size*sin($1.at+$1.rate*x)}
            for b in bends {
                let u=b.age+x
                // It swings at once and finds its old way slowly.
                if u>0 {h+=b.sweep*(1-exp(-u/0.32)+0.14*min(u,b.long))*(1-smooth(0,3.6,u-b.long))}
            }
            return h
        }
        let n=Int(Road.back/Road.step),m=Int(Road.front/Road.step)
        turns=(-n...m).map{heading(Float($0)*Road.step)}
        spots=[V3](repeating:.zero,count:n+m+1)
        func move(_ i:Int)->V3 {let h=(turns[i]+turns[i+1])*0.5;return V3(sin(h),0,-cos(h))*Road.step}
        for i in n..<n+m {spots[i+1]=spots[i]+move(i)}
        for i in stride(from:n-1,through:0,by:-1) {spots[i]=spots[i+1]-move(i)}
    }
    subscript(_ d:Float)->(at:V3,turn:Float) {
        let x=clamp((d+Road.back)/Road.step,0,Float(spots.count-1)-0.001),i=Int(x),k=x-Float(i)
        return (blend(spots[i],spots[i+1],k),blend(turns[i],turns[i+1],k))
    }
    // A place beside the road or over it.
    func place(_ d:Float,_ x:Float=0,_ y:Float=0)->V3 {let f=self[d];return f.at+V3(cos(f.turn)*x,y,sin(f.turn)*x)}
    // Things about `gap` units apart that pass by: how far ahead each one is, and
    // its number. In a loop the gap gives way a little, so that whole ones pass.
    func every(_ gap:Double,_ from:Float,_ to:Float)->(gap:Float,list:[(d:Float,id:Int)]) {
        let speed=Double(c.speed),n:Double,g:Double,u:Double
        if let lap=c.lap {
            let a=max(1,(lap*Road.least/gap).rounded()),b=(lap*Road.most*speed/gap).rounded()
            n=a+b;g=lap*Double(pace)/n;u=c.clock/lap*a+(b>0 ? Double(c.turn(lap*speed/b))/tau:0)
        }else{
            n=0;g=gap;u=c.clock*Road.least/gap+Double(c.turn(gap/Road.most))/tau
        }
        let part=u-u.rounded(.down),first=(c.clock*Double(pace)/g-part).rounded()
        let list=stride(from:(Double(from)/g+part).rounded(.up),through:(Double(to)/g+part).rounded(.down),by:1).map{j->(Float,Int) in
            let k=first+j
            return (Float((j-part)*g),Int(n>0 ? k-(k/n).rounded(.down)*n:k))
        }
        return (Float(g),list)
    }
}

private func sq(_ x:Float)->Float {x*x}

extension Diorama {
    // A ring of light between two directions.
    fileprivate mutating func halo(_ at:V3,_ a:V3,_ b:V3,_ r:Float,_ wide:Float,_ color:V3,_ parts:Int=88) {
        if simd_reduce_max(color)<0.003 {return}
        var last=at+a*r
        for i in 1...parts {
            let w=Float(i)/Float(parts)*Float.pi*2,p=at+(a*cos(w)+b*sin(w))*r
            beam(last,p,wide,wide,color);last=p
        }
    }
    static func carapace(_ c:Cue)->Diorama? {
        var s=Diorama()
        let hard=c.size,shine=c.weight,road=Road(c),pace=road.pace
        let X=V3(1,0,0),Y=V3(0,1,0)
        func ago(_ n:Played)->Float {Float(n.age)}
        func on(_ n:Played,_ fall:Float)->Float {1-smooth(0,fall,Float(n.after))}

        // MARK: Which world it is
        var (night,other)=nights[c.look]
        // The first voice color leaves every world its own. Any other lights the rails.
        if c.color != 0 {night.c[0]=blend(night[.rail],c.tone*1.05,0.8)}
        let away=c.of(10).reduce(Float(0)){max($0,on($1,0.30))}
        let here=night.towards(other,away)
        // The stretch of road that lies in the other world, as far as it can be seen.
        let shifts=c.strikes.filter{$0.pad==10}.map{(-Float($0.age)*pace,Float($0.long-$0.age)*pace)}
        func world(_ d:Float)->Night {away>0 ? here:shifts.contains{d>=$0.0 && d<$0.1} ? other:night}

        // MARK: What the notes do to the beetle
        // Every blow from above: thumps, and landings after a jump.
        var blows=[(age:Float,v:Float)]()
        for n in c.of(0) {blows.append((ago(n),n.v))}
        let drop:Float=0.13
        var high:Float=0,open:Float=0,flap:Float=0
        for n in c.of(4) {
            let a=ago(n),z=Float(n.after),up=(1-exp(-a/0.085))*(0.80+0.35*n.v)*(0.45+0.55*hard)
            if z<drop {high=max(high,up*(1-z*z/(drop*drop))+0.05*sin(a*5));open=max(open,smooth(0,0.10,a+0.03))}
            else{blows.append((z-drop,n.v*0.85));open=max(open,1-smooth(0,0.22,z-drop))}
            flap=sin(a*Float.pi*2*4.5)
        }
        var slam:Float=0,kick:Float=0
        for b in blows {
            slam+=b.v*exp(-b.age/0.11)*cos(b.age*19)
            if b.age<0.34 {kick+=b.v*exp(-b.age/0.075)*cos(b.age*30)}
        }
        slam=clamp(slam,-0.5,1.3)*hard;kick=clamp(kick,-1,1.5)*hard
        // In a bend it leans in at once, and its tail slides out to the rail.
        var lean:Float=0
        for n in c.strikes where n.age>=0 && (n.pad==2 || n.pad==3) {
            let a=ago(n);lean+=(n.pad==2 ? -1:1)*(0.55+0.45*n.v)*smooth(-0.02,0.03,a)*(1-smooth(0.12,0.62,a-Float(max(0.25,n.long))))
        }
        lean=clamp(lean,-1.2,1.2)
        let head=road[0].turn,ahead=V3(sin(head),0,-cos(head)),right=V3(cos(head),0,sin(head))
        // From right, up and back, as the beetle sees it, to the world.
        func way(_ x:Float,_ y:Float,_ z:Float)->V3 {right*x+Y*y-ahead*z}
        let swing=sin(c.turn(16))*0.05+0.03*sin(c.turn(7,0.3)),breath=0.5+0.5*sin(c.turn(4))
        let body=way(-lean*0.36+swing,high+0.012*breath,0)
        let pose=spin(-head-lean*0.20*(0.6+0.4*hard)-swing*0.4)*spin(-lean*0.36*(0.5+0.5*hard)-swing*0.5,V3(0,0,1))*spin(0.045+0.20*min(1,high)*open-0.05*slam,X)
        // Light runs from its head to its tail on everything that hits.
        let last=c.strikes.last{$0.age>=0 && $0.pad<10}
        let wake=c.any(0.35)*shine

        // MARK: Camera
        let far=0.50+0.50*c.spread
        let tall:Float=(0.90+0.05*sin(c.turn(20)))*far+0.10+high*0.68-0.11*kick,aside:Float=0.10*sin(c.turn(28,0.2))-lean*0.22
        s.eye=blend(road[-2.75*far].at,ahead*(-2.75*far),0.62)+way(aside,tall,-0.10*kick)
        s.aim=blend(ahead*10,road[10].at,0.34)+Y*(-0.42+high*0.42-0.22*kick)
        s.angle=61+4*min(1,open)-3*kick;s.lean=lean*0.16+0.012*sin(c.turn(24,0.4))
        s.focus=2.9;s.aperture=0
        s.beat=Float(c.beat);s.seconds=Float(c.beat*60/c.tempo)

        // MARK: Light and air
        s.top=here[.top];s.horizon=here[.horizon];s.bottom=here[.bottom];s.haze=here[.haze]
        s.thick=c.look==2 ? 0.017:0.015;s.clear=7;s.settle=c.look==2 ? 0.05:0.07
        // At dawn the light comes low from ahead, and everything throws a long shadow towards us.
        s.key=simd_normalize(c.look==2 ? way(0.42,0.40,-0.80):way(-0.45,0.85,-0.35));s.sun=here[.key]*1.2;s.softness=0.06;s.middle=body;s.reach=3.4;s.dark=0.9
        s.stars=c.look==2 ? 0.2:0.5;s.twinkle=c.turn(16);s.dust=0.34;s.low=here[.sun]*2.2;s.high=here[.rail]*0.22
        s.floor=0.002;s.edge=0;s.mirror=1;s.groundRough=0.1
        s.bloom=1.1;s.vignette=0.34;s.grain=0.22;s.exposure=1.05;s.corners=0.7
        // Long soft lights over the road, and a gantry of light that passes over in time.
        s.cards=[Card(way:way(0,1,-0.10),up:ahead,half:SIMD2(0.13,1.0),color:here[.over],soft:0.10),
                 Card(way:way(-0.80,0.62,0.15),up:ahead,half:SIMD2(0.05,1.3),color:here[.over]*0.55,soft:0.05),
                 Card(way:way(0.80,0.62,0.15),up:ahead,half:SIMD2(0.05,1.3),color:here[.over]*0.55,soft:0.05),
                 Card(way:way(0,0.30,1),half:SIMD2(0.9,0.22),color:here[.back],soft:0.35),
                 Card(way:way(0,0.10,-1),half:SIMD2(0.8,0.10),color:here[.horizon]*2.4,soft:0.12)]
        for (z,_) in road.every(Double(pace),-9,14).list.prefix(2) {
            let p=way(0,3.0,-z),d=simd_length(p)
            s.cards.append(Card(way:p,up:ahead,half:SIMD2(1.6/d,0.05/d),color:blend(here[.over],here[.rail]*3,0.7)*(1-smooth(9,13,z)),soft:0.025))
        }

        // MARK: The road
        // Every blow sends a wave up the road, as far as the horizon. It throws up
        // one panel after the other and takes the rails along, and light rides on it.
        func wave(_ d:Float)->Float {blows.reduce(Float(0)){
            let a=$1.age,q=d-1.4-23*a-3*a*a
            return a>3.4 ? $0:$0+$1.v*(1-0.45*smooth(0,2.4,a))*exp(-sq(q/(q>0 ? 1.1:2.3+0.02*d)))}}
        // Far away it is higher, or nobody would see it.
        func ride(_ d:Float)->Float {d<0 ? 0:wave(d)*(0.30+0.040*d)*(0.4+0.6*hard)}
        // A long thump is a lane of light, a jump is a hole in the road.
        let lanes=c.strikes.filter{$0.pad==0 && $0.long>0.6}.map{(-Float($0.age)*pace,Float($0.long-$0.age)*pace,$0.v)}
        let holes=c.strikes.filter{$0.pad==4}.map{(-Float($0.age)*pace+1.2,Float($0.long-$0.age)*pace-0.6)}
        var plates=[Prop](),sides=[Prop](),rails=[Prop]()
        let slabs=road.every(2,-7,Road.front-3),long=slabs.gap
        for (d,_) in slabs.list {
            let a=road[d],b=road[d+long],w=world(d+1)
            let ra=V3(cos(a.turn),0,sin(a.turn)),rb=V3(cos(b.turn),0,sin(b.turn)),fa=V3(sin(a.turn),0,-cos(a.turn))
            let wa=wave(d),wb=wave(d+long),ya=ride(d),rise=ride(d+long)-ya,run=wave(d+1)
            let lane=lanes.reduce(Float(0)){d+1>=$1.0 && d+1<$1.1 ? max($0,$1.2):$0}
            let q=spin(-a.turn)*spin(atan2(rise,long)-Float.pi/2,X)
            // Each piece follows a line of its own beside the middle and bends with it.
            // Rails are a little longer than their place, so no gap opens in a bend.
            func laid(_ x:Float,_ wide:Float,_ y:Float=0,_ more:Float=1)->Prop {
                let p=a.at+ra*x,v=b.at+rb*x-p,m=2*simd_dot(v,ra)/(wide*4)
                var o=Prop(at:p+Y*(ya+y),sizes:V3(wide,simd_dot(v,fa)/(2-0.48*abs(m))*more,1),turn:q);o.move.y=m
                return o
            }
            let whole=(wa+wb)*0.5,calm=1-0.9*smooth(5,24,d)
            if !holes.contains(where:{d+1>$0.0 && d+1<$0.1}) {
                var p=laid(0,1,0.22*(ya+rise*0.5));p.tint=V4(w[.glass],1);p.glow=V4(w[.rail]*((0.30*calm+1.5*lane+4.2*whole)*shine),0);p.skin.w = -0.75;plates.append(p)
                if whole>0.12,d>0 {
                    let y=1.22*ya+0.03,w=0.016+0.0022*d
                    s.beam(a.at-ra*1.02+Y*y,a.at+ra*1.02+Y*y,w,w,world(d)[.rail]*(7*sq(whole)*shine))
                }
                for k:Float in [-1,1] {var p=laid(k*0.52,k,-0.20*(ya+rise*0.5));p.tint=V4(w[.glass]*0.8,1);p.glow=V4(w[.rail]*((0.22*calm+3.0*whole)*shine),0);p.skin.w = -0.62;sides.append(p)}
            }
            for k:Float in [-1,1] {
                var p=laid(k*1.16,k,abs(slam)*0.05*exp(-abs(d)*0.5),1.008);p.glow=V4(w[.rail]*((0.95+2.2*run+1.2*whole)*shine),0);rails.append(p)
                if d<16 {
                    let x=k*1.16,y=ya+0.085,ink=blend(w[.rail],V3(1,1,1),0.45)*((0.9+2*run+whole)*(1-smooth(8,16,d))*shine)
                    s.beam(a.at+ra*x+Y*y,b.at+rb*x+Y*(y+rise),0.007,0.007,ink)
                }
                // Far away the tube of light is thinner than a pixel, so a line of light takes over.
                if d>9 {
                    let x=k*1.16,y=ya+0.06,on=(0.55+1.8*run+whole)*smooth(9,22,d)*shine
                    s.beam(a.at+ra*x+Y*y,b.at+rb*x+Y*(y+rise),0.030,0.030,w[.rail]*on)
                }
            }
        }
        s.add("roadplate",plates,shadow:false);s.add("roadside",sides,shadow:false);s.add("roadrail",rails,shadow:false)
        for b in blows where b.age<1.8 {
            let d=1.4+23*b.age+3*b.age*b.age
            if d<Road.front-6 {s.lamps.append(Lamp(at:road.place(d,0,1.0+ride(d)),reach:9,color:world(d)[.rail]*(1.4*b.v*shine*(1-b.age/1.8)),size:0.5))}
        }

        // MARK: The beetle
        do {
            let base=simd_float3x3(pose)*simd_float3x3(diagonal:V3(1+0.13*slam,1-0.32*max(-0.4,slam),1+0.08*slam)),still=simd_quatf(ix:0,iy:0,iz:0,r:1)
            // A part of it, turned about its hinge. Those on the left are the mirror image.
            func part(_ side:Float,_ at:V3,_ q:simd_quatf,_ sizes:V3=V3(1,1,1))->Prop {
                let flip=simd_float3x3(diagonal:V3(side,1,1)),m=(base*flip*simd_float3x3(q)*simd_float3x3(diagonal:sizes)).transpose,t=body+base*(flip*at)
                var p=Prop();p.x=V4(m.columns.0,t.x);p.y=V4(m.columns.1,t.y);p.z=V4(m.columns.2,t.z)
                p.tint=V4(here[.shell],1);p.glow=V4(here[.rail]*((0.42+0.12*breath+1.9*wake+1.6*open)*shine),0)
                if let n=last,n.age<0.8 {let a=ago(n);if a<=0.28 {p.run=V4(a*4.5-0.05,0.16,2.2*exp(-a*3.2),0)}}
                return p
            }
            // The wing cases lift and swing out. A wing is folded small under its case until there is room.
            let o=smooth(0,1,open),go=smooth(0.18,1,o),long=0.42+0.58*go,Z=V3(0,0,1),hinge=V3(0.150,0.390,-0.165)
            let lifted=spin(0.66*o)*spin(-0.42*o,Z)*spin(-0.98*o,X),beat=flap*smooth(0.8,1,open)
            let unfolded=spin((0.20+0.34*beat)*go,Z)*spin(-1.42+1.26*go)
            s.add("beetle",[part(1,.zero,still)])
            s.add("beetlecase",[-1,1].map{part($0,hinge+V3(0.035,0.02,-0.03)*o-lifted.act(hinge),lifted)})
            s.add("beetlewing",[-1,1].map{part($0,V3(0.120,0.330-0.045*(1-go),-0.080),unfolded,V3(long,1,long))})
            s.lamps.append(Lamp(at:body+way(0,0.10,0.35),reach:2.4,color:here[.rail]*((0.10+0.5*wake+0.6*open)*shine),size:0.25))
        }

        // MARK: Thump
        s.add("roadpad",c.strikes.filter{$0.pad==0 && -ago($0)*pace<Road.front-4 && ago($0)*pace<5}.map{n in
            let d = -ago(n)*pace,f=road[d],w=world(d),hit:Float=n.age>=0 ? 3.4*exp(-ago(n)*3):0
            var p=Prop(at:f.at+Y*(0.004+1.22*ride(d)),size:0.98,turn:spin(-f.turn))
            p.glow=V4(w[.rail]*((0.75+0.35*n.v+hit)*shine),0);return p},shadow:false)
        for b in blows where b.age<1.3 {
            let r=0.75+16*b.age,k=b.v*shine*sq(max(0,1-r/9))
            s.halo(body*V3(1,0,1)+Y*0.03,right,ahead,r,0.030+0.05*b.age,here[.rail]*4.6*k)
            s.halo(body*V3(1,0,1)+Y*0.03,right,ahead,r*0.78,0.014+0.03*b.age,here[.rail]*1.6*k)
            if b.age<0.5 {
                s.lamps.append(Lamp(at:body+Y*0.12,reach:5,color:here[.rail]*(2.6*b.v*shine*exp(-b.age*9)),size:0.5))
                // Grit jumps off the road.
                for i in 0..<26 {
                    let l=(0..<4).map{Played.luck(Double(i)*3.7,$0)},w=Float(i)/26*Float.pi*2,t=b.age
                    let o=0.55+(2.2+2.6*l[0])*t,y=(1.1+1.6*l[1])*t-5.2*t*t
                    if y>0 {s.spark(body*V3(1,0,1)+way(cos(w)*o,y+0.02,sin(w)*o+pace*0.35*t),0.010+0.010*l[2],here[.rail]*(5*b.v*shine*(1-t*2)))}
                }
            }
        }

        // MARK: Barrier
        // It is worked out early where the bar breaks.
        Models.find("roadbar")?.prepare()
        var bars=[Prop](),shards=[Prop]()
        for n in c.strikes where n.pad==1 {
            // It meets the horns, not the middle of the beetle.
            let a=ago(n),d = -a*pace+0.85,ink=world(d)[.bar]
            if a<0 {
                if d>Road.front-4 {continue}
                let f=road[d]
                for side:Float in [-1,1] {var p=Prop(at:f.at+Y*ride(d),sizes:V3(side,1,side)*smooth(-7,-6.4,a),turn:spin(-f.turn));p.glow=V4(ink*((0.80+1.1*exp(a*1.5))*shine),0);bars.append(p)}
                continue
            }
            // Its halves are blown open to both sides. One is the other turned round, so their
            // pieces never fly alike. They ride along and sink while the note lasts, then drop
            // to the road and pass the lens.
            // Their time runs fast on the blow, nearly stands while it is held, and then runs on.
            let z=Float(n.after),held=min(a,Float(n.long)),time=0.14+0.55*(1-exp(-a/0.07))+0.16*held+2.4*z,force=1.5*(0.55+0.45*hard)*(0.7+0.3*n.v)
            let back=pace*(z-0.20*(1-exp(-z/0.20)))+0.55*(1-exp(-a/0.12)),up=0.25*(1-exp(-a/0.12))-2.2*z*z
            if back>5 {continue}
            let blown=1-exp(-a/0.06),apart=0.06+(0.62*blown+0.24*held+1.8*z)*(0.4+0.6*hard)
            for side:Float in [-1,1] {
                var p=Prop(at:way(side*apart,up,back-0.85),sizes:V3(side,1,side),turn:spin(-head-side*0.75*blown)*spin(-side*0.30*blown,V3(0,0,1)))
                p.move=V4(force,time,(0.22+1.4*exp(-a*5))*n.v*shine,0);p.run=V4(ink*1.6,0);p.glow=V4(ink*((0.30+4.8*exp(-a*7))*n.v*shine),0);shards.append(p)
            }
            let hit=way(0,0.45,-0.95),k=n.v*shine
            s.spark(hit,0.42,blend(ink,V3(1,1,1),0.35)*(5*k*exp(-a*13)))
            s.halo(hit,right,Y,0.35+11*a,0.030+0.05*a,ink*(4.5*k*sq(max(0,1-a/0.42))),72)
            s.lamps.append(Lamp(at:hit+Y*0.2,reach:6,color:ink*(4*k*exp(-a*6)+0.5*k*on(n,0.3)),size:0.5))
            for i in 0..<54 {
                let l=(0..<5).map{Played.luck(n.start*3.3+Double(i),$0)},t=held*0.25*(1-exp(-held*3))+min(a,0.12)+z
                let w=l[0]*Float.pi*2,r=(0.3+5.5*l[1])*t,q=V3(cos(w)*r,sin(w)*r*0.8+0.4*t-3*t*t,pace*0.8*z-2.5*t*l[2]+0.6*t)
                let p=hit+way(q.x,q.y,q.z)
                if t<0.9 {s.spark(p,0.010+0.012*l[3],blend(ink,V3(1,1,1),0.3)*(6*k*(1-t/0.9)*(0.5+0.5*l[4])))}
            }
        }
        s.add("roadbar",bars);s.add("roadbar",shards,.broken)

        // MARK: Left and Right
        // Blades stand along the outside of the bend, and the outer legs grind sparks off the rail.
        var fins=[Prop]()
        for n in c.strikes where n.pad==2 || n.pad==3 {
            let a=ago(n),side:Float=n.pad==2 ? 1:-1,far=max(0.9,Float(n.long))*pace
            for i in 0..<min(40,Int(far/1.3)) {
                let o=Float(i)*1.3,d=o-a*pace
                if d<(-4) || d>Road.front-4 {continue}
                let f=road[d],run=exp(-sq((o-(a*pace+1))/2.4)),age=a+min(0,0.5-o/pace*0.1)
                var p=Prop(at:road.place(d,side*1.34,-0.03+ride(d)),sizes:V3(side,1,1)*(0.92*smooth(-7,-6.3,age)),turn:spin(-f.turn))
                p.glow=V4(world(d)[.fin]*((0.45+0.9*sq(sq(0.5+0.5*sin(o*0.9-a*16)))+2.4*run*(a>=0 ? 1:0))*shine),0);fins.append(p)
            }
            guard a>=0,a<max(0.25,Float(n.long))+0.6 else{continue}
            let grip=max(0.25,Float(n.long))+0.12,ink=here[.fin],from=body*V3(1,0,1)+way(side*0.76,0.09,0.12)
            for i in 0..<96 {
                let l=(0..<5).map{Played.luck(n.start*2.9+Double(i),$0)},life=0.20+0.26*l[0]
                // Each one starts again and again, so the shower lasts as long as the note.
                let u=a/life-l[1],turn=u.rounded(.down),t=(u-turn)*life
                if u<0 || a-t>grip {continue}
                let m=Played.luck(Double(turn)*1.7+Double(i),9),v=V3(-side*(0.3+2.4*m)*(0.3+l[2]),1.2+4.2*l[3],pace*(0.55+0.5*l[4]))
                func at(_ t:Float)->V3 {from+way(v.x*t,v.y*t-8*t*t,v.z*t)}
                let p=at(t),q=at(max(0,t-0.045)),k=n.v*shine*(1-t/life)*(0.5+0.5*hard)*smooth(0.9,1.8,simd_length(p-s.eye))
                if p.y>0 {s.beam(p,q,0.0055,0.0015,ink*(26*k),fade:1.6);s.spark(p,0.008,blend(ink,V3(1,1,1),0.4)*(16*k))}
            }
            let spark=n.v*shine*(1-smooth(grip,grip+0.1,a))*(0.75+0.25*sin(a*70))
            s.spark(from+Y*0.03,0.10,ink*(5*spark));s.spark(from+Y*0.03,0.035,ink*(9*spark),.star)
            s.lamps.append(Lamp(at:from+Y*0.22+way(-side*0.1,0,0.1),reach:3.4,color:ink*(0.8*spark),size:0.12))
        }
        s.add("roadfin",fins,shadow:false)

        // MARK: Hoop
        // One to fly through on the note, and one more for every half beat that it lasts.
        var hoops=[Prop]()
        for n in c.strikes where n.pad==5 {
            for i in 0...max(0,min(24,Int((n.long-0.26)/0.5))) {
                let a=ago(n)-Float(i)*0.5,d = -a*pace,k=n.v*shine
                if d>Road.front-4 || a>1 {continue}
                let ink=world(d)[.hoop]
                if d>(-4) {
                    let f=road[d],hit:Float=a>=0 ? 5*exp(-a*4):0
                    var p=Prop(at:f.at+Y*(0.62+0.5*ride(d)),size:1.13*smooth(-7,-6.4,a)*(1+(a>0 ? 0.35*a:0)),turn:spin(-f.turn)*spin(a*0.8+Float(i)*0.4,V3(0,0,1)))
                    p.glow=V4(ink*((0.75+0.8*exp(a*1.4)*(a<0 ? 1:0)+hit)*shine),0);hoops.append(p)
                }
                if a>=0 {
                    s.halo(body+way(0,0.42,-5*a),right,Y,1.72+3.2*a,0.022+0.05*a,ink*(4*k*exp(-a/0.16)))
                    s.halo(body+way(0,0.42,-9*a),right,Y,1.72-0.6*a,0.014,ink*(2*k*exp(-a/0.24)))
                    s.lamps.append(Lamp(at:body+Y*1.3,reach:5,color:ink*(3.4*k*exp(-a*7)),size:0.8))
                }
            }
        }
        s.add("roadhoop",hoops,shadow:false)

        // MARK: Spikes
        // They burst out along both edges, the next pair always a moment later.
        var spikes=[Prop]()
        for n in c.strikes where n.pad==6 {
            let a=ago(n),z=Float(n.after)
            for i in 0..<min(40,9+Int(Float(n.long)*pace/3.8)) {
                let o=2.2+3.8*Float(i),d=o-a*pace,late=max(0.050*Float(i),(o-36)/pace),t=a-late
                if d<(-4) || d>Road.front-4 {continue}
                let up=t<0 ? 0.10*smooth(-7,-6,a):min(1,0.30+t/0.045)+0.16*exp(-t/0.10)*sin(t*30),gone=smooth(0,0.30,z-0.02*Float(i))
                for side:Float in [-1,1] {
                    let l=Played.luck(n.start+Double(i)*1.3+Double(side),4),big=(1.10+0.50*l)*(0.75+0.25*n.v)*(0.7+0.3*hard),f=road[d]
                    var p=Prop(at:road.place(d,side*(1.50+0.10*l),-0.12-1.5*(1-up*(1-0.93*gone))),sizes:V3(side,1,1)*big,turn:spin(-f.turn+(l-0.5)*0.5))
                    p.glow=V4(world(d)[.spike]*((0.40+(t<0 ? 0.5:0.35+3.6*exp(-t*3.6))*(1-gone))*n.v*shine*(1-0.65*smooth(10,40,d))),0);spikes.append(p)
                }
            }
            if a>=0,a<0.8 {s.lamps.append(Lamp(at:road.place(min(20,2+a*40),0,0.8),reach:7,color:here[.spike]*(4*n.v*shine*exp(-a*3)),size:1))}
        }
        s.add("roadspikes",spikes)

        // MARK: Pillars
        // On the note the nearest pair shoots up, and behind it one more on every quarter
        // of a beat, as long as it is held. Before that only their feet can be seen.
        var columns=[Prop](),ledges=[Prop]()
        for n in c.strikes where n.pad==7 {
            let a=ago(n),long=max(0.5,Float(n.long)),z=max(0,a-long),lo=max(0,Int((a*pace-8.6)/5.6)),hi=min(Int(long*4+0.01),Int(max(-1,(a*pace+Road.front-8.6)/5.6)))
            if lo>hi {continue}
            for i in lo...hi {
                let d=4.6+5.6*Float(i)-a*pace,t=a-0.25*Float(i),sink=z-0.010*max(0,d),leave=9*sq(max(0,sink-0.22)/0.35)
                if d<(-4) || leave>14 {continue}
                let tall=t<0 ? 0:(0.30+0.70*(1-sq(1-min(1,t/0.14)))+0.02*exp(-t*6)*sin(t*40))*(1-smooth(0,0.26,sink)),hit:Float=t<0 ? 0:exp(-t*4.5)
                for side:Float in [-1,1] {
                    let f=road[d],p0=road.place(d,side*2.45,-leave),sunk:Float=t<0 ? 0:0.12*exp(-t*7)*cos(t*24)*hard
                    // The slab gives way under the push. Its near edge is a line of light.
                    let on=V3(sin(f.turn),0,-cos(f.turn)),over=V3(cos(f.turn),0,sin(f.turn)),lit=world(d)[.pillar]*((0.22+1.8*hit)*n.v*shine)
                    let near=road.place(d,side*2.36,-0.01-sunk-leave)-on*0.95,tip=near+on*0.24
                    var q=Prop(at:near,sizes:V3(1.75,0.90,1),turn:spin(-f.turn)*spin(-Float.pi/2,X))
                    q.tint=V4(world(d)[.glass]*0.8,1);q.skin.w = -0.62;q.glow=V4(lit,0);ledges.append(q)
                    for k:Float in [-1,1] {s.beam(near+over*(k*0.88),tip,0.010,0.010,lit)}
                    var p=Prop(at:p0-Y*sunk,size:1,turn:spin(-f.turn));p.move.x=0.8*clamp(tall,0,1)
                    p.glow=V4(world(d)[.pillar]*((0.55+4*hit)*n.v*shine),0);columns.append(p)
                    if t>=0,t<0.55,leave<0.5 {
                        let at=V3(p0.x,0.02,p0.z),k=n.v*shine*sq(1-t/0.55)
                        s.halo(at,right,ahead,0.65+5*t,0.035,here[.pillar]*(3.4*k),26)
                        s.lamps.append(Lamp(at:at+Y*(0.35+3*tall)-right*side*0.6,reach:4.5,color:here[.pillar]*(3.2*n.v*shine*exp(-t*6)),size:0.4))
                    }
                }
            }
        }
        s.add("roadpillar",columns);s.add("roadplate",ledges,shadow:false)

        // MARK: Arms
        // They come with the road, close over it on the note and go along while it lasts.
        var arms=[Prop]()
        for n in c.strikes where n.pad==8 {
            let a=ago(n),z=Float(n.after)
            for i in 0..<3 {
                let late=0.05*Float(i),t=a-late,o=4.4+5.4*Float(i),d=t<0 ? o-t*pace:o-pace*(z-0.25*(1-exp(-z/0.25)))
                if d>Road.front-4 || d<(-4) {continue}
                let f=road[d],shut=t<0 ? 0:1-exp(-t/0.045)*cos(t*22),wide=0.20+0.75*(1-shut)+0.9*smooth(0,0.5,z)
                for side:Float in [-1,1] {
                    var p=Prop(at:road.place(d,side*(3.7+0.25*Float(i)),-3.0),sizes:V3(side,1,1)*(1.10+0.10*Float(i))*smooth(-7,-6,a),turn:spin(-f.turn)*spin(-side*wide,V3(0,0,1)))
                    p.move.x=(a*0.42+Float(i)*0.21+(side>0 ? 0:0.13)+20).truncatingRemainder(dividingBy:1)
                    let beat=max(0,t)*2,u=beat-beat.rounded(.down),k=n.v*shine
                    p.glow=V4(world(d)[.arm]*((t<0 ? 0.35:0.55+2.6*exp(-t*5)+1.1*on(n,0.4))*k),0)
                    p.run.w=0.10;if t>=0 {p.run=V4(u*1.35-0.05,0.10,2.0*(1-smooth(0,0.5,z)),0)}
                    arms.append(p)
                    if t>=0,i<2 {s.lamps.append(Lamp(at:road.place(d,side*1.7,2.2-1.2*u),reach:5,color:world(d)[.arm]*((2.6*exp(-t*5)+0.75*(1-u)*on(n,0.4))*k),size:0.5))}
                }
            }
        }
        s.add("roadarm",arms)

        // MARK: Flare
        // A flash between the horns that falls together to a point, while its
        // reflection runs away over the glass.
        for n in c.strikes where n.pad==9 {
            let a=ago(n),z=Float(n.after),ink=here[.star],k=n.v*shine
            if a<0 {
                let d = -a*pace+0.98
                if d<Road.front-4 {s.spark(road.place(d,0,0.80),0.10,ink*(1.6*k*smooth(-7,-6,a)),.star)}
                continue
            }
            let nest=body+way(0,0.80+0.02*sin(a*7),-0.98),flash=exp(-a/0.040),core=exp(-a/0.085)*(0.55+0.45*hard),left=on(n,0.12)
            if left>0 || flash>0.01 {
                let big=0.032+0.20*core,far=0.20+3.4*core
                s.spark(nest,big,ink*((5+34*flash)*k*max(left,flash)),.star);s.spark(nest,big*0.45,ink*(9*k*left),.disc)
                for (x,y,r) in [(Float(1),Float(0),Float(1)),(-1,0,1),(0,1,0.72),(0,-1,0.5)] {
                    s.beam(nest,nest+way(x*far*r,y*far*r,0),0.012+0.045*core,0.002,ink*((2+22*flash+5*core)*k*max(left,flash)),fade:2.4)
                }
                // Splinters of light fall into it.
                for i in 0..<22 {
                    let l=(0..<4).map{Played.luck(n.start*2.7+Double(i)*1.9,$0)},t=a/(0.10+0.24*l[2]),w=(Float(i)+l[0])/22*Float.pi*2
                    if t<1 {
                        let r=(0.45+1.5*l[1])*(1-t*t),q=way(cos(w),sin(w),0.4*(l[3]-0.5))
                        s.beam(nest+q*r,nest+q*(r+(0.10+0.55*l[3])*(1-t)),0.013,0.002,ink*(11*k*(1-t*t)),fade:1.6)
                    }
                }
                s.lamps.append(Lamp(at:nest+way(0,-0.15,-1.3),reach:7,color:ink*((3.2*flash+0.25*left)*k),size:0.3))
            }
            // Its reflection: a streak on the glass and one on each rail, along every bend.
            let d=1.2+30*a+14*a*a
            for i in 0..<7 {
                let far=d-Float(i)*2.4,near=max(0.7,far-2.4)
                if far<=near || far>Road.front-5 {continue}
                let dim=k*sq(1-Float(i)/7)*(1-0.8*far/Road.front)
                for (x,y,w,b) in [(Float(0),Float(0.014),Float(0.075),Float(9)),(-1.16,0.084,0.020,20),(1.16,0.084,0.020,20)] {
                    s.beam(road.place(far,x,y+ride(far)),road.place(near,x,y+ride(near)),w*(1+0.035*far),w*(1+0.035*near),ink*(b*dim))
                }
            }
            if d<Road.front-5 {
                s.spark(road.place(d,0,0.05+ride(d)),0.24+0.012*d,ink*(3.2*k*(1-d/Road.front)))
                s.lamps.append(Lamp(at:road.place(d,0,0.6),reach:6,color:ink*(2.0*k*(1-d/Road.front)),size:0.3))
            }
        }

        // MARK: Shift
        s.add("roadgate",c.strikes.filter{$0.pad==10 && -ago($0)*pace<Road.front-4 && ago($0)*pace<4}.map{n in
            let a=ago(n),d = -a*pace,f=road[d]
            var p=Prop(at:f.at,size:1.05*smooth(-7,-6.2,a),turn:spin(-f.turn));p.glow=V4(other[.rail]*((1.1+(a<0 ? 0:5*exp(-a*5)))*n.v*shine),0);return p},shadow:false)

        // MARK: The blossom at the end of the road
        // Four rings of petals around a well of fire. Closed, each leaves a gap where the next
        // one can be seen, and the last has none. On the note the outermost ring opens, and
        // one more on every half beat that it lasts. The innermost closes first.
        do {
            let rings:[(petals:Int,long:Float,gap:Float,shut:Float,wide:Float)]=[(8,11.2,2.9,0.30,1),(8,10.6,1.9,0.22,0.85),(8,10,1,0.12,0.69),(6,9.4,0,0,0.52)]
            let opened=rings.indices.map{k in c.of(11).reduce(Float(0)){
                let late=0.5*Float(k),t=ago($1)-late,z=Float($1.after)-0.09*Float(3-k)
                return t<0 || Float($1.long)<late ? $0:max($0,(0.8+0.2*$1.v)*(1-exp(-t/0.045)*cos(t*14))*(1-smooth(0,0.5,z)))
            }}
            var burn:Float=0
            for n in c.of(11) {burn=max(burn,n.v*smooth(-0.03,0.05,ago(n))*on(n,0.7)*(0.86+0.08*sin(ago(n)*23)*sin(ago(n)*9.7)+0.30*exp(-4*(ago(n)-ago(n).rounded(.down)))))}
            burn*=0.55+0.15*opened.reduce(0,+)
            let end=road[Road.front-4].at,to=atan2(simd_dot(end,right),simd_dot(end,ahead)),held=0.34*tanh(to/0.34)
            let line=ahead*cos(held)+right*sin(held),at=line*(Road.front-3)+Y*6.6,fire=here[.fire],face=spin(-head-held)*spin(0.08,X)
            var petals=[Prop]()
            for (k,r) in rings.enumerated() {
                let o=clamp(opened[k],0,1)*r.wide+0.012*breath,fresh=c.of(11).last.map{exp(-max(0,ago($0)-0.5*Float(k))/0.16)*(ago($0)<0.5*Float(k) ? 0:1)*on($0,0.3)} ?? 0
                for i in 0..<r.petals {
                    let around=face*spin((Float(i)+0.5*Float(k%2))/Float(r.petals)*Float.pi*2+0.05*sin(c.turn(28)+Float(k)),V3(0,0,1))
                    var p=Prop(at:at+around.act(V3(0,0.4*r.long+r.gap,Float(k)*(0.85*smooth(0.1,0.5,o)-0.1))),size:r.long,turn:around*spin(r.shut*(1-smooth(0,0.5,o)),V3(0,0,1)))
                    p.move.x=min(1,o)*11/12;p.tint=V4(0.85,0.85,0.85,1)
                    p.glow=V4(fire*((0.22+0.07*breath+(0.62+0.22*Float(k))*burn+3.2*fresh)*(0.4+0.6*shine)),0);petals.append(p)
                }
            }
            s.add("roadpetal",petals,shadow:false)
            // Light from both sides shows the shape of the closed petals.
            for (x,y,k) in [(Float(-16),Float(13),V3(1,1,1)),(17,-3,V3(0.7,0.9,1.2))] {s.lamps.append(Lamp(at:at+face.act(V3(x,y,17)),reach:40,color:here[.key]*k*(9*(1-0.6*burn)),size:4))}
            let sun=at+line*12,side=V3(-line.z,0,line.x),glow=blend(here[.sun],fire*0.8,burn*0.75)
            // The sun behind it hides the stars, and then has a light of its own.
            s.moon=Moon(way:sun-s.eye,size:11.8/simd_length(sun-s.eye),color:.zero,halo:0)
            s.spark(sun,[15,17,24][c.look],glow*(0.9+0.2*breath+0.7*burn))
            s.spark(sun,11.8,glow*([0.30,0.95,0.85][c.look]*(1-0.6*burn)),.disc)
            s.halo(sun,side,Y,11.8,0.09+0.12*burn,glow*((7+2*breath+8*burn)*shine),72)
            s.halo(sun,side,Y,13.3+0.5*breath,0.035,glow*(3.4*shine),72)
            var well=Prop(at:at,size:1,turn:face);well.glow=V4(fire*(2.2*burn*shine),0);well.tint=V4(0.6,0.6,0.6,1)
            s.add("roadheart",[well],shadow:false)
            if burn>0.01 {
                let hot=blend(fire,V3(1,1,1),0.35),out=face.act(V3(0,0,1))
                s.spark(at-out*8.6,2.2,hot*(7*burn*shine));s.spark(at-out*2,7,fire*(0.9*burn*shine));s.spark(at+out*4,13,fire*(0.34*burn*shine))
                s.lamps.append(Lamp(at:at+out*5,reach:26,color:fire*(9*burn*shine),size:2))
                let back:V3=at+line*(-7)-Y*4,front:V3=body+line*5+Y*2.4
                s.lamps.append(Lamp(at:back,reach:60,color:fire*(4*burn*shine),size:4))
                s.lamps.append(Lamp(at:front,reach:10,color:fire*(0.7*burn*shine),size:1.5))
                s.cards.append(Card(way:line+Y*0.12,half:SIMD2(0.018,0.17),color:hot*(5.5*burn*shine),soft:0.045))
                // Pollen comes down the road.
                for i in 0..<70 {
                    let l=(0..<4).map{Played.luck(Double(i)*2.3,$0)},u=(l[0]+c.turn(1.6)/Float(tau)).truncatingRemainder(dividingBy:1),x=(l[1]-0.5)*(3+13*(1-u)),y=0.3+(l[2]*7)*(0.4+0.6*(1-u))+2*u
                    let d=(1-u)*(Road.front-6)-1
                    s.spark(blend(line*d,road[d].at,0.6)+right*x+Y*y,0.020+0.03*l[3],fire*(3.5*burn*shine*smooth(0,0.1,u)))
                }
            }
        }

        // MARK: The dark around it
        // Great arches over the road, crystals as tall as towers, and lights far below.
        var arches=[Prop]()
        for (d,id) in road.every(46,4,Road.front-2).list {
            let f=road[d],l=Played.luck(Double(id)*1.7,2)
            var p=Prop(at:f.at-Y*(9+3*l),size:6.4+1.4*l,turn:spin(-f.turn));p.tint=V4(0.35,0.35,0.40,1)
            p.glow=V4(world(d)[.rail]*(0.34*smooth(Road.front,Road.front-24,d)*shine),0);arches.append(p)
        }
        s.add("roadgate",arches,shadow:false)
        var towers=[Prop]()
        for (d,id) in road.every(9,-2,Road.front+30).list {
            let l=(0..<4).map{Played.luck(Double(id)*2.9,$0)},side:Float=id%2==0 ? 1:-1,x=side*(16+30*l[0]),f=road[min(d,Road.front-1)],on=ahead*max(0,d-Road.front+1)
            var p=Prop(at:f.at+on+right*x-Y*(15+6*l[1]),sizes:V3(side,1.0+0.9*l[2],1)*(6+6*l[3]),turn:spin(l[2]*6));p.tint=V4(0.6,0.6,0.6,1)
            p.glow=V4(here[.spike]*(0.16+0.10*l[1])*shine,0);towers.append(p)
        }
        s.add("roadspikes",towers,shadow:false)
        for (d,id) in road.every(1.6,-4,Road.front+40).list {
            let l=(0..<4).map{Played.luck(Double(id)*4.1,$0+3)},x=(l[0]-0.5)*150,f=road[min(d,Road.front-1)].at+ahead*max(0,d-Road.front+1)
            s.spark(f+right*x-Y*(12+34*l[1]),0.05+0.07*l[2],blend(here[.rail],here[.fin],l[3])*(0.5+0.9*l[2]))
        }
        if simd_reduce_max(here[.deep])>0 {
            for (d,id) in road.every(7,-14,Road.front+50).list {
                let l=(0..<4).map{Played.luck(Double(id)*6.7,$0+7)},x=(l[0]-0.5)*110,f=road[clamp(d,-8,Road.front-1)].at+ahead*(max(0,d-Road.front+1)+min(0,d+8))
                s.spark(f+right*x-Y*(26+14*l[1]),5+10*l[2],here[.deep]*(0.35+0.65*l[3])*(0.85+0.15*sin(c.turn(8)*2+l[1]*9)))
            }
        }
        // Air that rushes past the lens.
        for i in 0..<46 {
            let l=(0..<4).map{Played.luck(Double(i)*5.3,$0)},u=(l[0]+c.turn(4.5)/Float(tau)).truncatingRemainder(dividingBy:1),d=(1-u)*(Road.front-10)-3
            let w=l[1]*Float.pi*2,r=2.6+7*l[2],x=cos(w)*r*1.3,y=0.9+sin(w)*r*0.8,long=0.8+2.4*l[3]
            s.beam(road.place(d,x,y),road.place(d+long,x,y),0.010,0.004,blend(here[.over],here[.rail],0.5)*(0.16*smooth(0,0.2,u)*(0.4+0.6*c.speed)),fade:1.5)
        }
        s.lamps=s.lamps.filter{simd_reduce_max($0.color)>0.004}
        return s
    }
}
extension Project {
    // Bare thumps at first, one new thing in every bar, and at last the beetle
    // flies at the open blossom with everything around it.
    static func carapaceDemo()->Project {
        var n=[(Int,Double,Double,Double)]()
        func at(_ bar:Double,_ list:[(Int,Double,Double,Double)]) {for x in list {n.append((x.0,bar*4+x.1,x.2,x.3))}}
        at(0,[(0,0,0.5,1),(0,1,0.5,0.7),(0,2,0.5,1),(1,3,0.5,1)]);at(1,[(2,0,1.5,1),(0,0,0.5,0.9),(0,1.5,0.5,0.7),(3,2,1.5,1),(0,3.5,0.5,0.7)])
        at(2,[(6,0,3,1),(0,0,0.5,1),(5,1,0.25,0.8),(5,2,0.25,0.9),(5,3,0.25,1)]);at(3,[(4,0,2,1),(0,2,0.5,1),(1,3,0.5,1)])
        at(4,[(10,0,6,1),(7,0,3.5,1),(0,1,0.5,0.8),(9,2,1.5,1),(0,3,0.5,0.8)]);at(5,[(8,0,3,1),(0,1,0.5,0.8),(0,2,0.5,1),(1,3,0.5,0.9)])
        at(6,[(11,0,7,1),(0,0,0.5,1),(2,1,1,0.9),(5,2,0.25,1),(3,2.5,1,0.9),(0,3.5,0.5,0.7)]);at(7,[(6,0,3,1),(4,0,1.5,1),(9,0,1.5,0.9),(5,0.5,0.25,1),(0,1.5,0.5,1),(8,1.5,1.5,1),(1,2.5,0.5,1),(0,3,0.5,0.8)])
        return staged(carapaceID,124,8,n)
    }
}

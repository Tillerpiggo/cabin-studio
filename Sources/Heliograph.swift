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
        presets:[],
        still:9.4,set:Diorama.heliograph,demo:Project.heliographDemo)
}

// Where everything stands. The models are made to the same measures.
private let hub=V3(0,4.0,0),ringAt:Float=8.0,ringWide:Float=5.4,cageWide:Float=3.55,mirrors=12,pearls=120
private let golden:Float=2.3999632

// The shapes that the pearls take. Each has one place for every pearl, handed
// out so that all of the ways there together are as short as can be: then no
// two of them meet.
private enum Shapes {
    private static func around(_ angle:Float,_ r:Float,_ y:Float)->V3 {V3(cos(angle)*r,y,sin(angle)*r)}
    private static func each(_ place:(Int,Float)->V3)->[V3] {(0..<pearls).map{place($0,(Float($0)+0.5)/Float(pearls))}}
    // A shallow dome over everything, closed enough to stand inside of it.
    static let home:[V3]=each{i,u in
        let p=around(Float(i)*golden+0.4,sqrt(0.028+u*0.972),0),z=p.z<0 ? p.z*21:p.z*13.1,x=p.x*12.6
        return V3(x,5.8-0.0190*(x*x+z*z*(z<0 ? 0.36:1)),z)
    }
    static let far:[Float]=home.map{simd_length(V3($0.x,0,$0.z))}
    static let sphere:[V3]=matched(each{i,u in
        let y:Float=1-2*u
        return hub+around(Float(i)*golden,sqrt(1-y*y),y)*2.75
    })
    static let helix:[V3]=matched(each{i,_ in
        let u=(Float(i/2)+0.5)/Float(pearls/2),half=Float(i%2)*Float.pi
        return around(u*Float(tau)*2.25+half,2.0,0.55+u*9.4)
    })
    static let vault:[V3]=matched(each{i,_ in
        let row=Float(i/15),u:Float=(Float(i%15)+0.5)/7.5-1,side:Float=u<0 ? -1:1
        // A pointed arch: two arcs that meet over the middle.
        let a:Float=(1-abs(u))*1.18,wide:Float=5.6,bend:Float=wide*1.62
        return V3(side*(wide-bend*(1-cos(a))),0.35+bend*sin(a),4.0-row*3.3)
    })
    // The best way to share out places (Jonker and Volgenant, 1987).
    static func matched(_ to:[V3])->[V3] {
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
    // What beams are, what haze makes of them, what pearls are, and what is there without a note.
    var beam,air,pearl,rest:V3
    // Light from behind that draws the edge of every glass, and the lamps above.
    var back,above:V3
    var haze:V3,thick:Float,mirror:Float,rough:Float,glow:Float
}

extension Diorama {
    static func heliograph(_ c:Cue)->Diorama? {
        var s=Diorama()
        let power=c.weight,reach=c.size,air=c.spread
        let white=V3(1,1,1),tone=c.tone
        let looks=[
            Light(beam:blend(light(0xdcebff),tone,0.7),air:blend(light(0x5f9dff),tone*tone,0.35),pearl:blend(light(0xc4dcff),tone,0.7),rest:light(0x7fa6e0),
                  back:light(0x7fb0ff,0.20),above:light(0xbfd8ff,0.9),haze:light(0x03060c),thick:0.030,mirror:0.95,rough:0.05,glow:0.030),
            Light(beam:light(0xffa838),air:light(0xff7a12),pearl:light(0xffa030),rest:light(0xd8801e),
                  back:light(0xff9020,0.30),above:light(0xffb860,0.7),haze:light(0x120802),thick:0.050,mirror:0.75,rough:0.12,glow:0.075),
            Light(beam:light(0xff2024),air:light(0xff0a10),pearl:light(0x3a74ff),rest:light(0x2a50c8),
                  back:light(0x2450ff,0.22),above:light(0x5a80ff,0.8),haze:light(0x02030a),thick:0.026,mirror:1.0,rough:0.04,glow:0.026)]
        let l=looks[c.look]

        // Where we stand: low, a little outside, looking up. It is a slow arc.
        let arc=0.085*sin(c.turn(64)),kick=c.any(0.18)
        s.eye=V3(14.6*sin(arc),1.50+0.20*sin(c.turn(48,0.2)),14.6*cos(arc)-0.10*kick)
        s.aim=V3(0.15*sin(c.turn(64,0.3)),4.05,0);s.angle=48;s.lean=0.006*sin(c.turn(40,0.1))
        s.focus=simd_length(s.eye-hub)-0.6;s.aperture=0.055
        s.beat=Float(c.beat);s.seconds=Float(c.beat*60/c.tempo)
        s.key=simd_normalize(V3(0.12,1,-0.30));s.sun=l.above*0.35;s.softness=0.10;s.middle=V3(0,2.4,0);s.reach=8.5
        s.top=l.haze*0.3;s.horizon=l.haze*0.9;s.bottom=l.haze*0.2
        s.haze=l.haze*(0.3+0.7*air);s.thick=l.thick*(0.25+0.75*air);s.clear=5
        // Glass is seen by its edges: they mirror the haze that glows behind everything.
        s.cards=[Card(way:V3(0,0.16,-1),half:SIMD2(0.75,0.42),color:l.back,soft:0.45),
                 Card(way:V3(-0.30,1,-0.35),up:V3(0,0,1),half:SIMD2(0.16,0.42),color:l.above*0.55,soft:0.08),
                 Card(way:V3(0.62,1,0.25),up:V3(0,0,1),half:SIMD2(0.07,0.30),color:l.above*0.45,soft:0.05),
                 Card(way:V3(1,0.35,-0.25),half:SIMD2(0.06,0.7),color:l.above*0.20,soft:0.06),Card(way:V3(-1,0.30,0.10),half:SIMD2(0.10,0.5),color:l.back*0.6,soft:0.12),
                 Card(way:V3(0.25,0.35,1),half:SIMD2(0.6,0.35),color:l.back*0.16,soft:0.5)]
        s.floor=0;s.ground=l.haze*0.25;s.groundRough=l.rough;s.mirror=l.mirror;s.discreet=1;s.edge=90
        s.bloom=1.0;s.vignette=0.35;s.grain=0.22;s.exposure=1.0;s.corners=0.6
        let eye=s.eye
        // The haze itself glows a little behind the stage, and a pale shaft falls through the roof.
        s.spark(V3(0,5.5,-24),15,l.rest*l.glow*thinness(air));s.spark(V3(0,3.0,-17),7,l.rest*l.glow*0.5*thinness(air))
        s.beam(V3(0,33,-2),V3(0,0,0),2.2,4.2,l.rest*0.006*thinness(air),fade:0.2)

        // MARK: Light in the air
        // Haze drifts through every beam: thicker here, thinner there.
        let d1=c.turn(24),d2=c.turn(32,0.3),d3=c.turn(20,0.7)
        func smoke(_ p:V3)->Float {
            let a=sin(p.x*0.9+p.y*0.5+d1)+sin(p.y*1.1-p.z*0.8+d2)+sin(p.z*1.3+p.x*0.6-d3),b=sin(p.x*3.1-p.z*1.7+d3*2)*sin(p.y*2.7+p.z*2.3-d1*2)
            return max(0.12,0.70+0.17*a+0.22*b)
        }
        // Haze throws more light on than back: a beam that comes at us is brighter.
        func toward(_ p:V3,_ way:V3)->Float {let k=simd_dot(way,simd_normalize(eye-p));return pow(1.09-0.6*k,-1.5)*1.138}
        let thin=thinness(air)
        func ray(_ a:V3,_ b:V3,_ color:V3,_ k:Float,core:Float=1,halo:Float=1,fade:Float=0) {
            let v=b-a,long=simd_length(v)
            guard long>0.01,k>0.002 else{return}
            // Only the core is as white as the light. The haze around it takes the color of the air.
            let soft=color==l.beam ? l.air:color
            let way=v/long,n=min(26,max(1,Int(long/0.8)))
            var p=a,was=smoke(a)*toward(a,way)
            for i in 1...n {
                let u=Float(i)/Float(n),q=a+v*u,now=smoke(q)*toward(q,way)*exp(-fade*long*u)
                let f=log(was/max(1e-5,now)),hot=blend(color,white*simd_reduce_max(color),0.45)
                s.beam(p,q,0.0075*core,0.0075*core,hot*(5.2*k*was*(0.55+0.45*thin)),fade:f)
                if halo>0 {
                    s.beam(p,q,0.045*halo,0.045*halo,soft*(0.50*k*was*thin),fade:f)
                    s.beam(p,q,0.26*halo,0.26*halo,soft*(0.026*k*was*thin),fade:f)
                }
                p=q;was=now
            }
        }

        // MARK: Pearls
        let home=Shapes.home,far=Shapes.far
        let moving=c.strikes.filter{(4...8).contains($0.pad)}
        let swell1=c.turn(16),swell2=c.turn(24,0.4),wide=0.72+0.28*reach
        let lead=0.5
        func stand(_ i:Int,_ back:Double)->V3 {
            let h=home[i],r=far[i]
            var p=h
            p.y+=0.24*sin(swell1-r*0.75)+0.12*sin(swell2+h.x*0.6)
            for n in moving {
                let age=n.age-back,after=max(0,age-n.long)
                switch n.pad {
                case 4:
                    if age<0 {continue}
                    let x=(r-2.4-Float(age)*5.2)/1.5
                    p.y+=1.9*reach*n.v*exp(-x*x)*exp(-Float(age)*0.35)-0.5*reach*n.v*exp(-(x+1.9)*(x+1.9)*0.8)*exp(-Float(age)*0.5)
                case 5,6,7:
                    let late=Double(r)*0.011,x=Float((age-late+lead)/lead)
                    if x<=0 {continue}
                    let come=x>=1 ? 1:x*x*x,go=1-smooth(0,1,Float((after-late*2)/2.2)),spun=Float(max(0,age))*0.30
                    var q:V3
                    if n.pad==5 {
                        let ring=1+0.07*exp(-Float(max(0,age))*3)*cos(Float(max(0,age))*11)
                        q=hub+spin(spun).act(Shapes.sphere[i]-hub)*wide*ring
                    }else if n.pad==6 {
                        q=Shapes.helix[i];q=V3(q.x*wide,q.y,q.z*wide);q=spin(spun*1.5).act(q)
                    }else{
                        q=Shapes.vault[i];q.x*=wide;q.y*=0.6+0.4*wide
                    }
                    p=blend(p,q,come*go)
                case 8:
                    let l=V3(n.luckOf(i,1),n.luckOf(i,2),n.luckOf(i,3))-0.5
                    if age<0 {p=blend(p,hub,0.10*smooth(-0.35,0,Float(age)));continue}
                    let out=(1-exp(-Float(age)*20))*(1+0.10*Float(min(age,8)))*(1-smooth(0,1,Float(after/2.6)))
                    let way=simd_normalize(p-hub+V3(0,0.2,0)+l*1.4)
                    p+=way*out*3.0*reach*n.v*(0.55+0.9*n.luckOf(i,4))
                    p.y=max(0.3,p.y)
                default:break
                }
            }
            return p
        }
        let at=(0..<pearls).map{stand($0,0)},was=(0..<pearls).map{stand($0,0.09)}
        // What falls on each pearl from beams, and what it gives off itself.
        var struck=[V3](repeating:.zero,count:pearls),own=[Float](repeating:0.012,count:pearls)
        let ball:Float=0.18

        // The first pearl that a line meets, and how far away it is.
        func meet(_ a:V3,_ way:V3,_ long:Float)->(Int,Float)? {
            var best:(Int,Float)?,least=long
            for i in 0..<pearls {
                let o=at[i]-a,t=simd_dot(o,way)
                if t<0.3 || t>least {continue}
                if simd_length_squared(o-way*t)<ball*ball {least=t;best=(i,t-ball*0.4)}
            }
            return best
        }

        // MARK: Mirrors
        func spot(_ k:Int)->V3 {
            let k=((k%mirrors)+mirrors)%mirrors,a=Float(k)*Float(tau)/Float(mirrors)
            var p=V3(cos(a)*ringWide,k%2==0 ? 2.7:5.85,sin(a)*ringWide)
            p.y+=0.10*sin(c.turn(32)+Float(k)*2.1)
            return p
        }
        let places=(0..<mirrors).map(spot)
        // The projectors: where they stand, and what they look at.
        let stands=[V3(-3.45,0,6.7),V3(3.45,0,6.7),V3(-6.7,0,-2.6),V3(6.7,0,-2.6)],headSize:Float=1.3
        var looksAt=stands.map{_ in hub},firing=[Float](repeating:0,count:stands.count),fired=[Double](repeating:99,count:stands.count)
        func pivot(_ j:Int)->V3 {stands[j]+V3(0,0.52*headSize,0)}
        func lens(_ j:Int,_ to:V3)->V3 {let a=pivot(j);return a+simd_normalize(to-a)*0.28*headSize}
        func fire(_ j:Int,_ to:V3,_ k:Float,_ age:Double) {
            firing[j]=max(firing[j],k)
            if age<fired[j] {fired[j]=age;looksAt[j]=to}
        }
        struct Course {var note:Played,from:Int,stops:[Int],end:V3}
        let courses=c.strikes.filter{$0.pad==1 && $0.after<0.7}.map{n->Course in
            let first=Int(n.luck(1)*11.99),step=n.luck(2)<0.5 ? 5:7
            let stops=(0..<12).map{(first+$0*step)%12}
            // The projector whose light turns least sharply on the first mirror.
            let a=places[stops[0]],out=simd_normalize(places[stops[1]]-a)
            let from=(0..<4).max{simd_dot(simd_normalize(pivot($0)-a),out)<simd_dot(simd_normalize(pivot($1)-a),out)}!
            return Course(note:n,from:from,stops:stops,end:hub)
        }
        func between(_ a:V3,_ m:V3,_ b:V3)->V3 {simd_normalize(simd_normalize(a-m)+simd_normalize(b-m))}
        // At rest a mirror passes light on from the fifth before it to the fifth after.
        var normal=(0..<mirrors).map{between(places[($0+7)%12],places[$0],places[($0+5)%12])}
        for x in courses {
            let turn=smooth(-0.4,0,Float(x.note.age))*(1-smooth(0.35,0.7,Float(x.note.after)))
            for (j,k) in x.stops.enumerated() {
                let a=j==0 ? pivot(x.from):places[x.stops[j-1]],b=j==11 ? x.end:places[x.stops[j+1]]
                normal[k]=turn>=1 ? between(a,places[k],b):simd_normalize(blend(normal[k],between(a,places[k],b),turn))
            }
        }
        var flip=[Float](repeating:0,count:mirrors),flashes=[Float](repeating:0,count:mirrors)
        let flipping=c.of(9)
        for n in flipping {
            let first=Int(n.luck(3)*11.99)
            for j in 0..<mirrors {
                let k=(first+j)%mirrors,age=Float(n.age)-Float(j)*0.125
                if age<0 {continue}
                flip[k]+=Float(tau)*(1-exp(-age*2.6)*(1+age*1.2))
                flashes[k]=max(flashes[k],n.v*exp(-age*4))
            }
        }
        // Which way a mirror looks: round the line it hangs on, then up or down.
        func turned(_ k:Int)->(yaw:Float,pitch:Float) {let n=normal[k];return (atan2(n.x,n.z),-asin(clamp(n.y,-1,1)))}
        let poses=(0..<mirrors).map(turned)
        let faces=(0..<mirrors).map{k->V3 in (spin(poses[k].yaw)*spin(poses[k].pitch+flip[k],V3(1,0,0))).act(V3(0,0,1))}
        var spots=[Float](repeating:0,count:mirrors)

        // MARK: Beam
        for n in c.of(0) {
            let on=n.v*power*(1-smooth(0,1,Float(n.after/0.35))),left=n.v*power*(0.30+0.70*exp(-Float(n.age)*1.4))*(1-smooth(0,1,Float(n.after/2.6)))
            let pick=Int(n.luck(1)*Float(pearls)*0.62)%pearls,from=n.luck(2)<0.5 ? (n.luck(3)<0.7 ? 0:2):(n.luck(3)<0.7 ? 1:3)
            let to=at[pick],a=lens(from,to)
            if on>0 {
                ray(a,to,l.beam,on);fire(from,to,on,n.age)
            }
            struck[pick]=max(struck[pick],l.beam*(3.2*left))
            // Its light falls on those around it.
            for i in 0..<pearls where i != pick {
                let d=simd_length_squared(at[i]-to)
                if d<20 {struck[i]=max(struck[i],l.beam*(0.55*left/(0.6+d)))}
            }
            s.spark(to,0.55,l.beam*0.55*left);s.spark(to,0.42,l.beam*(1.4*n.v*power*exp(-Float(n.age)*5)),.star)
            s.lamps.append(Lamp(at:to+simd_normalize(eye-to)*0.25,reach:5.5,color:l.beam*2.2*left,size:0.18))
        }

        // MARK: Path
        for x in courses where x.note.age>=0 {
            let n=x.note,age=Float(n.age),dim=n.v*power*(1-smooth(0,1,Float(n.after/0.4)))
            if dim<=0 {continue}
            let first=places[x.stops[0]]
            var a=lens(x.from,first),b=first,k=x.stops[0]
            fire(x.from,first,dim,n.age)
            // One leg on every quarter of a beat, for as long as the note lasts.
            let legs=min(13,1+Int((min(age,Float(n.long))+0.001)*4))
            for j in 0..<legs {
                let fresh=age-Float(j)*0.25
                ray(a,b,l.beam,dim*pow(0.965,Float(j))*(0.85+0.9*exp(-fresh*7)))
                if j==12 {break}
                spots[k]=max(spots[k],dim*(0.6+1.6*exp(-fresh*5)))
                let way=simd_normalize(b-a),face=faces[k]
                if simd_dot(way,face)>=0 {break}
                let out=simd_reflect(way,face),next=j==11 ? x.end:places[x.stops[j+1]]
                a=b
                if simd_dot(out,simd_normalize(next-b))<0.9998 {
                    // This mirror looks somewhere else by now, and so does the light.
                    if j+1<legs {ray(a,a+out*26,l.beam,dim*0.8,fade:0.05)}
                    break
                }
                b=next;if j<11 {k=x.stops[j+1]}
            }
        }

        // MARK: Fan
        for n in c.of(2) {
            let on=n.v*power*(1-smooth(0,1,Float(n.after/0.4)));if on<=0 {continue}
            let age=Float(n.age),from=Int(n.luck(1)*3.99),many=22,a0=pivot(from)
            let mid=simd_normalize(hub+V3(0,0.6,0)-a0),flat=simd_normalize(simd_cross(mid,V3(0,1,0))),up=simd_cross(flat,mid)
            let level=n.luck(2)<0.6,u=level ? flat:up,v=level ? up:flat
            let open=(0.30+0.70*(1-exp(-age*4)))*0.62*wide,sweep=0.34*sin(age*0.8+(n.luck(3)<0.5 ? 0:Float.pi))
            let look=simd_normalize(mid+v*sweep)
            fire(from,a0+look*4,on,n.age)
            let a=a0+look*0.28*headSize
            for i in 0..<many {
                let t=(Float(i)/Float(many-1)*2-1)*open,way=simd_normalize(look*cos(t)+u*sin(t))
                let hit=meet(a,way,24)
                ray(a,a+way*(hit?.1 ?? 24),l.beam,on*0.55,core:0.8,halo:0.6,fade:0.05)
                if let (p,_)=hit {struck[p]=max(struck[p],l.beam*(1.5*on))}
            }
        }

        // MARK: Cage
        var cups=[Float](repeating:0.03,count:24),lean=[V3](repeating:V3(0,1,0),count:24)
        func foot(_ k:Int)->V3 {let a=(Float(k)+0.5)*Float(tau)/24;return V3(cos(a)*cageWide,0.02,sin(a)*cageWide)}
        for n in c.of(3) {
            let age=Float(n.age),twist=1.5*(1-exp(-max(0,age-0.6)*0.22))*(n.luck(1)<0.5 ? -1:1)
            for k in 0..<24 {
                let born=Float(k%6)*0.125,since=age-born
                if since<0 {continue}
                let on=n.v*power*(1-smooth(0,1,Float((n.after-Double(k%6)*0.05)/0.3)))*(0.75+0.9*exp(-since*6))
                if on<=0 {continue}
                let a=foot(k),b=spin(twist).act(V3(a.x,2*hub.y,a.z)),way=simd_normalize(b-a)
                ray(a,a+way*17,l.beam,on*0.8,halo:0.9,fade:0.09)
                cups[k]=max(cups[k],on);lean[k]=way
                s.spark(a+V3(0,0.05,0),0.16,l.beam*0.8*on)
            }
        }

        // MARK: Pearls again: the light that shapes and waves give them
        for n in c.of(4) {
            for i in 0..<pearls {
                let x=(far[i]-2.4-Float(n.age)*5.2)/1.2
                own[i]=max(own[i],1.5*n.v*power*exp(-x*x)*exp(-Float(n.age)*0.3))
            }
        }
        for n in moving where (5...7).contains(n.pad) {
            let near=smooth(-0.5,0,Float(n.age)),go=1-smooth(0,1,Float(n.after/2.0)),hit=n.age>=0 ? exp(-Float(n.age)*2.2):0
            for i in 0..<pearls {
                own[i]=max(own[i],n.v*power*(0.10+(0.45*near+1.3*hit)*go))
            }
        }
        for n in c.of(8) {for i in 0..<pearls {own[i]=max(own[i],n.v*power*1.6*exp(-Float(n.age)*1.1))}}

        // MARK: Flip
        for n in flipping {
            let on=n.v*power*(1-smooth(0,1,Float(n.after/1.0))),first=Int(n.luck(3)*11.99)
            for j in 0..<mirrors {
                let k=(first+j)%mirrors,age=Float(n.age)-Float(j)*0.125
                if age<0 {continue}
                let m=places[k],lit=on*exp(-age*1.7)
                if lit<0.01 {continue}
                let way=simd_normalize(m-hub)
                ray(hub+way*0.5,m,l.beam,lit*0.55,halo:0.7)
                s.spark(m+faces[k]*0.03,0.30,l.beam*(2.4*on*exp(-age*7)),.star)
                if simd_dot(way,faces[k])<0 {
                    let out=simd_reflect(way,faces[k]),hit=meet(m,out,20)
                    ray(m,m+out*(hit?.1 ?? 20),l.beam,lit,fade:0.06)
                    spots[k]=max(spots[k],lit*1.5)
                    if let (p,_)=hit {struck[p]=max(struck[p],l.beam*1.5*lit)}
                }
            }
        }

        // MARK: Chase
        var lamps=[Float](repeating:0.04,count:24)
        func above(_ k:Int)->V3 {let a=Float(k)*Float(tau)/24;return V3(cos(a)*ringWide,ringAt-0.16,sin(a)*ringWide)}
        for n in c.of(10) {
            let first=Int(n.luck(1)*23.99),way=n.luck(2)<0.5 ? 1:-1,age=Float(n.age)
            let rounds=Int(min(age,Float(n.long))/0.0625)
            for j in max(0,rounds-40)...max(0,rounds) {
                let since=age-Float(j)*0.0625,k=((first+way*j)%24+24)%24,on=n.v*power
                if since<0 {continue}
                lamps[k]=max(lamps[k],on*1.6*exp(-since*3.2))
                // A length of light falls down the line.
                let top=above(k),ground:Float=0.02,head=top.y-0.25-since*9,tail=min(top.y-0.25,head+2.6)
                if tail>ground {ray(V3(top.x,tail,top.z),V3(top.x,max(ground,head),top.z),l.beam,on*0.9*exp(-since*0.8),halo:0.8)}
                if head<ground,head>ground-4 {s.spark(V3(top.x,0.03,top.z),0.22,l.beam*(0.9*on*exp((head-ground)*0.9)))}
            }
        }

        // MARK: Bloom
        var gem:Float=0.05,fire_:Float=0
        for n in c.of(11) {
            let on=n.v*power*(1-smooth(0,1,Float(n.after/0.9)));if on<=0 {continue}
            let age=Float(n.age),open=0.35+0.65*(1-exp(-age*3))
            gem=max(gem,on*2);fire_=max(fire_,on)
            ray(V3(0,24,0),hub+V3(0,0.9,0),white,on*2.4,core:2.2,halo:1.6)
            for petal in 0..<6 {
                let yaw=Float(petal)*Float(tau)/6+0.26+age*0.05,flat=V3(cos(yaw),0,sin(yaw)),many=26
                for i in 0..<many {
                    let u=Float(i)/Float(many-1),tilt=(-0.42+0.98*u)*open+0.10,way=simd_normalize(flat*cos(tilt)+V3(0,1,0)*sin(tilt))
                    let hue=spectrum(u),hit=meet(hub,way,16)
                    var long=hit?.1 ?? 16
                    if way.y<0 {long=min(long,hub.y / -way.y)}
                    s.beam(hub+way*0.35,hub+way*long,0.010,0.020*long,hue*(on*1.1*smoke(hub+way*3)*thin),fade:0.10*long)
                    if let (p,_)=hit {struck[p]=max(struck[p],hue*2.2*on)}
                }
            }
            s.lamps.append(Lamp(at:hub+V3(0,-0.2,0.3),reach:11,color:white*5*on,size:0.5))
            s.spark(hub,0.9,white*0.9*on)
        }

        // MARK: Everything takes its place
        var set=[Prop]()
        for i in 0..<pearls {
            let p=at[i],beam=simd_reduce_max(struck[i]),mine=own[i]*max(0,1-1.6*beam),glow=struck[i]+l.pearl*mine,shine=simd_reduce_max(glow)
            // Each turns slowly on its line, so that hoops glint one after another.
            var q=Prop(at:p,size:ball*2,turn:spin(Float(i)*golden+c.turn(32)*(i%2==0 ? 1:-1)))
            q.glow=V4(glow*2.2+l.rest*0.02,1);set.append(q)
            // Without a note there is only a point of light in the glass.
            s.spark(p+simd_normalize(eye-p)*ball*0.36,0.020,l.pearl*0.9+glow*2)
            s.spark(p,ball*0.95,glow*0.42);if shine>0.2 {s.spark(p,0.62,glow*0.050)}
            let gone=simd_length(p-was[i])
            if gone>0.05 {s.beam(p,was[i],ball*0.30,0.006,(glow*0.8+l.pearl*0.10)*min(1,gone*1.4),fade:1.6)}
            // The line it hangs on, which only shows near the light.
            s.beam(p+V3(0,ball*1.2,0),p+V3(0,ball*1.2+1.7,0),0.0022,0.0022,l.rest*0.05+glow*0.12,fade:3.2)
        }
        s.add("heliopearl",set,shadow:true)
        s.add("heliomirror",(0..<mirrors).map{k in
            var q=Prop(at:places[k],size:0.92,turn:spin(poses[k].yaw)*spin(poses[k].pitch+flip[k],V3(1,0,0)))
            q.glow=V4(l.beam*1.6*spots[k],1);return q})
        s.add("helioyoke",(0..<mirrors).map{k in Prop(at:places[k],size:0.92,turn:spin(poses[k].yaw))})
        for k in 0..<mirrors {
            let m=places[k]
            s.beam(m+V3(0,0.74,0),V3(m.x,ringAt-0.1,m.z),0.004,0.004,l.rest*0.06+l.beam*0.10*spots[k],fade:0.4)
            if spots[k]>0.01 {
                s.spark(m+faces[k]*0.03,0.16,l.beam*1.6*spots[k])
                s.lamps.append(Lamp(at:m+faces[k]*0.35,reach:4,color:l.beam*0.9*spots[k],size:0.15))
            }
        }
        for j in stands.indices {
            let d=simd_normalize(looksAt[j]-pivot(j)),yaw=atan2(d.x,d.z)
            s.add("heliobase",[Prop(at:stands[j],size:headSize,turn:spin(yaw))])
            var q=Prop(at:pivot(j),size:headSize,turn:spin(yaw)*spin(-asin(d.y),V3(1,0,0)));q.glow=V4(l.beam*(0.05+5*firing[j]),1)
            s.add("heliohead",[q])
            if firing[j]>0.01 {
                let a=pivot(j)+d*0.36*headSize,see=pow(max(0,simd_dot(d,simd_normalize(eye-a))),6)
                s.spark(a,0.30,l.beam*firing[j]*(0.5+3*see));s.lamps.append(Lamp(at:a+d*0.25,reach:3.2,color:l.beam*1.4*firing[j],size:0.1))
            }
        }
        s.add("heliotruss",[Prop(at:V3(0,ringAt,0))])
        s.add("heliolamp",(0..<24).map{k in var q=Prop(at:above(k),size:1.5,turn:spin(-Float(k)*Float(tau)/24));q.glow=V4(l.beam*3*lamps[k],1);return q})
        for k in 0..<24 where lamps[k]>0.06 {s.spark(above(k)-V3(0,0.36,0),0.20,l.beam*lamps[k]*1.2)}
        s.add("heliocup",(0..<24).map{k in var q=Prop(at:foot(k),size:1.2);q.glow=V4(l.beam*3*cups[k],1);return q},shadow:false)
        var stone=Prop(at:hub,size:1.05,turn:spin(c.turn(32)));stone.glow=V4(l.beam*gem,fire_)
        s.add("heliogem",[stone],shadow:false)
        let outer=spin(c.turn(48)),middle=outer*spin(0.35+c.turn(40),V3(1,0,0)),inner=middle*spin(Float.pi/2,V3(0,1,0))*spin(0.9+c.turn(28),V3(1,0,0)),upright=spin(Float.pi/2,V3(1,0,0))
        s.add("helioring",[Prop(at:hub,size:1.18,turn:outer*spin(Float.pi/2,V3(0,0,1))*upright),Prop(at:hub,size:1.02,turn:middle*upright),Prop(at:hub,size:0.86,turn:inner*upright)])
        s.beam(hub+V3(0,1.25,0),V3(0,20,0),0.005,0.005,l.rest*0.06,fade:2)
        s.lamps.append(Lamp(at:hub+V3(0,1.6,0.8),reach:5,color:l.above*0.9,size:0.25))
        var dial=Prop(at:.zero);dial.glow=V4(0,0,0,1)
        if let n=c.of(4).last {dial.glow=V4(l.pearl*0.5*n.v*power*exp(-Float(n.age)*0.6),1);dial.run=V4((2.4+Float(n.age)*5.2)/8.2,0.10,2.2,0)}
        s.add("heliodial",[dial],shadow:false)
        var room=Prop(at:.zero);room.glow=V4(l.rest*0.55,1);room.tint=V4(l.rest*0.6+0.15,1)
        s.add("heliohall",[room],shadow:false)
        s.lamps=s.lamps.filter{simd_reduce_max($0.color)>0.004}
        return s
    }
}
// How much the haze shows of a beam.
private func thinness(_ air:Float)->Float {0.2+0.8*air}
// The colors of white light in order, evenly bright.
private func spectrum(_ u:Float)->V3 {
    let stops:[V3]=[light(0xff1020),light(0xff5a10),light(0xffc818),light(0x48ff38),light(0x18e8ff),light(0x2860ff),light(0x8a28ff)],x=clamp(u,0,0.9999)*6,i=Int(x)
    return blend(stops[i],stops[i+1],x-Float(i))
}
private extension Played {
    func luckOf(_ i:Int,_ k:Int)->Float {Played.luck(start*3.7+Double(i)*1.31,k)}
}

extension Project {
    static func heliographDemo()->Project {
        staged(heliographID,120,8,(0..<12).map{($0,Double($0)*2.5,1.75,1)})
    }
}

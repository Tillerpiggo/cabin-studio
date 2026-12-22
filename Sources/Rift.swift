import AppKit
import Metal

// Rift has no picture of its own. It takes the finished stage and plays it like
// a drum kit: kicks suck it into the middle, snares blow it up, toms twist it,
// hats scramble it and a crash breaks it like glass. The stage is a pure
// function of time, so Rift can also ask for another moment of it. That is how
// the ride stutters, and why the scene keeps running behind the broken glass.
let riftID=13
let riftNames=["Implode","Blast","Slice","Split","Scramble","Tear","Whirl","Wring","Bubbles","Shatter","Stutter","Tunnel","Off"]
let riftLooks=["Clean","Neon","Tape"]
let riftModes=["Snap back","Build up"]
extension Track {
    var riftBuilds:Bool {riftBuild==true}
    var riftKeeps:Bool {instrument==riftID && riftBuilds}
}

struct RiftCorner {var place=SIMD4<Float>(),face=SIMD4<Float>()}
struct RiftFrame {
    // See the uniforms of `bend` in Rift.metal. Rows 9 to 12 are shock fronts,
    // 13 to 18 cuts and 19 to 30 glass balls.
    var uniforms=[SIMD4<Float>](repeating:.zero,count:31)
    var clock=0.0             // the beat of the stage underneath
    var bare=false            // nothing else on stage
    var busy=false            // false when the picture passes through untouched
    var broken:RiftBreak?
}
struct RiftBreak {
    var uniforms:[SIMD4<Float>],clock:Double // the picture on the glass
    var corners:[RiftCorner],glass:SIMD4<Float>
}

private struct RiftHit {
    var start:Double,kind:Int,v:Double,length:Double,seed:Int,live=false,age=0.0
    var side:Double {seed%2==0 ? 1:-1}
    func dice(_ i:Int)->Double {
        var x=UInt64(bitPattern:Int64(seed &* 7919 &+ i &* 104729 &+ 12345))
        x ^= x>>30;x=x &* 0xbf58476d1ce4e5b9;x ^= x>>27;x=x &* 0x94d049bb133111eb;x ^= x>>31
        return Double(x>>11)/9007199254740992
    }
}
private func ease(_ x:Double)->Double {let u=clamp(x,0,1);return u*u*(3-2*u)}
// Everything has let go five beats after a drum is released. The editor forgets
// live hits after six, so none of them can leave a mark.
private func fading(_ y:Double)->Double {1-ease((y-3.5)/1.5)}
// Struck, held for the length of the note, then sprung back past rest.
private func spring(_ h:RiftHit,rise:Double,hold:Double,damp:Double,ring:Double)->Double {
    let y=max(0,h.age-max(hold,h.length))
    return (1-exp(-rise*h.age))*exp(-damp*y)*cos(ring*y)*fading(y)*h.v
}
// How long a live hit keeps its damage while the picture builds up.
let riftMemory=32.0

extension Scene {
    func riftFrame(_ t:Double,_ midi:[UUID:[Pitch]],_ pads:[Int:[Pitch]])->RiftFrame? {
        var first:Track?,mix=0.0
        var written=[RiftHit](),live=[RiftHit]()
        for (r,source) in project.tracks.enumerated() where source.instrument==riftID && project.enabled(r) && source.volume>0 {
            let lane=source.animated(t),force=lane.height*lane.value(t)
            first=first ?? lane;mix=max(mix,lane.volume)
            guard force>0.001 else{continue}
            let playing=lane.midi.flatMap{midi[$0.id]} ?? []
            // The place of a note in the song picks its details, so an edit
            // elsewhere never changes them.
            func seed(_ beat:Double)->Int {Int((beat*96).rounded())}
            var known=Set<UUID>()
            for n in lane.midi?.notes ?? (r<3 ? lane.drumNotes(r):[]) where n.start<project.length {
                let j=lane.effect(n.pitch)
                guard j<12 else{continue}
                var length=n.duration
                // A drum being recorded is on the timeline already, but not yet
                // as long as it will be.
                if let own=playing.first(where:{$0.id==n.id}) {known.insert(n.id);length=own.duration}
                written.append(RiftHit(start:n.start,kind:j,v:min(1.6,n.velocity*force),length:length,seed:seed(n.start)))
            }
            for n in playing+(pads[r] ?? []) where !known.contains(n.id) {
                let j=lane.effect(n.pitch),b=n.id.uuid
                if j<12 {
                    live.append(RiftHit(start:min(t,n.start),kind:j,v:min(1.6,n.velocity*force),length:n.duration,
                                        seed:placed[n.id].map(seed) ?? Int(b.14)*256+Int(b.15),live:true))
                }
            }
        }
        guard let lane=first else{return nil}
        written.sort{$0.start<$1.start};live.sort{$0.start<$1.start}
        let length=project.length,looping=project.looping
        func wrap(_ x:Double)->Double {looping ? x-floor(x/length)*length:max(0,x)}
        let speed=0.35+0.65*lane.drive

        // Every hit still heard at a moment, oldest first.
        func sounding(_ x:Double)->[RiftHit] {
            let y=looping ? wrap(x):x
            var out=[RiftHit]()
            for var h in written {
                var age=y-h.start
                if age<0 {guard looping else{continue};age+=length}
                while age<8+h.length {
                    h.age=age;out.append(h)
                    if !looping {break}
                    age+=length
                }
            }
            for var h in live where x>=h.start-1e-9 {h.age=max(0,x-h.start);out.append(h)}
            return out.sorted{$0.age>$1.age}
        }

        // What earlier hits have done for good, up to the last crash.
        let gains=[0.34,0.34,0,0.4,0.12,0.3,0.36,0.3,0,0,0,0.36]
        func damage(_ x:Double)->(level:[Double],hits:[RiftHit]) {
            let y=looping ? wrap(x):x
            func past(_ lap:Int)->[RiftHit] {
                written.compactMap{h in var h=h;h.age=y-h.start+Double(lap)*length;return h.age>=0 ? h:nil}
            }
            var order=past(0)
            var level=[Double](repeating:0,count:12)
            func toward(_ h:RiftHit)->Double {h.kind==6 || h.kind==7 ? h.side:1}
            if looping {
                if !written.contains(where:{$0.kind==9}) {
                    // Without a crash each lap adds to the last. A lap maps the
                    // level it meets to a*level+b, which settles at b/(1-a).
                    for j in 0..<12 {
                        var a=1.0,b=0.0
                        for h in written where h.kind==j {let g=min(0.9,gains[j]*h.v);a*=1-g;b=b*(1-g)+g*toward(h)}
                        level[j]=a<1-1e-9 ? b/(1-a):0
                    }
                }
                order=past(2)+past(1)+order
            }
            let mine=live.compactMap{h -> RiftHit? in var h=h;h.age=x-h.start;return h.age>=0 ? h:nil}
            // While stopped, hands on the pads come after everything written.
            order=audition ? order+mine:(order+mine).sorted{$0.age>$1.age}
            if let i=order.lastIndex(where:{$0.kind==9}) {
                order.removeFirst(i+1)
                level=[Double](repeating:0,count:12)
            }else if looping {
                order.removeFirst(min(order.count,written.count))
            }
            for h in order {
                let keep=h.live ? 1-ease((h.age-riftMemory*0.8)/(riftMemory*0.19)):1
                let g=min(0.9,gains[h.kind]*h.v)*ease(h.age/0.35)*keep
                level[h.kind]+=(toward(h)-level[h.kind])*g
            }
            return (level,order)
        }

        func color(_ c:Int)->SIMD3<Double> {SIMD3(Double(c>>16),Double((c>>8)&255),Double(c&255))/255}
        let tone=color(tones[lane.color]),builds=lane.riftBuilds
        func state(_ x:Double,_ base:Double)->(u:[SIMD4<Float>],clock:Double,busy:Bool) {
            var u=[SIMD4<Float>](repeating:.zero,count:31),hits=sounding(x)
            var a=[Double](repeating:0,count:12),flash=0.0,clock=base,zoom=1.0
            var shift=SIMD2<Double>(),angle=0.0,spread=0.0,spin=0.0,phase=0.0
            var scramble=(0.0,0),tear=(0.0,0,0.0),tunnel=(0.0,0.0)
            var fronts=[SIMD4<Float>](),cuts=[(RiftHit,Double)](),balls=[(RiftHit,Double,Double)]()
            func f(_ x:Double,_ y:Double,_ z:Double,_ w:Double)->SIMD4<Float> {SIMD4(Float(x),Float(y),Float(z),Float(w))}
            var left:(level:[Double],hits:[RiftHit])?
            if builds {
                let d=damage(x);left=d
                // Cuts and glass balls stay as they landed.
                hits.removeAll{$0.kind==2 || $0.kind==8}
                // Each written note leaves one, however often the loop repeats.
                let marks=d.hits.filter{!looping || $0.age<length-1e-9}
                hits+=marks.filter{$0.kind==2}.suffix(7)+marks.filter{$0.kind==8}.suffix(3)
            }
            for h in hits {
                let y=max(0,h.age-h.length)*speed
                var g=h;g.age=h.age<=h.length ? h.age:h.length+y
                flash+=h.v*exp(-9*h.age)*fading(h.age)
                switch h.kind {
                case 0:
                    a[0]+=spring(g,rise:22,hold:0.17,damp:4.2,ring:8.5)*(1+0.06*sin(h.age*13))
                    spin+=2.7*h.side*max(0,spring(g,rise:9,hold:0.17,damp:4.6,ring:0))
                    phase=h.age*7
                case 1:
                    a[1]+=0.92*spring(g,rise:30,hold:0.10,damp:4.4,ring:9.5)*(1+0.05*sin(h.age*21))
                    let push=0.40*h.v*exp(-1.4*h.age)*(1-ease((h.age-1.6)/1.2))
                    if push>0.001 {fronts.append(f(2.3*(1-exp(-1.25*h.age)),push,0.13+0.16*h.age,1.3*h.v*exp(-2.6*h.age)))}
                case 2:
                    let k=builds ? h.v*(1-exp(-26*h.age)):spring(g,rise:26,hold:0.34,damp:6,ring:7)
                    if abs(k)>0.0005 {cuts.append((h,k))}
                case 3:
                    // Three quick pairs of hands.
                    var clap=0.0
                    for i in 0..<3 {let z=h.age-Double(i)*0.085;if z>=0 {clap=max(clap,exp(-z*7)*(1-0.12*Double(i)))}}
                    let rest=max(0,g.age-max(0.3,h.length)),k=h.v*max(clap,0.62*min(1,h.age*30)*exp(-4*rest))*fading(rest)
                    a[3]+=k;let way=h.dice(1)*tau
                    shift+=SIMD2(cos(way),sin(way))*0.085*k;angle+=0.20*h.side*k;spread+=0.17*k
                case 4:
                    let stay=max(0.16,h.length),k=0.78*h.v*(1-ease((g.age-stay)/0.14))
                    if k>=scramble.0 {scramble=(k,h.seed*31+Int(h.age/0.11))}
                case 5:
                    let rest=max(0,g.age-max(0.42,h.length)),k=h.v*exp(-4.5*rest)*fading(rest)
                    if k>=tear.0 {tear=(k,h.seed*17+Int(h.age*13),0.85*h.side*k*sin(min(1,h.age*1.2)*tau)*0.35)}
                case 6:a[6]+=h.side*spring(g,rise:13,hold:0.14,damp:2.9,ring:7.2)
                case 7:a[7]+=h.side*spring(g,rise:11,hold:0.18,damp:3.1,ring:7);phase=h.age*5
                case 8:
                    let stay=builds ? 1e9:max(0.72,h.length),rest=max(0,g.age-stay)
                    let pop=1-ease(rest/0.20)
                    if pop>0 {balls.append((h,pop,rest))}
                case 10:
                    // Play the last quarter beat again and again.
                    let chop=0.25,stay=max(0.5,h.length)
                    if h.age<=stay+1e-6 {
                        let turn=floor(h.age/chop+1e-9)
                        clock=(h.live && audition ? base:x-h.age)-chop+(h.age-turn*chop)
                        zoom=1/(1+0.09*min(1.6,h.v)*(1+min(5,turn)));a[10]=1
                    }
                case 11:
                    let stay=max(0.9,h.length)
                    if g.age<stay+1.2 {
                        let run=min(g.age,stay),end=ceil(stay-1e-6)
                        let y=g.age-stay,p=y<=0 ? run:stay+(end-stay)*ease(y/0.5)
                        tunnel=(ease(h.age/0.16)*(1-ease((y-0.5)/0.4))*min(1,h.v),p-floor(p));a[11]=tunnel.0
                    }
                default:break
                }
            }
            if let d=left?.level {
                a[0]+=0.62*d[0];spin+=1.5*d[0]
                a[1]+=0.50*d[1]
                a[3]+=d[3];angle+=0.10*d[3];spread+=0.10*d[3];shift+=SIMD2(0.035,-0.02)*d[3]
                a[6]+=0.85*d[6];a[7]+=0.55*d[7]
                if tunnel.0<0.02 {tunnel=(max(tunnel.0,0.55*d[11]),tunnel.1)}
                a[11]=max(a[11],tunnel.0)
                u[3].z=Float(0.55*d[4]);u[3].w=77;u[4].w=Float(d[5])
            }
            u[1]=f(clamp(a[0],-1.2,1.45),spin,clamp(a[1],-0.7,1.05),phase)
            u[2]=f(angle,spread,shift.x,shift.y)
            u[3].x=Float(min(1.4,scramble.0));u[3].y=Float(scramble.1%65536)
            u[4].x=Float(min(1.5,tear.0));u[4].y=Float(tear.1%65536);u[4].z=Float(tear.2)
            u[5]=f(clamp(a[6],-1.5,1.5),clamp(a[7],-1.3,1.3),phase,zoom)
            u[6]=f(0.62*tunnel.0,tunnel.1,0.20,0.40+0.60*lane.gap)
            u[7]=f(tone.x,tone.y,tone.z,min(1,mix))
            for (i,front) in fronts.suffix(4).enumerated() {u[9+i]=front}
            // Newest first. A seventh cut lets the oldest one close.
            for (i,(h,k)) in cuts.suffix(7).reversed().enumerated() where i<6 {
                let close=i==5 && cuts.count>6 ? 1-ease(cuts.last!.0.age/0.3):1
                let way=(h.dice(1)-0.5)*2.2+(h.seed%3==0 ? .pi/2:0)
                u[13+i]=f(way,(h.dice(2)-0.5)*0.7,0.30*k*h.side*close,0.014*abs(k)*close)
            }
            for (s,(h,pop,rest)) in balls.suffix(2).reversed().enumerated() {
                // In a pile, a new set of balls pushes the one before last off.
                for i in 0..<6 {
                    let age=h.age-Double(i)*0.045
                    guard age>0 else{continue}
                    let grow=1-exp(-11*age)*cos(15*age),way=(Double(i)+0.8*h.dice(i))*tau/5+h.dice(9)*tau
                    let far=i==0 ? 0.12:0.42+0.26*h.dice(i+20),float=0.035*sin(h.age*2+Double(i)*2)
                    let size=(i==0 ? 0.34:0.15+0.13*h.dice(i+40))*sqrt(min(1.5,h.v))*grow*(1+rest*2)
                    u[19+6*s+i]=f(far*cos(way),far*sin(way)+float,size*(0.55+0.45*lane.gap),pop)
                }
            }
            flash=min(1.2,flash)
            var power=abs(a[0])+abs(a[1])+a[3]+abs(a[6])+abs(a[7])+a[10]+a[11]
            power+=scramble.0*1.4+tear.0+(balls.isEmpty ? 0:0.8)
            power+=cuts.last.map{abs($0.1)} ?? 0
            power+=Double(fronts.last?.y ?? 0)*2+Double(u[3].z+u[4].w)
            power=min(1,power)
            u[0]=f(0,0,Double(clamp(lane.helixMode ?? 0,0,2)),floor(x*24))
            u[8]=f(lane.width,power,0.35+0.65*min(1.5,lane.width),flash)
            return (u,clock==base ? base:wrap(clock),power>1e-4 || flash>1e-3)
        }

        var frame=RiftFrame()
        let now=state(t,t)
        frame.uniforms=now.u;frame.clock=now.clock
        // Other lanes that draw. Without any, a test card stands in.
        frame.bare = !project.tracks.indices.contains{project.tracks[$0].instrument != riftID && instruments.indices.contains(project.tracks[$0].instrument) && project.enabled($0) && project.tracks[$0].volume>0}
        frame.busy=now.busy && mix>0
        if let c=sounding(t).last(where:{$0.kind==9}) {
            // Panes hang in the air for as long as the crash is held.
            let early=0.32,held=max(early,c.length)
            let run=c.age<early ? c.age:early+(min(c.age,held)-early)*0.09+max(0,c.age-held)*speed
            let corners=run<2.3 ? riftPanes(c,run,lane.gap):[]
            if !corners.isEmpty {
                let still=c.live && audition,then=state(t-c.age-1e-4,still ? t:t-c.age-1e-4)
                frame.broken=RiftBreak(uniforms:then.u,clock:still && then.clock==t ? t:wrap(then.clock),corners:corners,
                                       glass:SIMD4(Float(tone.x),Float(tone.y),Float(tone.z),Float(1-ease((run-1.5)/0.8))))
                frame.uniforms[0].y=1;frame.busy=mix>0
            }
        }
        return frame
    }
}

// Cracks run out from the point of impact and across it. Panes near the middle
// leave first. All panes share corners, so at first they still form the picture.
private func riftPanes(_ hit:RiftHit,_ age:Double,_ reach:Double)->[RiftCorner] {
    let spokes=13,rings=[0.13,0.31,0.56,0.90,1.35,3.2]
    let heart=SIMD2((hit.dice(1)-0.5)*0.55,(hit.dice(2)-0.5)*0.45)
    func corner(_ r:Int,_ s:Int)->SIMD2<Double> {
        if r==0 {return heart}
        let k=s%spokes,wide=r==rings.count
        let way=(Double(k)+(wide ? 0:0.62*(hit.dice(100+k)-0.5)+0.35*(hit.dice(200+31*r+k)-0.5)))*tau/Double(spokes)
        let far=rings[r-1]*(wide ? 1:0.80+0.40*hit.dice(500+31*r+k))
        return heart+SIMD2(cos(way),sin(way))*far
    }
    // Keep the part of a pane that lies on the stage.
    func trim(_ shape:[SIMD2<Double>])->[SIMD2<Double>] {
        var out=shape
        for axis in 0..<2 {for sign in [-1.0,1] {
            let list=out;out=[]
            for i in list.indices {
                let a=list[i],b=list[(i+1)%list.count],da=1-sign*a[axis],db=1-sign*b[axis]
                if da>=0 {out.append(a)}
                if da*db<0 {
                    var c=a+(b-a)*(da/(da-db));c[axis]=sign;out.append(c)
                }
            }
            if out.count<3 {return []}
        }}
        return out
    }
    var panes=[(depth:Double,corners:[RiftCorner])]()
    func pane(_ shape:[SIMD2<Double>],_ id:Int) {
        let shape=trim(shape)
        guard shape.count>=3 else{return}
        let g=shape.reduce(SIMD2<Double>(),+)/Double(shape.count),d=g-heart,far=(d*d).sum().squareRoot()
        func dice(_ i:Int)->Double {hit.dice(1000+id*13+i)}
        let time=0.72*max(0,age-0.03-0.24*far*(0.7+0.6*dice(0))),out=far>1e-6 ? d/far:SIMD2(0,0)
        let push=(0.45+0.9*dice(1))*(0.6+0.4*hit.v)*reach.squareRoot()
        let move=SIMD2(out.x*push*time+(dice(2)-0.5)*0.35*time,out.y*push*time+(dice(3)-0.5)*0.35*time+1.25*time*time)
        let depth=(0.55+2.1*dice(4)*dice(4)+0.7/(1+4*far))*time*(0.6+0.4*hit.v)
        // Tumble about an axis that lies mostly in the plane of the glass.
        var axis=SIMD3(-out.y+0.9*(dice(5)-0.5),out.x+0.9*(dice(6)-0.5),0.7*(dice(7)-0.5))
        axis/=max(1e-6,(axis*axis).sum().squareRoot())
        let a=(1.6+5.5*dice(8))*time,c=cos(a),s=sin(a)
        func rolled(_ v:SIMD3<Double>)->SIMD3<Double> {
            let cross=SIMD3(axis.y*v.z-axis.z*v.y,axis.z*v.x-axis.x*v.z,axis.x*v.y-axis.y*v.x)
            return v*c+cross*s+axis*(axis*v).sum()*(1-c)
        }
        let n=rolled(SIMD3(0,0,1)),shine=abs(n.x*0.42-n.y*0.55+n.z*0.72)
        let light=clamp((shine-0.72)*2.6,-0.75,1.2)*min(1,time*5)+0.30*exp(-4*age)
        func place(_ q:SIMD2<Double>,_ edge:Double)->RiftCorner {
            let v=rolled(SIMD3(q.x-g.x,q.y-g.y,0)),w=1-0.42*(depth+v.z)
            return RiftCorner(place:SIMD4(Float(g.x+move.x+v.x),Float(-(g.y+move.y+v.y)),0,Float(w)),face:SIMD4(Float(q.x),Float(q.y),Float(edge),Float(light)))
        }
        let rim=shape.map{place($0,0)},middle=place(g,1)
        // A pane that reaches the viewer has gone past.
        guard rim.allSatisfy({$0.place.w>0.09}) else{return}
        var corners=[RiftCorner]()
        for i in rim.indices {corners+=[middle,rim[i],rim[(i+1)%rim.count]]}
        panes.append((depth,corners))
    }
    for r in 0..<rings.count {
        for s in 0..<spokes {
            let a=corner(r,s),b=corner(r+1,s),c=corner(r+1,s+1),d=corner(r,s+1),id=4*(r*spokes+s)
            if r==0 {pane([a,b,c],id);continue}
            // A dented pane splits from its dent, or its halves would overlap.
            func parts(_ p:SIMD2<Double>,_ q:SIMD2<Double>,_ x:SIMD2<Double>,_ y:SIMD2<Double>)->Bool {
                let l=q-p,m=x-p,n=y-p
                return (l.x*m.y-l.y*m.x)*(l.x*n.y-l.y*n.x)<0
            }
            let one=parts(a,c,b,d),two=parts(b,d,a,c)
            if one && two && hit.dice(3000+id)<0.5 {pane([a,b,c,d],id)}
            else if one && (!two || hit.dice(4000+id)<0.5) {pane([a,b,c],id);pane([a,c,d],id+1)}
            else{pane([a,b,d],id);pane([b,c,d],id+1)}
        }
    }
    return panes.sorted{$0.depth<$1.depth}.flatMap(\.corners)
}

final class Rift {
    static let engine:Rift? = {
        do{return try Rift()}catch{print("Rift shader error",error);return nil}
    }()
    let device:MTLDevice,queue:MTLCommandQueue
    private let warp:MTLComputePipelineState,card:MTLComputePipelineState,shatter:MTLRenderPipelineState
    private let lock=NSLock()
    private struct Plates {let near:MTLTexture,far:MTLTexture,bent:MTLTexture,panes:MTLTexture,samples:MTLTexture,out:MTLTexture}
    private var store=[Int:[Plates]]()
    init() throws {
        guard let gpu=MTLCreateSystemDefaultDevice(),let q=gpu.makeCommandQueue(),
              let url=Bundle.main.url(forResource:"Rift",withExtension:"metal") else{throw Problem("Missing Rift Metal support")}
        device=gpu;queue=q
        let lib=try gpu.makeLibrary(source:String(contentsOf:url,encoding:.utf8),options:nil)
        warp=try gpu.makeComputePipelineState(function:lib.makeFunction(name:"bendPicture")!)
        card=try gpu.makeComputePipelineState(function:lib.makeFunction(name:"testCard")!)
        let d=MTLRenderPipelineDescriptor()
        d.vertexFunction=lib.makeFunction(name:"throwPane");d.fragmentFunction=lib.makeFunction(name:"paintPane")
        d.rasterSampleCount=4
        let c=d.colorAttachments[0]!
        c.pixelFormat = .bgra8Unorm;c.isBlendingEnabled=true
        c.sourceRGBBlendFactor = .one;c.destinationRGBBlendFactor = .oneMinusSourceAlpha
        c.sourceAlphaBlendFactor = .one;c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        shatter=try gpu.makeRenderPipelineState(descriptor:d)
    }
    private func targets(_ n:Int)->Plates {
        if let existing=store[n]?.popLast() {return existing}
        func texture(_ mode:MTLStorageMode,mips:Bool=false,samples:Int=1)->MTLTexture {
            let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:n,height:n,mipmapped:mips)
            d.storageMode=mode;d.usage=samples>1 ? .renderTarget:[.renderTarget,.shaderRead,.shaderWrite]
            if samples>1 {d.textureType = .type2DMultisample;d.sampleCount=samples}
            return device.makeTexture(descriptor:d)!
        }
        return Plates(near:texture(.shared,mips:true),far:texture(.shared,mips:true),bent:texture(.private),panes:texture(.private),
                   samples:texture(.memoryless,samples:4),out:texture(.shared))
    }
    // Bends `ctx` in place. `past` holds the stage as it was when it broke.
    @discardableResult
    func draw(_ frame:RiftFrame,_ ctx:CGContext,_ past:CGContext?)->Bool {
        autoreleasepool {
            let n=ctx.width,t=lock.withLock{targets(n)},area=MTLRegionMake2D(0,0,n,n)
            defer{lock.withLock{store[n,default:[]].append(t)}}
            let cmd=queue.makeCommandBuffer()!
            func compute(_ state:MTLComputePipelineState,_ images:[MTLTexture],_ rows:[SIMD4<Float>]) {
                let pass=cmd.makeComputeCommandEncoder()!
                pass.setComputePipelineState(state)
                for (i,image) in images.enumerated() {pass.setTexture(image,index:i)}
                var rows=rows;rows[0].x=Float(n)
                rows.withUnsafeBytes{pass.setBytes($0.baseAddress!,length:$0.count,index:0)}
                pass.dispatchThreads(MTLSize(width:n,height:n,depth:1),threadsPerThreadgroup:MTLSize(width:16,height:8,depth:1))
                pass.endEncoding()
            }
            func load(_ image:MTLTexture,_ source:CGContext) {
                if frame.bare {compute(card,[image],frame.uniforms)}else{
                    source.flush()
                    image.replace(region:area,mipmapLevel:0,withBytes:source.data!,bytesPerRow:source.bytesPerRow)
                }
                let blit=cmd.makeBlitCommandEncoder()!
                blit.generateMipmaps(for:image);blit.endEncoding()
            }
            load(t.near,ctx)
            if let b=frame.broken,!b.corners.isEmpty,let list=device.makeBuffer(bytes:b.corners,length:b.corners.count*MemoryLayout<RiftCorner>.stride) {
                var old=t.near
                if let past {load(t.far,past);old=t.far}
                compute(warp,[t.bent,old,t.panes],b.uniforms)
                let pass=MTLRenderPassDescriptor(),a=pass.colorAttachments[0]!
                a.texture=t.samples;a.resolveTexture=t.panes
                a.loadAction = .clear;a.storeAction = .multisampleResolve
                a.clearColor=MTLClearColorMake(0,0,0,0)
                let pen=cmd.makeRenderCommandEncoder(descriptor:pass)!
                var glass=b.glass
                pen.setRenderPipelineState(shatter)
                pen.setVertexBuffer(list,offset:0,index:0)
                pen.setVertexBytes(&glass,length:16,index:1);pen.setFragmentBytes(&glass,length:16,index:1)
                pen.setFragmentTexture(t.bent,index:0)
                pen.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:b.corners.count)
                pen.endEncoding()
            }
            compute(warp,[t.out,t.near,t.panes],frame.uniforms)
            cmd.commit();cmd.waitUntilCompleted()
            if let error=cmd.error {print("Rift",error);return false}
            t.out.getBytes(ctx.data!,bytesPerRow:ctx.bytesPerRow,from:area,mipmapLevel:0)
            return true
        }
    }
}

extension Project {
    var usesRift:Bool {tracks.indices.contains{tracks[$0].instrument==riftID && enabled($0) && tracks[$0].volume>0}}
    // A small set with sound, and Rift playing the same groove on top of it.
    static func riftDemo()->Project {
        var p=Project()
        p.name="Rift";p.tempo=112;p.bars=8;p.version=2;p.kit=0.95
        for bar in 0..<8 {
            for k in [[0,6,10],[0,7,10],[0,6,10],[0,3,10]][bar%4] {p.tracks[0].hits[16*bar+k]=Hit(v:k==0 ? 1:0.8)}
            for k in [4,12] {p.tracks[1].hits[16*bar+k]=Hit(v:0.95)}
            for k in stride(from:0,to:16,by:2) {p.tracks[2].hits[16*bar+k]=Hit(v:k%4==0 ? 0.85:0.55)}
        }
        for r in 0..<3 {p.tracks[r].color=[4,3,0][r]}
        var chords=[Pitch]()
        for bar in 0..<8 {
            let root=[45,41,48,43][bar/2]
            for (i,step) in [0,7,12,16].enumerated() {
                chords.append(Pitch(pitch:root+step+12,start:Double(bar*4)+Double(i)*0.5,duration:3.6-Double(i)*0.5,velocity:0.72))
            }
        }
        p.tracks.append(Track(name:"Prism chords",color:3,instrument:5,volume:0.62,height:1.05,width:0.8,midi:Part(notes:chords,sound:2)))
        var notes=[Pitch]()
        func hit(_ key:Int,_ bar:Int,_ beats:[Double],_ v:Double=1,_ d:Double=0.2) {
            for b in beats {notes.append(Pitch(pitch:key,start:Double(bar*4)+b,duration:d,velocity:v))}
        }
        // Two bars of kick and snare on their own, then one new drum at a time.
        for bar in 0..<8 {
            hit(36,bar,bar==7 ? [0]:bar%2==0 ? [0,2.5]:[0,2.5],bar==4 ? 0.9:1,0.25)
            hit(38,bar,bar==3 || bar==7 ? [1]:[1,3],0.95,0.12)
            if bar>1 && bar != 7 {hit(42,bar,bar%2==0 ? [0.5,1.75,3.5]:[1.5,1.75,3.75],0.7,0.12)}
        }
        hit(43,1,[1.75],1,0.4);hit(37,2,[1.5,2],0.9,0.4)
        hit(46,3,[1.5],0.95,0.5);hit(51,3,[2.5],1,1.0);hit(47,3,[3.5],1,0.35)
        hit(49,4,[0],1,0.2);hit(50,4,[1.5],1,1.2);hit(39,5,[1],1,0.4)
        hit(47,5,[2],1,0.7);hit(56,6,[0],1,1.9);hit(39,6,[3],1,0.4);hit(43,6,[3.25],0.9,0.5)
        hit(43,7,[1.5],1,0.3);hit(47,7,[2],1,0.3);hit(50,7,[2.5],1,0.4);hit(37,7,[2.75,3,3.25],0.9,0.6);hit(49,7,[3.5],1,0.25)
        p.tracks.append(Track(name:"Rift",color:4,instrument:riftID,volume:1,midi:Part(notes:notes.sorted{$0.start<$1.start},sound:-1)))
        p.makeStack([.lane(0),.lane(1),.lane(2)],name:"Drum kit")
        p.place(.lane(4),in:nil,at:0)
        return p
    }
}

func checkRift() throws {
    guard Rift.engine != nil else{throw Problem("Rift shader not ready")}
    let demo=Project.riftDemo().forEditing(),r=4
    try demo.validate()
    // `--only pads,time,stills,speed` picks parts, which can run side by side.
    let args=CommandLine.arguments,only=args.firstIndex(of:"--only").map{args[$0+1].split(separator:",").map(String.init)}
    func on(_ s:String)->Bool {only?.contains(s) ?? true}
    let scene=Scene(demo),lane=demo.tracks[r].midi!.id
    // Silent itself, and the rest of the project keeps its sound.
    var without=demo;without.tracks[r].mute=true
    precondition(demo.tracks[r].instrument==riftID && riftNames.count==13)
    precondition(!scene.notes.isEmpty && scene.notes.count==Scene(without).notes.count && scene.synthNotes([]).count==Scene(without).synthNotes([]).count)
    for (i,key) in rosetteKeys.enumerated() {precondition(demo.tracks[r].effect(key)==i)}
    func pixels(_ s:Scene,_ t:Double,_ midi:[UUID:[Pitch]]=[:],size:Int=360)->[UInt8] {
        Array(s.render(t,size:size,midi:midi).dataProvider!.data! as Data)
    }
    func change(_ a:[UInt8],_ b:[UInt8])->Double {Double(zip(a,b).reduce(0){$0+abs(Int($1.0)-Int($1.1))})/Double(a.count)}
    let once=pixels(scene,16.4);_=pixels(scene,2)
    precondition(once==pixels(scene,16.4))

    // With nothing struck, the stage passes through untouched.
    var quiet=demo;quiet.tracks[r].midi?.notes=[]
    let blank=Scene(quiet),plain=Scene(without)
    for t in [0.3,1.0,9.7] {precondition(pixels(blank,t)==pixels(plain,t))}

    if on("pads") {
    // Every pad answers within one 60 Hz frame and leaves nothing behind.
    let frame=demo.tempo/3600
    for alone in [false,true] {
        var q=quiet
        if alone {for i in 0..<r {q.tracks[i].mute=true}}
        var s=Scene(q);s.audition=true
        let empty=pixels(s,1.2)
        precondition(empty.contains{$0>40 && $0<255})
        for (i,key) in rosetteKeys.enumerated() {
            func hit(_ age:Double,_ length:Double)->[UUID:[Pitch]] {[lane:[Pitch(id:strikeID(5),pitch:key,start:1.2-age,duration:length,velocity:1)]]}
            let d=change(empty,pixels(s,1.2,hit(frame,frame))),later=change(empty,pixels(s,1.2,hit(0.2,0.2))),held=change(empty,pixels(s,1.2,hit(3,3)))
            let gone=change(empty,pixels(s,1.2,hit(6.01,0.01)))
            print(String(format:"%-6@ %-9@ %@ first frame %.2f   0.2 beats %.2f   held 3 beats %.2f   forgotten %.4f",rosetteDrums[i] as NSString,riftNames[i] as NSString,alone ? "alone  ":"on demo",d,later,held,gone))
            guard d>0.05,later>0.4,gone==0 else{throw Problem("\(riftNames[i]) does not answer or does not let go")}
            for (name,age) in [("a",0.08),("b",0.3),("c",0.7)] {
                try png(s.render(1.2,size:480,midi:hit(age,min(age,0.3))),"build/Rift\(alone ? "Card":"Hit")\(i)\(name).png")
            }
        }
    }

    }
    if on("time") {
    // The ride plays the last quarter beat again. Broken glass keeps the moment
    // of the crash while the stage behind it moves on.
    var one=quiet
    one.tracks[r].midi?.notes=[Pitch(pitch:51,start:8,duration:1,velocity:1),Pitch(pitch:49,start:12,duration:0.2,velocity:1)]
    let timed=Scene(one)
    func at(_ t:Double)->RiftFrame {timed.riftFrame(t,[:],[:])!}
    for (t,clock) in [(7.9,7.9),(8.1,7.85),(8.35,7.85),(8.9,7.9),(9,7.75),(9.1,9.1)] {precondition(abs(at(t).clock-clock)<1e-9,"stutter at \(t)")}
    precondition(at(12.5).clock==12.5 && abs(at(12.5).broken!.clock-12)<0.001 && at(16).broken==nil)
    // The panes cover the stage exactly, wherever it is struck.
    for beat in 0..<24 {
        one.tracks[r].midi?.notes=[Pitch(pitch:49,start:Double(beat)+0.25,duration:0.2,velocity:1)]
        let corners=Scene(one).riftFrame(Double(beat)+0.251,[:],[:])!.broken!.corners
        var area=0.0
        for i in stride(from:0,to:corners.count,by:3) {
            let a=corners[i].face,b=corners[i+1].face,c=corners[i+2].face
            area+=Double(abs((b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x)))/2
        }
        guard abs(area-4)<0.002 else{throw Problem("Panes cover \(area) of 4")}
    }

    // Build up: damage outlasts the hits, a crash clears it, and a loop meets itself.
    func level(_ p:Project,_ t:Double)->[SIMD4<Float>] {Scene(p).riftFrame(t,[:],[:])!.uniforms}
    var pile=quiet
    pile.tracks[r].midi?.notes=[36,38,43,42,46,37,50].enumerated().map{Pitch(pitch:$1,start:Double($0)*0.5,duration:0.1,velocity:1)}
    precondition(!Scene(pile).riftFrame(12,[:],[:])!.busy)
    pile.tracks[r].riftBuild=true
    precondition(Scene(pile).riftFrame(12,[:],[:])!.busy)
    let first=level(pile,3.9)[1].x,twice:Float={var q=pile;q.looping=false;q.tracks[r].midi?.notes+=[Pitch(pitch:36,start:5,duration:0.1,velocity:1)];return level(q,14)[1].x}()
    precondition(first>0.1 && twice>0.2)
    pile.tracks[r].midi?.notes.append(Pitch(pitch:49,start:16,duration:0.1,velocity:1))
    let cleared=Scene(pile).riftFrame(20,[:],[:])!
    precondition(!cleared.busy && change(pixels(Scene(pile),20),pixels(plain,20))==0)
    for crash in [false,true] {
        var q=pile;q.tracks[r].midi?.notes.removeAll{$0.pitch==49 && !crash || $0.start==0}
        let a=level(q,31.99999),b=level(q,0)
        let jump=zip(a.dropFirst(),b.dropFirst()).reduce(Float(0)){most,pair in let d=pair.0-pair.1;return max(most,d.max(),-d.min())}
        print("Damage across the loop",crash ? "with":"without","a crash",jump)
        guard jump<0.002 else{throw Problem("The loop point jumps by \(jump)")}
    }

    // The three original lanes can play it, and each look and mode renders.
    var kit=quiet;kit.tracks[2].instrument=riftID
    precondition(change(pixels(Scene(kit),0.05),pixels(plain,0.05))>0.5 && Scene(kit).notes.allSatisfy{$0.row != 2})
    let serial=try JSONEncoder().encode(demo)
    try serial.write(to:URL(fileURLWithPath:"build/Rift.cabin"))
    let loaded=try JSONDecoder().decode(Project.self,from:serial)
    precondition(loaded==demo)
    }
    if on("stills") {
    for (j,t) in [0.12,1.1,1.5,5.95,9.7,13.75,14.8,15.6,16.5,17.9,22.3,25.1,30.3,31.1,31.8].enumerated() {
        try png(scene.render(t,size:1080),"build/Rift\(j).png")
    }
    for look in 0...2 {
        var q=demo;q.tracks[r].helixMode=look
        try png(Scene(q).render(2.62,size:720),"build/RiftLook\(look).png")
        q.tracks[r].riftBuild=true
        try png(Scene(q).render(14.9,size:720),"build/RiftBuild\(look).png")
    }
    // On top of everything else in the library.
    for (name,base) in [("Lattice",Project.latticeDemo()),("Rosette",.rosetteDemo()),("Loom",.loomDemo()),("Eventide",.eventide()),("Supernova",.supernova())] {
        var q=base.forEditing()
        q.tracks.append(demo.tracks[r])
        let s=Scene(q)
        for t in [0.14,16.6] {try png(s.render(t,size:720),"build/RiftOn\(name)\(Int(t)).png")}
    }
    }
    if on("speed") {
    for (name,s) in [("Demo without Rift",plain),("Demo with Rift",scene)] {
        let start=ProcessInfo.processInfo.systemUptime
        for i in 0..<180 {autoreleasepool{_ = s.render(Double(i)/180*32,size:1080)}}
        print(name,"fps at 1080 including readback",180/(ProcessInfo.processInfo.systemUptime-start))
    }
    }
    if args.contains("--movie") {
        try Movie().write(scene,nil,to:URL(fileURLWithPath:"build/Rift.mp4")){_ in}
    }
    print("Rift checks passed:",only?.joined(separator:", ") ?? "pads, release, untouched stage, stutter, glass, build up, loop seam, drum lanes, saved project")
}

func riftUI(_ e:Editor,_ capture:(String)throws->Void)throws {
    e.saved=e.p;e.replace(.riftDemo());e.until=0
    let demo=e.p
    e.selectLane(4)
    precondition(e.p.tracks[4].instrument==riftID && !e.scene.visualOnly)
    e.window?.setContentSize(NSSize(width:1440,height:950))
    e.seek(16.5);try capture("RiftStudio")
    precondition(Set(e.effectPads.keys)==Set(rosetteKeys))
    func zone(_ s:String)throws->Zone {
        guard let z=e.zones.first(where:{$0.help.hasPrefix(s)}) else{throw Problem("No control: "+s)}
        return z
    }
    let pad=try zone("Strike Z ·")
    pad.action(pad.rect.origin,true)
    precondition(e.held.first?.event.pitch==36)
    e.release("helixPad");e.seek(16.5)
    // Both rows of options, the sliders, then undo.
    e.openPlugin(4)
    guard let view=e.plugins[demo.tracks[4].midi!.id]?.view else{throw Problem("No Rift window")}
    func paint(){let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!;view.cacheDisplay(in:view.bounds,to:rep)}
    for help in ["Hits leave damage","Outlines light up"] {
        paint()
        guard let z=view.zones.first(where:{$0.help.hasPrefix(help)}) else{throw Problem("No control: "+help)}
        z.action(z.rect.origin,true)
    }
    for panel in e.plugins.values {panel.close()}
    precondition(e.p.tracks[4].riftBuilds && e.p.tracks[4].helixMode==1)
    try e.p.validate();try capture("RiftBuildUp")
    // Damage played by hand outlasts the usual six beats. A crash clears it.
    precondition(e.memory(Held(lane:e.p.tracks[4].midi!.id,key:"",event:Pitch(pitch:36,start:0,duration:1,velocity:1),started:0,recorded:false))==riftMemory)
    e.window?.setContentSize(NSSize(width:1024,height:704))
    try capture("RiftSmall")
    e.window?.setContentSize(NSSize(width:1440,height:950))
    e.restore();e.restore();precondition(e.p==demo)
    // With All tracks chosen, the library adds Rift on top and keeps the rest.
    e.saved=e.p;e.replace(.beat());e.all=true
    let before=e.p
    e.choose(riftID)
    precondition(e.p.tracks.count==4 && e.p.tracks[3].instrument==riftID && e.p.tracks.prefix(3)==before.tracks.prefix(3) && e.selected==3)
    e.all=true;e.choose(riftID);precondition(e.p.tracks.count==4)
    // It bends the finished picture, so it takes no inserts of its own.
    e.addEffect(echoFX,on:3);precondition(e.p.tracks.count==4)
    e.arm();e.press(3,36,1,"a");e.release("a");e.press(3,49,0.8,"b");e.release("b");e.stop()
    precondition(e.p.tracks[3].midi!.notes.map(\.pitch)==[36,49] && e.scene.synthNotes([]).isEmpty)
    try e.p.validate()
    e.saved=e.p;e.replace(demo)
    print("Rift UI, pads, options, library, recording and undo passed")
}

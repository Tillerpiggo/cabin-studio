import AppKit
import Metal

// Loom is curve stitching played from a drum kit. Every thread stays on one
// fixed straight line and only changes length. Kicks draw the threads back to
// their ends, snares return the whole figure. Notes on the timeline are known
// ahead, so the sine between two hits arrives exactly on the second one. The
// picture is a pure function of the notes, as in Rosette.
let loomID=12
let loomNames=["Retract","Weave","Eyes","Comb","Nudge","Bow","Triangle","Square","Octagon","Negative","Shimmer","Gold","Off"]
let loomPoses=["Outer ends","Full","Inner ends","Eye curves","Half out","Half in","Open middle","Open rim","Wide bow","Pinch","Half turn","Stitches","Off"]
let loomPapers=["Paper","Blueprint","Black"]
let loomPlays=["Full kit","Kick + snare","Poses"]
let loomInners=["Inner ends","Eye curves","Alternate"]
let loomTurns=["Turn off","1 step","2 steps","3 steps"]
extension Track {
    // Rosette, Loom, Rift and Murmur sit on the General MIDI drum keys.
    var drumPads:Bool {instrument==rosetteID || instrument==loomID || instrument==riftID || instrument==murmurID}
    var loomPlayMode:Int {clamp(loomPlay ?? 0,0,2)}
    var loomInnerMode:Int {clamp(loomInner ?? 0,0,2)}
    var loomTurnSteps:Int {clamp(loomTurn ?? 1,0,3)}
    func loomEffect(_ key:Int)->Int {
        let j=rosetteEffect(key)
        return loomPlayMode==1 && j>1 ? 12:j
    }
}

// How far the threads are drawn toward their outer ends, inner ends and the
// point where they touch an eye: three numbers for the threads round the
// middle, three for those on the rim, then extra bow and extra turn. Any blend
// of two poses stays inside both, so nothing can pass its limit.
typealias LoomPose=SIMD8<Double>
private let full=LoomPose()
private func pose(_ out:Double,_ inner:Double,_ eye:Double)->LoomPose {LoomPose(out,inner,eye,out,inner,eye,0,0)}
private func drawnIn(_ p:LoomPose)->Double {max(p[0]+p[1]+p[2],p[3]+p[4]+p[5])}
// Half a cosine: at rest on both hits, fastest midway.
private func wave(_ u:Double)->Double {let x=clamp(u,0,1);return (1-cos(.pi*x))/2}

private struct LoomHit {var t:Double,kind:Int,v:Double,seed:Int,length:Double,turn=0.0,beat:Double?=nil}
private struct LoomMove {
    var t0:Double,t1:Double,to:LoomPose,quick=false,from=full
    func at(_ t:Double)->LoomPose {
        let u=clamp((t-t0)/max(1e-6,t1-t0),0,1),k=quick ? sin(.pi/2*u):wave(u)
        return from+(to-from)*k
    }
}
struct LoomSegment {var ends=SIMD4<Float>(),look=SIMD4<Float>()} // look: half width, accent, gold, alpha
struct LoomPage {
    var segments=[LoomSegment]()
    var uniforms=[SIMD4<Float>](repeating:.zero,count:9)
}
private struct Thread {
    var p:SIMD4<Double>,q:SIMD4<Double> // position, then movement per unit of bow
    var touch:Double,f:Double,outer:Double,middle:Bool,odd:Bool
}
private func weave(_ sides:Int,_ count:Int)->[Thread] {
    var out=[Thread]();out.reserveCapacity(sides*3*(count+1))
    let rim=(0..<sides).map{i in let a = -Double.pi/2+Double(i)*tau/Double(sides);return SIMD2(cos(a),sin(a))}
    for k in 0..<sides {
        let c=[SIMD2(0.0,0.0),rim[k],rim[(k+1)%sides]],g=(c[1]+c[2])/3
        func side(_ a:SIMD2<Double>,_ b:SIMD2<Double>,_ t:Double)->SIMD4<Double> {
            let q=a+(b-a)*t,m=(a+b)/2-g,d=b-a
            let w=(-d.y*m.x+d.x*m.y<0 ? -1.0:1)*4*t*(1-t)
            return SIMD4(q.x,q.y,-d.y*w,d.x*w)
        }
        for j in 0..<3 {
            for i in 0...count {
                let f=Double(i)/Double(count)
                // The outer end is on the rim, or for threads round the middle
                // whichever end lies further out.
                let first=j==1 || (j==0 && f<0.5)
                out.append(Thread(p:side(c[j],c[(j+1)%3],1-f),q:side(c[j],c[(j+2)%3],f),touch:f,f:f,
                                  outer:first ? 0:1,middle:j==0,odd:i%2==1))
            }
        }
    }
    return out
}

extension Scene {
    func loomPage(_ t:Double,_ midi:[UUID:[Pitch]],_ pads:[Int:[Pitch]])->LoomPage? {
        var first:Track?,gain=0.0
        var kit=[LoomHit](),live=[LoomHit]()
        for (r,source) in project.tracks.enumerated() where source.instrument==loomID && project.enabled(r) && source.volume>0 {
            let lane=source.animated(t)
            first=first ?? lane
            gain=max(gain,lane.volume)
            let playing=lane.midi.flatMap{midi[$0.id]} ?? []
            for n in lane.midi?.notes ?? (r<3 ? lane.drumNotes(r):[]) where n.start<project.length {
                let j=lane.effect(n.pitch)
                if j<12 {kit.append(LoomHit(t:n.start,kind:j,v:n.velocity,seed:0,length:n.duration))}
            }
            // A note being recorded is already on the timeline.
            let written=playing.isEmpty ? []:Set((lane.midi?.notes ?? []).map(\.id))
            for n in playing+(pads[r] ?? []) where !written.contains(n.id) {
                let j=lane.effect(n.pitch),b=n.id.uuid
                if j<12 {live.append(LoomHit(t:min(t,n.start),kind:j,v:n.velocity,seed:Int(b.14)*256+Int(b.15),length:n.duration,beat:placed[n.id]))}
            }
        }
        guard let lane=first else{return nil}
        let posing=lane.loomPlayMode==2,length=project.length
        func moves(_ h:LoomHit)->Bool {posing || h.kind<3}
        // Of drums struck together, the snare decides and the rest keep out.
        func together(_ hits:[LoomHit])->[LoomHit] {
            var out=[LoomHit]()
            for h in hits.sorted(by:{$0.t<$1.t}) where moves(h) {
                if let last=out.last,h.t-last.t<0.06 {
                    if !posing && last.kind != 1 && (h.kind==1 || h.v>last.v) || posing && h.v>last.v {out[out.count-1]=h}
                }else{out.append(h)}
            }
            return out
        }
        func target(_ h:LoomHit)->LoomPose {
            let d=0.3+0.7*h.v
            if posing {
                switch h.kind {
                case 0:return pose(d,0,0)
                case 2:return pose(0,d,0)
                case 3:return pose(0,0,d)
                case 4:return pose(0.5*d,0,0)
                case 5:return pose(0,0.5*d,0)
                case 6:return LoomPose(d,0,0,0,0,0,0,0)
                case 7:return LoomPose(0,0,0,0,d,0,0,0)
                case 8:return LoomPose(0,0,0,0,0,0,0.17*d,0)
                case 9:return LoomPose(0,0,0,0,0,0,-0.17*d,0)
                case 10:return LoomPose(0,0,0,0,0,0,0,0.5)
                case 11:return pose(0,0,0.72*d)
                default:return full
                }
            }
            if h.kind==1 {return full}
            if h.kind==2 {return pose(0,0,d)}
            if h.seed%2==0 {return pose(d,0,0)}
            let eye=lane.loomInnerMode==1 || (lane.loomInnerMode==2 && h.seed%4==3)
            return eye ? pose(0,0,d):pose(0,d,0)
        }

        // Scheduled hits, in order, with the neighbors a loop brings round.
        var score=together(kit),kicks=0
        let step=Double(lane.loomTurnSteps)
        var turned=0.0
        for i in score.indices {
            if !posing && score[i].kind==0 {score[i].seed=kicks;kicks+=1}
            turned+=step;score[i].turn=turned
        }
        // Half a sector per hit. An odd total gains one more half on the last
        // hit, so the figure at the loop point covers itself exactly.
        if project.looping,let last=score.indices.last,Int(turned)%2 != 0 {turned+=1;score[last].turn=turned}
        let count=score.count
        func hit(_ i:Int)->LoomHit? {
            guard count>0 else{return nil}
            let lap=Int(floor(Double(i)/Double(count)))
            guard project.looping || lap==0 else{return nil}
            var h=score[i-lap*count]
            h.t+=Double(lap)*length;h.turn+=Double(lap)*turned
            return h
        }
        func following(_ x:Double)->Int { // index of the first hit after x
            guard count>0 else{return 0}
            let lap=project.looping ? floor(x/length):0,y=x-lap*length
            var lo=0,hi=count
            while lo<hi {let m=(lo+hi)/2;if score[m].t<=y {lo=m+1}else{hi=m}}
            return lo+Int(lap)*count
        }
        let reach=2.0 // the longest a thread takes to answer
        func path(_ a:LoomHit?,_ b:LoomHit?)->[LoomMove] {
            let from=a.map(target) ?? full
            guard let b else{
                if posing {return []}
                return a != nil && drawnIn(from)>0.05 ? [LoomMove(t0:a!.t,t1:a!.t+reach,to:full)]:[]
            }
            let to=target(b),t0=max(a?.t ?? -1e9,b.t-reach)
            if posing {return [LoomMove(t0:t0,t1:b.t,to:to)]}
            let closed=drawnIn(from)>0.05,closing=drawnIn(to)>0.05
            let gap=b.t-(a?.t ?? -1e9)
            if closed && closing {
                // Two retractions always pass through the whole figure.
                let mid=a!.t+min(reach,gap/2)
                return [LoomMove(t0:a!.t,t1:mid,to:full),LoomMove(t0:max(mid,b.t-reach),t1:b.t,to:to)]
            }
            if closed {
                if gap<=2*reach {return [LoomMove(t0:a!.t,t1:b.t,to:full)]}
                return [LoomMove(t0:a!.t,t1:a!.t+reach,to:full)]+breath(b.t-reach,b)
            }
            if closing {return [LoomMove(t0:t0,t1:b.t,to:to)]}
            return breath(max(t0,b.t-reach),b)
        }
        // A snare on a whole figure draws a short breath first.
        func breath(_ t0:Double,_ h:LoomHit)->[LoomMove] {
            let mid=(t0+h.t)/2
            return [LoomMove(t0:t0,t1:mid,to:pose(0.34*h.v,0,0)),LoomMove(t0:mid,t1:h.t,to:full)]
        }
        func scheduled(_ x:Double)->(LoomPose,Double,LoomHit?) {
            let i=following(x),a=hit(i-1),b=hit(i)
            var now=a.map(target) ?? full
            for m in path(a,b) {
                var m=m;m.from=now
                if x<m.t0 {break}
                now=m.at(x)
                if x<m.t1 {break}
            }
            var turn=a?.turn ?? 0
            if let b {turn+=(b.turn-turn)*wave((x-max(a?.t ?? -1e9,b.t-reach))/(b.t-max(a?.t ?? -1e9,b.t-reach)))}
            return (now,turn,a)
        }

        // Hands on the pads take over, then give the figure back to the notes.
        // A clicked note retracts to the end it has in the arrangement.
        let struck=together(live.map{h in
            guard !posing,h.kind==0,let beat=h.beat,let own=score.first(where:{$0.kind==0 && abs($0.t-beat)<0.06}) else{return h}
            var h=h;h.seed=own.seed;return h
        })
        var played=[LoomMove]()
        func answer(_ x:Double)->LoomPose {
            guard let m=played.last(where:{$0.t0<=x}) else{return scheduled(x).0}
            return m.at(x)
        }
        for h in struck {
            let from=answer(h.t),to=target(h)
            played.removeAll{$0.t0>=h.t}
            func then(_ t0:Double,_ t1:Double,_ to:LoomPose,_ quick:Bool=false) {
                var m=LoomMove(t0:t0,t1:t1,to:to,quick:quick)
                m.from=played.last.map{$0.t0<h.t ? from:$0.to} ?? from
                played.append(m)
            }
            if !posing && drawnIn(to)<0.05 && drawnIn(from)<0.15 {
                then(h.t,h.t+0.14,pose(0.34*h.v,0,0),true);then(h.t+0.14,h.t+0.55,full)
            }else{
                then(h.t,h.t+0.32,to,true)
                if !posing && drawnIn(to)>0.05 {then(h.t+1.1,h.t+2.1,full)}
            }
        }
        let grip=struck.last.map{1-wave((t-$0.t-$0.length-3)/2.5)} ?? 0

        // The other drums each lend a passing change.
        var pulses=[LoomHit]()
        for h in kit where !moves(h) {
            for lap in project.looping ? [-1.0,0]:[0] {
                var h=h;h.t+=lap*length
                if h.t<=t && t-h.t<h.length+7 {pulses.append(h)}
            }
        }
        pulses+=live.filter{!moves($0)}
        func lend(_ j:Int,_ x:Double,_ hold:Double,_ fall:Double,_ rise:Double=0.12)->Double {
            pulses.reduce(0){best,h in
                guard h.kind==j,x>=h.t else{return best}
                let age=x-h.t,stay=max(hold,h.length)
                return max(best,h.v*sin(.pi/2*min(1,age/rise))*(1-wave((age-stay)/fall)))
            }
        }

        let height=min(1.7,lane.height*lane.value(t)),count2=clamp(Int((16*lane.drive).rounded()),3,24)
        guard height>0.001 else{return LoomPage()}
        let scale=0.88*height,sideKeys=[3,4,8]
        var shapes=[(6,1.0)]
        for i in 0..<3 {
            let w=min(1,lend(6+i,t,0.7,0.7))
            if w>0.004 {
                shapes=shapes.map{($0.0,$0.1*(1-w))};shapes.append((sideKeys[i],w))
            }
        }
        let last=(struck.last ?? hit(following(t)-1)),since=last.map{t-$0.t} ?? 9
        let flash=(last?.v ?? 0)*exp(-7*max(0,since))
        let gold=Float(min(1,lend(11,t,0.4,1.6)))
        let shine=pulses.filter{$0.kind==10 && t-$0.t<1.3}
        var page=LoomPage()
        for (sides,presence) in shapes where presence>0.01 {
            let threads=weave(sides,count2)
            page.segments.reserveCapacity(page.segments.count+threads.count*7)
            // Six fading images trail behind the figure.
            for e in stride(from:6,through:0,by:-1) {
                let x=t-0.02*Double(e),plan=scheduled(x),hand=grip>0 ? answer(x):plan.0
                let now=plan.0+(hand-plan.0)*grip
                // Live hits turn a whole sector each, so a forgotten one
                // leaves no mark on the figure.
                let spun=struck.reduce(plan.1){$0+2*step*wave((x-$1.t)/0.7)}
                let sector=Double.pi/Double(sides)
                let angle=(spun+now[7]*2+0.42*lend(4,x,0,0.45,0.08))*sector
                let bow=0.03+0.08*lane.gap*sin(.pi/2*x)+now[6]+0.15*lend(5,x,0.1,1.4)
                let comb=0.62*min(1,lend(3,x,0.15,0.9))
                let alpha=Float(min(1,gain)*presence)*(e==0 ? 0.92:Float(0.30*(1-Double(e)/7)))
                let turnA=SIMD2(cos(angle),sin(angle))*scale,turnB=SIMD2(cos(-angle),sin(-angle))*scale
                let base=0.0011*lane.width*(e==0 ? 1+0.5*flash:0.8)
                for s in threads {
                    let k=s.middle ? 0:3
                    var a=now[k],b=now[k+1],c=now[k+2]
                    if comb>0,s.odd {a*=1-comb;b=b*(1-comb)+comb;c*=1-comb}
                    let o=s.outer,i=1-o
                    let from=o*a+i*b+s.touch*c,to=1+(o-1)*a+(i-1)*b+(s.touch-1)*c
                    let p=SIMD2(s.p.x+s.p.z*bow,s.p.y+s.p.w*bow),q=SIMD2(s.q.x+s.q.z*bow,s.q.y+s.q.w*bow)
                    let u=p+(q-p)*from,v=p+(q-p)*to,r=s.middle ? turnA:turnB
                    let short=min(1,a+b+c)
                    var width=base,accent=short*short
                    if e==0 {
                        for h in shine {
                            let d=(s.f-(t-h.t)/1.1)/0.11,g=h.v*exp(-d*d)
                            width*=1+2.6*g;accent=max(accent,min(1,g*1.2))
                        }
                        // A thread drawn right back leaves a bead at its end.
                        width=max(width,0.0052*lane.width*pow(short,8)*(1+0.6*flash))
                    }
                    page.segments.append(LoomSegment(
                        ends:SIMD4(Float(u.x*r.x-u.y*r.y),Float(u.x*r.y+u.y*r.x),Float(v.x*r.x-v.y*r.y),Float(v.x*r.y+v.y*r.x)),
                        look:SIMD4(Float(width),Float(accent)*(1-gold),gold,alpha)))
                }
            }
        }

        // A crash rolls the negative out from the middle, and later rolls it in.
        var rim=SIMD2<Double>(0,0),inside=false
        let crashes=pulses.filter{$0.kind==9}.sorted{$0.t<$1.t}
        if let c=crashes.last {
            let stay=max(3,c.length),age=t-c.t
            rim=SIMD2(1.5*sin(.pi/2*min(1,(age+0.03)/0.5)),age>stay ? 1.5*wave((age-stay)/1.0):0)
            inside=crashes.dropLast().contains{c.t-$0.t<max(3,$0.length)}
        }
        let stock=clamp(lane.helixMode ?? 0,0,2)
        func color(_ c:Int)->SIMD4<Float> {SIMD4(Float(c>>16)/255,Float((c>>8)&255)/255,Float(c&255)/255,1)}
        let deep=[0x0a78e0,0xf06400,0x009a70,0xe0287a,0x6a3cf0,0xc98a00,0xe4002b][lane.color],bright=tones[lane.color]
        let sheet=[0xffffff,0x1537c4,0x0b0c0e][stock],ink=[0x111111,0xffffff,0xf4f4f4][stock]
        page.uniforms[0]=SIMD4(0,0,Float(rim.x),Float(rim.y))
        page.uniforms[1]=color(sheet);page.uniforms[2]=color(ink)
        page.uniforms[3]=color(stock==0 ? deep:bright);page.uniforms[4]=color(stock==0 ? 0xb87c10:0xffcf5a)
        page.uniforms[5]=color(ink);page.uniforms[6]=color(sheet)
        page.uniforms[7]=color(stock==0 ? bright:deep);page.uniforms[8]=color(stock==0 ? 0xffcf5a:0xb87c10)
        page.uniforms[5].w=inside ? 1:0
        return page
    }
}

final class Loom {
    static let engine:Loom? = {
        do{return try Loom()}catch{print("Loom shader error",error);return nil}
    }()
    let device:MTLDevice,queue:MTLCommandQueue
    let stitch:MTLRenderPipelineState,mount:MTLComputePipelineState
    private let lock=NSLock()
    private var store=[Int:[[MTLTexture]]]()
    init() throws {
        guard let gpu=MTLCreateSystemDefaultDevice(),let q=gpu.makeCommandQueue(),
              let url=Bundle.main.url(forResource:"Loom",withExtension:"metal") else{throw Problem("Missing Loom Metal support")}
        device=gpu;queue=q
        let lib=try gpu.makeLibrary(source:String(contentsOf:url,encoding:.utf8),options:nil)
        let d=MTLRenderPipelineDescriptor()
        d.vertexFunction=lib.makeFunction(name:"stitch");d.fragmentFunction=lib.makeFunction(name:"strand")
        let c=d.colorAttachments[0]!
        c.pixelFormat = .rgba16Float;c.isBlendingEnabled=true
        c.sourceRGBBlendFactor = .one;c.destinationRGBBlendFactor = .oneMinusSourceAlpha
        c.sourceAlphaBlendFactor = .one;c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        stitch=try gpu.makeRenderPipelineState(descriptor:d)
        mount=try gpu.makeComputePipelineState(function:lib.makeFunction(name:"mount")!)
    }
    private func targets(_ n:Int)->[MTLTexture] {
        if let existing=store[n]?.popLast() {return existing}
        func texture(_ format:MTLPixelFormat)->MTLTexture {
            let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:format,width:n,height:n,mipmapped:false)
            d.storageMode=format == .bgra8Unorm ? .shared:.private
            d.usage=[.renderTarget,.shaderRead,.shaderWrite]
            return device.makeTexture(descriptor:d)!
        }
        return [texture(.rgba16Float),texture(.bgra8Unorm),texture(.bgra8Unorm)]
    }
    @discardableResult
    func draw(_ page:LoomPage,_ ctx:CGContext?,_ mixed:Bool=false,output:MTLTexture?=nil)->Bool {
        autoreleasepool {
            let n=output?.width ?? ctx!.width,t=lock.withLock{targets(n)},area=MTLRegionMake2D(0,0,n,n)
            defer{lock.withLock{store[n,default:[]].append(t)}}
            if mixed,let ctx {
                ctx.flush()
                t[1].replace(region:area,mipmapLevel:0,withBytes:ctx.data!,bytesPerRow:ctx.bytesPerRow)
            }
            var u=page.uniforms
            u[0].x=Float(n);u[0].y=mixed ? 1:0
            let cmd=queue.makeCommandBuffer()!,pass=MTLRenderPassDescriptor()
            let a=pass.colorAttachments[0]!
            a.texture=t[0];a.loadAction = .clear;a.storeAction = .store
            a.clearColor=MTLClearColorMake(0,0,0,0)
            let pen=cmd.makeRenderCommandEncoder(descriptor:pass)!
            if !page.segments.isEmpty,let list=device.makeBuffer(bytes:page.segments,length:page.segments.count*MemoryLayout<LoomSegment>.stride) {
                var size=Float(n)
                pen.setRenderPipelineState(stitch)
                pen.setVertexBuffer(list,offset:0,index:0)
                pen.setVertexBytes(&size,length:4,index:1)
                pen.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:4,instanceCount:page.segments.count)
            }
            pen.endEncoding()
            let film=cmd.makeComputeCommandEncoder()!
            film.setComputePipelineState(mount)
            for (i,image) in [output ?? t[2],t[0],t[1]].enumerated() {film.setTexture(image,index:i)}
            u.withUnsafeBytes{film.setBytes($0.baseAddress!,length:$0.count,index:0)}
            film.dispatchThreads(MTLSize(width:n,height:n,depth:1),threadsPerThreadgroup:MTLSize(width:16,height:8,depth:1))
            film.endEncoding()
            cmd.commit();cmd.waitUntilCompleted()
            if let error=cmd.error {print("Loom",error);return false}
            if let ctx {t[2].getBytes(ctx.data!,bytesPerRow:ctx.bytesPerRow,from:area,mipmapLevel:0)}
            return true
        }
    }
}

extension Project {
    var usesLoom:Bool {tracks.indices.contains{tracks[$0].instrument==loomID && enabled($0) && tracks[$0].volume>0}}
    var allLoom:Bool {usesLoom && tracks.indices.allSatisfy{tracks[$0].instrument==loomID || !enabled($0) || tracks[$0].volume==0}}
    static func loomDemo()->Project {
        var p=Project()
        p.name="Loom";p.tempo=96;p.bars=8;p.version=2
        for r in 0..<3 {p.tracks[r].mute=true}
        var notes=[Pitch]()
        func hit(_ key:Int,_ bar:Int,_ beats:[Double],_ v:Double=1,_ d:Double=0.2) {
            for b in beats {notes.append(Pitch(pitch:key,start:Double(bar*4)+b,duration:d,velocity:v))}
        }
        // Two plain bars first: outer ends, full, inner ends, full.
        for bar in 0..<8 {
            hit(36,bar,bar==3 || bar==6 ? [0,2,2.5]:[0,2]);hit(38,bar,bar==7 ? [1]:[1,3])
            if bar>1 {hit(42,bar,[0.5,1.5,2.5,3.5],0.55)}
        }
        hit(46,2,[3.5],0.9);hit(46,5,[1.5],0.8)
        hit(39,3,[1],0.9);hit(39,6,[3],0.9)
        hit(50,3,[3],0.95,0.6)
        hit(49,4,[0],1,3.4)
        for bar in 4..<6 {hit(51,bar,[1,3],0.85)}
        hit(37,5,[2.5],1);hit(56,6,[1],1,0.8)
        hit(43,7,[2],1,0.4);hit(47,7,[2.75],1,0.3);hit(50,7,[3.25],1,0.4)
        p.tracks.append(Track(name:"Loom",color:6,instrument:loomID,volume:1,midi:Part(notes:notes.sorted{$0.start<$1.start},sound:-1)))
        p.makeStack([.lane(0),.lane(1),.lane(2)],name:"Drum kit")
        p.place(.lane(3),in:nil,at:0)
        return p
    }
}

func checkLoom() throws {
    setvbuf(stdout,nil,_IOLBF,0)
    guard Loom.engine != nil else{throw Problem("Loom shader not ready")}
    let demo=Project.loomDemo().forEditing()
    try demo.validate()
    let scene=Scene(demo)
    precondition(scene.visualOnly && scene.notes.isEmpty && scene.synthNotes([]).isEmpty)
    for (i,key) in rosetteKeys.enumerated() {precondition(demo.tracks[3].effect(key)==i)}
    func pixels(_ s:Scene,_ t:Double,_ midi:[UUID:[Pitch]]=[:],size:Int=360)->[UInt8] {
        Array(s.render(t,size:size,midi:midi).dataProvider!.data! as Data)
    }
    func change(_ a:[UInt8],_ b:[UInt8])->Double {Double(zip(a,b).reduce(0){$0+abs(Int($1.0)-Int($1.1))})/Double(a.count)}
    let once=pixels(scene,9.13);_=pixels(scene,2)
    precondition(once==pixels(scene,9.13))

    // Hold the turn and bow still. Every thread must then stay on its own line
    // inside its own ends, and be at rest at every hit.
    var still=demo
    still.tracks[3].loomTurn=0;still.tracks[3].gap=0
    still.tracks[3].midi?.notes=(0..<32).map{Pitch(pitch:$0%2==0 ? 36:38,start:Double($0),duration:0.2,velocity:1)}
    let count=6*3*17
    for inner in 0...2 {
        still.tracks[3].loomInner=inner
        let fixed=Scene(still),whole=fixed.loomPage(1,[:],[:])!.segments.suffix(count).map(\.ends)
        var worst=Float(0),past=Float(0),shortest=Float(9)
        func lengths(_ t:Double)->[Float] {
            fixed.loomPage(t,[:],[:])!.segments.suffix(count).map{length2($0.ends)}
        }
        for i in 0..<320 {
            let now=fixed.loomPage(Double(i)/40,[:],[:])!.segments.suffix(count).map(\.ends)
            for (a,b) in zip(whole,now) {
                let p=SIMD2(a.x,a.y),d=SIMD2(a.z,a.w)-p,l=(d*d).sum().squareRoot()
                for e in [SIMD2(b.x,b.y),SIMD2(b.z,b.w)] {
                    let v=e-p,u=(v*d).sum()/(l*l)
                    worst=max(worst,abs(v.x*d.y-v.y*d.x)/l);past=max(past,max(-u,u-1))
                }
            }
            shortest=min(shortest,lengths(Double(i)/40).max()!)
        }
        func speed(_ t:Double)->Float {zip(lengths(t),lengths(t+0.01)).reduce(0){max($0,abs($1.0-$1.1))}}
        print(loomInners[inner],"off its line",worst,"past its ends",past,"longest thread when drawn in",shortest,"speed at hit/midway",speed(2),speed(2.5))
        precondition(worst<1e-4 && past<1e-4 && shortest<1e-4 && speed(2)*20<speed(2.5))
    }

    // Every pad answers within one 60 Hz frame, in both full modes.
    let frame=demo.tempo/3600
    for mode in [0,2] {
        var quiet=demo;quiet.tracks[3].midi?.notes=[];quiet.tracks[3].loomPlay=mode
        let blank=Scene(quiet),lane=quiet.tracks[3].midi!.id,empty=pixels(blank,1)
        for (i,key) in rosetteKeys.enumerated() {
            func hit(_ age:Double,_ length:Double)->[UUID:[Pitch]] {[lane:[Pitch(id:strikeID(0),pitch:key,start:1-age,duration:length,velocity:1)]]}
            let d=change(empty,pixels(blank,1,hit(frame,frame))),later=change(empty,pixels(blank,1,hit(0.3,0.3)))
            let gone=change(empty,pixels(blank,1,hit(6.1,0.1)))
            print(String(format:"%-6@ %-11@ first frame %.2f   0.3 beats %.2f   forgotten %.3f",rosetteDrums[i] as NSString,(mode==0 ? loomNames:loomPoses)[i] as NSString,d,later,gone))
            precondition(d>0.05 && later>0.5 && gone<0.02)
            try png(blank.render(1,size:480,midi:hit(0.3,0.3)),"build/Loom\(mode==0 ? "Hit":"Pose")\(i).png")
        }
    }
    var two=demo;two.tracks[3].loomPlay=1
    precondition(two.tracks[3].effect(36)==0 && two.tracks[3].effect(40)==1 && two.tracks[3].effect(42)==12)
    two.tracks[3].shapeMap=[42:5];precondition(two.tracks[3].effect(42)==5)

    // The loop joins for even and odd numbers of hits.
    for extra in [false,true] {
        var loop=demo
        if extra {loop.tracks[3].midi?.notes.append(Pitch(pitch:38,start:27.5,duration:0.2,velocity:1))}
        // A hit thickens the threads at once. Leave that out of the comparison.
        let opening=loop.tracks[3].midi!.notes.firstIndex{$0.pitch==36 && $0.start==0}!
        loop.tracks[3].midi?.notes[opening].velocity=0
        let seam=Scene(loop),jump=change(pixels(seam,31.9999),pixels(seam,0))
        print("Loop seam",jump);precondition(jump<0.3)
    }
    var worst=0.0,at=0.0,before=pixels(scene,0,size:160)
    for i in 1...1280 {
        let now=pixels(scene,Double(i)/40,size:160),d=change(before,now)
        if d>worst {worst=d;at=Double(i)/40}
        before=now
    }
    print("Largest step in 1/40 beat",worst,"at beat",at)

    var kit=Project.beat();for r in 0..<3 {kit.tracks[r].instrument=loomID}
    let old=Scene(kit.forEditing())
    precondition(change(pixels(old,0),pixels(old,1))>1)
    let serial=try JSONEncoder().encode(demo)
    try serial.write(to:URL(fileURLWithPath:"build/Loom.cabin"))
    let loaded=try JSONDecoder().decode(Project.self,from:serial)
    precondition(loaded==demo)
    for (j,t) in [0.0,0.5,1,1.5,2.5,5.4,12.95,15.3,17,16.2,22.5,25.2,30.2,31.5].enumerated() {
        try png(scene.render(t,size:1080),"build/Loom\(j).png")
    }
    for mode in 1...2 {
        var q=demo;q.tracks[3].helixMode=mode
        try png(Scene(q).render(5.4,size:1080),"build/LoomStock\(mode).png")
    }
    var layered=demo
    layered.tracks[0].mute=false;layered.tracks[0].loadDrums(0,[0:Hit(v:1),4:Hit(v:1)],layered.length)
    try png(Scene(layered).render(0.4,size:720),"build/LoomLayered.png")
    let start=ProcessInfo.processInfo.systemUptime
    for i in 0..<180 {autoreleasepool{_ = scene.render(Double(i)/180*32,size:1080)}}
    print("Loom fps at 1080 including readback",180/(ProcessInfo.processInfo.systemUptime-start))
    if CommandLine.arguments.contains("--movie") {
        try Movie().write(scene,nil,to:URL(fileURLWithPath:"build/Loom.mp4")){_ in}
    }
    print("Loom fixed lines, limits, rest at hits, live pads, loop seam, drum lanes and saved project passed")
}
private func length2(_ e:SIMD4<Float>)->Float {let d=SIMD2(e.z-e.x,e.w-e.y);return (d*d).sum().squareRoot()}

func loomUI(_ e:Editor,_ capture:(String)throws->Void)throws {
    e.saved=e.p;e.replace(.loomDemo());e.until=0
    let demo=e.p
    precondition(e.selected==3 && e.scene.visualOnly && e.p.allLoom)
    e.window?.setContentSize(NSSize(width:1440,height:950))
    e.seek(5.4);try capture("LoomStudio")
    precondition(Set(e.effectPads.keys)==Set(rosetteKeys))
    // Kicks alternate even with other drums struck between them.
    e.loomKicks=0
    var ends=[UInt8]()
    for letter in ["Z","X","Z","B","B","Z"] {
        let pad=e.zones.first{$0.help.hasPrefix("Strike \(letter) ·")}!
        pad.action(pad.rect.origin,true)
        if letter=="Z" {ends.append(e.held.last!.event.id.uuid.15)}
        e.release("helixPad")
    }
    precondition(ends==[0,1,2])
    e.seek(5.4)
    for (option,value) in [(0,2),(1,1),(2,3)] {e.setLoom(option,value)}
    precondition(e.p.tracks[3].effectNames==loomPoses && e.p.tracks[3].loomTurnSteps==3 && e.p.tracks[3].loomInnerMode==1)
    try e.p.validate()
    e.window?.setContentSize(NSSize(width:1024,height:704))
    try capture("LoomSmall")
    e.window?.setContentSize(NSSize(width:1440,height:950))
    for _ in 0..<3 {e.restore()}
    precondition(e.p==demo)

    // Live playback must match export.
    let plane=CAMetalLayer(),scene=e.scene,direct=DispatchSemaphore(value:0)
    plane.device=Loom.engine!.device;plane.pixelFormat = .bgra8Unorm
    plane.framebufferOnly=false;plane.drawableSize=CGSize(width:480,height:480)
    var shown=[UInt8](repeating:0,count:480*480*4)
    DispatchQueue.global().async {
        if let d=scene.renderDirect(plane,5.4,480,[10,10,10],[:],[:]) {
            let gpu=Loom.engine!,b=gpu.device.makeBuffer(length:shown.count,options:.storageModeShared)!
            let cmd=gpu.queue.makeCommandBuffer()!,copy=cmd.makeBlitCommandEncoder()!
            copy.copy(from:d.texture,sourceSlice:0,sourceLevel:0,sourceOrigin:MTLOrigin(),sourceSize:MTLSize(width:480,height:480,depth:1),
                      to:b,destinationOffset:0,destinationBytesPerRow:480*4,destinationBytesPerImage:shown.count)
            copy.endEncoding();cmd.commit();cmd.waitUntilCompleted()
            memcpy(&shown,b.contents(),shown.count)
        }
        direct.signal()
    }
    direct.wait()
    let still=scene.render(5.4,size:480).dataProvider!.data! as Data
    precondition(shown.contains{$0 != 0} && zip(shown,still).allSatisfy{abs(Int($0)-Int($1))<=1})
    e.saved=e.p;e.replace(Project(name:"Untitled"));e.addHelix(loomID)
    precondition(e.low==35)
    e.arm();e.press(3,36,1,"a");e.release("a");e.press(3,38,0.8,"b");e.release("b");e.stop()
    precondition(e.p.tracks[3].midi!.notes.map(\.pitch)==[36,38] && e.scene.synthNotes([]).isEmpty)
    e.saved=e.p;e.replace(demo)
    print("Loom UI, alternating pads, options, recording, undo and live display passed")
}

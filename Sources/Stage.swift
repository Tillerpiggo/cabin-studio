import Metal

// One arch of Rush on its way out.
struct Arc {var when,shape,look,more:SIMD4<Float>}
// One drawing of a line instrument.
struct Voice {var place,shape,more,look:SIMD4<Float>}

// The first six instruments and the master effects.
final class Stage {
    static let engine:Stage? = {
        do{return try Stage()}catch{print("Stage shader error",error);return nil}
    }()
    private let tube,pen,settle:MTLRenderPipelineState,nearest:MTLDepthStencilState
    private let fold,sky,quarter,film:Gpu.Kernel
    // Triangles of the longest arch, and of the longest row of strokes.
    private let arch:MTLBuffer,quads:MTLBuffer
    static let steps=256
    // Strokes in a path and paths in a voice, by instrument. 6 is Orrery's planets.
    private static let plan=[1:(220,18),2:(160,5),6:(10,1),3:(360,7),4:(840,1),5:(12,5)]
    init() throws {
        guard let shared=Gpu.shared else{throw Problem("Missing Metal support")}
        let gpu=shared.device,lib=try shared.library("Stage")
        let a=MTLRenderPipelineDescriptor()
        a.vertexFunction=lib.makeFunction(name:"tube");a.fragmentFunction=lib.makeFunction(name:"paint")
        a.colorAttachments[0].pixelFormat = .rgba16Float;a.depthAttachmentPixelFormat = .depth32Float
        tube=try gpu.makeRenderPipelineState(descriptor:a)
        let d=MTLDepthStencilDescriptor()
        d.depthCompareFunction = .greater;d.isDepthWriteEnabled=true
        nearest=gpu.makeDepthStencilState(descriptor:d)!
        // Lines gather in memory that only exists while the tile is drawn.
        func lines(_ vertex:String,_ fragment:String,_ written:Set<Int>)throws->MTLRenderPipelineState {
            let p=MTLRenderPipelineDescriptor()
            p.vertexFunction=lib.makeFunction(name:vertex);p.fragmentFunction=lib.makeFunction(name:fragment)
            for i in 0..<3 {
                p.colorAttachments[i].pixelFormat=i==0 ? .bgra8Unorm:.rgba16Float
                p.colorAttachments[i].writeMask=written.contains(i) ? .all:[]
            }
            return try gpu.makeRenderPipelineState(descriptor:p)
        }
        pen=try lines("pen","glow",[1,2]);settle=try lines("cover","settle",[0])
        func kernel(_ name:String)throws->Gpu.Kernel {try shared.kernel(lib.makeFunction(name:name)!)}
        fold=try kernel("fold");sky=try kernel("sky");quarter=try kernel("quarter");film=try kernel("film")
        var net=[UInt16]()
        for j in 1...Stage.steps {for k in 1..<9 {
            let a=UInt16(9*j-9+k-1),b=a+9
            net+=[a,a+1,b+1,a,b+1,b]
        }}
        let corners:[UInt16]=[0,1,2,2,1,3],row:[UInt16]=(0..<840).flatMap{(i:Int)->[UInt16] in corners.map{UInt16(4*i)+$0}}
        arch=gpu.makeBuffer(bytes:net,length:net.count*2)!;quads=gpu.makeBuffer(bytes:row,length:row.count*2)!
    }
    // `night` is the dark blue behind the tubes. Without it they stand on black.
    func rush(_ take:Take,_ arcs:[Arc],night:Bool,layer:Bool=false,_ out:MTLTexture) {
        let n=out.width,u=[SIMD4(Float(n),night ? 1:0,layer ? 1:0,0)],half=(n/2,n/2)
        if arcs.isEmpty {
            if night {take.compute(sky,[out],u,grid:half)}else{take.clear(out,layer ? 0:1)}
            return
        }
        let skin=take.light(n,.ink),depth=take.light(n,.ink,.depth32Float),(list,at)=take.store(arcs)
        take.render([skin],depth:depth) {pass in
            pass.setRenderPipelineState(tube);pass.setDepthStencilState(nearest)
            pass.setVertexBuffer(list,offset:at,index:0)
            for (i,a) in arcs.enumerated() {
                pass.drawIndexedPrimitives(type:.triangle,indexCount:48*Int(a.more.y),indexType:.uint16,indexBuffer:arch,indexBufferOffset:0,
                                           instanceCount:1,baseVertex:0,baseInstance:i)
            }
        }
        take.compute(fold,[out,skin,depth],u,grid:half)
        take.done(skin,depth)
    }
    // Adds lines to a picture in place, or to black if `fresh`.
    func lines(_ take:Take,_ voices:[Int:[Voice]],fresh:Bool,_ out:MTLTexture) {
        let n=out.width,sum=take.light(n,.passing),last=take.light(n,.passing)
        take.render([out,sum,last],clear:fresh ? MTLClearColorMake(0,0,0,1):nil) {pass in
            pass.setRenderPipelineState(pen)
            var drawn=0
            for (instrument,list) in voices.sorted(by:{$0.key<$1.key}) where !list.isEmpty {
                let (buffer,at)=take.store(list)
                pass.setVertexBuffer(buffer,offset:at,index:0)
                for kind in instrument==2 ? [2,6]:[instrument] {
                    let (strokes,paths)=Stage.plan[kind]!
                    var u=SIMD4(Float(n),Float(kind),Float(paths),Float(drawn%2000))
                    pass.setVertexBytes(&u,length:16,index:1)
                    pass.drawIndexedPrimitives(type:.triangle,indexCount:6*strokes,indexType:.uint16,indexBuffer:quads,indexBufferOffset:0,instanceCount:list.count*paths)
                    drawn+=list.count*paths
                }
            }
            pass.setRenderPipelineState(settle)
            pass.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
        }
        take.done(sum,last)
    }
    func finish(_ take:Take,_ picture:MTLTexture,glow:Double,angle:Double,_ out:MTLTexture) {
        let n=out.width,zoom=max(1,abs(cos(angle))+abs(sin(angle)))
        let u=[SIMD4(Float(cos(angle)/zoom),Float(sin(angle)/zoom),Float(n),Float(glow))]
        guard glow>0 else{take.compute(film,[out,picture,take.gpu.blank],u);return}
        let a=take.light(n/4),b=take.light(n/4),width=n/95*2+1
        take.compute(quarter,[a,picture]);take.box(width,a,b)
        take.compute(film,[out,picture,b],u)
        take.done(a,b)
    }
}

private func sat(_ x:Float)->Float {min(1,max(0,x))}
// Where every arch is at a moment. Drum arms share one clock each, which rushes
// from hit to hit. A note of the piano roll has a clock of its own.
func arcs(_ events:[E],_ t:Float,_ styles:[Style],_ score:Bool)->[Arc] {
    func rushing(_ e:E,_ drive:Float,_ wide:Float,_ s:Style)->(clock:Float,gap:Float,pulse:Float) {
        let age=t-e.t,u=age/e.d,w=min(0.21,0.097*e.d)
        return (t+drive*s.drive*w*(exp((age-e.d)/w)-exp(-age/w)-(2*u-1)*(1-exp(-e.d/w))),
                wide*min(1,sqrt(e.d/1.7))*(1-pow(abs(2*u-1),max(2,2.35*e.d)))*s.gap,exp(-min(age,e.d-age)*12))
    }
    var arms=[(clock:Float,gap:Float,pulse:Float)](repeating:(t,0,0),count:3)
    for e in events where e.r<3 && t>=e.t && t<e.t+e.d {
        let r=Int(e.r)
        let now=rushing(e,(r==2 ? 1.65:3)*(score ? sat((514-t)/2):1),r==0 ? 132:r==1 ? 158:67,styles[r])
        arms[r]=(arms[r].clock+now.clock-t,now.gap,now.pulse)
    }
    var out=[Arc]()
    out.reserveCapacity(events.count)
    for e in events {
        let own=e.r>=3,r=own ? 0:Int(e.r),s=styles[Int(e.r)]
        let now = !own ? arms[r]:t>=e.t && t<e.t+e.d ? rushing(e,3,132,s):(t,0,0)
        let fade:Float=score && !own ? sat((632.7-t)/4)*(e.t>=514 ? 0.45:1):1
        let a=now.0-e.t
        if e.d<=0 || a-e.d>0.22 || a < -4 {continue}
        let first=max(0,(a-0.22)/e.d),last=min(1,(a+4)/e.d)
        let steps=min(Float(Stage.steps),((last-first)*(34+54*sat((a+5)/5)+32*e.d)).rounded(.up))
        if steps<=0 {continue}
        out.append(Arc(when:SIMD4(a,e.d,first,last),shape:SIMD4(min(0.875,e.peak/432),e.w,now.1,now.2),
                       look:SIMD4(s.red,s.green,s.blue,fade),more:SIMD4(Float(r),steps,0,0)))
    }
    return out
}
extension Track {
    // A line instrument on arm `r`, `u` of the way through its note. `tall` is
    // its height with the automation.
    func voice(_ r:Int,_ t:Double,_ tall:Double,_ u:Double,_ weight:Double,turn:Double=0,size:Double=1,strength:Double=1)->Voice {
        let k=Double(r%3),c=tones[color],phase=u+0.13*drive*sin(tau*u)
        let lift=sin(.pi*phase),pulse=exp(-min(u,1-u)*17),drift=t*0.077*drive+0.12*phase
        return Voice(place:SIMD4(Float(cos(turn)),Float(sin(turn)),Float(size),Float(strength)),
                     shape:SIMD4(Float(k),Float(t*tau/32*drive),Float(phase),Float(lift*tall*gap)),
                     more:SIMD4(Float(lift),Float(pulse),Float(163+114*k),Float(width*weight*(1+0.42*pulse))),
                     look:SIMD4(Float(c>>16)/255,Float((c>>8)&255)/255,Float(c&255)/255,Float(drift-floor(drift))))
    }
}

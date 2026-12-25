import Foundation
import CoreGraphics
import Metal
import MetalPerformanceShaders

// What Passage.metal draws from. The layout matches its Tunnel struct.
struct Tunnel {
    var camera=SIMD4<Float>(0,0,0,0),body=SIMD4<Float>(0,1,1,64)
    var shape=SIMD4<Float>(1,0,0,0),walls=SIMD4<Float>(1,0,0,0)
    var film=SIMD4<Float>(0,0,1,0)
    var rig=TunnelRig()
    var pulses=[SIMD4<Float>]()
    var bytes:[SIMD4<Float>] {
        [camera,body,shape,walls,film]+rig.values+pulses.prefix(8)+Array(repeating:.zero,count:max(0,8-pulses.count))
    }
}

// One lighting setup. Every number in it blends, so two setups can cross-fade.
struct TunnelRig {
    var values=[SIMD4<Float>](repeating:.zero,count:10)
    init() {}
    init(hoops:(SIMD3<Float>,SIMD3<Float>),haze:Float,tube:Float,sides:(SIMD3<Float>,SIMD3<Float>),gloss:Float,metal:Float,
         sky:SIMD3<Float>,ground:SIMD3<Float>,contrast:Float,fog:SIMD3<Float>,density:Float,
         end:SIMD3<Float>,strength:Float,size:Float,skins:(SIMD3<Float>,SIMD3<Float>),drift:Float) {
        values=[SIMD4(hoops.0,haze),SIMD4(hoops.1,tube),SIMD4(sides.0,gloss),SIMD4(sides.1,metal),SIMD4(sky,size),SIMD4(ground,contrast),
                SIMD4(fog,density),SIMD4(end,strength),SIMD4(skins.0,drift),SIMD4(skins.1,0)]
    }
    static func + (a:TunnelRig,b:TunnelRig)->TunnelRig {var c=a;for i in 0..<10 {c.values[i]+=b.values[i]};return c}
    static func * (a:TunnelRig,k:Float)->TunnelRig {var c=a;for i in 0..<10 {c.values[i]*=k};return c}
    // Turns every color round the wheel together, so the lights keep their
    // relation to each other. No saturation leaves black and white.
    func dyed(_ turn:Float,_ saturation:Float)->TunnelRig {
        let c=cos(turn),s=sin(turn),k=(1-c)/3,q=s/3.0.squareRoot().f
        var out=self
        for i in 0..<10 {
            let v=values[i],l=max(0,0.30*v.x+0.55*v.y+0.15*v.z)
            var r=SIMD3(v.x*(c+k)+v.y*(k-q)+v.z*(k+q),v.x*(k+q)+v.y*(c+k)+v.z*(k-q),v.x*(k-q)+v.y*(k+q)+v.z*(c+k))
            r=SIMD3(max(0,r.x),max(0,r.y),max(0,r.z))
            // Keep each light as bright to the eye as it was.
            let m=0.30*r.x+0.55*r.y+0.15*r.z
            if m>1e-5 {r*=0.5+0.5*min(2,l/m)}
            r=SIMD3(repeating:l)*(1-saturation)+r*saturation
            out.values[i]=SIMD4(r,v.w)
        }
        return out
    }
    // Neon, Dawn, Duotone, Ember.
    static let all:[TunnelRig]=[
        TunnelRig(hoops:(SIMD3(2.1,0.05,0.85),SIMD3(0.03,0.75,2.0)),haze:0.030,tube:0.015,
                  sides:(SIMD3(0.05,0.02,0.20),SIMD3(0.01,0.05,0.16)),gloss:0.75,metal:0.45,
                  sky:SIMD3(0.008,0.006,0.035),ground:SIMD3(0.004,0.009,0.025),contrast:1.4,
                  fog:SIMD3(0.006,0.002,0.020),density:0.085,end:SIMD3(0.40,0.06,0.70),strength:0.45,size:0.5,
                  skins:(SIMD3(0.17,0.15,0.26),SIMD3(0.07,0.09,0.18)),drift:0),
        TunnelRig(hoops:(SIMD3(0.62,0.30,0.12),SIMD3(0.52,0.17,0.16)),haze:0.006,tube:0.007,
                  sides:(SIMD3(0.62,0.28,0.14),SIMD3(0.05,0.12,0.42)),gloss:0.10,metal:0,
                  sky:SIMD3(0.10,0.11,0.27),ground:SIMD3(0.20,0.07,0.08),contrast:1.8,
                  fog:SIMD3(0.46,0.19,0.15),density:0.100,end:SIMD3(1.0,0.58,0.26),strength:0.55,size:1.4,
                  skins:(SIMD3(0.92,0.58,0.46),SIMD3(0.42,0.44,0.80)),drift:0.1),
        TunnelRig(hoops:(SIMD3(0.10,0.13,0.12),SIMD3(0.06,0.11,0.13)),haze:0.002,tube:0,
                  sides:(SIMD3(1.75,0.10,0.10),SIMD3(0.02,0.66,0.50)),gloss:0.42,metal:0.25,
                  sky:SIMD3(0.035,0.012,0.018),ground:SIMD3(0.005,0.022,0.024),contrast:1.7,
                  fog:SIMD3(0.006,0.020,0.024),density:0.080,end:SIMD3(0.85,0.95,0.80),strength:0.24,size:0.4,
                  skins:(SIMD3(0.74,0.70,0.68),SIMD3(0.30,0.32,0.37)),drift:0),
        TunnelRig(hoops:(SIMD3(0.70,0.17,0.015),SIMD3(0.30,0.05,0.005)),haze:0.010,tube:0.005,
                  sides:(SIMD3(0.10,0.03,0.01),SIMD3(0.01,0.03,0.06)),gloss:0.62,metal:0.85,
                  sky:SIMD3(0.012,0.007,0.006),ground:SIMD3(0.014,0.005,0.002),contrast:1.6,
                  fog:SIMD3(0.020,0.005,0.001),density:0.070,end:SIMD3(1.0,0.46,0.12),strength:1.7,size:0.9,
                  skins:(SIMD3(0.50,0.33,0.18),SIMD3(0.16,0.12,0.10)),drift:0)]
    static func blend(_ w:SIMD4<Float>)->TunnelRig {
        (0..<4).reduce(TunnelRig()){$0+all[$1]*w[$1]}
    }
}
private extension Double {var f:Float {Float(self)}}

final class TunnelEngine {
    static let shared:TunnelEngine? = {
        do{return try TunnelEngine()}catch{print("Passage shader error",error);return nil}
    }()
    let device:MTLDevice,queue:MTLCommandQueue
    private let trace:MTLComputePipelineState,edges:MTLComputePipelineState,develop:MTLComputePipelineState
    private let shrink:MPSImageBilinearScale,near:MPSImageGaussianBlur,wide:MPSImageGaussianBlur
    private let lock=NSLock()
    private var store=[Int:[[MTLTexture]]]()
    init(_ source:URL?=Bundle.main.url(forResource:"Passage",withExtension:"metal")) throws {
        guard let gpu=MTLCreateSystemDefaultDevice(),let q=gpu.makeCommandQueue(),let source else{throw Problem("Missing Passage Metal support")}
        device=gpu;queue=q
        let lib=try gpu.makeLibrary(source:String(contentsOf:source,encoding:.utf8),options:nil)
        trace=try gpu.makeComputePipelineState(function:lib.makeFunction(name:"tunnel")!)
        edges=try gpu.makeComputePipelineState(function:lib.makeFunction(name:"edges")!)
        develop=try gpu.makeComputePipelineState(function:lib.makeFunction(name:"develop")!)
        shrink=MPSImageBilinearScale(device:gpu)
        near=MPSImageGaussianBlur(device:gpu,sigma:2.2)
        wide=MPSImageGaussianBlur(device:gpu,sigma:6)
        near.edgeMode = .clamp;wide.edgeMode = .clamp
    }
    private func targets(_ n:Int)->[MTLTexture] {
        if let existing=store[n]?.popLast() {return existing}
        func texture(_ size:Int,_ byte:Bool=false)->MTLTexture {
            let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:byte ? .bgra8Unorm:.rgba16Float,width:size,height:size,mipmapped:false)
            d.storageMode=byte ? .shared:.private
            d.usage=[.shaderRead,.shaderWrite]
            return device.makeTexture(descriptor:d)!
        }
        let a=max(8,n/4),b=max(4,n/16)
        return [texture(n),texture(n),texture(a),texture(a),texture(b),texture(b),texture(n,true),texture(n,true)]
    }
    // The picture is traced, edges get extra rays, then bloom and film.
    @discardableResult
    func draw(_ view:Tunnel,_ ctx:CGContext?,_ mixed:Bool=false,output:MTLTexture?=nil)->Bool {
        autoreleasepool {
            let n=output?.width ?? ctx!.width,t=lock.withLock{targets(n)},area=MTLRegionMake2D(0,0,n,n)
            defer{lock.withLock{store[n,default:[]].append(t)}}
            if mixed,let ctx {
                ctx.flush()
                t[6].replace(region:area,mipmapLevel:0,withBytes:ctx.data!,bytesPerRow:ctx.bytesPerRow)
            }
            var view=view
            view.film.x=Float(n);view.film.y=mixed ? 1:0
            let bytes=view.bytes
            guard let cmd=queue.makeCommandBuffer() else{return false}
            func run(_ pipeline:MTLComputePipelineState,_ list:[MTLTexture]) {
                let pass=cmd.makeComputeCommandEncoder()!
                pass.setComputePipelineState(pipeline)
                for (i,image) in list.enumerated() {pass.setTexture(image,index:i)}
                bytes.withUnsafeBytes{pass.setBytes($0.baseAddress!,length:$0.count,index:0)}
                pass.dispatchThreads(MTLSize(width:n,height:n,depth:1),threadsPerThreadgroup:MTLSize(width:8,height:8,depth:1))
                pass.endEncoding()
            }
            run(trace,[t[0]])
            run(edges,[t[0],t[1]])
            lock.lock()
            shrink.encode(commandBuffer:cmd,sourceTexture:t[1],destinationTexture:t[2])
            near.encode(commandBuffer:cmd,sourceTexture:t[2],destinationTexture:t[3])
            shrink.encode(commandBuffer:cmd,sourceTexture:t[3],destinationTexture:t[4])
            wide.encode(commandBuffer:cmd,sourceTexture:t[4],destinationTexture:t[5])
            lock.unlock()
            run(develop,[output ?? t[7],t[1],t[3],t[5],t[6]])
            cmd.commit();cmd.waitUntilCompleted()
            if let error=cmd.error {print("Passage",error);return false}
            if let ctx {t[7].getBytes(ctx.data!,bytesPerRow:ctx.bytesPerRow,from:area,mipmapLevel:0)}
            return true
        }
    }
}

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
    private let trace:MTLComputePipelineState,edges:MTLComputePipelineState,develop:MTLComputePipelineState
    init(_ source:URL?=nil) throws {
        guard let shared=Gpu.shared else{throw Problem("Missing Metal support")}
        let gpu=shared.device
        let lib=try source.map{try gpu.makeLibrary(source:String(contentsOf:$0,encoding:.utf8),options:nil)} ?? shared.library("Passage")
        trace=try gpu.makeComputePipelineState(function:lib.makeFunction(name:"tunnel")!)
        edges=try gpu.makeComputePipelineState(function:lib.makeFunction(name:"edges")!)
        develop=try gpu.makeComputePipelineState(function:lib.makeFunction(name:"develop")!)
    }
    // The picture is traced, edges get extra rays, then bloom and film.
    func encode(_ take:Take,_ view:Tunnel,_ base:MTLTexture?,_ out:MTLTexture) {
        let n=out.width,first=take.light(n),shine=take.light(n),clean=take.light(n)
        let a=take.light(max(8,n/4)),near=take.light(max(8,n/4)),b=take.light(max(4,n/16)),wide=take.light(max(4,n/16))
        var view=view
        view.film.x=Float(n);view.film.y=base==nil ? 0:1
        let rows=view.bytes
        take.enter("passage trace \(n)"){take.compute(trace,[first,shine],rows)}
        take.enter("passage edges \(n)"){take.compute(edges,[first,clean,shine],rows,grid:Take.tiles(first))}
        take.shrink(clean,a);take.blur(2.2,a,near,edge:.clamp);take.shrink(near,b);take.blur(6,b,wide,edge:.clamp)
        take.compute(develop,[out,clean,near,wide,base ?? take.blank],rows)
        take.done(first,shine,clean,a,near,b,wide)
    }
}

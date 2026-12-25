import AppKit
import Metal
import MetalPerformanceShaders

struct Burst {
    var origin,shape,light,optics:SIMD4<Float>
    var priority:Float {light.w*shape.x*exp(-origin.z*1.25)}
}

final class Nova {
    static let engine:Nova? = {
        do{return try Nova()}
        catch {print("Metal renderer unavailable:",error);return nil}
    }()
    let gpu:MTLDevice
    let stars:MTLRenderPipelineState,gas:MTLComputePipelineState,finish:MTLComputePipelineState
    let noise:MTLTexture
    init()throws{
        guard let shared=Gpu.shared else{throw Problem("No Metal device")}
        let device=shared.device,lib=try shared.library("Nova")
        gpu=device
        let render=MTLRenderPipelineDescriptor()
        render.vertexFunction=lib.makeFunction(name:"stars")
        render.fragmentFunction=lib.makeFunction(name:"spark")
        let attachment=render.colorAttachments[0]!
        attachment.pixelFormat = .rgba16Float
        attachment.isBlendingEnabled=true
        attachment.sourceRGBBlendFactor = .one;attachment.destinationRGBBlendFactor = .one
        stars=try device.makeRenderPipelineState(descriptor:render)
        gas=try device.makeComputePipelineState(function:lib.makeFunction(name:"gas")!)
        finish=try device.makeComputePipelineState(function:lib.makeFunction(name:"finish")!)
        let d=MTLTextureDescriptor()
        d.textureType = .type3D;d.width=64;d.height=64;d.depth=64
        d.pixelFormat = .r8Unorm;d.storageMode = .shared
        noise=device.makeTexture(descriptor:d)!
        var rng:UInt32=92183577
        let bytes:[UInt8]=(0..<64*64*64).map{_ in
            rng=rng &* 1664525 &+ 1013904223
            return UInt8(rng>>24)
        }
        bytes.withUnsafeBytes{noise.replace(region:MTLRegionMake3D(0,0,0,64,64,64),mipmapLevel:0,slice:0,withBytes:$0.baseAddress!,bytesPerRow:64,bytesPerImage:4096)}
    }
    // The cloud in linear light: grains at full size and gas at half. Eventide
    // reads both before it reuses the grains for water.
    func cloud(_ take:Take,_ input:[Burst],_ n:Int)->(grains:MTLTexture,dust:MTLTexture) {
        let bursts=Array(input.sorted{$0.priority>$1.priority}.prefix(18)),grains=take.light(n),dust=take.light(n/2)
        take.render([grains]) {encoder in
            encoder.setRenderPipelineState(stars)
            for var b in bursts {
                // Fade the outer part of the point buffer with the burst instead
                // of switching its particle count when another note hits.
                let budget=clamp(b.priority*2,0.06,1)
                let count=Int(86000*budget)
                b.optics.y=Float(n)
                b.optics.z=min(2.2,1/sqrt(budget));b.optics.w=Float(count)
                encoder.setVertexBytes(&b,length:MemoryLayout<Burst>.stride,index:0)
                encoder.drawPrimitives(type:.point,vertexStart:0,vertexCount:count)
            }
        }
        take.compute(gas,[dust,noise]) {haze in
            bursts.withUnsafeBytes{haze.setBytes($0.baseAddress!,length:$0.count,index:0)}
            var count=UInt32(bursts.count)
            haze.setBytes(&count,length:4,index:1)
        }
        return (grains,dust)
    }
    // Two sizes of bloom.
    func bloom(_ take:Take,_ light:MTLTexture)->(tight:MTLTexture,broad:MTLTexture) {
        let n=light.width,a=take.light(n/2),tight=take.light(n/2),b=take.light(n/4),broad=take.light(n/4)
        take.shrink(light,a);take.blur(2.6,a,tight);take.shrink(tight,b);take.blur(10.5,b,broad)
        take.done(a,b)
        return (tight,broad)
    }
    func encode(_ take:Take,_ bursts:[Burst],_ base:MTLTexture,_ out:MTLTexture) {
        let (grains,dust)=cloud(take,bursts,out.width),(tight,broad)=bloom(take,grains)
        take.compute(finish,[grains,dust,tight,broad,base,out],over:out)
        take.done(grains,dust,tight,broad)
    }
}

extension Scene {
    func novaBursts(_ t:Double,_ live:[Double],_ midi:[UUID:[Pitch]],_ pads:[Int:[Pitch]],sky:Bool=false)->[Burst] {
        var out=[Burst]()
        for player in cast.playing(6) {
            let r=player.row,tr=player.at(t),c=tones[tr.color],tall=tr.height*player.value(t)
            let color=SIMD3<Float>(Float(c>>16),Float((c>>8)&255),Float(c&255))/255
            func emit(_ beat:Double,_ pitch:Int,_ v:Double,_ duration:Double,_ realtime:Bool=false){
                let age=(t-beat)/(0.42+0.64*tr.gap+min(0.28,0.07*duration))
                if age<0 || age>=3.5 {return}
                let stamp=beat<0 ? beat+project.length:beat
                let seed=(Int(abs(realtime ? 0:stamp)*997)+r*373+pitch*19+7)%65437
                let a=Double(seed)*2.39996
                let radius=r==0 ? 0:r==1 ? 0.32:r==2 ? 0.59:min(0.7,abs(Double(pitch)-60)/28)
                let spread=r==0 ? 1.0:r==1 ? 0.72:r==2 ? 0.35:0.64
                let base=r==0 ? 1:r==1 ? 0.68:r==2 ? 0.34:tr.volume
                let power=base*v*v
                let size=spread*(0.45+v*0.56)*tall
                guard size>0.005,power>0,tr.width>0 else{return}
                var origin=SIMD4<Float>(Float(radius*cos(a)),Float(radius*sin(a)),Float(age),Float(seed))
                var shape=SIMD4<Float>(Float(size),Float(tr.width),Float(tr.drive),Float(tr.gap))
                if sky {
                    origin.x = r<3 ? Float(0.63*cos(a)):Float(clamp(Double(pitch-60)/24,-0.82,0.82))
                    origin.y = Float(0.618+0.136*sin(a))
                    shape.x *= 0.5
                }
                out.append(Burst(origin:origin,shape:shape,light:SIMD4<Float>(color,Float(power)),optics:SIMD4<Float>(Float(tr.burstMode ?? 0),0,0,0)))
            }
            func hit(_ beat:Double,_ key:Int,_ v:Double,_ d:Double){
                let age=t-beat
                if age>=0 && age<6 {emit(beat,key,v,d)}
                if project.looping && age+project.length<6 {emit(beat-project.length,key,v,d)}
            }
            if let m=tr.midi {
                let pressed=midi[m.id] ?? []
                for note in player.notes.near(t,back:6,lap:lap) where !pressed.contains(where:{$0.id==note.id}) {hit(note.start,r<3 ? 60+note.pitch-drumRoots[r]:note.pitch,note.velocity,r<3 ? 4*note.duration:note.duration)}
                for e in pads[r] ?? [] {emit(e.start,e.pitch,e.velocity,1,true)}
                for e in pressed {emit(e.start,e.pitch,e.velocity,0.65,true)}
            }else {
                for n in player.notes.near(t,back:6,lap:lap) where n.start<project.length {hit(n.start,60,n.velocity,1)}
                if let recent=pads[r] {
                    for e in recent {emit(e.start,e.pitch,e.velocity,1,true)}
                } else if live[r]<6 {emit(t-live[r],60,1,1,true)}
            }
        }
        return out
    }
}

extension Project {
    static func supernova()->Project {
        var p=Project(name:"Supernova",tempo:112,bars:16)
        p.version=2;p.kit=0.85
        for i in 0..<3 {
            p.tracks[i].instrument=6
            p.tracks[i].burstMode=[0,1,2][i]
            p.tracks[i].color=[0,4,1][i]
            p.tracks[i].height=[1.04,0.92,0.8][i]
            p.tracks[i].width=[1.04,0.85,0.68][i]
            p.tracks[i].gap=[1.08,0.78,0.5][i]
            p.tracks[i].name=["Ignition","Vortex","Embers"][i]
        }
        for bar in 0..<16 {
            let base=bar*16
            let kicks=[[0,10],[0,6,11],[0,7,10],[0,3,10,14]][bar%4]
            for k in kicks {p.tracks[0].hits[base+k]=Hit(v:k==0 ? 1:0.73)}
            if bar != 7 {
                for k in [4,12] {p.tracks[1].hits[base+k]=Hit(v:0.86)}
            }
            if bar>=1 && bar != 7 {
                for k in stride(from:0,to:16,by:2){p.tracks[2].hits[base+k]=Hit(v:k%4==2 ? 0.8:0.45)}
            }
        }
        var part=Part(input:1)
        for i in [3,6,8,11,12,13,14,15] {
            for pitch in [48,65,76] {
                part.notes.append(Pitch(pitch:pitch,start:Double(i*4)+1.75+Double(pitch-48)/60,duration:0.6,velocity:0.93))
            }
        }
        p.tracks.append(Track(name:"Flares",color:2,instrument:6,volume:0.72,height:0.85,width:0.83,drive:1.2,gap:0.65,midi:part,burstMode:0))
        p.tracks[0].envelope=[0:1,32:0.82,84:1.15,112:0.7,129:1.2,159:0.8,208:1.1,252:0.87]
        p.makeStack([.lane(0),.lane(1),.lane(2)],name:"Supernova")
        return p
    }
}

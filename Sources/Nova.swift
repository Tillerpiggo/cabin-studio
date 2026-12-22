import AppKit
import Metal
import MetalPerformanceShaders

struct Burst {
    var origin,shape,light,optics:SIMD4<Float>
    var priority:Float {light.w*shape.x*exp(-origin.z*1.25)}
}

// Shared HDR pipelines. The offline writer and preview keep independent targets.
final class Nova {
    static let engine:Nova? = {
        do{return try Nova()}
        catch {print("Metal renderer unavailable:",error);return nil}
    }()
    let gpu:MTLDevice,queue:MTLCommandQueue
    let stars:MTLRenderPipelineState,gas:MTLComputePipelineState,finish:MTLComputePipelineState
    let noise:MTLTexture
    let scale:MPSImageBilinearScale
    let tight:MPSImageGaussianBlur, broad:MPSImageGaussianBlur
    let lock=NSLock()
    // Render targets are checked out per frame, so several frames can be in
    // flight while the lock only covers encoding.
    var pools=[Int:[[MTLTexture]]]()
    func recycle(_ size:Int,_ list:[MTLTexture]){lock.withLock{pools[size,default:[]].append(list)}}
    init()throws{
        guard let device=MTLCreateSystemDefaultDevice(),let queue=device.makeCommandQueue() else{
            throw Problem("No Metal device")
        }
        gpu=device;self.queue=queue
        guard let url=Bundle.main.url(forResource:"Nova",withExtension:"metal") else{throw Problem("Missing Nova.metal")}
        let lib=try device.makeLibrary(source:try String(contentsOf:url,encoding:.utf8),options:nil)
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
        scale=MPSImageBilinearScale(device:device)
        tight=MPSImageGaussianBlur(device:device,sigma:2.6)
        broad=MPSImageGaussianBlur(device:device,sigma:10.5)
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
    func textures(_ size:Int)->[MTLTexture] {
        if let list=pools[size]?.popLast() {return list}
        func surface(_ n:Int,_ ldr:Bool=false)->MTLTexture {
            let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:ldr ? .bgra8Unorm:.rgba16Float,width:n,height:n,mipmapped:false)
            d.storageMode=ldr ? .shared:.private
            d.usage=[.renderTarget,.shaderRead,.shaderWrite]
            return gpu.makeTexture(descriptor:d)!
        }
        let list=[surface(size),surface(size/2),surface(size/2),surface(size/2),surface(size/4),surface(size/4),surface(size,true),surface(size,true)]
        return list
    }
    private func dispatch(_ encoder:MTLComputeCommandEncoder,_ size:Int) {
        encoder.dispatchThreads(MTLSize(width:size,height:size,depth:1),threadsPerThreadgroup:MTLSize(width:16,height:8,depth:1))
        encoder.endEncoding()
    }
    // Caller holds the texture-pool lock. Eventide reads both linear HDR
    // surfaces before reusing the grain target for water and tone mapping.
    func encodeCloud(_ input:[Burst],_ n:Int,_ surfaces:[MTLTexture],_ command:MTLCommandBuffer){
        let bursts=Array(input.sorted{$0.priority>$1.priority}.prefix(18))
        let pass=MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture=surfaces[0]
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        let encoder=command.makeRenderCommandEncoder(descriptor:pass)!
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
        encoder.endEncoding()
        let haze=command.makeComputeCommandEncoder()!
        haze.setComputePipelineState(gas)
        haze.setTexture(surfaces[1],index:0);haze.setTexture(noise,index:1)
        bursts.withUnsafeBytes{haze.setBytes($0.baseAddress!,length:$0.count,index:0)}
        var count=UInt32(bursts.count)
        haze.setBytes(&count,length:4,index:1)
        dispatch(haze,n/2)
    }
    @discardableResult
    func draw(_ input:[Burst],_ ctx:CGContext,output:MTLTexture?=nil)->Bool {
        guard !input.isEmpty else{return false}
        return autoreleasepool {
            let n=ctx.width,surfaces=lock.withLock{textures(n)},region=MTLRegionMake2D(0,0,n,n)
            ctx.flush()
            surfaces[6].replace(region:region,mipmapLevel:0,withBytes:ctx.data!,bytesPerRow:ctx.bytesPerRow)
            defer{recycle(n,surfaces)}
            lock.lock()
            let command=queue.makeCommandBuffer()!
            encodeCloud(input,n,surfaces,command)
            scale.encode(commandBuffer:command,sourceTexture:surfaces[0],destinationTexture:surfaces[2])
            tight.encode(commandBuffer:command,sourceTexture:surfaces[2],destinationTexture:surfaces[3])
            scale.encode(commandBuffer:command,sourceTexture:surfaces[3],destinationTexture:surfaces[4])
            broad.encode(commandBuffer:command,sourceTexture:surfaces[4],destinationTexture:surfaces[5])
            let composite=command.makeComputeCommandEncoder()!
            composite.setComputePipelineState(finish)
            for (i,j) in [0,1,3,5,6,7].enumerated(){composite.setTexture(j==7 ? (output ?? surfaces[j]):surfaces[j],index:i)}
            dispatch(composite,n)
            command.commit();lock.unlock();command.waitUntilCompleted()
            if let error=command.error {print(error);return false}
            if output==nil {surfaces[7].getBytes(ctx.data!,bytesPerRow:ctx.bytesPerRow,from:region,mipmapLevel:0)}
            return true
        }
    }
}

extension Scene {
    func novaBursts(_ t:Double,_ live:[Double],_ midi:[UUID:[Pitch]],_ pads:[Int:[Pitch]],sky:Bool=false)->[Burst] {
        var out=[Burst]()
        for (r,source) in project.tracks.enumerated() where source.instrument==6 && project.enabled(r) {
            let tr=source.animated(t),c=tones[tr.color]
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
                let size=spread*(0.45+v*0.56)*tr.height*tr.value(t)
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
                for note in m.notes where !pressed.contains(where:{$0.id==note.id}) {hit(note.start,r<3 ? 60+note.pitch-drumRoots[r]:note.pitch,note.velocity,r<3 ? 4*note.duration:note.duration)}
                for e in pads[r] ?? [] {emit(e.start,e.pitch,e.velocity,1,true)}
                for e in pressed {emit(e.start,e.pitch,e.velocity,0.65,true)}
            }else {
                for (k,h) in tr.hits where Double(k)/4<project.length {hit(Double(k)/4,60,h.v,1)}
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

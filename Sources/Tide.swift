import Metal
import MetalPerformanceShaders
import AppKit

// Sky and ridges are shaded once into a projected HDR environment. Both
// direct and reflected rays then read the same animated light field.
final class Tide {
    static let engine:Tide? = {
        do {return try Tide()} catch {print("Eventide unavailable",error);return nil}
    }()
    let metal:Nova
    let spray:MTLRenderPipelineState
    let stages:[MTLComputePipelineState]
    var skies=[Int:[MTLTexture]](),peaks=[Int:MTLTexture]()
    init() throws {
        guard let m=Nova.engine,let source=Bundle.main.url(forResource:"Tide",withExtension:"metal") else {throw Problem("Missing Metal support")}
        metal=m
        let lib=try m.gpu.makeLibrary(source:String(contentsOf:source,encoding:.utf8),options:nil)
        let pipeline=MTLRenderPipelineDescriptor()
        pipeline.vertexFunction=lib.makeFunction(name:"droplets")
        pipeline.fragmentFunction=lib.makeFunction(name:"glisten")
        let color=pipeline.colorAttachments[0]!
        color.pixelFormat = .rgba16Float
        color.isBlendingEnabled=true
        color.sourceRGBBlendFactor = .one
        color.destinationRGBBlendFactor = .one
        spray=try m.gpu.makeRenderPipelineState(descriptor:pipeline)
        stages=try ["firmament","lake","develop","relief","ridges"].map{ name in
            guard let f=lib.makeFunction(name:name) else {throw Problem("Missing shader "+name)}
            return try m.gpu.makeComputePipelineState(function:f)
        }
    }
    @discardableResult
    func draw(_ data:[SIMD4<Float>],_ ctx:CGContext?,_ foreground:Bool,_ nova:[Burst],output:MTLTexture?=nil)->Bool {
        let m=metal
        return autoreleasepool {
            let n=output?.width ?? ctx!.width,region=MTLRegionMake2D(0,0,n,n)
            m.lock.lock()
            let t=m.textures(n)
            if skies[n]?.isEmpty != false {
                let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba16Float,width:n*5/4,height:n*3/4,mipmapped:true)
                d.storageMode = .private;d.usage=[.shaderWrite,.shaderRead]
                skies[n]=[m.gpu.makeTexture(descriptor:d)!]
            }
            if foreground,let ctx {ctx.flush();t[6].replace(region:region,mipmapLevel:0,withBytes:ctx.data!,bytesPerRow:ctx.bytesPerRow)}
            let sky=skies[n]!.removeLast()
            defer{m.lock.withLock{skies[n]!.append(sky);m.pools[n,default:[]].append(t)}}
            let cmd=m.queue.makeCommandBuffer()!
            var uniforms=data
            uniforms[1].w=(foreground ? 1:0)+(nova.isEmpty ? 0:2)
            func compute(_ i:Int,_ textures:[MTLTexture]){
                let encoder=cmd.makeComputeCommandEncoder()!
                encoder.setComputePipelineState(stages[i])
                for (index,target) in textures.enumerated(){encoder.setTexture(target,index:index)}
                uniforms.withUnsafeBytes{encoder.setBytes($0.baseAddress!,length:$0.count,index:0)}
                encoder.dispatchThreads(MTLSize(width:textures[0].width,height:textures[0].height,depth:1),threadsPerThreadgroup:MTLSize(width:16,height:8,depth:1))
                encoder.endEncoding()
            }
            if peaks[n]==nil {
                let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba16Float,width:sky.width,height:sky.height,mipmapped:false)
                d.storageMode = .private;d.usage=[.shaderWrite,.shaderRead]
                peaks[n]=m.gpu.makeTexture(descriptor:d)
                compute(3,[sky,m.noise])
                compute(4,[peaks[n]!,sky])
            }
            if !nova.isEmpty {m.encodeCloud(nova,n,t,cmd)}
            compute(0,[sky,m.noise,peaks[n]!,t[0],t[1]])
            let mip=cmd.makeBlitCommandEncoder()!
            mip.generateMipmaps(for:sky);mip.endEncoding()
            compute(1,[t[0],sky,m.noise])
            let count=Int(data[0].w)
            let sprayCount=data[2].x+data[3].x+data[4].x>0.001 ? 16:0
            if count+sprayCount>0 {
                let pass=MTLRenderPassDescriptor()
                pass.colorAttachments[0].texture=t[0]
                pass.colorAttachments[0].loadAction = .load
                pass.colorAttachments[0].storeAction = .store
                let render=cmd.makeRenderCommandEncoder(descriptor:pass)!
                render.setRenderPipelineState(spray)
                uniforms.withUnsafeBytes{render.setVertexBytes($0.baseAddress!,length:$0.count,index:0)}
                var pixels=Float(n)
                render.setVertexBytes(&pixels,length:4,index:1)
                render.drawPrimitives(type:.point,vertexStart:0,vertexCount:1600,instanceCount:count+sprayCount)
                render.endEncoding()
            }
            m.scale.encode(commandBuffer:cmd,sourceTexture:t[0],destinationTexture:t[2])
            m.tight.encode(commandBuffer:cmd,sourceTexture:t[2],destinationTexture:t[3])
            m.scale.encode(commandBuffer:cmd,sourceTexture:t[3],destinationTexture:t[4])
            m.broad.encode(commandBuffer:cmd,sourceTexture:t[4],destinationTexture:t[5])
            compute(2,[output ?? t[7],t[0],t[3],t[5],t[6]])
            cmd.commit();m.lock.unlock();cmd.waitUntilCompleted()
            if let e=cmd.error {print(e);return false}
            if let ctx,output==nil {t[7].getBytes(ctx.data!,bytesPerRow:ctx.bytesPerRow,from:region,mipmapLevel:0)}
            return true
        }
    }
}

extension Scene {
    func water(_ t:Double,_ live:[Double],_ midi:[UUID:[Pitch]],_ pads:[Int:[Pitch]])->[SIMD4<Float>]? {
        var drops=[(SIMD4<Float>,SIMD4<Float>)]()
        var sky=SIMD3<Float>.zero,wind=0.0,weight=0.0,impact=0.0
        for (r,lane) in project.tracks.enumerated() where lane.instrument==7 && project.enabled(r) {
            let tr=lane.animated(t),c=tones[tr.color],mode=tr.burstMode ?? min(r,2)
            let gain=tr.height*tr.value(t)*(r>=3 ? tr.volume:1)
            guard gain>0 else{continue}
            let color=SIMD3<Float>(Float(c>>16),Float((c>>8)&255),Float(c&255))/255
            wind+=tr.drive*gain;weight+=gain
            func pulse(_ start:Double,_ pitch:Int,_ v:Double,_ duration:Double,_ live:Bool=false){
                let age=(t-start)/(0.48+tr.gap*0.48+min(duration*0.08,0.35))
                if age<0 || age>=4.5 {return}
                let strength=v*gain
                let light=(color*color)*SIMD3<Float>(repeating:Float(strength*tr.width))
                if mode==1 {
                    sky+=light*Float(exp(-2.7*age))
                    return
                }
                let big=mode==0
                if big {impact+=strength*exp(-age*4)}
                let stamp=live ? 0:(start<0 ? start+project.length:start)
                let a=round(stamp*4)*7.74+Double(r*19+pitch)*3.2
                let depth=big ? 2.25+0.15*cos(a):3.5+1.35*cos(a)
                let x=r>=3 ? clamp(Double(pitch-60)/24,-0.83,0.83):big ? 0:0.72*sin(a)
                let center=SIMD4<Float>(Float(x*depth/1.42),Float(depth),Float(age),Float(strength*(big ? 1:-0.5)))
                drops.append((center,SIMD4<Float>(light,Float(tr.width))))
            }
            func event(_ b:Double,_ key:Int,_ v:Double,_ d:Double){
                guard b<project.length else{return}
                if t>=b && t-b<8 {pulse(b,key,v,d)}
                if project.looping && t-b+project.length<8 {pulse(b-project.length,key,v,d)}
            }
            if let part=tr.midi {
                let held=midi[part.id] ?? []
                for e in part.notes where !held.contains(where:{$0.id==e.id}) {event(e.start,r<3 ? 60+e.pitch-drumRoots[r]:e.pitch,e.velocity,r<3 ? 2*e.duration:e.duration)}
                for e in pads[r] ?? [] {pulse(e.start,e.pitch,e.velocity,0.5,true)}
                for e in held {pulse(e.start,e.pitch,e.velocity,e.duration,true)}
            } else {
                for (k,h) in tr.hits {event(Double(k)/4,60,h.v,0.5)}
                if let recent=pads[r] {for e in recent {pulse(e.start,e.pitch,e.velocity,0.5,true)}}
                else if live[r]<8 {pulse(t-live[r],60,1,0.5,true)}
            }
        }
        let bass=bassAt(t,midi,pads)
        guard weight>0 || bass.on else{return nil}
        if weight==0 {weight=1;wind=0.45}
        drops.sort{a,b in a.0.z != b.0.z ? a.0.z<b.0.z:a.0.x<b.0.x}
        let seconds=t*60/project.tempo
        var data=[SIMD4<Float>(Float(seconds),Float(wind/weight),Float(min(1.5,impact)),Float(min(12,drops.count))),SIMD4<Float>(sky,0)]
        data+=bass.uniforms
        for d in drops.prefix(12) {data.append(d.0);data.append(d.1)}
        return data
    }
}

extension Project {
    static func eventide()->Project {
        var p=Project(name:"Eventide",tempo:96,bars:8)
        p.version=2;p.kit=0.55;p.music="@bed";p.backing=0.86
        for i in 0..<3 {
            p.tracks[i].instrument=7;p.tracks[i].burstMode=i
            p.tracks[i].color=[0,1,2][i]
            p.tracks[i].height=[1,1.15,0.69][i]
            p.tracks[i].drive=0.74
            p.tracks[i].name=["Undertow","Solar wind","Sea glass"][i]
        }
        for i in 0..<8 {
            for k in [[0,10],[0,7,12],[0,6,10],[0,14]][i%4] {p.tracks[0].hits[16*i+k]=Hit(v:k==0 ? 1:0.66)}
            if i != 7 {p.tracks[1].hits[16*i+8]=Hit(v:0.79)}
            for k in (i%2==0 ? [2,6,9,14]:[2,5,6,10,13,14]) {p.tracks[2].hits[16*i+k]=Hit(v:k%4==2 ? 0.68:0.34)}
        }
        var part=Part(input:1,sound:2)
        for (i,pitch) in [62,69,72,77,65,69,60,55,62,72,69,65,64,60,57,53].enumerated() {
            let b=Double(i*2)+(i%2==1 ? 0.75:0)
            part.notes.append(Pitch(pitch:pitch,start:b,duration:1.6,velocity:0.92))
        }
        p.tracks.append(Track(name:"Echoes",color:5,instrument:7,volume:0.96,height:1.22,width:1.2,drive:0.48,gap:1.25,midi:part,burstMode:2))
        p.tracks[0].envelope=[0:1,30:0.55,64:1.4,92:1.1,119:0.58,127:1]
        var lights=Part(input:2)
        for (beat,pitch) in [(5.5,45),(7.0,76),(13.5,42),(14.0,74),(21.0,75),(22.75,48),(26.5,42),(26.5,78),(28.0,50)] {
            lights.notes.append(Pitch(pitch:pitch,start:beat,duration:0.86,velocity:0.91))
        }
        p.tracks.append(Track(name:"Meteor shower",color:4,instrument:6,volume:0.94,height:1.16,width:0.92,drive:0.67,gap:1.22,midi:lights))
        p.makeStack([.lane(0),.lane(2),.lane(3)],name:"Ocean")
        return p
    }
}

func testTide()throws{
    guard let engine=Tide.engine else {throw Problem("Missing renderer")}
    let p=Project.eventide(),s=Scene(p)
    try p.validate()
    try JSONEncoder().encode(p).write(to:URL(fileURLWithPath:"build/Eventide.cabin"))
    for i in [0,21,37,62,212,515,626,765,1466,1848,2700] {try png(s.render(Double(i)/100,size:1080),"build/Tide\(i).png")}
    let doc=try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(p))
    precondition(doc==p)
    func pixels(_ scene:Scene,_ time:Double)->Data {
        scene.render(time,size:360).dataProvider!.data! as Data
    }
    let all=pixels(s,27)
    var muted=p
    muted.tracks[4].mute=true
    let water=pixels(Scene(muted),27)
    precondition(all.prefix(all.count/2) != water.prefix(water.count/2))
    precondition(all.suffix(all.count/2) != water.suffix(water.count/2))
    precondition(pixels(s,27)==all)
    for (r,beat) in [0.32,2.07,1.62,2.98].enumerated() {
        var q=p;q.tracks[r].mute=true
        precondition(pixels(s,beat) != pixels(Scene(q),beat))
    }
    print("Eventide project roundtrip, note response, deterministic seek and reflected sparks passed")
    let start=ProcessInfo.processInfo.systemUptime
    for i in 0..<90 {autoreleasepool{_ = s.render(Double(i)/40+25.5,size:720)}}
    print(engine.metal.gpu.name,90/(ProcessInfo.processInfo.systemUptime-start),"fps, 720")
    if CommandLine.arguments.contains("--film") {
        try Movie().write(s,try Clip(p.audioURL!),to:URL(fileURLWithPath:"build/Eventide.mp4")){_ in}
    }
}

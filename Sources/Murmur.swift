import AppKit
import Metal
import MetalPerformanceShaders

// Murmur is a swarm of a million particles played from a drum kit. It always
// holds a shape: a galaxy, a planet, a knot, a lotus or a strange attractor.
// Snares send it flying to the next one, kicks push a shock through it and a
// crash throws it across the stage. Nothing is simulated from frame to frame.
// Each particle's place is worked out from the notes and the beat alone, so
// scrubbing, looping, playback and export all agree.
let murmurID=14
let murmurNames=["Pulse","Reform","Flick","Split","Glitter","Silk","Vortex","Tumble","Halo","Scatter","Comet","Ember","Off"]
let murmurLights=["Dusk","Prism","Pearl"]
let murmurForms=["Galaxy","Planet","Knot","Orb","Lotus","Triad","Helix","Butterfly"]
let murmurPaths=["Journey","Cosmos","Threads","Hold"]
private let journeys=[[0,4,3,2,1,7,6,5],[0,1,3,0,5,1],[3,7,2,5],[0]]
private let slices=12

extension Track {
    var murmurPathMode:Int {clamp(murmurPath ?? 0,0,murmurPaths.count-1)}
}
private struct Strike {
    var start:Double,kind:Int,v:Double,length:Double,seed:Int,live=false
    var side:Double {seed%2==0 ? 1:-1}
}
private struct Flight {var start:Double,length:Double,form:Int,strength:Double}
private func ease(_ x:Double)->Double {let u=clamp(x,0,1);return u*u*(3-2*u)}
// The editor forgets a live hit six beats after it is let go. By then nothing
// of it may be left.
private func letGo(_ tail:Double)->Double {1-ease((tail-3)/2.2)}

// The layout of `Sky` in Murmur.metal, as rows of four floats.
struct MurmurSky {
    var rows=[SIMD4<Float>](repeating:.zero,count:26+5*slices)
    static let kick=8,glint=12,comet=16,move=20,pose=26
}

extension Scene {
    func murmurSky(_ t:Double,_ midi:[UUID:[Pitch]],_ pads:[Int:[Pitch]])->MurmurSky? {
        var first:Track?,base:Track?,gain=0.0
        var written=[Strike](),live=[Strike]()
        for (r,source) in project.tracks.enumerated() where source.instrument==murmurID && project.enabled(r) && source.volume>0 {
            let lane=source.animated(t)
            first=first ?? lane;base=base ?? source;gain=max(gain,lane.volume)
            let playing=lane.midi.flatMap{midi[$0.id]} ?? []
            var known=Set<UUID>()
            for n in lane.midi?.notes ?? (r<3 ? lane.drumNotes(r):[]) where n.start<project.length {
                let j=lane.effect(n.pitch)
                guard j<12 else{continue}
                var length=n.duration
                // A drum being recorded is on the timeline before its length is known.
                if let own=playing.first(where:{$0.id==n.id}) {known.insert(n.id);length=own.duration}
                written.append(Strike(start:n.start,kind:j,v:n.velocity,length:length,seed:Int((n.start*96).rounded())%9973+n.pitch))
            }
            for n in playing+(pads[r] ?? []) where !known.contains(n.id) {
                let j=lane.effect(n.pitch),b=n.id.uuid
                if j<12 {live.append(Strike(start:min(t,n.start),kind:j,v:n.velocity,length:n.duration,seed:Int(b.14)*256+Int(b.15),live:true))}
            }
        }
        guard let lane=first,let steady=base else{return nil}
        written.sort{$0.start<$1.start};live.sort{$0.start<$1.start}
        let length=project.length,looping=project.looping
        let speed=0.35+0.65*lane.drive

        // Which shape each written snare or crash leads to. Around a loop, the
        // song opens on the shape its last hit left behind.
        let path=journeys[lane.murmurPathMode]
        var turns=[Strike]()
        for h in written where h.kind==1 || h.kind==9 {
            if let last=turns.last,h.start-last.start<0.06 {if h.kind==9 {turns[turns.count-1]=h}}else{turns.append(h)}
        }
        var goal=turns.indices.map{path[($0+1)%path.count]}
        if looping,turns.count>1,path.count>2,goal.last==goal.first {goal[goal.count-1]=path[(turns.count+1)%path.count]}
        let opening=looping ? goal.last ?? path[0]:path[0]
        func flight(_ h:Strike,_ start:Double,_ form:Int)->Flight {
            let long=(h.kind==9 ? 3.1:1.7)/(0.55+0.45*speed)
            return Flight(start:start,length:long,form:form,strength:(0.35+0.65*h.v)*(h.kind==9 ? 1.5:1))
        }
        var flights=[Flight]()
        if looping {for (h,g) in zip(turns,goal) {flights.append(flight(h,h.start-length,g))}}
        for (h,g) in zip(turns,goal) where h.start<=t {flights.append(flight(h,h.start,g))}
        let home=flights.last?.form ?? opening
        // Snares on the pads count for themselves, then the notes take over again.
        let struck=live.filter{$0.kind==1 || $0.kind==9}
        for (i,h) in struck.enumerated() {
            flights.append(flight(h,h.start,path[h.seed%path.count]))
            let back=h.start+h.length+2.4
            if (i+1==struck.count || struck[i+1].start>back) && back<=t {
                flights.append(Flight(start:back,length:2.2,form:home,strength:0.5))
            }
        }
        flights.sort{$0.start<$1.start}
        let wake=0.5*min(1.4,0.4+0.6*lane.gap)
        var from=opening
        if let settled=flights.lastIndex(where:{t-$0.start>=$0.length+wake}) {
            from=flights[settled].form;flights.removeFirst(settled+1)
        }
        while flights.count>6 {from=flights.removeFirst().form}

        // Every hit that can still be seen, with its age.
        var heard=[(h:Strike,age:Double)]()
        for h in written {
            for lap in looping ? [0.0,length]:[0] {
                let age=t-h.start+lap
                if age>=0 && age<7+h.length {heard.append((h,age))}
            }
        }
        for h in live {heard.append((h,max(0,t-h.start)))}
        heard.sort{$0.age<$1.age}

        // Whole turns per loop, so the song joins up. Short loops sway instead.
        let clock=helixClock ?? t
        func wheel(_ rate:Double)->Double {
            let turns=rate*(0.35+0.65*steady.drive)*length/tau
            guard looping else{return tau*turns*clock/length}
            if turns<0.5 {return 0.7*sin(tau*clock/length)}
            return tau*turns.rounded()*clock/length
        }
        let size=min(1.8,lane.height*lane.value(t))
        guard size>0.001 else{return nil}
        var sky=MurmurSky()
        let frame=project.tempo/3600
        for k in 0..<slices {
            let back=wake*pow(Double(k)/Double(slices-1),2)
            var vortex=0.0,split=0.0,flick=0.0,silk=0.0,halo=0.0,scatter=0.0,ember=0.0,flash=0.0,thump=0.0,tumble=0.0
            for (h,now) in heard {
                let a=now-back
                if a<=0 {continue}
                let tail=max(0,a-h.length),v=h.v,rest=letGo(tail)
                func hold(_ rise:Double,_ fall:Double)->Double {(1-exp(-rise*a))*exp(-fall*tail)*rest*v}
                flash+=0.22*v*exp(-8*a)
                switch h.kind {
                case 0:flash+=0.75*v*exp(-6*a);thump+=v*(exp(-5*a)-exp(-26*a))
                case 1:flash+=0.6*v*exp(-5*a)
                case 2:flick+=v*exp(-7.5*a)
                case 3:split=max(split,hold(13,2.7)*(1+0.25*cos(7*tail)*exp(-2*tail)))
                case 5:silk=max(silk,hold(7,1.1))
                case 6:vortex+=h.side*hold(6,1.4)
                case 7:tumble+=h.side*tau*(1-pow(1-clamp(a/(2.6-0.8*v),0,1),3))
                case 8:halo=max(halo,hold(6,1.5))
                case 9:flash+=1.5*v*exp(-3.6*a);scatter=max(scatter,v*(1-exp(-4.6*a))*(1-ease((a-0.25)/2.7)))
                case 11:ember=max(ember,hold(14,0.9))
                default:break
                }
            }
            // The swarm turns under a camera that slowly nods.
            let yaw=wheel(0.21)-back*0.21*speed,nod=0.42+0.17*sin(wheel(0.13)-back*0.13)
            func matrix(_ x:Double,_ y:Double)->[SIMD3<Double>] {
                let c=cos(y),s=sin(y),d=cos(x),e=sin(x)
                return [SIMD3(c,0,s),SIMD3(e*s,d,-e*c),SIMD3(-d*s,e,d*c)]
            }
            let m=matrix(nod+tumble,yaw)
            let row=MurmurSky.pose+5*k
            for (i,w) in [clamp(vortex,-1.6,1.6),split,clamp(flick,-1.4,1.4)].enumerated() {
                sky.rows[row+i]=SIMD4(Float(m[i].x),Float(m[i].y),Float(m[i].z),Float(w))
            }
            sky.rows[row+3]=SIMD4(Float(silk),Float(min(1,halo)),Float(scatter),Float(1+0.13*min(1.5,thump)+0.018*sin(wheel(0.8))))
            sky.rows[row+4]=SIMD4(Float(min(1,ember)),Float(min(2.6,flash)),Float(wheel(0.55)-back*0.55),Float(thump))
        }
        func color(_ c:Int,_ w:Double=0)->SIMD4<Float> {SIMD4(Float(c>>16)/255,Float((c>>8)&255)/255,Float(c&255)/255,Float(w))}
        let mode=clamp(lane.helixMode ?? 0,0,2)
        let tone=[0x3fb4ff,0xff8a3a,0x35f0b4,0xff5fa6,0x9a78ff,0xffcc4d,0xc9dcff][lane.color]
        let partner=[0xff5fb8,0x8b5cff,0x4a8bff,0xffb45a,0x2fe0ff,0xff4f7b,0x6f8dff][lane.color]
        let deep=[0x1a2cff,0x7a1030,0x0a4fb8,0x4a1ac8,0x3210c0,0x8a2a08,0x2438a8][lane.color]
        let hot=[0xd8f4ff,0xfff0c8,0xe6fff0,0xffe6f0,0xf2e8ff,0xfffae0,0xffffff][lane.color]
        sky.rows[0]=SIMD4(0,0,Float(max(0.05,lane.width)),Float(min(1,gain)))
        sky.rows[1]=SIMD4(Float(size),Float(0.008+0.048*pow(lane.gap,1.6)),Float(wake),Float(frame))
        sky.rows[2]=color(deep,Double(mode));sky.rows[3]=color(tone)
        sky.rows[4]=color(partner,[0.55,0,0.38,0.85,0.68,0.1,0.6][lane.color]);sky.rows[5]=color(hot)
        func recent(_ kind:Int,_ limit:Double,_ row:Int)->Float {
            let list=heard.filter{$0.h.kind==kind && $0.age<limit}.prefix(4)
            for (i,e) in list.enumerated() {sky.rows[row+i]=SIMD4(Float(e.age),Float(e.h.v),Float(e.h.seed),0)}
            return Float(list.count)
        }
        sky.rows[6]=SIMD4(recent(0,5,MurmurSky.kick),recent(4,2,MurmurSky.glint),recent(10,2,MurmurSky.comet),Float(flights.count))
        let slip=heard.first{$0.h.kind==2}?.h.seed ?? 0
        sky.rows[7]=SIMD4(Float(from),0,0,Float(slip))
        for (i,f) in flights.enumerated() {
            sky.rows[MurmurSky.move+i]=SIMD4(Float(t-f.start),Float(f.length),Float(f.form),Float(f.strength))
        }
        return sky
    }
}

final class Murmur {
    static let engine:Murmur? = {
        do{return try Murmur()}catch{print("Murmur shader error",error);return nil}
    }()
    // One particle for every pixel at 1080, and as dense in a smaller picture.
    static let full=1<<20
    static func population(_ n:Int)->Int {min(full,Int(Double(n*n)*0.9))}
    let device:MTLDevice,queue:MTLCommandQueue
    let fly:MTLRenderPipelineState,gather:MTLComputePipelineState,expose:MTLComputePipelineState
    let shrink:MPSImageBilinearScale,near:MPSImageGaussianBlur,far:MPSImageGaussianBlur
    private let lock=NSLock(),forming=NSLock()
    private var store=[Int:[[MTLTexture]]]()
    private var small:MTLBuffer?,large:MTLBuffer?
    init() throws {
        guard let gpu=MTLCreateSystemDefaultDevice(),let q=gpu.makeCommandQueue(),
              let url=Bundle.main.url(forResource:"Murmur",withExtension:"metal") else{throw Problem("Missing Murmur Metal support")}
        device=gpu;queue=q
        let lib=try gpu.makeLibrary(source:String(contentsOf:url,encoding:.utf8),options:nil)
        let d=MTLRenderPipelineDescriptor()
        d.vertexFunction=lib.makeFunction(name:"fly");d.fragmentFunction=lib.makeFunction(name:"mote")
        d.inputPrimitiveTopology = .point
        let c=d.colorAttachments[0]!
        c.pixelFormat = .rgba16Float;c.isBlendingEnabled=true
        c.sourceRGBBlendFactor = .one;c.destinationRGBBlendFactor = .one
        fly=try gpu.makeRenderPipelineState(descriptor:d)
        gather=try gpu.makeComputePipelineState(function:lib.makeFunction(name:"gather")!)
        expose=try gpu.makeComputePipelineState(function:lib.makeFunction(name:"expose")!)
        shrink=MPSImageBilinearScale(device:gpu)
        near=MPSImageGaussianBlur(device:gpu,sigma:2.4)
        far=MPSImageGaussianBlur(device:gpu,sigma:13)
    }
    // The formations, worked out on first use. Thumbnails need far fewer
    // particles than the stage, so a launch does not pay for all of them.
    private func formations(_ count:Int)->(MTLBuffer,Int)? {
        forming.withLock {
            let size=count<=1<<16 ? 1<<16:Murmur.full
            if let ready=size==Murmur.full ? large:small {return (ready,size)}
            guard let buffer=device.makeBuffer(length:size*8*murmurForms.count,options:.storageModePrivate),
                  let cmd=queue.makeCommandBuffer(),let pass=cmd.makeComputeCommandEncoder() else{return nil}
            pass.setComputePipelineState(gather)
            for k in murmurForms.indices {
                var form=UInt32(k)
                pass.setBuffer(buffer,offset:size*8*k,index:0);pass.setBytes(&form,length:4,index:1)
                pass.dispatchThreads(MTLSize(width:size,height:1,depth:1),threadsPerThreadgroup:MTLSize(width:gather.maxTotalThreadsPerThreadgroup,height:1,depth:1))
            }
            pass.endEncoding();cmd.commit();cmd.waitUntilCompleted()
            if let error=cmd.error {print("Murmur",error);return nil}
            if size==Murmur.full {large=buffer}else{small=buffer}
            return (buffer,size)
        }
    }
    private func targets(_ n:Int)->[MTLTexture] {
        if let existing=store[n]?.popLast() {return existing}
        func texture(_ size:Int,_ byte:Bool=false)->MTLTexture {
            let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:byte ? .bgra8Unorm:.rgba16Float,width:max(1,size),height:max(1,size),mipmapped:false)
            d.storageMode=byte ? .shared:.private
            d.usage=[.renderTarget,.shaderRead,.shaderWrite]
            return device.makeTexture(descriptor:d)!
        }
        return [texture(n),texture(n/2),texture(n/2),texture(n/4),texture(n/4),texture(n,true),texture(n,true)]
    }
    @discardableResult
    func draw(_ sky:MurmurSky,_ ctx:CGContext?,_ mixed:Bool=false,output:MTLTexture?=nil)->Bool {
        autoreleasepool {
            let n=output?.width ?? ctx!.width,count=Murmur.population(n)
            guard let (places,stride)=formations(count) else{return false}
            let t=lock.withLock{targets(n)},area=MTLRegionMake2D(0,0,n,n)
            defer{lock.withLock{store[n,default:[]].append(t)}}
            if mixed,let ctx {
                ctx.flush()
                t[5].replace(region:area,mipmapLevel:0,withBytes:ctx.data!,bytesPerRow:ctx.bytesPerRow)
            }
            var rows=sky.rows
            rows[0].x=Float(count);rows[0].y=Float(n)
            rows[7].y=mixed ? 1:0;rows[7].z=Float(stride)
            let bytes=rows.count*16
            lock.lock()
            let cmd=queue.makeCommandBuffer()!,pass=MTLRenderPassDescriptor()
            let a=pass.colorAttachments[0]!
            a.texture=t[0];a.loadAction = .clear;a.storeAction = .store
            a.clearColor=MTLClearColorMake(0,0,0,0)
            let swarm=cmd.makeRenderCommandEncoder(descriptor:pass)!
            swarm.setRenderPipelineState(fly)
            swarm.setVertexBytes(&rows,length:bytes,index:0)
            swarm.setVertexBuffer(places,offset:0,index:1)
            swarm.drawPrimitives(type:.point,vertexStart:0,vertexCount:count)
            swarm.endEncoding()
            shrink.encode(commandBuffer:cmd,sourceTexture:t[0],destinationTexture:t[1])
            near.encode(commandBuffer:cmd,sourceTexture:t[1],destinationTexture:t[2])
            shrink.encode(commandBuffer:cmd,sourceTexture:t[2],destinationTexture:t[3])
            far.encode(commandBuffer:cmd,sourceTexture:t[3],destinationTexture:t[4])
            let film=cmd.makeComputeCommandEncoder()!
            film.setComputePipelineState(expose)
            for (i,image) in [output ?? t[6],t[0],t[2],t[4],t[5]].enumerated() {film.setTexture(image,index:i)}
            film.setBytes(&rows,length:bytes,index:0)
            film.dispatchThreads(MTLSize(width:n,height:n,depth:1),threadsPerThreadgroup:MTLSize(width:16,height:8,depth:1))
            film.endEncoding()
            cmd.commit();lock.unlock();cmd.waitUntilCompleted()
            if let error=cmd.error {print("Murmur",error);return false}
            if output==nil,let ctx {t[6].getBytes(ctx.data!,bytesPerRow:ctx.bytesPerRow,from:area,mipmapLevel:0)}
            return true
        }
    }
}

extension Project {
    var usesMurmur:Bool {tracks.indices.contains{tracks[$0].instrument==murmurID && enabled($0) && tracks[$0].volume>0}}
    var allMurmur:Bool {usesMurmur && tracks.indices.allSatisfy{tracks[$0].instrument==murmurID || !enabled($0) || tracks[$0].volume==0}}
    static func murmurDemo()->Project {
        var p=Project()
        p.name="Murmur";p.tempo=100;p.bars=16;p.version=2
        for r in 0..<3 {p.tracks[r].mute=true}
        var notes=[Pitch]()
        func hit(_ key:Int,_ bar:Int,_ beats:[Double],_ v:Double=1,_ d:Double=0.2) {
            for b in beats {notes.append(Pitch(pitch:key,start:Double(bar*4)+b,duration:d,velocity:v))}
        }
        for bar in 0..<16 {
            // A new shape every other bar, on the third beat.
            hit(36,bar,bar==15 ? [2.5,3.25]:bar%4==3 ? [0,1.5,2.75]:[0,2.5],0.95)
            if bar%2==1 && bar != 7 && bar != 15 {hit(38,bar,[2],0.95)}
            if bar>1 {hit(42,bar,bar%2==0 ? [0.5,1.5,3.5]:[0.5,1,1.5,3.5],0.6)}
        }
        hit(46,1,[0],0.8,1.4);hit(51,2,[0,2],0.9);hit(41,4,[1],0.9,1)
        hit(51,5,[0],0.9);hit(39,6,[1,3],0.9,0.3);hit(37,6,[2,2.25],0.8)
        hit(49,7,[2],1,0.5);hit(46,8,[2],0.7,2)
        hit(45,9,[0],1);hit(48,10,[0],1,2.6);hit(51,10,[2],1)
        hit(56,11,[0],1,6);hit(43,12,[2],1,1);hit(37,12,[3.25,3.5],0.9)
        hit(39,13,[0.5],0.8,0.4);hit(48,14,[0],0.9,1.6);hit(46,14,[2],0.9,2);hit(51,14,[1],1)
        hit(49,15,[0],1,0.5);hit(47,15,[2],0.9)
        p.tracks.append(Track(name:"Murmur",color:0,instrument:murmurID,volume:1,midi:Part(notes:notes.sorted{$0.start<$1.start},sound:-1)))
        p.makeStack([.lane(0),.lane(1),.lane(2)],name:"Drum kit")
        p.place(.lane(3),in:nil,at:0)
        return p
    }
}

func checkMurmur() throws {
    setvbuf(stdout,nil,_IOLBF,0)
    guard Murmur.engine != nil else{throw Problem("Murmur shader not ready")}
    let args=CommandLine.arguments,only=args.firstIndex(of:"--only").map{args[$0+1].split(separator:",").map(String.init)}
    func on(_ s:String)->Bool {only?.contains(s) ?? true}
    let demo=Project.murmurDemo().forEditing(),scene=Scene(demo),lane=demo.tracks[3].midi!.id
    try demo.validate()
    precondition(scene.visualOnly && scene.notes.isEmpty && scene.synthNotes([]).isEmpty)
    precondition(murmurNames.count==13 && MemoryLayout<SIMD4<Float>>.stride==16 && MurmurSky().rows.count==86)
    for (i,key) in rosetteKeys.enumerated() {precondition(demo.tracks[3].effect(key)==i)}
    func pixels(_ s:Scene,_ t:Double,_ midi:[UUID:[Pitch]]=[:],size:Int=360)->[UInt8] {
        Array(s.render(t,size:size,midi:midi).dataProvider!.data! as Data)
    }
    func change(_ a:[UInt8],_ b:[UInt8])->Double {Double(zip(a,b).reduce(0){$0+abs(Int($1.0)-Int($1.1))})/Double(a.count)}
    if on("logic") {
        let once=pixels(scene,9.13);_=pixels(scene,2)
        precondition(once==pixels(scene,9.13))
        // The buffer for thumbnails holds the same places as the full one.
        precondition(once.contains{$0>200})

        // Every pad answers within one 60 Hz frame and is forgotten in time.
        var quiet=demo;quiet.tracks[3].midi?.notes=[]
        let blank=Scene(quiet),empty=pixels(blank,8),frame=demo.tempo/3600
        for (i,key) in rosetteKeys.enumerated() {
            func hit(_ age:Double,_ length:Double)->[UUID:[Pitch]] {[lane:[Pitch(id:strikeID(3),pitch:key,start:8-age,duration:length,velocity:1)]]}
            let d=change(empty,pixels(blank,8,hit(frame,frame))),later=change(empty,pixels(blank,8,hit(0.35,0.35)))
            let gone=change(empty,pixels(blank,8,hit(6.05,0.05)))
            print(String(format:"%-6@ %-8@ first frame %.2f   0.35 beats %.2f   forgotten %.3f",rosetteDrums[i] as NSString,murmurNames[i] as NSString,d,later,gone))
            guard d>0.05,later>0.3,gone<0.03 else{throw Problem("Murmur pad \(murmurNames[i])")}
        }
        // Every shape differs from the others, in all three palettes.
        var seen=[[UInt8]]()
        for k in murmurForms.indices {
            var sky=blank.murmurSky(8,[:],[:])!;sky.rows[7].x=Float(k)
            let c=bitmap(360);Murmur.engine!.draw(sky,c)
            let now=Array(UnsafeRawBufferPointer(start:c.data!,count:360*360*4))
            precondition(seen.allSatisfy{change($0,now)>2});seen.append(now)
        }
        // The loop joins, for odd and even numbers of snares, in short loops too.
        for (bars,extra) in [(16,false),(16,true),(1,false),(2,true)] {
            var loop=demo;loop.bars=bars
            loop.tracks[3].midi?.notes.removeAll{$0.start>=Double(bars*4)}
            loop.tracks[3].midi?.regions=nil
            loop.tracks[3].midi?.notes.append(Pitch(pitch:38,start:Double(bars*4)-2.5,duration:0.2,velocity:1))
            if extra {loop.tracks[3].midi?.notes.append(Pitch(pitch:38,start:Double(bars*4)-1.25,duration:0.2,velocity:1))}
            // The hit on the first beat lights up at once, so leave it out.
            loop.tracks[3].midi?.notes.removeAll{$0.start==0}
            let seam=Scene(loop),end=Double(bars*4),jump=change(pixels(seam,end-1e-4),pixels(seam,0))
            print("Loop seam, \(bars) bars",jump);guard jump<0.4 else{throw Problem("Murmur loop seam")}
        }
        let serial=try JSONEncoder().encode(demo)
        try serial.write(to:URL(fileURLWithPath:"build/Murmur.cabin"))
        let loaded=try JSONDecoder().decode(Project.self,from:serial)
        precondition(loaded==demo)
        var kit=Project.beat();for r in 0..<3 {kit.tracks[r].instrument=murmurID}
        let old=Scene(kit.forEditing())
        precondition(change(pixels(old,0.2),pixels(old,1.2))>1)
    }
    if on("smooth") {
        // Nothing may jump. Motion between frames grows and fades, so no step
        // stands far above its neighbors unless a drum was just struck.
        let hits=demo.tracks[3].midi!.notes.map(\.start)
        var before=pixels(scene,0,size:120),last=0.0,worst=0.0,at=0.0
        for i in 1...1920 {
            let t=Double(i)/30,now=pixels(scene,t,size:120),d=change(before,now)
            let struck=hits.contains{t-$0>=0 && t-$0<0.12}
            if !struck && last>0 && d/(last+0.6)>worst {worst=d/(last+0.6);at=t}
            last=d;before=now
        }
        print("Largest sudden step away from a hit",worst,"at beat",at)
        guard worst<2.2 else{throw Problem("Murmur jumps at beat \(at)")}
    }
    if on("stills") {
        for (j,t) in [0.1,1.0,4.9,6.4,8.6,14.6,17.5,22.6,24.6,25.4,30.1,30.4,30.9,31.2,33,36.8,41,46,50.7,55,57.5,60.4,61.4].enumerated() {
            try png(scene.render(t,size:1080),"build/Murmur\(j).png")
        }
        var quiet=demo;quiet.tracks[3].midi?.notes=[];quiet.tracks[3].helixMode=0
        for k in murmurForms.indices {
            var sky=Scene(quiet).murmurSky(5,[:],[:])!;sky.rows[7].x=Float(k)
            let c=bitmap(720);Murmur.engine!.draw(sky,c);try png(c.makeImage()!,"build/MurmurForm\(k).png")
        }
        for mode in 1...2 {var q=demo;q.tracks[3].helixMode=mode;try png(Scene(q).render(12.8,size:720),"build/MurmurLight\(mode).png")}
        var mixed=Project.beat();mixed.tracks.append(Track(name:"Murmur",color:3,instrument:murmurID,volume:1,midi:demo.tracks[3].midi))
        try png(Scene(mixed).render(1.2,size:720),"build/MurmurMixed.png")
    }
    if on("speed") {
        for n in [480,720,960,1080] {
            _=scene.render(1,size:n)
            measure("Murmur \(n), \(Murmur.population(n)) particles",240){i in _=scene.render(Double(i)/240*64,size:n)}
        }
    }
    if args.contains("--movie") {try Movie().write(scene,nil,to:URL(fileURLWithPath:"build/Murmur.mp4")){_ in}}
    print("Murmur checks passed")
}

func murmurUI(_ e:Editor,_ capture:(String)throws->Void)throws {
    e.saved=e.p;e.replace(.murmurDemo());e.until=0
    let demo=e.p
    precondition(e.selected==3 && e.scene.visualOnly && e.p.allMurmur)
    e.window?.setContentSize(NSSize(width:1440,height:950))
    e.seek(17.5);try capture("MurmurStudio")
    precondition(Set(e.effectPads.keys)==Set(rosetteKeys))
    // Each snare on the pads moves on to another shape, whatever is played between.
    e.murmurTurns=0
    var serials=[UInt8]()
    for letter in ["X","Z","X","B","X"] {
        guard let pad=e.zones.first(where:{$0.help.hasPrefix("Strike \(letter) ·")}) else{throw Problem("No pad "+letter)}
        pad.action(pad.rect.origin,true)
        if letter=="X" {serials.append(e.held.last!.event.id.uuid.15)}
        e.release("helixPad")
    }
    precondition(serials==[1,2,3])
    e.seek(17.5)
    // Both rows of options, then undo.
    e.openPlugin(3)
    guard let view=e.plugins[demo.tracks[3].midi!.id]?.view else{throw Problem("No Murmur window")}
    func paint(){let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!;view.cacheDisplay(in:view.bounds,to:rep)}
    for help in ["The whole spectrum","Strange attractors and a knot"] {
        paint()
        guard let z=view.zones.first(where:{$0.help.hasPrefix(help)}) else{throw Problem("No control: "+help)}
        z.action(z.rect.origin,true)
    }
    precondition(e.p.tracks[3].helixMode==1 && e.p.tracks[3].murmurPath==2)
    try e.p.validate()
    var state=e.p.tracks[3];state.resetControls();precondition(state.murmurPath==nil)
    state.device=e.p.tracks[3].device;precondition(state.murmurPath==2)
    for panel in e.plugins.values {panel.close()}
    e.window?.setContentSize(NSSize(width:1024,height:704));try capture("MurmurSmall")
    e.window?.setContentSize(NSSize(width:1440,height:950))
    for _ in 0..<2 {e.restore()}
    precondition(e.p==demo)

    // Live playback writes to the screen surface. It must match export.
    let plane=CAMetalLayer(),scene=e.scene,direct=DispatchSemaphore(value:0)
    plane.device=Murmur.engine!.device;plane.pixelFormat = .bgra8Unorm
    plane.framebufferOnly=false;plane.drawableSize=CGSize(width:480,height:480)
    var shown=[UInt8](repeating:0,count:480*480*4)
    DispatchQueue.global().async {
        if let d=scene.renderDirect(plane,17.5,480,[10,10,10],[:],[:]) {
            let gpu=Murmur.engine!,b=gpu.device.makeBuffer(length:shown.count,options:.storageModeShared)!
            let cmd=gpu.queue.makeCommandBuffer()!,copy=cmd.makeBlitCommandEncoder()!
            copy.copy(from:d.texture,sourceSlice:0,sourceLevel:0,sourceOrigin:MTLOrigin(),sourceSize:MTLSize(width:480,height:480,depth:1),
                      to:b,destinationOffset:0,destinationBytesPerRow:480*4,destinationBytesPerImage:shown.count)
            copy.endEncoding();cmd.commit();cmd.waitUntilCompleted()
            memcpy(&shown,b.contents(),shown.count)
        }
        direct.signal()
    }
    direct.wait()
    let still=scene.render(17.5,size:480).dataProvider!.data! as Data
    precondition(shown.contains{$0 != 0} && zip(shown,still).allSatisfy{abs(Int($0)-Int($1))<=1})
    e.saved=e.p;e.replace(Project(name:"Untitled"));e.addHelix(murmurID)
    e.arm();e.press(3,36,1,"a");e.release("a");e.press(3,49,0.8,"b");e.release("b");e.stop()
    precondition(e.p.tracks[3].midi!.notes.map(\.pitch)==[36,49] && e.scene.synthNotes([]).isEmpty)
    e.saved=e.p;e.replace(demo)
    print("Murmur UI, pads, options, recording, undo and live display passed")
}

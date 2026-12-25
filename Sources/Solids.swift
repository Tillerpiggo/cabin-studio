import AppKit
import Metal
import MetalPerformanceShaders
import simd

// Solids and Pop: one note, one object. Solids are ray-traced things that turn
// in space and reflect each other's light. Pop is their flat cousin: loud paper
// shapes that step on the beat. Both share the notes, the way a chord finds
// room on stage, and this engine. Solids.metal and Pop.metal draw them.
let solidsID=16,popID=17
let solidsNames=["Bubbles","Torus","Cubes","Knot","Helix","Gyroid","Sponge","Bulb","Drops","City","Hilbert","Stars","Off"]
let popNames=["Polka","Targets","Hexagon","Star","Flower","Stripes","Rings","Zigzag","Eye","Triangle","Checker","Sunburst","Off"]
let solidsLooks=["Pearl","Neon","Clay"],popLooks=["Candy","Night","Mono"]

extension Track {
    var oneShape:Bool {instrument==solidsID || instrument==popID}
}
private func ease(_ x:Double)->Double {let u=clamp(x,0,1);return u*u*(3-2*u)}
// How long a shape takes to leave after its note.
private let leaving=1.1

// The rows of `s` in both shader files.
struct ShapeStage {
    var rows:[SIMD4<Float>],count:Int
}
extension Scene {
    func shapeStage(_ id:Int,_ t:Double,_ midi:[UUID:[Pitch]],_ pads:[Int:[Pitch]])->ShapeStage? {
        var open=[Double](repeating:0,count:12),shut=[Double](repeating:1,count:12),age=[Double](repeating:99,count:12),force=open
        var total=0.0,size=0.0,detail=0.0,speed=0.0,gap=0.0,gain=0.0,look:Int?,tone=SIMD3<Double>.zero,first=0
        for (r,source) in project.tracks.enumerated() where source.instrument==id && project.enabled(r) && source.volume>0 {
            let lane=source.animated(t),w=max(0.0001,lane.volume)
            if look==nil {look=lane.helixMode ?? 0;first=lane.color}
            total+=w;gain=max(gain,lane.volume);size+=lane.height*lane.value(t)*w
            detail+=lane.width*w;speed+=lane.drive*w;gap+=lane.gap*w
            let c=tones[lane.color];tone+=SIMD3(Double(c>>16),Double((c>>8)&255),Double(c&255))/255*w
            func hit(_ n:Pitch,_ a:Double) {
                let j=lane.effect(n.pitch),tail=max(0,a-n.duration)
                guard j<12,a>=0,tail<leaving else{return}
                // Shoots past its size and settles. A new hit never starts below
                // what is left of the last one.
                let rise=1-exp(-a*9)*cos(a*11),close=ease(tail/leaving)
                open[j]=max(open[j],rise);shut[j]=min(shut[j],close)
                if a<age[j] {age[j]=a;force[j]=n.velocity}
            }
            let live=lane.midi.flatMap{midi[$0.id]} ?? []
            for n in lane.midi?.notes ?? (r<3 ? lane.drumNotes(r):[]) where !(audition && !live.isEmpty) && !live.contains(where:{$0.id==n.id}) {
                hit(n,t-n.start)
                if project.looping && n.end+leaving>=project.length {hit(n,t+project.length-n.start)}
            }
            for n in live {hit(n,max(0,t-n.start))}
            for n in pads[r] ?? [] {hit(n,t-n.start)}
        }
        guard total>0,let look else{return nil}
        let clock=(helixClock ?? t)*speed/total,spread=gap/total,solid=id==solidsID
        size=clamp(size/total,0,2.5);tone/=total
        // Everything that sounds shares a slowly turning ring. The room each one
        // takes follows its loudness, so shapes make way instead of jumping.
        let here=(0..<12).filter{shut[$0]<1 && open[$0]>0.001}
        let room=here.map{min(1,open[$0])*(1-shut[$0])},sum=room.reduce(0,+)
        var before=0.0,voices=[(age:Double,rows:[SIMD4<Float>])]()
        for (i,j) in here.enumerated() {
            let share=sum>0.0001 ? (sum-room[i])/sum:0,a=tau*(before+room[i]/2)/max(sum,0.0001)-tau/4+clock*(solid ? 0.12:0.06)
            before+=room[i]
            var radius=(solid ? 0.80:0.86)*size*(0.70+0.30*force[j])/(1+0.42*min(4,sum-room[i]))
            // Solids shrink away. Paper stays its size and opens a hole.
            // A chord fills the frame and stays inside it.
            let out=max(0.15,0.98-radius)*clamp(0.35+0.65*spread,0,1.35)*(1-pow(1-share,2.5))
            radius*=open[j]*(solid ? 1-shut[j]:1-0.12*shut[j])
            let kick=age[j]*exp(-age[j]*3.2)*(0.6+force[j])
            let yaw=clock*0.38+Double(j)*0.9+1.5*kick+1.6*shut[j],tilt=0.46+0.30*sin(clock*0.23+Double(j)*1.3)+(j==9 ? 0.18:j==11 ? 0.50:0),roll=0.22*sin(clock*0.31+Double(j))
            let (cy,sy,ct,st,cr,sr)=(cos(yaw),sin(yaw),cos(tilt),sin(tilt),cos(roll),sin(roll))
            // Turn about the object's own axle, tip it towards the camera, then lean.
            let x=SIMD3(cr*cy-sr*st*sy,-sr*ct,cr*sy+sr*st*cy),y=SIMD3(sr*cy+cr*st*sy,cr*ct,sr*sy-cr*st*cy)
            voices.append((age[j],[
                SIMD4(Float(j),Float(open[j]),Float(shut[j]),Float(age[j])),
                SIMD4(Float(out*cos(a)),Float(out*sin(a)*(solid ? -1:1)),solid ? Float(0.25*sin(a*2)*share):0,Float(radius)),
                SIMD4(Float(x.x),Float(x.y),Float(x.z),0),SIMD4(Float(y.x),Float(y.y),Float(y.z),0)]))
        }
        // The newest paper lies on top.
        voices.sort{$0.age>$1.age}
        let part=1.35-0.35*spread
        let rows=[SIMD4(0,Float(clock),Float(voices.count),0),
                  SIMD4(Float(clamp(detail/total,0.35,2)),Float(clamp(part,0.45,1.35)),Float(look),Float(min(1.6,gain))),
                  SIMD4(Float(tone.x),Float(tone.y),Float(tone.z),Float(first)),SIMD4<Float>.zero]+voices.flatMap(\.rows)
        return ShapeStage(rows:rows,count:voices.count)
    }
}

// Hilbert's curve through a cube of 2^bits cells a side (Skilling's method).
private func hilbertCell(_ index:Int,_ bits:Int)->SIMD3<Int> {
    var x=[0,0,0]
    for b in 0..<bits {for k in 0..<3 {x[k] |= (index>>(3*b+2-k)&1)<<b}}
    let n=2<<(bits-1);var t=x[2]>>1
    for i in stride(from:2,to:0,by:-1) {x[i]^=x[i-1]}
    x[0]^=t
    var q=2
    while q != n {
        let p=q-1
        for i in stride(from:2,through:0,by:-1) {
            if x[i]&q != 0 {x[0]^=p}else{t=(x[0]^x[i])&p;x[0]^=t;x[i]^=t}
        }
        q<<=1
    }
    return SIMD3(x[0],x[1],x[2])
}
// Each cell knows which of its six walls the pipe goes through, which one leads
// on, and its number. The last cell leads nowhere.
func hilbertPath()->[UInt32] {
    var all=[UInt32]()
    for bits in [2,3] {
        let n=1<<bits,cells=(0..<n*n*n).map{hilbertCell($0,bits)}
        var out=[UInt32](repeating:0,count:cells.count)
        for (i,c) in cells.enumerated() {
            var word=UInt32(i)<<9 | 7<<6
            for next in [i-1,i+1] where cells.indices.contains(next) {
                let d=cells[next] &- c
                for k in 0..<3 where d[k] != 0 {
                    let wall=UInt32(2*k+(d[k]<0 ? 1:0));word|=1<<wall
                    if next>i {word=word & ~(7<<6) | wall<<6}
                }
            }
            out[c.x+n*(c.y+n*c.z)]=word
        }
        all+=out
    }
    return all
}

final class Solids {
    static let engine:Solids? = {
        do{return try Solids()}catch{print("Solids shader error",error);return nil}
    }()
    // Past this size the picture is traced smaller and scaled up.
    static let finest=1080
    let device:MTLDevice,queue:MTLCommandQueue
    private let trace:MTLComputePipelineState,polish:MTLComputePipelineState,develop:MTLComputePipelineState,press:MTLComputePipelineState
    private let shrink:MPSImageBilinearScale,near:MPSImageGaussianBlur,far:MPSImageGaussianBlur,path:MTLBuffer
    private let lock=NSLock()
    private var store=[Int:[[MTLTexture]]]()
    init() throws {
        guard let gpu=MTLCreateSystemDefaultDevice(),let q=gpu.makeCommandQueue() else{throw Problem("Missing Metal support")}
        device=gpu;queue=q
        // The two shader files are independent. Compile them side by side.
        var built=[Result<[MTLComputePipelineState],Error>?](repeating:nil,count:2)
        let gate=NSLock()
        DispatchQueue.concurrentPerform(iterations:2){i in
            let result=Result<[MTLComputePipelineState],Error>{
                guard let url=Bundle.main.url(forResource:["Solids","Pop"][i],withExtension:"metal") else{throw Problem("Missing shape shaders")}
                let lib=try gpu.makeLibrary(source:String(contentsOf:url,encoding:.utf8),options:nil)
                return try [["trace","polish","develop"],["print"]][i].map{try gpu.makeComputePipelineState(function:lib.makeFunction(name:$0)!)}
            }
            gate.withLock{built[i]=result}
        }
        let solid=try built[0]!.get()
        trace=solid[0];polish=solid[1];develop=solid[2];press=try built[1]!.get()[0]
        shrink=MPSImageBilinearScale(device:gpu)
        near=MPSImageGaussianBlur(device:gpu,sigma:2.2);far=MPSImageGaussianBlur(device:gpu,sigma:9)
        let cells=hilbertPath()
        guard let buffer=gpu.makeBuffer(bytes:cells,length:cells.count*4,options:.storageModeShared) else{throw Problem("Missing Metal memory")}
        path=buffer
    }
    // Two pictures to swap with the caller, then the traced ones and their glow.
    private func targets(_ n:Int)->[MTLTexture] {
        if let ready=store[n]?.popLast() {return ready}
        func texture(_ size:Int,_ byte:Bool=false)->MTLTexture {
            let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:byte ? .bgra8Unorm:.rgba16Float,width:max(1,size),height:max(1,size),mipmapped:false)
            d.storageMode=byte ? .shared:.private;d.usage=[.shaderRead,.shaderWrite]
            return device.makeTexture(descriptor:d)!
        }
        let m=min(n,Solids.finest)
        return [texture(n,true),texture(n,true),texture(m),texture(m),texture(m/2),texture(m/2),texture(m/6),texture(m/6)]
    }
    @discardableResult
    func draw(_ stage:ShapeStage,_ ctx:CGContext?,_ mixed:Bool=false,pop:Bool,output:MTLTexture?=nil)->Bool {
        autoreleasepool {
            let n=output?.width ?? ctx!.width
            // Nothing sounds: the picture under it is already finished.
            if stage.count==0,mixed,output==nil {return true}
            let t=lock.withLock{targets(n)},area=MTLRegionMake2D(0,0,n,n)
            defer{lock.withLock{store[n,default:[]].append(t)}}
            if mixed,let ctx {
                ctx.flush()
                t[0].replace(region:area,mipmapLevel:0,withBytes:ctx.data!,bytesPerRow:ctx.bytesPerRow)
            }
            var rows=stage.rows;rows[0].x=Float(n);rows[0].w=mixed ? 1:0
            let final=output ?? t[1]
            lock.lock()
            let cmd=queue.makeCommandBuffer()!
            func run(_ state:MTLComputePipelineState,_ size:Int,_ images:[MTLTexture]) {
                let pass=cmd.makeComputeCommandEncoder()!
                pass.setComputePipelineState(state)
                for (i,image) in images.enumerated() {pass.setTexture(image,index:i)}
                pass.setBytes(&rows,length:rows.count*16,index:0);pass.setBuffer(path,offset:0,index:1)
                pass.dispatchThreads(MTLSize(width:size,height:size,depth:1),threadsPerThreadgroup:MTLSize(width:8,height:8,depth:1))
                pass.endEncoding()
            }
            if pop {run(press,n,[final,t[0]])}else{
                run(trace,t[2].width,[t[2]]);run(polish,t[3].width,[t[3],t[2]])
                shrink.encode(commandBuffer:cmd,sourceTexture:t[3],destinationTexture:t[4])
                near.encode(commandBuffer:cmd,sourceTexture:t[4],destinationTexture:t[5])
                shrink.encode(commandBuffer:cmd,sourceTexture:t[5],destinationTexture:t[6])
                far.encode(commandBuffer:cmd,sourceTexture:t[6],destinationTexture:t[7])
                run(develop,n,[final,t[3],t[5],t[7],t[0]])
            }
            cmd.commit();lock.unlock();cmd.waitUntilCompleted()
            if let error=cmd.error {print("Solids",error);return false}
            if output==nil,let ctx {t[1].getBytes(ctx.data!,bytesPerRow:ctx.bytesPerRow,from:area,mipmapLevel:0)}
            return true
        }
    }
}

extension Project {
    func uses(_ id:Int)->Bool {tracks.indices.contains{tracks[$0].instrument==id && enabled($0) && tracks[$0].volume>0}}
    func only(_ id:Int)->Bool {uses(id) && tracks.indices.allSatisfy{tracks[$0].instrument==id || !enabled($0) || tracks[$0].volume==0}}
}

extension Project {
    private static func shapes(_ name:String,_ id:Int,_ color:Int,_ look:Int,_ tempo:Double,_ notes:[(j:Int,at:Double,long:Double,v:Double)])->Project {
        var p=Project()
        p.name=name;p.tempo=tempo;p.bars=8;p.version=2
        for r in 0..<3 {p.tracks[r].mute=true}
        var lane=Track(name:name,color:color,instrument:id,volume:1,midi:Part(notes:notes.sorted{$0.at<$1.at}.map{Pitch(pitch:60+$0.j,start:$0.at,duration:$0.long,velocity:$0.v)},sound:-1))
        if look>0 {lane.helixMode=look}
        p.tracks.append(lane)
        p.makeStack([.lane(0),.lane(1),.lane(2)],name:"Drum kit")
        p.place(.lane(3),in:nil,at:0)
        return p
    }
    // One object for each bar, then pairs and a chord of small ones.
    static func solidsDemo()->Project {
        shapes("Solids",solidsID,4,0,104,[(0,0,3.6,1),(3,4,3.6,1),(2,8,3.7,1),(5,12,1.7,1),(1,14,1.7,1),
            (10,16,3.6,1),(7,20,3.6,1),(4,24,1.8,0.9),(11,24.5,1.3,0.9),(6,26,1.7,1),(8,28,1.7,0.9),(0,28.5,1.2,0.8),(3,29,0.8,0.8),
            (9,30,1.6,1)])
    }
    // Shapes swap on the beat. Short notes punch, long ones step in place.
    static func popDemo()->Project {
        shapes("Pop",popID,0,0,122,[(2,0,1.9,1),(0,2,1.9,1),(3,4,1.9,1),(6,6,0.9,1),(11,7,0.9,1),(8,8,3.6,1),(4,12,1.9,1),(5,14,1.7,1),
            (9,16,1.9,1),(7,18,1.9,1),(1,20,3.6,1),(10,24,1.9,1),(3,26,0.4,1),(4,26.5,0.4,1),(2,27,0.4,1),(11,27.5,0.4,1),
            (0,28,3,0.9),(3,28.5,2.5,0.9),(4,29,2,0.9),(8,29.5,1.6,0.9)])
    }
    // Solids through all four new effects, over the drums and chords of
    // Masquerade: light first, then formations, then a tunnel, then a skin.
    static func hyperspace()->Project {
        var p=Project.masqueDemo()
        p.name="Hyperspace"
        p.removeTrack(p.tracks.firstIndex{$0.instrument==masqueID}!)
        let host=p.tracks.firstIndex{$0.instrument==latticeID}!
        p.tracks[host].name="Solids";p.tracks[host].instrument=solidsID;p.tracks[host].color=4;p.tracks[host].shapeMap=nil;p.tracks[host].helixMode=nil
        func notes(_ all:[(Int,Double,Double)])->[Pitch] {all.map{Pitch(pitch:60+$0.0,start:$0.1*4,duration:$0.2*4-0.1,velocity:1)}}
        p.tracks[host].midi?.regions=nil
        p.tracks[host].midi?.notes=notes([(0,0,2),(3,2,2),(10,4,2),(2,6,2),(1,8,1),(5,9,1),(7,10,2),(11,12,1),(4,13,1),(0,14,1),(8,15,1)])
        func insert(_ kind:Int,_ all:[(Int,Double,Double)]) {
            let r=p.insertEffect(kind,on:host)
            p.tracks[r].midi?.notes=notes(all)
        }
        insert(textureFX,[(0,3,1),(2,7,1),(4,9,1),(3,13,1)])
        insert(lightFX,[(3,1,1),(8,2,1),(5,4,1),(11,6,1),(2,10,1),(9,14,1)])
        insert(motionFX,[(2,2.5,0.5),(1,5,1),(3,7.5,1.5),(4,11,1),(9,13.5,0.5),(10,15,1)])
        insert(tunnelFX,[(0,3.5,0.5),(5,5.5,0.5),(3,8,1),(9,10.5,0.5),(7,12,1),(10,14.5,0.5),(11,15.5,0.5)])
        return p
    }
}

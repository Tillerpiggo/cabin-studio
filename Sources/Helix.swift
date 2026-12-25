import AppKit
import Metal
import MetalPerformanceShaders

let helixID=9,latticeID=10
let latticeNames=["Strike","Rotate","Globes","Radial","Portal","Bend","Tiles","Crystal","Gold","UV","Rainbow","Halo","Off"]
let helixNames=["Pulse","Twist","Petals","Twin","Fold","Ripple","Trio","Hexagon","Ember","Glacier","Spectrum","Rim light","Off"]
let helixKeys=Array("zxcvbnm,./qw")
let helixColors=[0x78f6e4,0xaf9afa,0xff95cf,0x8dc8ff,0xe89bff,0x61f7d7,0x7fafff,0xb8a8fd,0xffae65,0x93ecff,0xff80af,0xfcf2cb,0x80899c]
extension Track {
    var visualFX:Bool {instrument==helixID || instrument==latticeID || instrument==rosetteID || instrument==loomID || instrument==riftID || instrument==murmurID || instrument==masqueID || oneShape || instrument==passageID || staged || isFX}
    var effectNames:[String] {fx==clonesFX ? clonePads.names:isFX ? kind!.actions:staged ? staging!.pads:instrument==solidsID ? solidsNames:instrument==popID ? popNames:instrument==passageID ? passageNames:instrument==murmurID ? murmurNames:instrument==riftID ? riftNames:instrument==masqueID ? masqueNames:instrument==loomID ? (loomPlayMode==2 ? loomPoses:loomNames):instrument==rosetteID ? rosetteNames:instrument==latticeID ? latticeNames:helixNames}
    func effect(_ key:Int)->Int {clamp(shapeMap?[key] ?? defaultEffect(key),0,12)}
}

extension Scene {
    // All Helix lanes feed one sculptural field. Per-pitch overrides are
    // evaluated before merging simultaneous notes, including live input.
    func visualData(_ id:Int,_ t:Double,_ midi:[UUID:[Pitch]],_ pads:[Int:[Pitch]])->[SIMD4<Float>]? {
        var fx=[Double](repeating:0,count:12)
        var total=0.0,scale=0.0,width=0.0,speed=0.0,space=0.0,hue=0.0,gain=0.0
        for player in cast.playing(id) where player.track.volume>0 {
            let lane=player.at(t)
            if lane.helixMode==1 {fx[2]=1}
            if lane.helixMode==2 {fx[id==helixID ? 7:4]=1}
            let weight=lane.volume
            let strength=lane.height*player.value(t)
            total+=weight;gain=max(gain,weight)
            scale+=strength*weight;width+=lane.width*weight
            speed+=lane.drive*weight;space+=lane.gap*weight
            hue += [0.58,0.045,0.42,0.86,0.683,0.133,0.54][lane.color]*weight
            func hit(_ n:Pitch,_ age:Double){
                let j=lane.effect(n.pitch)
                guard j<12,age>=0 else{return}
                let tail=max(0,age-n.duration)
                if tail>1.3 {return}
                let env:Double
                if j==0 {
                    env=(0.25+0.75*exp(-age*6))*exp(-tail*7)
                }else{
                    let ramp=(j==2 || j==8 || j==9 || j==10) ? 0.055:0.19
                    let f=clamp(age/ramp,0,1)
                    env=(0.04+0.96*f*f*(3-2*f))*exp(-tail*tail*13)
                }
                fx[j]=max(fx[j],clamp(env*n.velocity*strength,0,1))
            }
            let live=lane.midi.flatMap{midi[$0.id]} ?? []
            if !(audition && !live.isEmpty) {
                for n in player.notes.near(t,back:1.3,lap:lap) where !live.contains(where:{$0.id==n.id}) {
                    hit(n,t-n.start)
                    if project.looping && n.end+1.3>=project.length {hit(n,t+project.length-n.start)}
                }
            }
            for n in live {hit(n,max(0,t-n.start))}
            for n in pads[player.row] ?? [] {hit(n,t-n.start)}
        }
        guard total>0 else{return nil}
        let clock=(helixClock ?? t)*speed/total
        let a=SIMD4<Float>(Float(clock),Float(scale/total),Float(width/total),Float(0.45+0.55*space/total))
        let b=SIMD4<Float>(Float(hue/total),Float(gain),0,0)
        var data=[a]
        for i in stride(from:0,to:12,by:4) {
            data.append(SIMD4<Float>(Float(fx[i]),Float(fx[i+1]),Float(fx[i+2]),Float(fx[i+3])))
        }
        data.append(b)
        return data
    }
    // Nothing on stage but instruments that paint the whole frame.
    var visualOnly:Bool {cast.visualOnly}
}

final class Helix {
    static let engine:Helix? = {
        do{return try Helix()}catch{print("Helix shader error",error);return nil}
    }()
    let wind:MTLRenderPipelineState,hub:MTLRenderPipelineState,optics:MTLComputePipelineState
    let nearest:MTLDepthStencilState,visible:MTLDepthStencilState
    let lattice:MTLRenderPipelineState,spread:MTLComputePipelineState,radiance:MTLComputePipelineState
    init() throws {
        guard let shared=Gpu.shared else{throw Problem("Missing Metal support")}
        let gpu=shared.device
        // The two shader files are independent. Compile them side by side.
        var built=[Result<MTLLibrary,Error>?](repeating:nil,count:2)
        let gate=NSLock()
        DispatchQueue.concurrentPerform(iterations:2){i in
            let result=Result{try shared.library(["Helix","Lattice"][i])}
            gate.withLock{built[i]=result}
        }
        let lib=try built[0]!.get(),second=try built[1]!.get()
        let d=MTLRenderPipelineDescriptor()
        d.vertexFunction=lib.makeFunction(name:"wind")
        d.fragmentFunction=lib.makeFunction(name:"enamel")
        let color=d.colorAttachments[0]!
        color.pixelFormat = .rgba16Float;color.isBlendingEnabled=true
        color.sourceRGBBlendFactor = .sourceAlpha;color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        d.depthAttachmentPixelFormat = .depth32Float
        wind=try gpu.makeRenderPipelineState(descriptor:d)
        d.vertexFunction=lib.makeFunction(name:"hub");color.isBlendingEnabled=false
        hub=try gpu.makeRenderPipelineState(descriptor:d)
        func depth(_ write:Bool)->MTLDepthStencilState {
            let d=MTLDepthStencilDescriptor();d.depthCompareFunction = .greater;d.isDepthWriteEnabled=write
            return gpu.makeDepthStencilState(descriptor:d)!
        }
        nearest=depth(true);visible=depth(false)
        d.depthAttachmentPixelFormat = .invalid
        optics=try gpu.makeComputePipelineState(function:lib.makeFunction(name:"optics")!)
        d.vertexFunction=second.makeFunction(name:"screenQuad")
        d.fragmentFunction=second.makeFunction(name:"lattice")
        lattice=try gpu.makeRenderPipelineState(descriptor:d)
        spread=try gpu.makeComputePipelineState(function:second.makeFunction(name:"spread")!)
        radiance=try gpu.makeComputePipelineState(function:second.makeFunction(name:"radiance")!)
    }
    func encode(_ take:Take,_ data:[SIMD4<Float>],symmetry:Bool,_ base:MTLTexture?,_ out:MTLTexture) {
        // A quarter of the lattice is enough to know all of it.
        let n=out.width,wide=symmetry ? (n*3/2+1)/2:n*3/2,fine=take.light(wide,.ink),low=take.light(n/3),soft=take.light(n/3)
        var values=data;values[4].z=base==nil ? 0:1
        values[4].w=Float(symmetry ? 2*wide:wide)
        let depth=symmetry ? nil:take.light(wide,.passing,.depth32Float)
        take.render([fine],clear:MTLClearColorMake(0,0,0,1),depth:depth) {raster in
            values.withUnsafeBytes{
                if symmetry {raster.setFragmentBytes($0.baseAddress!,length:$0.count,index:0)}
                else{raster.setVertexBytes($0.baseAddress!,length:$0.count,index:0)}
            }
            if symmetry {
                raster.setRenderPipelineState(lattice)
                raster.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
                return
            }
            raster.setRenderPipelineState(hub);raster.setDepthStencilState(nearest)
            raster.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:12,instanceCount:513*8)
            raster.setRenderPipelineState(wind);raster.setDepthStencilState(visible)
            raster.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:4,instanceCount:513*8)
        }
        if let depth {take.done(depth)}
        if symmetry {take.compute(spread,[low,fine])}else{take.shrink(fine,low)}
        take.blur(4,low,soft)
        take.compute(symmetry ? radiance:optics,[out,fine,soft,base ?? fine],values)
        take.done(fine,low,soft)
    }
}

extension Project {
    static func helixDemo()->Project {
        var p=Project()
        p.name="Helix";p.tempo=128;p.bars=8;p.version=2
        for r in 0..<3 {p.tracks[r].mute=true}
        var notes=[Pitch]()
        func note(_ effect:Int,_ beat:Double,_ length:Double,_ v:Double=1){
            notes.append(Pitch(pitch:60+effect,start:beat,duration:length,velocity:v))
        }
        for bar in 0..<8 {
            let t=Double(bar*4)
            note(0,t,0.23,0.84);note(0,t+1.5,0.23,0.49);note(0,t+2.5,0.25,0.73)
            note(11,t+1,0.17,0.84);note(11,t+3,0.18,0.91)
        }
        note(9,0,1.65,0.5);note(1,1,2.33,0.48);note(5,2.5,1.31,0.8)
        note(7,4,3.7);note(4,4.25,2.35);note(10,6,2.34,0.8)
        note(6,8,3.38);note(10,8,3.6);note(1,9,1.6,0.55)
        note(3,12,3.25);note(5,12.5,2.4,0.7);note(9,13.5,1.85)
        note(2,16,7.7);note(8,16,4.77);note(1,16,1.45,0.66)
        note(5,18.5,1.29,0.92);note(10,20.5,1.14,0.68);note(9,22,2)
        note(4,24,1.48,0.62);note(7,24,3.3);note(1,25,2.2,0.38)
        note(3,28,1.62);note(10,28,2.1,0.58);note(5,30,0.82,0.46)
        p.tracks.append(Track(name:"Helix",color:4,instrument:helixID,volume:1,midi:Part(notes:notes.sorted{$0.start<$1.start},sound:-1)))
        p.makeStack([.lane(0),.lane(1),.lane(2)],name:"Drum kit")
        p.place(.lane(3),in:nil,at:0)
        return p
    }
    static func latticeDemo()->Project {
        var p=Project.helixDemo()
        p.name="Lattice";p.tracks[3].name="Lattice";p.tracks[3].color=0;p.tracks[3].instrument=latticeID
        var notes=[Pitch]()
        func note(_ j:Int,_ t:Double,_ d:Double,_ v:Double=1) {
            notes.append(Pitch(pitch:60+j,start:t,duration:d,velocity:v))
        }
        for bar in 0..<8 {
            let b=Double(bar)*4
            for i in [0.0,1.5,2.0,3.75] {note(0,b+i,0.16,i==0 ? 0.86:0.39)}
            note(11,b+1,0.18,0.7);note(11,b+3,0.23,0.62)
        }
        note(7,0,1.68,0.73);note(1,2,1.5,0.82)
        note(2,4,3.8);note(10,5,1.74,0.53)
        note(3,8,3.8);note(7,9,2.64);note(9,10,1.66,0.74)
        note(4,12,3.7);note(8,14,1.7,0.76)
        note(6,16,3.66);note(5,17.5,1.56,0.50)
        note(2,20,3.81);note(1,21,1.52);note(3,22,1.80)
        note(10,24,3.75);note(4,24,1.82);note(7,26,1.72);note(5,26,1.56)
        note(9,28,1.38,0.69);note(1,28.75,1.13);note(2,29.5,1.67)
        p.tracks[3].midi?.notes=notes.sorted{$0.start<$1.start}
        return p
    }
}

func checkHelix() throws {
    guard Helix.engine != nil else{throw Problem("Helix shader not ready")}
    let symmetry=CommandLine.arguments.contains("--lattice")
    let demo=(symmetry ? Project.latticeDemo():Project.helixDemo()).forEditing()
    try demo.validate()
    let scene=Scene(demo)
    precondition(scene.notes.isEmpty && scene.synthNotes([]).isEmpty)
    var mapped=demo
    mapped.tracks[3].shapeMap=[32:4,51:10,79:12]
    mapped.tracks[3].midi?.notes=[]
    let hits=[32,51,79].map{Pitch(pitch:$0,start:1,duration:1,velocity:0.8)}
    let data=Scene(mapped).visualData(mapped.tracks[3].instrument,1.5,[mapped.tracks[3].midi!.id:hits],[:])!
    precondition(data[2].x==0.8 && data[3].z==0.8 && data[2].w==0)
    if symmetry {
        let n=420
        for t in [0.73,5.32,10.5,13.5,17.8] {
            let pixels=Array(scene.render(t,size:n).dataProvider!.data! as Data)
            var error=0,light=0
            for y in 0..<n {for x in 0..<n {for c in 0..<3 {
                let v=Int(pixels[4*(n*y+x)+c])
                light+=v
                error+=abs(v-Int(pixels[4*(n*y+n-1-x)+c]))
                error+=abs(v-Int(pixels[4*(n*(n-1-y)+x)+c]))
            }}}
            let mean=Double(error)/Double(6*n*n)
            print("Mirror check",t,"mean channel error",mean)
            precondition(light>n*n*4 && mean<3)
        }
    }
    let serial=try JSONEncoder().encode(demo)
    try serial.write(to:URL(fileURLWithPath:"build/"+demo.name+".cabin"))
    let loaded=try JSONDecoder().decode(Project.self,from:serial)
    precondition(loaded==demo)
    for (j,t) in [0.0,1.82,4.81,8.72,12.72,16.42,19.26,22.58,25.3,28.71].enumerated() {
        try png(scene.render(t,size:840),"build/"+demo.name+"\(j).png")
    }
    let start=ProcessInfo.processInfo.systemUptime
    for i in 0..<120 {autoreleasepool{_ = scene.render(Double(i)/4,size:720)}}
    print(demo.name,"fps including readback",120/(ProcessInfo.processInfo.systemUptime-start))
    if CommandLine.arguments.contains("--movie") {
        try Movie().write(scene,nil,to:URL(fileURLWithPath:"build/"+demo.name+".mp4")){_ in}
    }
}

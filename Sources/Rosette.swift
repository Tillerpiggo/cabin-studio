import AppKit
import Metal
import MetalPerformanceShaders
import CoreMIDI

// Rosette is a drawing machine played from a drum kit. Every hit puts one
// gear-and-pen figure on the sheet at once. The page is a pure function of the
// notes behind the playhead, so scrubbing, playback and export agree.
let rosetteID=11
let rosetteNames=["Rosette","Star","Stroke","Echo","Beads","Ripple","Trefoil","Quintet","Garland","New sheet","Weave","Gold","Off"]
// Pads follow the General MIDI drum keys, one per drum.
let rosetteKeys=[36,38,37,39,42,46,43,47,50,49,51,56]
let rosetteDrums=["Kick","Snare","Stick","Clap","Hat","Open","Tom L","Tom M","Tom H","Crash","Ride","Bell"]
func rosetteEffect(_ key:Int)->Int {
    switch key {
    case 35,36:return 0
    case 38,40:return 1
    case 37:return 2
    case 39:return 3
    case 42,44:return 4
    case 46:return 5
    case 41,43:return 6
    case 45,47:return 7
    case 48,50:return 8
    case 49,52,55,57:return 9
    case 51,59:return 10
    case 53,54,56:return 11
    default:return key%12
    }
}
extension Track {
    func defaultEffect(_ key:Int)->Int {instrument==loomID ? loomEffect(key):drumPads ? rosetteEffect(key):key%12}
    // The key each of the twelve on-screen pads plays.
    func padKey(_ i:Int)->Int {drumPads ? rosetteKeys[i]:48+12*octave+i}
    func padIndex(_ key:Int)->Int? {(0..<12).first{padKey($0)==key}}
}
// A live strike keeps a serial number in the last two bytes of its id. It has
// no place on the timeline while the transport is stopped, and it needs a gear
// that differs from the strike before it.
func strikeID(_ serial:Int)->UUID {
    var b=UUID().uuid
    b.14=UInt8((serial>>8)&255);b.15=UInt8(serial&255)
    return UUID(uuid:b)
}

private struct Strike {
    var kind:Int,age:Double,v:Double,seed:Int,phase:Double,life:Double,lane:Track,gain:Double,live=false
    var present:Double {
        let x=clamp((life-age)/min(1.5,life*0.4),0,1)
        return x*x*(3-2*x)
    }
}
struct RosetteFigure {
    var place=SIMD4<Float>(0,0,1,0),gear=SIMD4<Float>(96,36,3,1),pens=SIMD4<Float>(0.5,0.9,0,1)
    var nib=SIMD4<Float>(0.002,1,0,0),inkA=SIMD4<Float>(0,0,0,1),inkB=SIMD4<Float>(0,0,0,0),draw=SIMD4<Float>(1,0,400,0)
}
struct RosetteSpatter {var place:SIMD4<Float>,ink:SIMD4<Float>,state:SIMD4<Float>}
struct RosettePage {
    var figures=[RosetteFigure](),specks=[(RosetteSpatter,Int)]()
    var uniforms=[SIMD4<Float>](repeating:.zero,count:4)
}

// Five inks each: deep, hot, cool, warm, accent. The voice color picks the
// first set and every New sheet strike moves to the next.
private let inkSets:[[Int]]=[
    [0x1f35c4,0xf5402c,0x008f9c,0xffa51f,0x8a2be0],
    [0x8d1458,0xff5a1f,0x1667c9,0xffb52e,0x008a78],
    [0x0a6a55,0xf2386b,0x243a9e,0xf0a010,0x00a2d4],
    [0xc2185b,0x2340c8,0x7b2fd0,0xff7a2f,0x00907f],
    [0x4a25b8,0xff3f6e,0x0090c4,0xff9d2e,0x12936a],
    [0x9a4a08,0x0a53b8,0xc8263a,0xf0a800,0x2a7a4b],
    [0x20242e,0xe8261f,0x3d5a80,0xd99a2b,0x0a8fa0]]
private let creams=[0xf6efe1,0xf7ebe3,0xeef0e6,0xf5e9ea,0xeeedf2,0xf3efdc,0xf3f1ec]
private let indigos=[0x141b45,0x231744,0x0c2a40,0x321436,0x1c1650,0x2c1b2e,0x162236]
private let onyxes=[0x111216,0x171215,0x0f1616,0x17121a,0x121320,0x18150f,0x151618]
private func tint(_ c:Int)->SIMD3<Double> {SIMD3(Double(c>>16),Double((c>>8)&255),Double(c&255))/255}
private func absorb(_ c:Int)->SIMD3<Float> {
    let t=tint(c)
    return SIMD3(Float(-log(max(0.012,pow(t.x,2.2)))),Float(-log(max(0.012,pow(t.y,2.2)))),Float(-log(max(0.012,pow(t.z,2.2)))))
}
// Real ring and wheel tooth counts, with the span of pen holes that suits each.
private let bloomGears:[(Int,Int,Double,Double)]=[
    (105,80,0.52,0.98),(96,60,0.40,0.96),(105,75,0.30,0.92),(96,56,0.48,0.97),(144,80,0.36,0.95),
    (105,56,0.55,0.98),(96,84,0.62,0.98),(96,52,0.60,0.99),(105,63,0.34,0.93),(150,84,0.58,0.98),
    (96,36,0.42,0.98),(105,45,0.40,0.99)]
private let starGears:[(Int,Int)]=[(105,42),(96,36),(105,45),(144,64),(96,40),(105,40)]

private func gcd(_ a:Int,_ b:Int)->Int {b==0 ? a:gcd(b,a%b)}
private func out(_ x:Double)->Double {1-exp(-max(0,x))}
// A gear tooth dropping into place: quick, one small overshoot, then still.
private func click(_ age:Double)->Double {age<=0 ? 0:1-exp(-11*age)*cos(15*age)}

extension Scene {
    func rosettePage(_ t:Double,_ midi:[UUID:[Pitch]],_ pads:[Int:[Pitch]])->RosettePage? {
        var strikes=[Strike](),starts=[[Double]](repeating:[],count:12)
        var first:Track?
        let lives=[12.0,7,3,2.6,4,2.6,6,6,6,16,6,5]
        var raw=[(Int,Double,Double,Pitch,Track,Double)](),live=[(Int,Double,Pitch,Track,Double)]()
        for (r,source) in project.tracks.enumerated() where source.instrument==rosetteID && project.enabled(r) && source.volume>0 {
            let lane=source.animated(t)
            first=first ?? lane
            let strength=lane.height*lane.value(t)
            guard strength>0.001 else{continue}
            let playing=lane.midi.flatMap{midi[$0.id]} ?? []
            let notes=lane.midi?.notes ?? (r<3 ? lane.drumNotes(r):[])
            for n in notes where n.start<project.length {
                let j=lane.effect(n.pitch)
                guard j<12 else{continue}
                starts[j].append(n.start)
                if playing.contains(where:{$0.id==n.id}) {continue}
                var age=t-n.start
                if age<0 && project.looping {age+=project.length}
                while age>=0 && age<16 {
                    raw.append((j,age,n.velocity,n,lane,strength))
                    if !project.looping {break}
                    age+=project.length
                }
            }
            for n in playing+(pads[r] ?? []) {
                let j=lane.effect(n.pitch)
                if j<12 {live.append((j,max(0,t-n.start),n,lane,strength))}
            }
        }
        guard let first else{return nil}
        for j in 0..<12 {starts[j].sort()}
        // Order within the song chooses the gear, so neighbors always differ.
        func rank(_ j:Int,_ start:Double)->Int {
            var lo=0,hi=starts[j].count
            while lo<hi {let m=(lo+hi)/2;if starts[j][m]<start {lo=m+1}else{hi=m}}
            return lo
        }
        for (j,age,v,n,lane,strength) in raw where age<lives[j] {
            strikes.append(Strike(kind:j,age:age,v:v,seed:rank(j,n.start),phase:n.start/4-floor(n.start/4),life:lives[j],lane:lane,gain:strength))
        }
        for (j,age,n,lane,strength) in live {
            let b=n.id.uuid,serial=Int(b.14)*256+Int(b.15)
            // Released live notes leave the editor after six beats.
            // A previewed note keeps the gear and rim position it has in the song.
            let beat=placed[n.id]
            strikes.append(Strike(kind:j,age:age,v:n.velocity,seed:beat.map{rank(j,$0)} ?? serial,
                                  phase:beat.map{$0/4-floor($0/4)} ?? Double(serial%16)/16,life:min(6,lives[j]),lane:lane,gain:strength,live:true))
        }
        strikes.sort{$0.age>$1.age}

        // Influence of later strikes. Each fades with its source, so expiring
        // live hits hand the page back without a jump.
        func since(_ kind:Int,_ age:Double,_ f:(Double)->Double)->Double {
            strikes.reduce(0){$1.kind==kind && $1.age<age-1e-9 ? $0+f($1.age)*$1.present:$0}
        }
        let base=first.color
        let crashes=strikes.filter{$0.kind==9},crash=crashes.last
        // Sheets used up to a point in the arrangement. A loop carries on from
        // the last sheet of the previous pass.
        func sheets(_ time:Double)->Int {
            let x=time<0 && project.looping ? time+project.length:time,i=rank(9,x+1e-6)
            return i==0 && project.looping ? starts[9].count:i
        }
        // Which set of inks was on the desk when a strike landed.
        func inks(_ s:Strike)->[SIMD3<Float>] {
            let c=strikes.last{$0.kind==9 && $0.age>=s.age-1e-9}
            let i=c.map{$0.seed+1} ?? sheets(s.live ? t:t-s.age)
            return inkSets[(base+i)%inkSets.count].map(absorb)
        }
        let before=base+(crash.map{c in
            c.live ? (crashes.dropLast().last.map{$0.seed+1} ?? sheets(t)):sheets(t-c.age-1e-4)
        } ?? sheets(t))
        let after=crash.map{base+$0.seed+1} ?? before

        var page=RosettePage(),leaf=[RosetteFigure]()
        func figure(_ s:Strike,_ gears:(Int,Int),epi:Bool=false,holes:(Double,Double),pens:Int,fan:Double=0,
                    scale:Double,rotation:Double,nib:Double,burst:Double=2.4,alpha:Double,a:SIMD3<Float>,b:SIMD3<Float>,
                    center:(Double,Double)=(0,0),copies:Int=1,orbit:Double=0,orbitTurn:Double=0,foil:Double=0,
                    pace:Double=0.36,delay:Double=0) {
            let age=s.age-delay
            guard age>=0,alpha>0.004 else{return}
            let g=gcd(gears.0,gears.1),lobes=gears.0/g,turns=gears.1/g
            let ring=Double(gears.0),wheel=Double(gears.1),hole=max(holes.0,holes.1)
            let outer=epi ? ring+wheel*(1+hole):ring-wheel+hole*wheel
            // Land bold with a third already on paper. The pens then run round,
            // fan apart from one line into lace, and dry to a hairline.
            let run=min(1,age/pace),drawn=0.34+0.66*(1-pow(1-run,3))
            let spread=out(age*7)
            let dirt=Double(s.lane.width)
            var f=RosetteFigure()
            f.place=SIMD4(Float(center.0),Float(center.1),Float(scale*(1+0.10*exp(-age*9))),Float(rotation))
            f.gear=SIMD4(Float(ring),Float(epi ? -wheel:wheel),Float(turns),Float(outer))
            let middle=(holes.0+holes.1)/2,lace=0.35+0.65*s.lane.gap
            let half=(holes.1-holes.0)/2*spread*min(lace,1.15)
            f.pens=SIMD4(Float(middle-half),Float(epi ? middle+half:min(0.995,middle+half)),Float(fan*spread*lace*(1+0.05*age*s.lane.drive)),Float(pens))
            f.nib=SIMD4(Float(nib*dirt*(1+burst*exp(-age*5.5))),Float(alpha),Float(exp(-age*1.5)),Float(foil))
            f.inkA=SIMD4(a,Float(copies));f.inkB=SIMD4(b,Float(orbit))
            f.draw=SIMD4(Float(drawn),Float(orbitTurn),Float(min(5400,max(240,lobes*46,turns*190))),0)
            if foil>0 {leaf.append(f)}else{page.figures.append(f)}
        }
        for s in strikes {
            let c=inks(s),v=s.v,size=0.55+0.45*min(1.6,s.gain),age=s.age
            let motion=s.lane.drive*age
            // A new sheet throws everything before it off the page.
            let swept=since(9,age){out($0*9)},thrown=since(9,age){out($0*4)}
            var alpha=s.present*s.lane.volume*(0.58+0.42*v)*max(0,1-swept)
            let push=1+0.55*thrown
            let ratchet=since(1,age,click)*tau/20
            func rest(_ kind:Int,_ keep:Double)->Double {
                let k=since(kind,age){out($0*6)}
                return pow(keep,k)*max(0,1-k*0.17)
            }
            switch s.kind {
            case 0:
                let g=bloomGears[(s.seed*5)%bloomGears.count],lobes=Double(g.0/gcd(g.0,g.1))
                let later=since(0,age){out($0*7)}
                alpha*=rest(0,0.50)
                let pair=[(0,2),(4,1),(2,0),(1,3)][s.seed%4]
                figure(s,(g.0,g.1),holes:(g.2,g.3),pens:12,fan:tau/lobes*0.62,scale:(0.55+0.13*v)*size*push*(1+0.17*min(3,later)),
                       rotation:Double(s.seed)*2.39996+0.10*motion+ratchet,nib:0.00215,burst:3.4*v,alpha:alpha,a:c[pair.0],b:c[pair.1])
                if alpha>0.02 {
                    page.specks.append((RosetteSpatter(place:SIMD4(0,0,Float((0.62+0.34*v)*push),Float(s.seed%97)+0.5),
                        ink:SIMD4(c[pair.0],Float(alpha*0.85)),
                        state:SIMD4(Float(out(age*16)),Float(exp(-age*1.5)),Float(0.0105*size),0)),Int(6+16*v*v)))
                }
            case 1:
                let g=starGears[s.seed%starGears.count]
                alpha*=rest(1,0.34)
                figure(s,g,holes:(0.60,0.985),pens:7,fan:tau*0.006,scale:(0.62+0.19*v)*size*push*(1+0.05*out(age*1.4)),
                       rotation:Double(s.seed)*tau/14-0.05*motion+0.22*exp(-age*8),nib:0.0032,burst:3.2*v,alpha:alpha,a:c[1],b:c[3],pace:0.24)
            case 2:
                figure(s,[(96,64),(105,70),(96,72)][s.seed%3],holes:(0.72,0.72),pens:1,scale:0.72*size*push,
                       rotation:Double(s.seed)*2.39996+0.16*motion,nib:0.0082*(0.6+0.4*v),burst:1.1,alpha:alpha*0.92,a:c[4],b:c[4],pace:0.5)
            case 3:
                // Three misregistered passes over whichever rosette is showing.
                let host=strikes.last{$0.kind==0 && $0.age>=age-1e-9}
                let k=host?.seed ?? s.seed
                let g=bloomGears[(k*5)%bloomGears.count],lobes=Double(g.0/gcd(g.0,g.1))
                for i in 0..<3 {
                    let d=Double(i)*0.075,lean=Double(i-1)
                    figure(s,(g.0,g.1),holes:(g.2+0.10,g.3-0.04),pens:3,fan:tau/lobes*0.18,scale:(0.70+0.055*Double(i))*size*push,
                           rotation:Double(k)*2.39996+ratchet+(lean*0.31+0.16)*tau/lobes+0.12*lean*motion,nib:0.0027,burst:2.4,
                           alpha:alpha*0.86,a:c[[1,4,3][i]],b:c[[3,2,1][i]],center:(0.016*lean,-0.012*lean),pace:0.22,delay:d)
                }
            case 4:
                // A bar of hats is a ring of beads. Each lands at its own beat.
                let angle=s.phase*tau,reach=(0.872+0.4*thrown)
                let big=(0.030+0.034*v)*size*(1+1.5*exp(-age*8))
                figure(s,[(105,42),(96,36),(96,60),(105,63)][s.seed%4],holes:(0.45,0.96),pens:3,fan:0.09,scale:big,
                       rotation:angle+0.55*motion,nib:0.0023,burst:1.6,alpha:min(1,alpha*1.15),a:c[v>0.8 ? 1:0],b:c[v>0.8 ? 3:2],
                       center:(reach*sin(angle),-reach*cos(angle)),pace:0.16)
            case 5:
                let grow=out(age*2.2)
                figure(s,(144,s.seed%2==0 ? 8:9),epi:true,holes:(1.2,4.6),pens:9,fan:tau/144*2.2,scale:(0.62+0.22*grow)*size*push,
                       rotation:0.22*motion+s.phase*tau,nib:0.0019,burst:2.8,alpha:alpha,a:c[2],b:c[4],pace:0.3)
            case 6,7,8:
                // Toms throw matched wheels out from the middle.
                let i=s.kind-6,copies=[3,5,8][i],fling=click(age*0.72)
                let g=[(105,75),(96,60),(105,63)][i],twist=since(s.kind,age,click)
                alpha*=rest(s.kind,0.32)
                figure(s,g,holes:(0.38,0.95),pens:[9,7,5][i],fan:tau/12*0.5,scale:[0.335,0.225,0.142][i]*(0.8+0.2*v)*size*push,
                       rotation:-0.28*motion+Double(s.seed)*0.7,nib:[0.0024,0.0022,0.0020][i],burst:2.7*v,alpha:alpha,
                       a:c[[2,4,3][i]],b:c[[0,1,1][i]],copies:copies,orbit:[0.44,0.565,0.70][i]*max(0,fling)*push,
                       orbitTurn:Double(s.seed)*tau/Double(copies*2)+0.09*motion*(i==1 ? -1:1)+twist*tau/Double(copies*4),pace:0.28)
            case 9:
                // The full-bleed lathe work stays behind as a watermark.
                let settle=0.065+0.935*exp(-age*2.1)
                alpha=s.present*s.lane.volume*(0.7+0.3*v)*max(0,1-swept)*settle
                let grow=1.02+0.52*out(age*3.2)
                figure(s,(150,84),holes:(0.40,0.98),pens:11,fan:tau/25*0.9,scale:grow*size,rotation:0.05*motion+Double(s.seed),
                       nib:0.0026,burst:2.6*v,alpha:alpha,a:c[1],b:c[3],pace:0.42)
                figure(s,(105,80),holes:(0.30,0.98),pens:9,fan:-tau/21*0.9,scale:grow*1.05*size,rotation:-0.07*motion,
                       nib:0.0021,burst:2.0*v,alpha:alpha*0.9,a:c[4],b:c[2],pace:0.42)
                if age<8 {
                    page.specks.append((RosetteSpatter(place:SIMD4(0,0,1.35,Float(s.seed%89)+0.25),
                        ink:SIMD4(c[1],Float(alpha*0.9)),state:SIMD4(Float(out(age*11)),Float(exp(-age*1.4)),0.017,0)),Int(20+44*v)))
                }
            case 10:
                // Successive rides are threads in a single band of lathe work.
                alpha*=rest(10,0.74)
                figure(s,(150,52),holes:(0.30+0.05*Double(s.seed%3),0.36+0.05*Double(s.seed%3)),pens:2,fan:tau/75*0.5,
                       scale:0.865*size*push,rotation:Double(s.seed)*tau/75*0.236+0.045*motion*(s.seed%2==0 ? 1:-1),nib:0.00115,burst:3.6*v,
                       alpha:alpha*0.62,a:c[s.seed%2==0 ? 0:4],b:c[2],pace:0.30)
            default:
                figure(s,[(96,80),(105,84),(96,56)][s.seed%3],holes:(0.35,0.95),pens:9,fan:0.22,scale:(0.155+0.05*v)*size*push,
                       rotation:0.4*motion+Double(s.seed)*0.9,nib:0.0030,burst:2.0,alpha:alpha,a:c[3],b:c[3],foil:1,pace:0.2)
            }
        }
        // Foil is laid on last, over the ink.
        page.figures+=leaf
        let papers=[creams,indigos,onyxes][clamp(first.helixMode ?? 0,0,2)]
        func sheet(_ i:Int)->SIMD3<Float> {let c=tint(papers[i%papers.count]);return SIMD3(Float(c.x),Float(c.y),Float(c.z))}
        let old=sheet(before),next=sheet(after),hold=crash.map{$0.life<16 ? $0.present:1} ?? 1
        let kick=strikes.last{$0.kind==0},hit=kick.map{0.026*$0.v*exp(-$0.age*8)*$0.present} ?? 0
        let slam=crash.map{0.05*$0.v*exp(-$0.age*6)*$0.present} ?? 0
        page.uniforms[0]=SIMD4(Float(t/4-floor(t/4)),0,0,Float(1+hit+slam))
        page.uniforms[1]=SIMD4(old,(first.helixMode ?? 0)==0 ? 0:1)
        let wipe=crash.map{2.4*(0.10+0.90*out($0.age*7))} ?? 0
        page.uniforms[2]=SIMD4(old+(next-old)*Float(hold),Float(wipe))
        page.uniforms[3]=SIMD4(0,1,0,0)
        return page
    }
}

final class Rosette {
    static let engine:Rosette? = {
        do{return try Rosette()}catch{print("Rosette shader error",error);return nil}
    }()
    let device:MTLDevice,queue:MTLCommandQueue
    let trace:MTLRenderPipelineState,fling:MTLRenderPipelineState,press:MTLComputePipelineState
    let shrink:MPSImageBilinearScale,blur:MPSImageGaussianBlur
    private let lock=NSLock()
    private var store=[Int:[[MTLTexture]]]()
    init() throws {
        guard let gpu=MTLCreateSystemDefaultDevice(),let q=gpu.makeCommandQueue(),
              let url=Bundle.main.url(forResource:"Rosette",withExtension:"metal") else{throw Problem("Missing Rosette Metal support")}
        device=gpu;queue=q
        let lib=try gpu.makeLibrary(source:String(contentsOf:url,encoding:.utf8),options:nil)
        func pipeline(_ v:String,_ f:String)throws->MTLRenderPipelineState {
            let d=MTLRenderPipelineDescriptor()
            d.vertexFunction=lib.makeFunction(name:v);d.fragmentFunction=lib.makeFunction(name:f)
            for i in 0..<2 {
                let c=d.colorAttachments[i]!
                c.pixelFormat=i==0 ? .rgba16Float:.rg16Float
                c.isBlendingEnabled=true
                c.sourceRGBBlendFactor = .one;c.destinationRGBBlendFactor = .oneMinusSourceAlpha
                c.sourceAlphaBlendFactor = .one;c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try gpu.makeRenderPipelineState(descriptor:d)
        }
        trace=try pipeline("trace","nib");fling=try pipeline("fling","speck")
        press=try gpu.makeComputePipelineState(function:lib.makeFunction(name:"press")!)
        shrink=MPSImageBilinearScale(device:gpu)
        blur=MPSImageGaussianBlur(device:gpu,sigma:5)
    }
    private func targets(_ n:Int)->[MTLTexture] {
        if let existing=store[n]?.popLast() {return existing}
        func texture(_ size:Int,_ format:MTLPixelFormat)->MTLTexture {
            let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:format,width:size,height:size,mipmapped:false)
            d.storageMode=format == .bgra8Unorm ? .shared:.private
            d.usage=[.renderTarget,.shaderRead,.shaderWrite]
            return device.makeTexture(descriptor:d)!
        }
        let fine=n*3/2
        return [texture(fine,.rgba16Float),texture(fine,.rg16Float),texture(n/3,.rgba16Float),texture(n/3,.rgba16Float),
                texture(n,.bgra8Unorm),texture(n,.bgra8Unorm)]
    }
    @discardableResult
    func draw(_ page:RosettePage,_ ctx:CGContext?,_ mixed:Bool=false,output:MTLTexture?=nil)->Bool {
        autoreleasepool {
            let n=output?.width ?? ctx!.width,t=lock.withLock{targets(n)},area=MTLRegionMake2D(0,0,n,n)
            defer{lock.withLock{store[n,default:[]].append(t)}}
            if mixed,let ctx {
                ctx.flush()
                t[4].replace(region:area,mipmapLevel:0,withBytes:ctx.data!,bytesPerRow:ctx.bytesPerRow)
            }
            var u=page.uniforms
            u[0].y=Float(n);u[0].z=mixed ? 1:0
            lock.lock()
            let cmd=queue.makeCommandBuffer()!,pass=MTLRenderPassDescriptor()
            for i in 0..<2 {
                let a=pass.colorAttachments[i]!
                a.texture=t[i];a.loadAction = .clear;a.storeAction = .store
                a.clearColor=MTLClearColorMake(0,0,0,0)
            }
            let pen=cmd.makeRenderCommandEncoder(descriptor:pass)!
            pen.setRenderPipelineState(trace)
            for figure in page.figures {
                var f=figure
                f.draw.w=Float(t[0].width)
                // Hairlines keep their weight on a small stage.
                f.nib.x=max(f.nib.x,1.05/Float(t[0].width))
                pen.setVertexBytes(&f,length:MemoryLayout<RosetteFigure>.stride,index:0)
                pen.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:2*(Int(f.draw.z)+1),instanceCount:Int(f.pens.w*f.inkA.w))
            }
            pen.setRenderPipelineState(fling)
            for (spatter,count) in page.specks {
                var s=spatter
                pen.setVertexBytes(&s,length:MemoryLayout<RosetteSpatter>.stride,index:0)
                pen.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:4,instanceCount:count)
            }
            pen.endEncoding()
            shrink.encode(commandBuffer:cmd,sourceTexture:t[0],destinationTexture:t[2])
            blur.encode(commandBuffer:cmd,sourceTexture:t[2],destinationTexture:t[3])
            let film=cmd.makeComputeCommandEncoder()!
            film.setComputePipelineState(press)
            for (i,image) in [output ?? t[5],t[0],t[1],t[3],t[4]].enumerated() {film.setTexture(image,index:i)}
            u.withUnsafeBytes{film.setBytes($0.baseAddress!,length:$0.count,index:0)}
            film.dispatchThreads(MTLSize(width:n,height:n,depth:1),threadsPerThreadgroup:MTLSize(width:16,height:8,depth:1))
            film.endEncoding()
            cmd.commit();lock.unlock();cmd.waitUntilCompleted()
            if let error=cmd.error {print("Rosette",error);return false}
            if let ctx {t[5].getBytes(ctx.data!,bytesPerRow:ctx.bytesPerRow,from:area,mipmapLevel:0)}
            return true
        }
    }
}

extension Project {
    var usesRosette:Bool {tracks.indices.contains{tracks[$0].instrument==rosetteID && enabled($0) && tracks[$0].volume>0}}
    var allRosette:Bool {usesRosette && tracks.indices.allSatisfy{tracks[$0].instrument==rosetteID || !enabled($0) || tracks[$0].volume==0}}
    static func rosetteDemo()->Project {
        var p=Project()
        p.name="Rosette";p.tempo=108;p.bars=8;p.version=2
        for r in 0..<3 {p.tracks[r].mute=true}
        var notes=[Pitch]()
        func hit(_ key:Int,_ bar:Int,_ beats:[Double],_ v:Double=1) {
            for b in beats {notes.append(Pitch(pitch:key,start:Double(bar*4)+b,duration:0.2,velocity:v))}
        }
        for bar in 0..<8 {
            let fill=bar==3 || bar==7
            hit(36,bar,bar%2==0 ? [0,1.5,2.5]:[0,0.75,2.5],bar%2==0 ? 1:0.92)
            hit(38,bar,fill ? [1]:[1,3],0.96)
            if bar<4 {
                hit(42,bar,[0,1,2],0.92);hit(42,bar,[0.5,1.5,2.5,3],0.62);hit(42,bar,[1.75,3.25],0.4)
                if !fill {hit(46,bar,[3.5],0.8)}
            }else{
                hit(51,bar,[0,0.5,1,1.5,2,2.5,3,3.5],0.8)
                hit(42,bar,[1,3],0.7)
            }
        }
        hit(49,0,[0]);hit(49,4,[0])
        hit(37,1,[1.75],0.8);hit(39,2,[3],0.95);hit(56,1,[2],0.9);hit(56,5,[2],0.95)
        hit(50,3,[2,2.25],0.9);hit(47,3,[2.75,3],0.95);hit(43,3,[3.5])
        hit(39,5,[3],0.95);hit(39,6,[1],0.8);hit(37,6,[2.25],0.9);hit(56,6,[3.5],1)
        hit(43,7,[2]);hit(47,7,[2.5],0.95);hit(50,7,[3,3.25,3.5],0.9)
        p.tracks.append(Track(name:"Rosette",color:0,instrument:rosetteID,volume:1,midi:Part(notes:notes.sorted{$0.start<$1.start},sound:-1)))
        p.makeStack([.lane(0),.lane(1),.lane(2)],name:"Drum kit")
        p.place(.lane(3),in:nil,at:0)
        return p
    }
}

func checkRosette() throws {
    guard Rosette.engine != nil else{throw Problem("Rosette shader not ready")}
    let demo=Project.rosetteDemo().forEditing()
    try demo.validate()
    let scene=Scene(demo)
    precondition(scene.visualOnly && scene.notes.isEmpty && scene.synthNotes([]).isEmpty)
    for (i,key) in rosetteKeys.enumerated() {precondition(demo.tracks[3].effect(key)==i)}
    precondition((0...127).allSatisfy{(0..<12).contains(rosetteEffect($0))})
    func pixels(_ s:Scene,_ t:Double,_ midi:[UUID:[Pitch]]=[:])->[UInt8] {
        Array(s.render(t,size:360,midi:midi).dataProvider!.data! as Data)
    }
    func change(_ a:[UInt8],_ b:[UInt8])->Double {Double(zip(a,b).reduce(0){$0+abs(Int($1.0)-Int($1.1))})/Double(a.count)}
    // The same beat always gives the same page, whichever order it is asked for.
    let once=pixels(scene,9.13);_=pixels(scene,2)
    precondition(once==pixels(scene,9.13))
    // Every drum must change the page within one 60 Hz frame of landing.
    let frame=demo.tempo/3600
    var quiet=demo;quiet.tracks[3].midi?.notes=[]
    let blank=Scene(quiet),lane=quiet.tracks[3].midi!.id,empty=pixels(blank,1)
    for (i,key) in rosetteKeys.enumerated() {
        let hit=[lane:[Pitch(id:strikeID(3),pitch:key,start:1-frame,duration:frame,velocity:1)]]
        let d=change(empty,pixels(blank,1,hit))
        print(String(format:"%-6@ %-10@ first-frame change %.2f",rosetteDrums[i] as NSString,rosetteNames[i] as NSString,d))
        precondition(d>0.05)
        for (name,age) in [("a",0.04),("b",0.45)] {
            let part=[lane:[Pitch(id:strikeID(3),pitch:key,start:1-age,duration:0.1,velocity:1)]]
            try png(blank.render(1,size:480,midi:part),"build/RosetteHit\(i)\(name).png")
        }
    }
    // The loop point is a cut only where a drum lands on it.
    var soft=demo
    soft.tracks[3].midi?.notes.removeAll{$0.start.truncatingRemainder(dividingBy:32)==0}
    let seam=Scene(soft),jump=change(pixels(seam,31.9999),pixels(seam,0))
    print("Loop seam",jump);precondition(jump<0.6)
    // Existing drum lanes play it without remapping.
    var kit=Project.beat();for r in 0..<3 {kit.tracks[r].instrument=rosetteID}
    precondition(change(pixels(Scene(kit.forEditing()),0.1),empty)>1)
    let serial=try JSONEncoder().encode(demo)
    try serial.write(to:URL(fileURLWithPath:"build/Rosette.cabin"))
    let loaded=try JSONDecoder().decode(Project.self,from:serial)
    precondition(loaded==demo)
    for (j,t) in [0.03,0.4,1.06,2.9,7.05,11.2,15.6,16.05,22.3,30.9].enumerated() {
        try png(scene.render(t,size:1080),"build/Rosette\(j).png")
    }
    for mode in 1...2 {
        var q=demo;q.tracks[3].helixMode=mode
        try png(Scene(q).render(22.3,size:1080),"build/RosetteStock\(mode).png")
    }
    var layered=demo
    layered.tracks[0].mute=false;layered.tracks[0].loadDrums(0,[0:Hit(v:1),4:Hit(v:1)],layered.length)
    try png(Scene(layered).render(0.4,size:720),"build/RosetteLayered.png")
    let start=ProcessInfo.processInfo.systemUptime
    for i in 0..<180 {autoreleasepool{_ = scene.render(Double(i)/180*32,size:1080)}}
    print("Rosette fps at 1080 including readback",180/(ProcessInfo.processInfo.systemUptime-start))
    if CommandLine.arguments.contains("--movie") {
        try Movie().write(scene,nil,to:URL(fileURLWithPath:"build/Rosette.mp4")){_ in}
    }
    print("Rosette mapping, first-frame response, loop seam, drum lanes and saved project passed")
}

func rosetteUI(_ e:Editor,_ capture:(String)throws->Void)throws {
    e.saved=e.p;e.replace(.rosetteDemo());e.until=0
    let demo=e.p
    precondition(e.selected==3 && e.scene.visualOnly && e.p.allRosette)
    e.window?.setContentSize(NSSize(width:1440,height:950))
    e.seek(9.4);try capture("RosetteStudio")
    precondition(Set(e.effectPads.keys)==Set(rosetteKeys))
    let pad=e.zones.first{$0.help.hasPrefix("Strike X ·")}!
    pad.action(pad.rect.origin,true)
    precondition(e.held.first?.event.pitch==38)
    e.release("helixPad");e.seek(22.3)
    e.window?.setContentSize(NSSize(width:1024,height:704))
    try capture("RosetteSmall")
    e.window?.setContentSize(NSSize(width:1440,height:950))
    e.setEffect(36,9);precondition(e.p.tracks[3].effect(36)==9 && e.p.tracks[3].effect(35)==0)
    e.setEffect(36,0);precondition(e.p.tracks[3].shapeMap==nil)
    e.restore();e.restore();precondition(e.p==demo)

    // Live playback writes straight to the screen surface. It must match export.
    let plane=CAMetalLayer(),scene=e.scene,direct=DispatchSemaphore(value:0)
    plane.device=Rosette.engine!.device;plane.pixelFormat = .bgra8Unorm
    plane.framebufferOnly=false;plane.drawableSize=CGSize(width:480,height:480)
    var shown=[UInt8](repeating:0,count:480*480*4)
    DispatchQueue.global().async {
        if let d=scene.renderDirect(plane,9.4,480,[10,10,10],[:],[:]) {
            // Drawables are private to the GPU, so copy one out to compare.
            let gpu=Rosette.engine!,b=gpu.device.makeBuffer(length:shown.count,options:.storageModeShared)!
            let cmd=gpu.queue.makeCommandBuffer()!,copy=cmd.makeBlitCommandEncoder()!
            copy.copy(from:d.texture,sourceSlice:0,sourceLevel:0,sourceOrigin:MTLOrigin(),sourceSize:MTLSize(width:480,height:480,depth:1),
                      to:b,destinationOffset:0,destinationBytesPerRow:480*4,destinationBytesPerImage:shown.count)
            copy.endEncoding();cmd.commit();cmd.waitUntilCompleted()
            memcpy(&shown,b.contents(),shown.count)
        }
        direct.signal()
    }
    direct.wait()
    let still=scene.render(9.4,size:480).dataProvider!.data! as Data
    precondition(shown.contains{$0 != 0} && zip(shown,still).allSatisfy{abs(Int($0)-Int($1))<=1})

    // A virtual drum kit on channel 10, through CoreMIDI itself.
    var client=MIDIClientRef(),source=MIDIEndpointRef()
    precondition(MIDIClientCreate("Rosette test kit" as CFString,nil,nil,&client)==noErr)
    defer{MIDIClientDispose(client)}
    precondition(MIDISourceCreateWithProtocol(client,"Rosette test kit" as CFString,._1_0,&source)==noErr)
    func pump(_ s:Double,_ done:()->Bool){
        let end=Date().addingTimeInterval(s)
        while Date()<end && !done() {RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
    }
    func send(_ key:UInt32,_ velocity:UInt32) {
        var list=MIDIEventList()
        let packet=MIDIEventListInit(&list,._1_0)
        var word:UInt32=(velocity==0 ? 0x20890000:0x20990000)|key<<8|velocity
        _=MIDIEventListAdd(&list,MemoryLayout<MIDIEventList>.size,packet,0,1,&word)
        MIDIReceivedEventList(source,&list)
    }
    e.saved=e.p;e.replace(Project(name:"Untitled"));e.addHelix(rosetteID)
    precondition(e.low==35 && e.keyArea.height/e.pitchExtent>=9)
    pump(1.5){false}
    var serials=Set<Int>()
    for key in rosetteKeys {
        send(UInt32(key),110)
        pump(2){e.held.contains{$0.event.pitch==key}}
        guard let hit=e.held.first(where:{$0.event.pitch==key}) else{throw Problem("Virtual kit note \(key) did not arrive")}
        precondition(e.p.tracks[3].effect(key)==rosetteKeys.firstIndex(of:key))
        serials.insert(Int(hit.event.id.uuid.15))
        send(UInt32(key),0)
        pump(2){!e.held.contains{$0.event.pitch==key}}
        precondition(!e.held.contains{$0.event.pitch==key})
    }
    precondition(serials.count==12)
    try capture("RosetteLive")
    e.arm();send(36,120);pump(0.3){false};send(36,0);pump(0.2){false};send(38,90);pump(0.2){false};send(38,0);pump(0.2){false};e.stop()
    precondition(e.p.tracks[3].midi!.notes.map(\.pitch)==[36,38] && e.scene.synthNotes([]).isEmpty)
    try e.p.validate()
    // On the original kit lanes the drums keep their own pads and patterns.
    e.saved=e.p;e.replace(.beat());e.all=true;e.choose(rosetteID)
    e.trigger(1,1)
    precondition(e.flashes()[1]!.first!.pitch==38 && e.scene.notes.isEmpty)
    e.saved=e.p;e.replace(demo)
    print("Rosette UI, General MIDI pads, CoreMIDI kit input, recording, mapping and undo passed")
}

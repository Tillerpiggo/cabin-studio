import AppKit
import CryptoKit
import IOSurface
import Metal
import QuartzCore

// What a key does, shown before it is pressed. Each clip is a tiny project with
// one key in it, played once: pressed, held and let go.

// Everything about a lane that its clips depend on, and nothing else. Naming,
// muting or writing notes keeps them.
struct KeyLook:Codable,Equatable {
    var lane:Track,host:Track?=nil
    var row=3               // some instruments draw differently on each row
    var usual=[Int]()       // what the host of an effect mostly plays
}
private let laneID=UUID(uuidString:"00000000-0000-0000-0000-00000000C11A")!
private let hostID=UUID(uuidString:"00000000-0000-0000-0000-00000000C11B")!
extension Project {
    func keyLook(_ r:Int)->KeyLook {
        func plain(_ i:Int,_ id:UUID)->Track {
            var t=tracks[i]
            t.name="";t.mute=false;t.solo=false;t.hits=[:];t.envelope=[:];t.curves=nil
            t.parent=nil;t.laneOrder=nil;t.pan=nil;t.shapeMap=nil;t.host=nil
            t.extra?["octave"]=nil;if t.extra?.isEmpty==true {t.extra=nil}
            // The level says how much of it there is, not what it does.
            t.volume=t.isFX ? max(0.35,t.volume):1
            t.midi=Part(id:id,sound:-1)
            return t
        }
        func row(_ i:Int)->Int {tracks[i].visualFX ? 3:i<3 ? i:3+i%3}
        guard let h=hostIndex(r) else{return KeyLook(lane:plain(r,laneID),row:row(r))}
        var count=[Int:Int]()
        for n in tracks[h].midi?.notes ?? [] {count[n.pitch,default:0]+=1}
        let usual=count.sorted{($1.value,$0.key)<($0.value,$1.key)}.compactMap{tracks[h].action($0.key)}.reduce(into:[Int]()){if $0.count<2 && !$0.contains($1) {$0.append($1)}}
        return KeyLook(lane:plain(r,laneID),host:plain(h,hostID),row:row(h),usual:usual)
    }
}
extension Track {
    // What a key does: 128 times the effect plus a key to play it on, or nil for a
    // key that does nothing. Keys that do the same share a clip. Those of another
    // octave do, unless their name says that the octave matters.
    func action(_ pitch:Int)->Int? {
        if instrument==8 && bassSource==2 {return nil}
        guard visualFX else{return pitch}
        let j=effect(pitch),name=effectLabel(pitch)
        guard j<12 else{return nil}
        var lane=self
        func same(_ key:Int)->Bool {lane.shapeMap=[key:j];return lane.effectLabel(key)==name}
        let keys=[drumPads ? rosetteKeys[j]:60+j]+[48,72,84,96].map{$0+j}
        return 128*j+(keys.first(where:same) ?? pitch)
    }
}

// How much of the picture a clip shows. A key is too small for all of it, so each
// instrument is framed where it moves. The large clip beside a key has it all.
struct KeyFrame {
    private(set) var crop=R(x:0.04,y:0.04,width:0.92,height:0.92),light=1.0,size=240
    var aspect:Double {crop.width/crop.height}
    init(_ look:KeyLook,_ action:Int,large:Bool=false) {
        func center(_ half:Double,_ tall:Double=1) {crop=R(x:0.5-half,y:0.5-half*tall,width:2*half,height:2*half*tall)}
        let tr=look.host ?? look.lane,k=Double(look.row%3),room=look.host==nil ? 1.0:1.14
        // Thin lines and particles are drawn for a whole stage. On a key they
        // need more light.
        switch tr.instrument {
        case 0:crop=R(x:0,y:0.24,width:0.52,height:0.52)
        case 1:center(0.47);light=2
        case 2:center(min(0.5,(0.17+0.12*k)*1.3*room*room));light=2
        case 3:center(min(0.5,(0.17+0.12*k)*1.35*room*room));light=2
        case 4:center(0.4);light=2.5;size=480
        case 5:center(min(0.5,(0.17+0.12*k)*1.6*room*room));light=2
        case 6:center(0.42*room)
        case 7:crop=R(x:0,y:0.46,width:1,height:0.5)
        case 8:crop=R(x:0,y:0.42,width:1,height:0.5)
        case helixID:center(0.44*room,2.0/3)
        case rosetteID,loomID:center(0.44*room)
        case murmurID:center(0.48,2.0/3);light=3;size=480
        case masqueID,passageID:center(0.42*room,2.0/3)
        default:center(0.46)
        }
        if look.host != nil {
            // Copies spread over the whole stage.
            if [motionFX,tunnelFX,clonesFX].contains(look.lane.fx) {
                center(0.5,look.lane.fx==clonesFX ? 1:crop.height/crop.width)
                if light>1 {light=6;size=480}
            }
        }else if tr.instrument==rosetteID {
            // A closed hat is a dot at the rim, a cowbell a small star.
            if action/128==4 {crop=R(x:0.56,y:0,width:0.2,height:0.2)}
            if action/128==11 {center(0.2)}
        }
        if large {crop=R(x:0,y:0,width:1,height:1);size=480}
    }
}

// One clip on its way: what is played, and which moments to draw.
struct KeyScene {
    private(set) var scene:Scene
    let row:Int,event:Pitch,frame:KeyFrame
    let from=4.0,press=0.15,hold:Double,beats=2.0
    init(_ look:KeyLook,_ action:Int,large:Bool=false) {
        var p=Project(name:"Key",tempo:120,bars:8).forEditing()
        p.version=5;p.looping=false
        for r in p.tracks.indices {p.tracks[r].mute=true;p.tracks[r].midi?.notes=[]}
        func put(_ t:Track,_ r:Int) {
            while p.tracks.count<=r {p.tracks.append(Track(name:"",color:0,mute:true,midi:Part(sound:-1)))}
            p.tracks[r]=t
        }
        var lane=look.lane
        let j=action/128,key=action%128
        if lane.visualFX {lane.shapeMap=[key:j]}
        row=look.host==nil ? look.row:max(3,look.row+1)
        if var host=look.host {
            let usual=look.usual.isEmpty ? (host.visualFX ? [0,6].compactMap{host.action(host.padKey($0))}:[60,67]):look.usual
            if host.visualFX {host.shapeMap=Dictionary(usual.map{($0%128,$0/128)}){$1}}
            let notes=Self.tune(look.lane.fx,j,host,usual.isEmpty ? [60]:usual.map{$0%128})
            host.midi?.notes=notes
            put(host,look.row);lane.host=hostID
        }else if lane.instrument==passageID {
            // A choice only shows when it changes something, and in time.
            let kind=j/4,choice=j%4
            if lane.passageBase(kind)==choice {lane.set(passageKinds[kind],Double((choice+1)%4))}
            lane.set("morph",Double(min(2,lane.passageMorph)))
        }
        put(lane,row)
        scene=Scene(p)
        event=Pitch(id:strikeID(1),pitch:key,start:0,duration:0.25,velocity:0.95)
        frame=KeyFrame(look,action,large:large);hold=look.lane.instrument<6 ? 1.6:1.05
        // The night sky would only get brighter along with thin lines.
        if frame.light>1 {scene.nightly=false}
    }
    // What the host of effect `j` of a kind plays. Echo and Reverb need something
    // that comes and goes, the rest something that stays.
    private static func tune(_ fx:Int?,_ j:Int,_ host:Track,_ keys:[Int])->[Pitch] {
        func hits(_ count:Int,_ first:Double,_ step:Double,_ length:Double,_ keys:[Int])->[Pitch] {
            (0..<count).map{Pitch(pitch:keys[$0%keys.count],start:first+Double($0)*step,duration:length,velocity:0.9)}
        }
        let one=[keys[0]]
        if fx==echoFX || fx==reverbFX {
            // Ink piles up. One drawing is enough to repeat.
            if host.instrument==rosetteID {return hits(1,3.6,1,0.3,one)}
            if fx==reverbFX {return hits(8,2.15,1,0.45,one)}
            // Two pads that fill the picture in turn would hide the copies. Freeze,
            // Stutter, Rewind and Half time only show when there is some change.
            return host.visualFX && !(7...10).contains(j) ? hits(8,2.15,1,0.35,one):hits(16,2.15,0.5,0.35,keys)
        }
        return host.drumPads || host.instrument==6 || host.instrument==7 ? hits(8,2.15,1,0.7,one):hits(1,0,1,32,one)
    }
    // The only place that draws a clip. It hands the scene the same live note as
    // a finger on the key would.
    func picture(_ take:Take,_ t:Double,_ out:MTLTexture) {
        let tr=scene.project.tracks[row],id=tr.midi!.id,age=t-press
        var s=scene,ages=[10.0,10,10],parts=[UUID:[Pitch]]()
        if age>=0 {
            if row<3 {ages[row]=age}
            if age<hold || tr.instrument>=6 {
                var note=event;note.start=from+press
                note.duration=tr.instrument==8 || tr.visualFX ? max(0.001,min(age,hold)):max(0.65,age+0.15)
                parts[id]=[note]
            }
            if tr.instrument==passageID {s.touches=[Touch(lane:id,id:event.id,pitch:event.pitch,velocity:event.velocity,age:age,idle:false)]}
        }
        s.picture(take,from+t,s.playing(ages,parts),out)
    }
}

// All moments of a clip side by side, in memory the screen can show as it is.
final class KeySheet {
    static let count=28,across=7,down=(count+across-1)/across,edge=2
    let surface:IOSurface,wide:Int,tall:Int
    // The moment that stands for the whole clip where nothing may move.
    private(set) var still=10
    init?(wide:Int,tall:Int) {
        let options:[CFString:Any]=[kIOSurfaceWidth:wide*Self.across,kIOSurfaceHeight:tall*Self.down,kIOSurfaceBytesPerElement:4,kIOSurfacePixelFormat:kCVPixelFormatType_32BGRA]
        guard let s=IOSurfaceCreate(options as CFDictionary) else{return nil}
        if let profile=rgbSpace.copyPropertyList() {IOSurfaceSetValue(s,kIOSurfaceColorSpace,profile)}
        surface=s;self.wide=wide;self.tall=tall
    }
    // Where moment `i` is, in pixels from the top left.
    func place(_ i:Int)->R {R(x:i%Self.across*wide,y:i/Self.across*tall,width:wide,height:tall)}
    var bytes:Int {IOSurfaceGetAllocSize(surface)}
    // Of the moments while the key is down, the one least like those before.
    func chooseStill() {
        IOSurfaceLock(surface,.readOnly,nil);defer{IOSurfaceUnlock(surface,.readOnly,nil)}
        let bytes=IOSurfaceGetBaseAddress(surface).assumingMemoryBound(to:UInt8.self),row=IOSurfaceGetBytesPerRow(surface),step=max(4,tall/16)
        var most=0
        for i in 3...16 {
            let r=place(i),shift=Int(r.minY)*row+Int(r.minX)*4
            var sum=0
            for y in stride(from:step/2,to:tall,by:step) {
                for x in stride(from:step/2,to:wide,by:step) {
                    let p=y*row+x*4
                    for k in p..<(p+3) {sum+=abs(Int(bytes[k])-Int(bytes[k+shift]))}
                }
            }
            if sum>most {most=sum;still=i}
        }
    }
    // The whole sheet for the processor.
    func bitmap(_ body:(CGContext)->Void) {
        IOSurfaceLock(surface,[],nil);defer{IOSurfaceUnlock(surface,[],nil)}
        if let ctx=CGContext(data:IOSurfaceGetBaseAddress(surface),width:IOSurfaceGetWidth(surface),height:IOSurfaceGetHeight(surface),bitsPerComponent:8,
                             bytesPerRow:IOSurfaceGetBytesPerRow(surface),space:rgbSpace,bitmapInfo:flags) {body(ctx)}
    }
    var image:CGImage? {var out:CGImage?;bitmap{out=$0.makeImage()};return out}
}
// Draws a sheet a few moments at a time, so that nobody waits long for the
// graphics processor.
final class KeyPainter {
    static let engine:MTLComputePipelineState? = {
        guard let gpu=Gpu.shared else{return nil}
        do{return try gpu.device.makeComputePipelineState(function:gpu.library("Clips").makeFunction(name:"tile")!)}catch{print("Clip shader error",error);return nil}
    }()
    let scene:KeyScene,sheet:KeySheet
    private let paper:MTLTexture
    private(set) var done=0
    init?(_ scene:KeyScene,tall:Int=96) {
        guard let gpu=Gpu.shared,let sheet=KeySheet(wide:Int((Double(tall)*scene.frame.aspect/16).rounded())*16,tall:tall) else{return nil}
        let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:IOSurfaceGetWidth(sheet.surface),height:IOSurfaceGetHeight(sheet.surface),mipmapped:false)
        d.storageMode = .shared;d.usage=[.shaderRead,.shaderWrite]
        guard let paper=gpu.device.makeTexture(descriptor:d,iosurface:sheet.surface,plane:0) else{return nil}
        self.scene=scene;self.sheet=sheet;self.paper=paper
    }
    var finished:Bool {done==KeySheet.count}
    // False when the graphics processor dropped the work.
    func paint(_ count:Int)->Bool {
        guard let gpu=Gpu.shared,let tile=Self.engine else{return false}
        return autoreleasepool {
            let take=Take(gpu),end=min(KeySheet.count,done+count),n=scene.frame.size,c=scene.frame.crop
            for i in done..<end {
                let out=take.picture(n),r=sheet.place(i)
                scene.picture(take,(Double(i)+0.5)*scene.beats/Double(KeySheet.count),out)
                let looks=max(1,(c.height*Double(n)/r.height/1.5).rounded(.up))
                take.compute(tile,[paper,out],[SIMD4(Float(r.minX),Float(r.minY),Float(r.width),Float(r.height)),
                                               SIMD4(Float(c.minX),Float(c.minY),Float(c.width),Float(c.height)),SIMD4(Float(scene.frame.light),Float(looks),0,0)],grid:(sheet.wide,sheet.tall))
                take.done(out)
            }
            guard take.finish() else{return false}
            done=end
            if finished {sheet.chooseStill()}
            return true
        }
    }
}

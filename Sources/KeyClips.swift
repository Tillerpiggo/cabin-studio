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
    var model:Date?=nil     // an imported model can be missing and come back
}
private let laneID=UUID(uuidString:"00000000-0000-0000-0000-00000000C11A")!
private let hostID=UUID(uuidString:"00000000-0000-0000-0000-00000000C11B")!
extension Project {
    func keyLook(_ r:Int)->KeyLook {
        func plain(_ i:Int,_ id:UUID)->Track {
            var t=tracks[i]
            t.name="";t.mute=false;t.solo=false;t.hits=[:];t.envelope=[:];t.curves=nil
            t.parent=nil;t.laneOrder=nil;t.pan=nil;t.shapeMap=nil;t.host=nil;t.gone=nil;t.paints=nil
            t.extra?["octave"]=nil;if t.extra?.isEmpty==true {t.extra=nil}
            // The level says how much of it there is, not what it does.
            t.volume=t.isFX ? max(0.35,t.volume):1
            t.midi=Part(id:id,sound:-1)
            return t
        }
        func row(_ i:Int)->Int {tracks[i].visualFX ? 3:i<3 ? i:3+i%3}
        func date(_ i:Int)->Date? {tracks[i].model.flatMap(Models.url).flatMap{try? $0.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate}}
        guard let h=hostIndex(r) else{return KeyLook(lane:plain(r,laneID),row:row(r),model:date(r))}
        var count=[Int:Int]()
        for n in tracks[h].midi?.notes ?? [] {count[n.pitch,default:0]+=1}
        let usual=count.sorted{($1.value,$0.key)<($0.value,$1.key)}.compactMap{tracks[h].action($0.key)}.reduce(into:[Int]()){if $0.count<2 && !$0.contains($1) {$0.append($1)}}
        return KeyLook(lane:plain(r,laneID),host:plain(h,hostID),row:row(h),usual:usual,model:date(h))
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
    fileprivate(set) var crop=R(x:0.04,y:0.04,width:0.92,height:0.92),light=1.0,size=240
    // Nobody picked a frame for this instrument, so its clips find their own. Those
    // of an effect, and of something that stands alone, keep the whole thing in view
    // and only find out how much light they need.
    private(set) var open=false,whole=false
    var aspect:Double {crop.width/crop.height}
    init(_ look:KeyLook,_ action:Int,large:Bool=false) {
        func center(_ wide:Double,_ tall:Double=1) {let half=min(0.5,wide);crop=R(x:0.5-half,y:0.5-half*tall,width:2*half,height:2*half*tall)}
        let tr=look.host ?? look.lane,k=Double(look.row%3),room=look.host==nil ? 1.0:1.14
        // Thin lines and particles are drawn for a whole stage. On a key they
        // need more light.
        switch tr.instrument {
        case 0:crop=R(x:0,y:0.24,width:0.52,height:0.52)
        case 1:center(0.47);light=2
        case 2:center((0.17+0.12*k)*1.3*room*room);light=2
        case 3:center((0.17+0.12*k)*1.35*room*room);light=2
        case 4:center(0.4);light=2.5;size=480
        case 5:center((0.17+0.12*k)*1.6*room*room);light=2
        case 6:center(0.42*room)
        case 7:crop=R(x:0,y:0.46,width:1,height:0.5)
        case 8:crop=R(x:0,y:0.42,width:1,height:0.5)
        case helixID:center(0.44*room,2.0/3)
        case rosetteID,loomID:center(0.44*room)
        case murmurID:center(0.48,2.0/3);light=3;size=480
        case masqueID,passageID,chromaID:center(0.42*room,2.0/3)
        case textID:center(0.5,2.0/3)
        case latticeID,riftID,solidsID,popID:break
        default:
            open=true
            // One thing that stands before the others is always in the middle. Its
            // parts by themselves would say little.
            if Staging.of(tr.instrument)?.front==true {center(0.42);whole=true}
        }
        if look.host != nil {
            whole=true
            // These change the picture where it is. The others move it or spread
            // copies over the whole stage, and one that is new may do so too.
            if ![echoFX,invertFX,reverbFX,distortFX,symmetryFX,lightFX,textureFX,muteFX].contains(look.lane.fx) {
                center(0.5,look.lane.fx==clonesFX ? 1:crop.height/crop.width)
                if light>1 {light=6;size=480}
            }
        }else if tr.instrument==rosetteID {
            // A closed hat is a dot at the rim, a cowbell a small star.
            if action/128==4 {crop=R(x:0.56,y:0,width:0.2,height:0.2)}
            if action/128==11 {center(0.2)}
        }
        if large {crop=R(x:0,y:0,width:1,height:1);size=480;open=false}
    }
}
// Finds the place where a key shows, by what is different while it is down.
// Scenes full of things that light up one by one would look the same on every key
// otherwise.
struct KeyHunt {
    static let side=96,cells=24
    var moments:[Double]
    // How much changes in each place, and how bright it is then.
    private var heat=[Double](repeating:0,count:KeyHunt.cells*KeyHunt.cells),glow=[Double](repeating:0,count:KeyHunt.cells*KeyHunt.cells)
    private var seen=0
    init(whole:Bool) {moments=whole ? [0.55]:[0.3,0.55,0.9,1.3]}
    // The same moment with the key and without it.
    mutating func add(_ a:MTLTexture,_ b:MTLTexture) {
        let n=Self.side,k=n/Self.cells
        func bytes(_ t:MTLTexture)->[UInt8] {
            var out=[UInt8](repeating:0,count:n*n*4)
            t.getBytes(&out,bytesPerRow:n*4,from:MTLRegionMake2D(0,0,n,n),mipmapLevel:0)
            return out
        }
        let p=bytes(a),q=bytes(b)
        for i in 0..<n*n {
            let c=i/n/k*Self.cells+i%n/k
            for o in i*4..<i*4+3 {heat[c]+=Double(abs(Int(p[o])-Int(q[o])));glow[c]+=Double(max(p[o],q[o]))}
        }
        seen+=1
    }
    // How much light a clip of this part needs to be seen on a key.
    func light(_ crop:R)->Double {
        let n=Self.cells,x=Int((crop.minX*Double(n)).rounded()),y=Int((crop.minY*Double(n)).rounded()),w=Int((crop.width*Double(n)).rounded()),h=Int((crop.height*Double(n)).rounded())
        var sum=0.0
        for j in y..<min(n,y+h) {for i in x..<min(n,x+w) {sum+=glow[j*n+i]}}
        let bytes=w*h*(Self.side/n)*(Self.side/n)*3*max(1,seen)
        return clamp(0.3/max(0.01,sum/Double(bytes*255)),1,2)
    }
    var crop:R? {
        let n=Self.cells,most=heat.max() ?? 0
        guard most>Double(Self.side*Self.side)/Double(n*n)*4 else{return nil}
        // Light also spreads thinly over everything around.
        let hot=heat.map{max(0,$0-most*0.12)}
        // Twice the width has to show more than twice as much, and what is in the
        // middle counts most. Something that changes the whole picture gets all of it
        // that way, a lamp in the corner gets a frame around itself.
        var best=(worth:0.0,x:1,y:1,w:n-2)
        for w in [9,11,13,16,19,22] {
            let lean=(0..<w).map{(i:Int)->Double in let u:Double=(Double(i)+0.5)/Double(w)*2-1;return 1-u*u},less=1/pow(Double(w),1.25)
            for y in 0...n-w {
                for x in 0...n-w {
                    var sum=0.0
                    for j in 0..<w {
                        var row=0.0
                        for i in 0..<w {row+=hot[(y+j)*n+x+i]*lean[i]}
                        sum+=row*lean[j]
                    }
                    if sum*less>best.worth {best=(sum*less,x,y,w)}
                }
            }
        }
        let k=1/Double(n)
        return R(x:Double(best.x)*k,y:Double(best.y)*k,width:Double(best.w)*k,height:Double(best.w)*k)
    }
}

// One clip on its way: what is played, and which moments to draw.
struct KeyScene {
    private(set) var scene:Scene
    let row:Int,event:Pitch
    fileprivate(set) var frame:KeyFrame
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
        return host.drumPads || host.staged || host.instrument==6 || host.instrument==7 ? hits(8,2.15,1,0.7,one):hits(1,0,1,32,one)
    }
    // The only place that draws a clip. It hands the scene the same live note as
    // a finger on the key would.
    func picture(_ take:Take,_ t:Double,_ out:MTLTexture,pressed:Bool=true) {
        let tr=scene.project.tracks[row],id=tr.midi!.id,age=pressed ? t-press:-1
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
    // The part of the picture that it shows.
    var crop=R(x:0,y:0,width:1,height:1)
    init?(wide:Int,tall:Int) {
        let options:[CFString:Any]=[kIOSurfaceWidth:wide*Self.across,kIOSurfaceHeight:tall*Self.down,kIOSurfaceBytesPerElement:4,kIOSurfacePixelFormat:kCVPixelFormatType_32BGRA]
        guard let s=IOSurfaceCreate(options as CFDictionary) else{return nil}
        if let profile=rgbSpace.copyPropertyList() {IOSurfaceSetValue(s,kIOSurfaceColorSpace,profile)}
        surface=s;self.wide=wide;self.tall=tall
    }
    // Where moment `i` is, in pixels from the top left.
    func place(_ i:Int)->R {R(x:i%Self.across*wide,y:i/Self.across*tall,width:wide,height:tall)}
    var bytes:Int {IOSurfaceGetAllocSize(surface)}
    // Of the moments while the key is down, the one least like the first. One where
    // the picture is gone does not count, unless it is gone most of the time. A wipe
    // says more on its way, while a part is as before and the rest as at the end.
    func chooseStill() {
        IOSurfaceLock(surface,.readOnly,nil);defer{IOSurfaceUnlock(surface,.readOnly,nil)}
        let bytes=IOSurfaceGetBaseAddress(surface).assumingMemoryBound(to:UInt8.self),row=IOSurfaceGetBytesPerRow(surface),step=max(4,tall/16)
        func dots(_ i:Int)->[Int] {
            let r=place(i)
            return stride(from:step/2,to:tall,by:step).flatMap{ y in stride(from:step/2,to:wide,by:step).flatMap{ x -> [Int] in
                let p=(Int(r.minY)+y)*row+(Int(r.minX)+x)*4
                return (0..<3).map{Int(bytes[p+$0])}
            }}
        }
        let first=dots(0),last=dots(16),turn=zip(first,last).map{abs($0-$1)},whole=turn.reduce(0,+)
        let all=(3...16).map{ i -> (i:Int,change:Int,shape:Int,half:Int) in
            let d=dots(i),mean=(0..<3).map{(k:Int)->Int in stride(from:k,to:d.count,by:3).reduce(0){$0+d[$1]}*3/d.count}
            var change=0,shape=0,neither=0,old=0
            for k in d.indices {
                let a=abs(d[k]-first[k]),b=abs(d[k]-last[k])
                change+=a;shape+=abs(d[k]-mean[k%3]);neither+=min(a,b)
                if a<b {old+=turn[k]}
            }
            return (i,change,shape,neither*4<whole ? min(old,whole-old):0)
        }
        let most=all.map(\.shape).max()!,seen=all.filter{$0.shape*12>=most},wipe=all.max{$0.half<$1.half}!
        still=wipe.half*4>whole ? wipe.i:(seen.count*2>all.count ? seen:all).max{$0.change<$1.change}!.i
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
    static let engine:Gpu.Kernel? = {
        guard let gpu=Gpu.shared else{return nil}
        do{return try gpu.kernel(gpu.library("Clips").makeFunction(name:"tile")!)}catch{print("Clip shader error",error);return nil}
    }()
    private(set) var scene:KeyScene
    let sheet:KeySheet
    private let paper:MTLTexture
    private(set) var done=0
    private var hunt:KeyHunt?
    init?(_ scene:KeyScene,tall:Int=96) {
        guard let gpu=Gpu.shared,let sheet=KeySheet(wide:Int((Double(tall)*scene.frame.aspect/16).rounded())*16,tall:tall) else{return nil}
        let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:IOSurfaceGetWidth(sheet.surface),height:IOSurfaceGetHeight(sheet.surface),mipmapped:false)
        d.storageMode = .shared;d.usage=[.shaderRead,.shaderWrite]
        guard let paper=gpu.device.makeTexture(descriptor:d,iosurface:sheet.surface,plane:0) else{return nil}
        self.scene=scene;self.sheet=sheet;self.paper=paper
        sheet.crop=scene.frame.crop;hunt=scene.frame.open ? KeyHunt(whole:scene.frame.whole):nil
    }
    var finished:Bool {done==KeySheet.count}
    // Looks for the frame first, where nobody picked one.
    var framed:Bool {hunt==nil}
    private func look(_ gpu:Gpu,_ count:Int)->Int {
        let take=Take(gpu),times=hunt!.moments.prefix(max(1,count/2)),shots=times.map{ t in [true,false].map{ on in
            let out=take.picture(KeyHunt.side,.shared);scene.picture(take,t,out,pressed:on);return out
        }}
        guard take.finish({for s in shots {hunt!.add(s[0],s[1])}}) else{return 0}
        hunt!.moments.removeFirst(times.count)
        if hunt!.moments.isEmpty {
            if !scene.frame.whole,let r=hunt!.crop {scene.frame.crop=r;sheet.crop=r}
            scene.frame.light=hunt!.light(scene.frame.crop)
            hunt=nil
        }
        return times.count*2
    }
    // Draws up to `count` pictures and says how many it drew: none when the
    // graphics processor dropped the work.
    func paint(_ count:Int)->Int {
        guard let gpu=Gpu.shared,let tile=Self.engine else{return 0}
        return autoreleasepool {
            if !framed {return look(gpu,count)}
            let take=Take(gpu),end=min(KeySheet.count,done+count),n=scene.frame.size,c=scene.frame.crop
            for i in done..<end {
                let out=take.picture(n),r=sheet.place(i)
                scene.picture(take,(Double(i)+0.5)*scene.beats/Double(KeySheet.count),out)
                let looks=max(1,(c.height*Double(n)/r.height/1.5).rounded(.up))
                take.compute(tile,[paper,out],[SIMD4(Float(r.minX),Float(r.minY),Float(r.width),Float(r.height)),
                                               SIMD4(Float(c.minX),Float(c.minY),Float(c.width),Float(c.height)),SIMD4(Float(scene.frame.light),Float(looks),0,0)],grid:(sheet.wide,sheet.tall))
                take.done(out)
            }
            guard take.finish() else{return 0}
            let drew=end-done
            done=end
            if finished {sheet.chooseStill()}
            return drew
        }
    }
}

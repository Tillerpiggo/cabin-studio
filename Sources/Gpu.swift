import Metal
import MetalPerformanceShaders
import CoreVideo
import IOKit
import IOSurface
import QuartzCore

// Everything that draws shares one device, one queue and one shelf of
// textures. On a single queue Metal keeps the order of work on a texture, so
// a picture stays on the graphics processor from the first instrument to the
// last effect. Only a finished frame ever leaves it.
final class Gpu {
    static let shared:Gpu? = {
        guard let device=MTLCreateSystemDefaultDevice(),let queue=device.makeCommandQueue(maxCommandBufferCount:64) else{return nil}
        return Gpu(device,queue)
    }()
    // `ink` is only drawn into and read, which lets the hardware compress it.
    // `passing` and `samples` never leave the tile they are drawn in.
    enum Kind {case plain,ink,mips,shared,samples,passing}
    struct Paper:Hashable {var w:Int,h:Int,format:MTLPixelFormat,kind:Kind}
    struct Lens:Hashable {enum Kind {case scale,blur,box};var kind:Kind,size:Float,edge:UInt}
    let device:MTLDevice,queue:MTLCommandQueue
    // Bound where a shader has a place for a picture that is not there.
    let blank:MTLTexture
    private let lock=NSLock()
    private var shelf=[Paper:[(MTLTexture,Double)]](),pages=[MTLBuffer](),swept=0.0
    // MPS filters may not be used by two threads at once, so each picture
    // borrows its own.
    private var lenses=[Lens:[MPSUnaryImageKernel]]()
    private var total=(gpu:0.0,cpu:0.0,frames:0)
    private init(_ device:MTLDevice,_ queue:MTLCommandQueue) {
        self.device=device;self.queue=queue
        let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:1,height:1,mipmapped:false)
        blank=device.makeTexture(descriptor:d)!
        blank.replace(region:MTLRegionMake2D(0,0,1,1),mipmapLevel:0,withBytes:[UInt8](repeating:0,count:4),bytesPerRow:4)
    }
    // Seconds spent drawing and preparing pictures since last asked, and how many.
    func spent()->(gpu:Double,cpu:Double,frames:Int) {lock.withLock{defer{total=(0,0,0)};return total}}

    // Seconds this program has kept the graphics processor busy, as macOS counts
    // them. What other programs draw meanwhile is left out, so the benchmarks
    // can be trusted on a busy machine.
    static func busy()->Double {
        var total=0.0,found:io_iterator_t=0
        let own="pid \(getpid()),"
        guard IOServiceGetMatchingServices(kIOMainPortDefault,IOServiceMatching("IOAccelerator"),&found)==KERN_SUCCESS else{return 0}
        while case let service=IOIteratorNext(found),service != 0 {
            var clients:io_iterator_t=0
            IORegistryEntryGetChildIterator(service,kIOServicePlane,&clients)
            while case let c=IOIteratorNext(clients),c != 0 {
                func read(_ name:String)->Any? {IORegistryEntryCreateCFProperty(c,name as CFString,nil,0)?.takeRetainedValue()}
                if (read("IOUserClientCreator") as? String)?.hasPrefix(own)==true,let queues=read("AppUsage") as? [[String:Any]] {
                    for q in queues {total+=(q["accumulatedGPUTime"] as? Double ?? 0)/1e9}
                }
                IOObjectRelease(c)
            }
            IOObjectRelease(clients);IOObjectRelease(service)
        }
        IOObjectRelease(found)
        return total
    }

    fileprivate func texture(_ p:Paper)->MTLTexture {
        if let t=lock.withLock({shelf[p]?.popLast()}) {return t.0}
        let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:p.format,width:max(1,p.w),height:max(1,p.h),mipmapped:p.kind == .mips)
        d.storageMode=p.kind == .shared ? .shared:p.kind == .passing || p.kind == .samples ? .memoryless:.private
        d.usage=p.kind == .samples || p.kind == .passing ? .renderTarget:p.kind == .ink ? [.renderTarget,.shaderRead]:[.renderTarget,.shaderRead,.shaderWrite]
        if p.kind == .samples {d.textureType = .type2DMultisample;d.sampleCount=4}
        return device.makeTexture(descriptor:d)!
    }
    fileprivate func page(_ bytes:Int)->MTLBuffer {
        if bytes<=1<<20,let b=lock.withLock({pages.popLast()}) {return b}
        return device.makeBuffer(length:max(1<<20,bytes),options:.storageModeShared)!
    }
    fileprivate func lens(_ l:Lens)->MPSUnaryImageKernel {
        if let ready=lock.withLock({lenses[l]?.popLast()}) {return ready}
        let made:MPSUnaryImageKernel
        switch l.kind {
        case .scale:return MPSImageBilinearScale(device:device)
        case .blur:made=MPSImageGaussianBlur(device:device,sigma:l.size)
        case .box:made=MPSImageBox(device:device,kernelWidth:Int(l.size),kernelHeight:Int(l.size))
        }
        made.edgeMode=MPSImageEdgeMode(rawValue:l.edge)!
        return made
    }
    fileprivate func give(_ textures:[(Paper,MTLTexture)],_ buffers:[MTLBuffer],_ used:[(Lens,MPSUnaryImageKernel)],_ cost:(gpu:Double,cpu:Double)) {
        let now=CACurrentMediaTime()
        lock.withLock {
            for (p,t) in textures {shelf[p,default:[]].append((t,now))}
            for b in buffers where b.length==1<<20 {pages.append(b)}
            for (l,k) in used {lenses[l,default:[]].append(k)}
            total.gpu+=cost.gpu;total.cpu+=cost.cpu;total.frames+=1
            // Sizes nobody draws any more go after a few seconds.
            guard now-swept>2 else{return}
            swept=now
            for key in shelf.keys {
                shelf[key]!.removeAll{now-$0.1>4}
                if shelf[key]!.isEmpty {shelf[key]=nil}
            }
        }
    }
    // A window onto a video frame's own memory.
    func texture(of buffer:CVPixelBuffer)->MTLTexture? {
        guard let surface=CVPixelBufferGetIOSurface(buffer)?.takeUnretainedValue() else{return nil}
        let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:CVPixelBufferGetWidth(buffer),height:CVPixelBufferGetHeight(buffer),mipmapped:false)
        d.storageMode = .shared;d.usage=[.shaderRead,.shaderWrite,.renderTarget]
        return device.makeTexture(descriptor:d,iosurface:surface,plane:0)
    }
    func library(_ name:String)throws->MTLLibrary {
        guard let url=Bundle.main.url(forResource:name,withExtension:"metal") else{throw Problem("Missing \(name).metal")}
        return try device.makeLibrary(source:String(contentsOf:url,encoding:.utf8),options:nil)
    }
}

// One picture in the making: its commands and everything it borrowed. Passes
// run in the order they are added. Nothing waits until `finish`.
final class Take {
    let gpu:Gpu
    private(set) var cmd:MTLCommandBuffer
    // For --bench --only parts: drawing time by part of the picture. It costs
    // a wait at every change, so it stays off otherwise.
    static var ledger:[String:(seconds:Double,passes:Int)]?
    private var part="stage"
    func enter<T>(_ name:String,_ body:()->T)->T {
        guard Take.ledger != nil else{return body()}
        let outer=part
        split(name);defer{split(outer)}
        return body()
    }
    private func split(_ next:String) {
        send();sent.last!.waitUntilCompleted()
        Take.ledger![part,default:(0,0)].seconds+=sent.last!.gpuEndTime-sent.last!.gpuStartTime
        Take.ledger![part]!.passes+=1
        part=next
    }
    // A long job is sent in pieces. The graphics processor starts on the first
    // while the rest is prepared, and macOS stops any one piece that keeps the
    // screen waiting. `pixels` is how much the last step drew.
    private var sent=[MTLCommandBuffer](),load=0
    func drew(_ pixels:Int) {
        load+=pixels
        if load>1_600_000 && !dry {send()}
    }
    private func send() {
        cmd.commit();sent.append(cmd);load=0
        cmd=gpu.queue.makeCommandBuffer()!
    }
    private var borrowed=[(Gpu.Paper,MTLTexture)](),idle=[Gpu.Paper:[MTLTexture]]()
    private var open=[ObjectIdentifier:(Gpu.Paper,MTLTexture)](),kept=Set<ObjectIdentifier>()
    private var lenses=[(Gpu.Lens,MPSUnaryImageKernel)](),pages=[MTLBuffer](),filled=0
    private let began=CACurrentMediaTime()
    // How long the graphics processor took, once it is finished.
    private(set) var seconds=0.0
    // A dry take is prepared but never drawn, to time the preparation alone.
    private let dry:Bool
    init(_ gpu:Gpu,dry:Bool=false) {self.gpu=gpu;self.dry=dry;cmd=gpu.queue.makeCommandBuffer()!}
    var blank:MTLTexture {gpu.blank}

    private func borrow(_ p:Gpu.Paper)->MTLTexture {
        let t=idle[p]?.popLast() ?? {let t=gpu.texture(p);borrowed.append((p,t));return t}()
        open[ObjectIdentifier(t)]=(p,t)
        return t
    }
    // A picture as instruments hand it on, and one with room for bright light.
    func picture(_ n:Int,_ kind:Gpu.Kind = .plain)->MTLTexture {borrow(.init(w:n,h:n,format:.bgra8Unorm,kind:kind))}
    func light(_ n:Int,_ kind:Gpu.Kind = .plain,_ format:MTLPixelFormat = .rgba16Float,high h:Int?=nil)->MTLTexture {borrow(.init(w:n,h:h ?? n,format:format,kind:kind))}
    // Lets the passes that follow draw over textures nobody needs any more.
    func done(_ list:MTLTexture...) {
        for t in list {
            let id=ObjectIdentifier(t)
            guard !kept.contains(id),let (p,_)=open.removeValue(forKey:id) else{continue}
            idle[p,default:[]].append(t)
        }
    }
    // Everything borrowed inside is free again afterwards, except the result
    // and what was asked to be kept.
    func scope(_ body:()->MTLTexture)->MTLTexture {
        let before=Set(open.keys),out=body()
        for (id,(_,t)) in open where !before.contains(id) && t !== out {done(t)}
        return out
    }
    func keep(_ t:MTLTexture) {kept.insert(ObjectIdentifier(t))}
    func letGo(_ list:[MTLTexture]) {for t in list {kept.remove(ObjectIdentifier(t));done(t)}}
    // Copies numbers into memory the graphics processor can read until the
    // picture is finished.
    func store<T>(_ list:[T])->(MTLBuffer,Int) {
        list.withUnsafeBytes{bytes in
            var at=(filled+255) & ~255
            if pages.isEmpty || at+bytes.count>pages.last!.length {pages.append(gpu.page(bytes.count));at=0}
            if !bytes.isEmpty {(pages.last!.contents()+at).copyMemory(from:bytes.baseAddress!,byteCount:bytes.count)}
            filled=at+bytes.count
            return (pages.last!,at)
        }
    }

    func compute(_ state:MTLComputePipelineState,_ images:[MTLTexture],_ rows:[SIMD4<Float>]=[],over:MTLTexture?=nil,grid:(Int,Int)?=nil,_ more:((MTLComputeCommandEncoder)->Void)?=nil) {
        let pass=cmd.makeComputeCommandEncoder()!,out=over ?? images[0],(w,h)=grid ?? (out.width,out.height)
        pass.setComputePipelineState(state)
        for (i,t) in images.enumerated() {pass.setTexture(t,index:i)}
        pass.rows(rows,0,self)
        more?(pass)
        pass.dispatchThreads(MTLSize(width:w,height:h,depth:1),threadsPerThreadgroup:MTLSize(width:16,height:8,depth:1))
        pass.endEncoding()
    }
    // Draws into one or more targets, over what is there or from `clear`.
    // Targets that never leave the tile always start empty.
    func render(_ targets:[MTLTexture],clear:MTLClearColor?=MTLClearColorMake(0,0,0,0),depth:MTLTexture?=nil,_ body:(MTLRenderCommandEncoder)->Void) {
        let d=MTLRenderPassDescriptor()
        for (i,t) in targets.enumerated() {
            let a=d.colorAttachments[i]!,passing=t.storageMode == .memoryless
            a.texture=t;a.loadAction=clear==nil && !passing ? .load:.clear;a.storeAction=passing ? .dontCare:.store
            a.clearColor=passing ? MTLClearColorMake(0,0,0,0):clear ?? MTLClearColorMake(0,0,0,0)
        }
        if let depth {
            d.depthAttachment.texture=depth;d.depthAttachment.loadAction = .clear;d.depthAttachment.clearDepth=0
            d.depthAttachment.storeAction=depth.storageMode == .memoryless ? .dontCare:.store
        }
        let pass=cmd.makeRenderCommandEncoder(descriptor:d)!
        body(pass);pass.endEncoding()
    }
    func clear(_ t:MTLTexture) {render([t],clear:MTLClearColorMake(0,0,0,1)){_ in}}
    func shrink(_ from:MTLTexture,_ to:MTLTexture) {look(.init(kind:.scale,size:0,edge:0),from,to)}
    func blur(_ sigma:Float,_ from:MTLTexture,_ to:MTLTexture,edge:MPSImageEdgeMode = .zero) {look(.init(kind:.blur,size:sigma,edge:edge.rawValue),from,to)}
    func box(_ width:Int,_ from:MTLTexture,_ to:MTLTexture) {look(.init(kind:.box,size:Float(width),edge:MPSImageEdgeMode.clamp.rawValue),from,to)}
    private func look(_ l:Gpu.Lens,_ from:MTLTexture,_ to:MTLTexture) {
        let lens=lenses.first{$0.0==l}?.1 ?? {let k=gpu.lens(l);lenses.append((l,k));return k}()
        lens.encode(commandBuffer:cmd,sourceTexture:from,destinationTexture:to)
    }
    func mips(_ t:MTLTexture) {let b=cmd.makeBlitCommandEncoder()!;b.generateMipmaps(for:t);b.endEncoding()}
    func copy(_ from:MTLTexture,_ to:MTLTexture) {
        let b=cmd.makeBlitCommandEncoder()!
        b.copy(from:from,sourceSlice:0,sourceLevel:0,sourceOrigin:MTLOrigin(),sourceSize:MTLSize(width:from.width,height:from.height,depth:1),
               to:to,destinationSlice:0,destinationLevel:0,destinationOrigin:MTLOrigin())
        b.endEncoding()
    }
    // Runs it all, then lets `use` read the result before the textures go back.
    // False means the graphics processor dropped the picture.
    @discardableResult
    func finish(_ use:()->Void={})->Bool {
        send()
        let ready=CACurrentMediaTime()-began
        sent.last!.waitUntilCompleted()
        let error=sent.lazy.compactMap(\.error).first
        if error==nil {use()}else{print("Metal",error!)}
        seconds=sent.last!.gpuEndTime-sent[0].gpuStartTime
        gpu.give(borrowed,pages,lenses,(seconds,ready))
        borrowed=[];pages=[];lenses=[];sent=[]
        return error==nil
    }
    // Gives everything back without drawing.
    func drop() {
        gpu.give(borrowed,pages,lenses,(0,CACurrentMediaTime()-began))
        borrowed=[];pages=[];lenses=[]
    }
    // Draws one thing by itself and brings it back to the processor.
    static func still(_ n:Int,_ body:(Take,MTLTexture)->Void)->CGContext? {
        guard let gpu=Gpu.shared else{return nil}
        return autoreleasepool {
            let take=Take(gpu),out=take.picture(n,.shared),ctx=bitmap(n)
            body(take,out)
            return take.finish{out.getBytes(ctx.data!,bytesPerRow:ctx.bytesPerRow,from:MTLRegionMake2D(0,0,n,n),mipmapLevel:0)} ? ctx:nil
        }
    }
}
extension MTLComputeCommandEncoder {
    // Metal copies at most 4 KB inline. A full formation is larger than that.
    func rows(_ list:[SIMD4<Float>],_ i:Int,_ take:Take) {
        if list.isEmpty {return}
        if list.count<=256 {list.withUnsafeBytes{setBytes($0.baseAddress!,length:$0.count,index:i)}}
        else{let (b,at)=take.store(list);setBuffer(b,offset:at,index:i)}
    }
}

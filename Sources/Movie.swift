import AVFoundation
import AppKit

// One position in the export window, handed from a render worker to the writer.
private final class Slot {
    private let lock=NSLock()
    private var buffer:CVPixelBuffer?,complete=false
    var done:Bool {lock.withLock{complete}}
    func finish(_ b:CVPixelBuffer?){lock.withLock{buffer=b;complete=true}}
    func take()->CVPixelBuffer? {lock.withLock{defer{buffer=nil;complete=false};return buffer}}
}
extension Scene {
    var gpuBound:Bool {project.tracks.contains{$0.instrument>=6}}
    // Render straight into the encoder's own memory.
    func frame(_ time:Double,_ size:Int,_ pool:CVPixelBufferPool)->CVPixelBuffer? {
        var buffer:CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil,pool,&buffer)==0,let b=buffer else{return nil}
        CVPixelBufferLockBaseAddress(b,[])
        defer{CVPixelBufferUnlockBaseAddress(b,[])}
        let row=CVPixelBufferGetBytesPerRow(b),data=CVPixelBufferGetBaseAddress(b)!
        memset(data,0,row*size)
        guard let ctx=CGContext(data:data,width:size,height:size,bitsPerComponent:8,bytesPerRow:row,space:rgbSpace,bitmapInfo:flags) else{return nil}
        let result=paint(time,ctx)
        if result !== ctx {ctx.draw(result.makeImage()!,in:CGRect(x:0,y:0,width:size,height:size))}
        ctx.flush()
        return b
    }
}
final class Movie {
    private let lock=NSLock()
    private var stop=false
    // Frames the GPU never managed, and a hook that lets --bench --faults fail some.
    private var spoiled=false
    private let rescue=NSLock()
    var fault:((_ frame:Int,_ attempt:Int)->Bool)?
    // Sees each picture on its way to the encoder, for the same check.
    var seen:((CVPixelBuffer)->Void)?
    // A busy or restarted GPU can drop a frame. Try again, one frame at a time
    // and with growing pauses, before giving up on the export.
    private func attempt(_ i:Int,_ make:()->CVPixelBuffer?)->CVPixelBuffer? {
        func over()->Bool {lock.withLock{stop || spoiled}}
        func draw(_ k:Int)->CVPixelBuffer? {
            _=drawFailed()
            let b=autoreleasepool{make()}
            if fault?(i,k)==true {drawn(false)}
            return drawFailed() ? nil:b
        }
        if over() {return nil}
        if let b=draw(0) {return b}
        rescue.lock()
        defer{rescue.unlock()}
        for (k,pause) in [0.05,0.25,1,2].enumerated() {
            // Pause in short steps, so that a cancel never has to wait for it.
            let end=Date().addingTimeInterval(pause)
            while !over() && Date()<end {Thread.sleep(forTimeInterval:0.02)}
            if over() {return nil}
            if let b=draw(k+1) {return b}
        }
        lock.withLock{spoiled=true}
        return nil
    }
    func cancel(){lock.withLock{stop=true}}
    var cancelled:Bool {lock.withLock{stop}}
    // Start the mixer early, so sounds that began before the excerpt carry in.
    static func cue(_ mix:UnsafeMutableRawPointer,_ beat:Double,_ tempo:Double){
        var lead=min(192000,Int(beat*60/tempo*48000))
        transport(mix,beat-Double(lead)*tempo/60/48000,true)
        var left=[Float](repeating:0,count:4800),right=left
        while lead>0 {let n=min(lead,4800);audioBlock(mix,&left,&right,Int32(n));lead-=n}
    }
    // `range` is in beats. Without one the movie covers the whole song.
    func write(_ scene:Scene,_ clip:Clip?,to url:URL,size:Int=1080,fps:Int=60,range:ClosedRange<Double>?=nil,
               progress:(Double)->Void)throws {
        let temp=url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).mp4")
        let writer=try AVAssetWriter(outputURL:temp,fileType:.mp4)
        defer {
            if writer.status == .writing {writer.cancelWriting()}
            try? FileManager.default.removeItem(at:temp)
        }
        let video=AVAssetWriterInput(mediaType:.video,outputSettings:[
            AVVideoCodecKey:AVVideoCodecType.h264,AVVideoWidthKey:size,AVVideoHeightKey:size,
            AVVideoCompressionPropertiesKey:[AVVideoAverageBitRateKey:scene.project.tracks.contains(where:{$0.instrument>=6}) ? 32_000_000:16_000_000,AVVideoAllowFrameReorderingKey:false]])
        let adaptor=AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:video,sourcePixelBufferAttributes:[
            kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,kCVPixelBufferWidthKey as String:size,kCVPixelBufferHeightKey as String:size])
        let audio=AVAssetWriterInput(mediaType:.audio,outputSettings:[
            AVFormatIDKey:kAudioFormatMPEG4AAC,AVNumberOfChannelsKey:2,AVSampleRateKey:48000,AVEncoderBitRateKey:256000])
        let silent=scene.visualOnly && clip==nil
        writer.add(video)
        if !silent {writer.add(audio)}
        guard writer.startWriting() else{throw writer.error ?? Problem("Cannot start encoding")}
        writer.startSession(atSourceTime:.zero)
        let mix=newMixer()!
        defer{freeMixer(mix)}
        // The loop area is for playback. A movie runs straight through.
        var straight=scene;straight.project.loopArea=nil
        let p=scene.project,from=max(0,range?.lowerBound ?? 0),to=min(p.length,range?.upperBound ?? p.length)
        guard to>from else{throw Problem("Nothing to export in this range")}
        straight.configure(mix); clip?.load(mix); Movie.cue(mix,from,p.tempo)
        let frames=Int(ceil((to-from)*60/p.tempo*Double(fps)-1e-8))
        let count=48000/fps
        let format=AVAudioFormat(commonFormat:.pcmFormatFloat32,sampleRate:48000,channels:2,interleaved:true)!
        var left=[Float](repeating:0,count:count),right=left
        // Frames depend only on their time, so a window of them renders at once
        // and the writer consumes the window in order.
        let window=min(24,ProcessInfo.processInfo.activeProcessorCount*2)
        let slots=(0..<window).map{_ in Slot()}
        let crew=DispatchQueue(label:"studio.cabin.export",qos:.userInitiated,attributes:.concurrent)
        let ready=DispatchSemaphore(value:0),jobs=DispatchGroup()
        let permits=DispatchSemaphore(value:scene.gpuBound ? 5:ProcessInfo.processInfo.activeProcessorCount)
        // Never leave while a worker still holds a buffer from this writer.
        defer{jobs.wait()}
        guard let pool=adaptor.pixelBufferPool else{throw Problem("Video buffer unavailable")}
        var next=0
        func schedule(){
            while next<frames && next<vi+window {
                let i=next,slot=slots[i%window]
                next+=1
                crew.async(group:jobs){
                    permits.wait();renderSolo(true)
                    defer{renderSolo(false);permits.signal();ready.signal()}
                    let result=self.attempt(i){scene.frame(from+Double(i)/Double(fps)*p.tempo/60,size,pool)}
                    slot.finish(result)
                }
            }
        }
        var vi=0,ai=silent ? frames:0,deadline=Date().addingTimeInterval(30)
        while vi<frames || ai<frames {
            if cancelled {throw Problem("Cancelled")}
            guard writer.status == .writing && Date()<deadline else {throw writer.error ?? Problem("Encoding interrupted at frame \(vi), audio packet \(ai)")}
            schedule()
            let canVideo=vi<frames && slots[vi%window].done && video.isReadyForMoreMediaData
            let canAudio=ai<frames && audio.isReadyForMoreMediaData
            if !canVideo && !canAudio { _=ready.wait(timeout:.now()+0.0005);continue }
            deadline=Date().addingTimeInterval(30)
            try autoreleasepool {
                if canVideo && (!canAudio || vi<=ai) {
                let i=vi
                guard let b=slots[i%window].take() else{throw Problem(cancelled ? "Cancelled":lock.withLock{spoiled} ? "The graphics processor could not draw every frame, so no movie was saved. Close other apps that use it and export again.":"Video buffer unavailable")}
                seen?(b)
                guard adaptor.append(b,withPresentationTime:CMTime(value:Int64(i),timescale:Int32(fps))) else{throw writer.error ?? Problem("Frame rejected")}
                vi+=1
                if vi%6==0 {progress(Double(vi)/Double(frames))}
                if vi==frames {video.markAsFinished()}
                } else {
                let i=ai
                audioBlock(mix,&left,&right,Int32(count))
                var block:CMBlockBuffer?, sample:CMSampleBuffer?
                let bytes=count*8
                guard CMBlockBufferCreateWithMemoryBlock(allocator:nil,memoryBlock:nil,blockLength:bytes,blockAllocator:nil,customBlockSource:nil,offsetToData:0,dataLength:bytes,flags:kCMBlockBufferAssureMemoryNowFlag,blockBufferOut:&block)==0,let block else{throw Problem("Audio buffer unavailable")}
                var ptr:UnsafeMutablePointer<Int8>?
                guard CMBlockBufferGetDataPointer(block,atOffset:0,lengthAtOffsetOut:nil,totalLengthOut:nil,dataPointerOut:&ptr)==0,let ptr else{throw Problem("Audio memory unavailable")}
                let data=UnsafeMutableRawPointer(ptr).assumingMemoryBound(to:Float.self)
                for j in 0..<count{data[2*j]=left[j];data[2*j+1]=right[j]}
                let when=CMTime(value:Int64(i*count),timescale:48000)
                guard CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator:nil,dataBuffer:block,formatDescription:format.formatDescription,sampleCount:count,presentationTimeStamp:when,packetDescriptions:nil,sampleBufferOut:&sample)==0,let sample,audio.append(sample) else{throw writer.error ?? Problem("Audio rejected")}
                ai+=1
                if ai==frames {audio.markAsFinished()}
                }
            }
        }
        let done=DispatchSemaphore(value:0)
        writer.finishWriting{done.signal()}
        done.wait()
        guard writer.status == .completed,!cancelled else{throw writer.error ?? Problem("Export incomplete")}
        if FileManager.default.fileExists(atPath:url.path){ _=try FileManager.default.replaceItemAt(url,withItemAt:temp) }
        else{try FileManager.default.moveItem(at:temp,to:url)}
    }
}

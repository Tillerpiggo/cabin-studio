import AVFoundation
import VideoToolbox
import AppKit

// A chip can hold several video encoders, but one stream only ever uses one of
// them. The movie is therefore cut into chunks that each start on a key frame.
// Every lane encodes its share of the chunks with a session of its own, and the
// writer puts the finished packets back in order without touching them.
private final class Lane {
    let session:VTCompressionSession
    private let queue=DispatchQueue(label:"studio.cabin.encode",qos:.userInitiated)
    private let lock=NSLock(),frames:[Int],chunk:Int,fps:Int
    private var ready=[Int:CVPixelBuffer](),next=0
    // Called for every frame, with nothing if the encoder failed.
    private let packet:(Int,CMSampleBuffer?)->Void
    init?(_ size:Int,_ fps:Int,_ rate:Int,_ frames:[Int],_ chunk:Int,_ packet:@escaping(Int,CMSampleBuffer?)->Void) {
        var made:VTCompressionSession?
        guard VTCompressionSessionCreate(allocator:nil,width:Int32(size),height:Int32(size),codecType:kCMVideoCodecType_H264,encoderSpecification:nil,
                                         imageBufferAttributes:nil,compressedDataAllocator:nil,outputCallback:nil,refcon:nil,compressionSessionOut:&made)==noErr,let made else{return nil}
        session=made;self.frames=frames;self.chunk=chunk;self.fps=fps;self.packet=packet
        for (key,value) in [(kVTCompressionPropertyKey_ProfileLevel,kVTProfileLevel_H264_High_AutoLevel),(kVTCompressionPropertyKey_AverageBitRate,rate as CFNumber),
                            (kVTCompressionPropertyKey_AllowFrameReordering,kCFBooleanFalse),(kVTCompressionPropertyKey_ExpectedFrameRate,fps as CFNumber),
                            (kVTCompressionPropertyKey_MaxKeyFrameInterval,Lane.run(fps) as CFNumber),(kVTCompressionPropertyKey_RealTime,kCFBooleanFalse)] as [(CFString,CFTypeRef)] {
            VTSessionSetProperty(made,key:key,value:value)
        }
        VTCompressionSessionPrepareToEncodeFrames(made)
    }
    // From one key frame to the next: half a second, or 30 frames at least.
    static func run(_ fps:Int)->Int {max(30,fps/2)}
    // How many encoders work side by side on this machine.
    static func count(_ size:Int)->Int {
        guard let probe=Lane(size,60,16_000_000,[],1,{_,_ in}) else{return 1}
        defer{VTCompressionSessionInvalidate(probe.session)}
        var value:CFTypeRef?
        VTSessionCopyProperty(probe.session,key:kVTCompressionPropertyKey_RecommendedParallelizationLimit,allocator:nil,valueOut:&value)
        return clamp((value as? Int) ?? 1,1,4)
    }
    // Frames finish rendering in any order and are encoded in theirs.
    func add(_ i:Int,_ buffer:CVPixelBuffer) {
        lock.withLock{ready[i]=buffer}
        queue.async{ [self] in
            while next<frames.count,let b=lock.withLock({ready.removeValue(forKey:frames[next])}) {
                let i=frames[next],place=next
                next+=1
                // The session sees one unbroken stream, which keeps its rate
                // control even. Packets get their place in the movie afterwards.
                let first=place%chunk==0 ? [kVTEncodeFrameOptionKey_ForceKeyFrame:true] as CFDictionary:nil
                let status=VTCompressionSessionEncodeFrame(session,imageBuffer:b,presentationTimeStamp:CMTime(value:Int64(place),timescale:Int32(fps)),
                                                           duration:CMTime(value:1,timescale:Int32(fps)),frameProperties:first,infoFlagsOut:nil){ [packet,fps] error,_,sample in
                    guard error==noErr,let sample else{packet(i,nil);return}
                    var timing=CMSampleTimingInfo(duration:CMTime(value:1,timescale:Int32(fps)),presentationTimeStamp:CMTime(value:Int64(i),timescale:Int32(fps)),decodeTimeStamp:.invalid),moved:CMSampleBuffer?
                    CMSampleBufferCreateCopyWithNewTiming(allocator:nil,sampleBuffer:sample,sampleTimingEntryCount:1,sampleTimingArray:&timing,sampleBufferOut:&moved)
                    packet(i,moved)
                }
                if status != noErr {packet(i,nil)}
            }
            if next==frames.count {VTCompressionSessionCompleteFrames(session,untilPresentationTimeStamp:.invalid)}
        }
    }
    // Waits until no callback can arrive any more.
    func close() {
        queue.sync{VTCompressionSessionCompleteFrames(session,untilPresentationTimeStamp:.invalid);VTCompressionSessionInvalidate(session)}
    }
}
private struct Mismatch:Error {}
extension Scene {
    // Render straight into the encoder's own memory. Nil means the graphics
    // processor dropped the picture.
    func frame(_ time:Double,_ size:Int,_ pool:CVPixelBufferPool)->CVPixelBuffer? {
        var buffer:CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil,pool,&buffer)==0,let b=buffer,let gpu=Gpu.shared,let out=gpu.texture(of:b) else{return nil}
        let take=Take(gpu)
        picture(take,time,playing(),out)
        return take.finish() ? b:nil
    }
}
// Memory that both the graphics processor and the video encoder can use.
func framePool(_ size:Int)->CVPixelBufferPool? {
    var made:CVPixelBufferPool?
    CVPixelBufferPoolCreate(nil,nil,[kCVPixelBufferPixelFormatTypeKey:kCVPixelFormatType_32BGRA,kCVPixelBufferWidthKey:size,kCVPixelBufferHeightKey:size,
                                     kCVPixelBufferMetalCompatibilityKey:true,kCVPixelBufferIOSurfacePropertiesKey:[:] as CFDictionary] as CFDictionary,&made)
    return made
}
// A movie is not a recording of the stage. Every frame is drawn for its own time,
// however long that takes, and nothing is left out to keep up.
final class Movie {
    static let rates=[60,120]
    private let lock=NSLock()
    private var stop=false
    // Frames the GPU never managed, and a hook that lets --bench --faults fail some.
    private var spoiled=false
    private let rescue=NSLock()
    var fault:((_ frame:Int,_ attempt:Int)->Bool)?
    // Sees each picture on its way to the encoder, for the same check. Called
    // from the render workers, in any order.
    var seen:((_ frame:Int,CVPixelBuffer)->Void)?
    private var halted=false
    // A busy or restarted GPU can drop a frame. Try again, one frame at a time
    // and with growing pauses, before giving up on the export.
    private func attempt(_ i:Int,_ make:()->CVPixelBuffer?)->CVPixelBuffer? {
        func over()->Bool {lock.withLock{stop || spoiled || halted}}
        func draw(_ k:Int)->CVPixelBuffer? {
            let b=autoreleasepool{make()}
            return fault?(i,k)==true ? nil:b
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
    // `range` is in beats. Without one the movie covers the whole song. Tells how
    // many frames it has.
    @discardableResult func write(_ scene:Scene,_ clip:Clip?,to url:URL,size:Int=1080,fps:Int=60,range:ClosedRange<Double>?=nil,
               lanes:Int?=nil,progress:(Double)->Void)throws->Int {
        let count=lanes ?? Lane.count(size)
        do {return try encode(scene,clip,to:url,size,fps,range,count,progress)}
        catch is Mismatch {
            // The encoders disagree on the format, so let one do all the work.
            lock.withLock{halted=false}
            return try encode(scene,clip,to:url,size,fps,range,1,progress)
        }
    }
    private func encode(_ scene:Scene,_ clip:Clip?,to url:URL,_ size:Int,_ fps:Int,_ range:ClosedRange<Double>?,_ most:Int,_ progress:(Double)->Void)throws->Int {
        let p=scene.project,from=max(0,range?.lowerBound ?? 0),to=min(p.length,range?.upperBound ?? p.length)
        guard to>from else{throw Problem("Nothing to export in this range")}
        let frames=Int(ceil((to-from)*60/p.tempo*Double(fps)-1e-8))
        let temp=url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).mp4")
        let writer=try AVAssetWriter(outputURL:temp,fileType:.mp4)
        defer {
            if writer.status == .writing {writer.cancelWriting()}
            try? FileManager.default.removeItem(at:temp)
        }
        let audio=AVAssetWriterInput(mediaType:.audio,outputSettings:[
            AVFormatIDKey:kAudioFormatMPEG4AAC,AVNumberOfChannelsKey:2,AVSampleRateKey:48000,AVEncoderBitRateKey:256000])
        let silent=scene.visualOnly && clip==nil
        let mix=newMixer()!
        defer{freeMixer(mix)}
        // The loop area is for playback. A movie runs straight through.
        var straight=scene;straight.project.loopArea=nil
        straight.configure(mix); clip?.load(mix); Movie.cue(mix,from,p.tempo)
        let count=48000/fps
        let format=AVAudioFormat(commonFormat:.pcmFormatFloat32,sampleRate:48000,channels:2,interleaved:true)!
        var left=[Float](repeating:0,count:count),right=left

        // Chunks of about two seconds, dealt out in turn and equally long, so
        // that all lanes finish together.
        let run=Lane.run(fps),width=clamp(frames/(2*run),1,most),rounds=max(1,Int(ceil(Double(frames)/Double(width*4*run))))
        let chunk=Int(ceil(Double(frames)/Double(width*rounds*run)))*run
        let shares=(0..<width).map{l in (0..<rounds).flatMap{r -> Range<Int> in
            let start=(r*width+l)*chunk
            return min(frames,start)..<min(frames,start+chunk)
        }}
        // Render for every lane in turn.
        var order=[Int]();order.reserveCapacity(frames)
        for k in 0..<(shares.map(\.count).max() ?? 0) {for share in shares where k<share.count {order.append(share[k])}}

        let ready=DispatchSemaphore(value:0),jobs=DispatchGroup(),gate=NSLock()
        // Finished packets waiting for their turn. They are small. The pictures
        // are not, so only a window of those exists at any time.
        var packets=[Int:CMSampleBuffer](),broken=false
        // Counted up from zero, because a semaphore may not end below its first
        // value and a cancelled export leaves pictures behind.
        let window=DispatchSemaphore(value:0)
        for _ in 0..<min(24,ProcessInfo.processInfo.activeProcessorCount*2) {window.signal()}
        var lanes=[Lane]()
        // Never leave while a worker or an encoder still holds a buffer.
        defer{lock.withLock{halted=true};jobs.wait();lanes.forEach{$0.close()}}
        // Twice as many frames change half as much each, so they need more room but
        // not twice as much.
        let rate=(p.tracks.contains{$0.instrument>=6} ? 32_000_000:16_000_000)/5*(fps>60 ? 8:5)
        for share in shares {
            guard let lane=Lane(size,fps,rate,share,chunk,{i,sample in
                gate.withLock{if let sample {packets[i]=sample}else{broken=true}}
                window.signal();ready.signal()
            }) else{
                if width>1 {throw Mismatch()}
                throw Problem("Cannot start encoding")
            }
            lanes.append(lane)
        }
        guard let pool=framePool(size) else{throw Problem("Video buffer unavailable")}
        // Frames depend only on their time, so many of them render at once.
        let crew=DispatchQueue(label:"studio.cabin.export",qos:.userInitiated,attributes:.concurrent)
        let permits=DispatchSemaphore(value:6)
        var next=0
        func schedule(){
            while next<frames && window.wait(timeout:.now()) == .success {
                let i=order[next],lane=lanes[i/chunk%width]
                next+=1
                crew.async(group:jobs){
                    permits.wait()
                    let result=self.attempt(i){scene.frame(from+Double(i)/Double(fps)*p.tempo/60,size,pool)}
                    permits.signal()
                    if let result {self.seen?(i,result);lane.add(i,result)}
                    else{gate.withLock{broken=true};window.signal();ready.signal()}
                }
            }
        }
        var video:AVAssetWriterInput?
        var vi=0,ai=silent ? frames:0,deadline=Date().addingTimeInterval(30)
        while vi<frames || ai<frames {
            if cancelled {throw Problem("Cancelled")}
            let (packet,lost)=gate.withLock{(packets[vi],broken)}
            if lost {
                if cancelled {throw Problem("Cancelled")}
                throw Problem(lock.withLock{spoiled} ? "The graphics processor could not draw every frame, so no movie was saved. Close other apps that use it and export again.":"The video encoder stopped at frame \(vi), so no movie was saved. Try the export again.")
            }
            guard video==nil || writer.status == .writing,Date()<deadline else {throw writer.error ?? Problem("Encoding interrupted at frame \(vi), audio packet \(ai)")}
            schedule()
            if video==nil {
                // The file needs the stream's format before it can begin.
                guard let packet else{_=ready.wait(timeout:.now()+0.002);continue}
                let input=AVAssetWriterInput(mediaType:.video,outputSettings:nil,sourceFormatHint:CMSampleBufferGetFormatDescription(packet))
                writer.add(input)
                if !silent {writer.add(audio)}
                guard writer.startWriting() else{throw writer.error ?? Problem("Cannot start encoding")}
                writer.startSession(atSourceTime:.zero)
                video=input
            }
            let input=video!
            let canVideo=packet != nil && input.isReadyForMoreMediaData
            let canAudio=ai<frames && audio.isReadyForMoreMediaData
            if !canVideo && !canAudio {_=ready.wait(timeout:.now()+0.0005);continue}
            deadline=Date().addingTimeInterval(30)
            try autoreleasepool {
                if canVideo,let packet,!canAudio || vi<=ai {
                    if vi%chunk==0,vi<width*chunk,let mine=CMSampleBufferGetFormatDescription(packet),
                       let first=input.sourceFormatHint,!CMFormatDescriptionEqual(mine,otherFormatDescription:first) {throw Mismatch()}
                    guard input.append(packet) else{throw writer.error ?? Problem("Frame rejected")}
                    gate.withLock{_=packets.removeValue(forKey:vi)}
                    vi+=1
                    if vi%6==0 {progress(Double(vi)/Double(frames))}
                    if vi==frames {input.markAsFinished()}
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
        if fps>60 {try Movie.mark(temp)}
        try Movie.count(temp,frames,fps)
        if FileManager.default.fileExists(atPath:url.path){ _=try FileManager.default.replaceItemAt(url,withItemAt:temp) }
        else{try FileManager.default.moveItem(at:temp,to:url)}
        return frames
    }
    // QuickTime Player and Photos take a movie with 85 frames a second or more for
    // slow motion and play its middle at a quarter of the speed. A mark prevents
    // that, but AVAssetWriter leaves it out of an MP4. So it goes where an iPhone
    // puts it, to the end of the index, which is the last thing in the file.
    static let fullSpeed="com.apple.quicktime.full-frame-rate-playback-intent"
    static func mark(_ file:URL)throws {
        func number(_ n:Int)->[UInt8] {withUnsafeBytes(of:UInt32(n).bigEndian){Array($0)}}
        func atom(_ kind:[UInt8],_ body:[UInt8])->[UInt8] {number(body.count+8)+kind+body}
        func atom(_ kind:String,_ body:[UInt8])->[UInt8] {atom(Array(kind.utf8),body)}
        let hand=atom("hdlr",number(0)+number(0)+Array("mdta".utf8)+[UInt8](repeating:0,count:14))
        let keys=atom("keys",number(0)+number(1)+atom("mdta",Array(fullSpeed.utf8)))
        let list=atom("ilst",atom(number(1),atom("data",number(21)+number(0)+[1])))
        let mark=atom("meta",hand+keys+list)
        let f=try FileHandle(forUpdating:file);defer{try? f.close()}
        let end=try f.seekToEnd();var at:UInt64=0
        while at+8<=end {
            try f.seek(toOffset:at)
            guard let head=try f.read(upToCount:16) else{return}
            func value(_ r:Range<Int>)->UInt64 {head[r].reduce(0){$0<<8|UInt64($1)}}
            let short=value(0..<4),size=short==1 && head.count==16 ? value(8..<16):short
            guard size>=8 else{return}
            if head[4..<8].elementsEqual("moov".utf8) {
                // Anywhere else it would push the pictures out of their places.
                guard short==size,at+size==end else{return}
                try f.seekToEnd();try f.write(contentsOf:mark)
                try f.seek(toOffset:at);try f.write(contentsOf:number(Int(size)+mark.count))
                return
            }
            at+=size
        }
    }
    // Reads the finished file once more. Only a movie with every frame in it, each
    // at its own time, is saved.
    static func count(_ file:URL,_ frames:Int,_ fps:Int)throws {
        let asset=AVURLAsset(url:file)
        guard let track=asset.tracks(withMediaType:.video).first else{throw Problem("The movie has no picture, so it was not saved.")}
        let reader=try AVAssetReader(asset:asset),out=AVAssetReaderTrackOutput(track:track,outputSettings:nil)
        out.alwaysCopiesSampleData=false;reader.add(out);reader.startReading()
        var n=0
        while let s=out.copyNextSampleBuffer() {
            for k in 0..<CMSampleBufferGetNumSamples(s) {
                var t=CMSampleTimingInfo()
                CMSampleBufferGetSampleTimingInfo(s,at:k,timingInfoOut:&t)
                guard t.presentationTimeStamp==CMTime(value:Int64(n),timescale:Int32(fps)) else{throw Problem("Frame \(n) of the movie is not in its place, so it was not saved.")}
                n+=1
            }
        }
        guard reader.status == .completed,n==frames else{throw reader.error ?? Problem("The movie has \(n) of \(frames) frames, so it was not saved.")}
    }
}

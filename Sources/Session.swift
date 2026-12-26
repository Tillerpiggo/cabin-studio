import AppKit
import AVFoundation
import Accelerate
import AudioToolbox
import CoreMIDI

func clamp<T:Comparable>(_ x:T,_ a:T,_ b:T)->T { min(b,max(a,x)) }
let instruments = ["Confluence Rush","Sine Stack","Orrery","Clover","Starfall","Prism","Supernova","Eventide","Seismic","Helix","Lattice","Rosette","Loom","Rift","Murmur","Masque","Solids","Pop","Passage"]+stagings.map(\.name)+["Chroma","Text"]
let families = ["Perspective","Waves","Orbit","Harmonics","Particles","Geometry","Metal · Particles","Metal · Water","Bass · Water","Metal · Shapes","Metal · Mirrors","Metal · Ink","Metal · Thread","Warps the stage","Metal · Swarm","Dancing masks","Metal · Ray-traced","Metal · Flat color","Metal · Tunnel"]+stagings.map(\.family)+["Colors the stage","Metal · Words"]
let tones = [0x67caff,0xffa656,0x57f4c0,0xfa86b8,0xb199ff,0xffdf7a,0xe7f1ff]
let keys = ["A","S","D"]
struct Problem: LocalizedError {
    var errorDescription:String?
    init(_ message:String) { errorDescription=message }
}
struct Hit: Codable, Equatable {
    var v:Double = 0.9
    var originalD:Double = 0
    var peak:Double = 0
    var weight:Double = 0
}
struct Track: Codable, Equatable {
    var name:String, color:Int
    var instrument=0, mute=false, solo=false
    var volume=0.88, height=1.0, width=1.0, drive=1.0, gap=1.0
    var hits=[Int:Hit]()
    var envelope=[Int:Double]()
    var midi:Part?
    var shapeMap:[Int:Int]?,helixMode:Int?
    var loomPlay:Int?,loomInner:Int?,loomTurn:Int?
    var riftBuild:Bool?,murmurPath:Int?
    var burstMode:Int?, bassMode:Int?
    var parent:UUID?, laneOrder:Double?, curves:[String:[Int:Double]]?
    // Effect lanes: which effect, the track it processes, and its switches.
    var fx:Int?,host:UUID?,extra:[String:Double]?
    // What a Clones effect builds, or nil for its default pads.
    var rig:CloneRig?
    // Stereo position of the track's sound, -1 left to 1 right.
    var pan:Double?
    // A drum lane that was deleted. See Copies.swift.
    var gone:Bool?
    // The model an Exhibit shows, by its file name in the Models folder.
    var model:String?
    // The tracks that a Chroma colors, by the id of their notes. nil is all of them.
    var paints:[UUID]?
    // Styles of a Text track that differ from the ones it came with, by pad.
    var styles:[Int:WordStyle]?
    func value(_ t:Double,_ parameter:String="Height") -> Double {
        let envelope=points(parameter)
        let x=t*4
        var a = -1, b=Int.max
        for k in envelope.keys {
            if Double(k)<=x {a=max(a,k)} else {b=min(b,k)}
        }
        guard let l=envelope[a] else{return envelope[b] ?? 1}
        guard let h=envelope[b] else{return l}
        return l+(h-l)*(x-Double(a))/Double(b-a)
    }
}
struct Project: Codable, Equatable {
    var stacks:[Stack]?
    var loopArea:LoopArea?
    // Arrangement markers and MIDI controllers, both optional.
    var markers:[Marker]?,links:[Link]?
    var detected:Double?, manual:Bool?
    var version=1, name="Backbeat", tempo=120.0, bars=1, looping=true, score=false
    var tracks=[Track(name:"Kick",color:0),Track(name:"Snare",color:1),Track(name:"Hi-hat",color:2)]
    var music="", backing=0.9, kit=0.9, glow=0.0, spin=0.0
    var length:Double { score ? 18982.0/30 : Double(bars*4) }
    var audioURL:URL? {
        if music=="@bed" || (music=="@tide" && name=="Eventide") {return Bundle.main.url(forResource:"EventideBed",withExtension:"wav")}
        if music=="@tide" {return Bundle.main.url(forResource:"Eventide",withExtension:"wav")}
        if music=="@mix" {return Bundle.main.url(forResource:"arealsong_mix",withExtension:"mp3")}
        return music.isEmpty ? nil : URL(fileURLWithPath:music)
    }
    func enabled(_ r:Int)->Bool {
        if tracks[r].mute || tracks[r].gone==true {return false}
        if tracks[r].isFX {return hostIndex(r).map(enabled) ?? false}
        var solo=tracks[r].solo
        for id in lineage(.lane(r)) {
            if let g=group(id) {
                if g.mute {return false}
                if g.solo {solo=true}
            }
        }
        return solo || !soloed
    }
    static func beat(_ index:Int=0)->Project {
        var p=Project()
        let patterns=[[[0,6,10],[4,12],[0,2,4,6,8,10,12,14]],
                      [[0,4,8,12],[4,11,12],[2,3,6,10,14,15]],
                      [[0,7,11],[3,8,14],[0,3,6,9,12,15]],
                      [[0,2,10],[6,13],[0,4,7,8,11,14,15]]]
        p.name=["Backbeat","Night Drive","Crosscurrent","Half Light"][index]
        p.tempo=[120,126,108,88][index]
        for r in 0..<3 {
            for i in patterns[index][r] {p.tracks[r].hits[i]=Hit(v:i%4==0 ? 1:0.72)}
        }
        return p
    }
    static func song() throws -> Project {
        var p=Project()
        p.name="Confluence Rush"; p.score=true; p.looping=false; p.bars=159
        p.kit=0; p.music="@mix"; p.backing=1
        guard let url=Bundle.main.url(forResource:"depth",withExtension:"dat") else {throw Problem("Score missing")}
        let data=try Data(contentsOf:url)
        data.withUnsafeBytes { bytes in
            for e in bytes.bindMemory(to:E.self) {
                let r=Int(e.r)
                p.tracks[r].name=["Bass","Harmony","Melody"][r]
                p.tracks[r].hits[Int(e.t*4)]=Hit(v:min(1,Double(e.w)),originalD:Double(e.d),peak:Double(e.peak),weight:Double(e.w))
            }
        }
        return p
    }
    func validate() throws {
        guard (1...5).contains(version),tracks.count>=3,(1...512).contains(bars),(40...240).contains(tempo),
              (!score || bars==159),[spin,glow,kit,backing].allSatisfy({(0...1).contains($0)}) else {throw Problem("Unsupported project")}
        if let a=loopArea {
            guard a.start>=0,a.length>=0.25,a.end<=length else {throw Problem("Invalid loop area")}
        }
        let groupIDs=Set(groups.map{$0.id})
        guard groupIDs.count==groups.count,groups.allSatisfy({g in
            !lineage(.stack(g.id)).contains(g.id) && (g.parent==nil || groupIDs.contains(g.parent!))
        }) else {throw Problem("Invalid stack structure")}
        guard (markers ?? []).allSatisfy({$0.beat.isFinite && $0.beat>=0 && $0.beat<=2048}),
              tracks.allSatisfy({(-1...1).contains($0.pan ?? 0)}) else{throw Problem("Invalid marker or pan")}
        var ids=Set<UUID>()
        let hosts=Set(tracks.compactMap{$0.isFX ? nil:$0.midi?.id})
        for (index,a) in tracks.enumerated() {
            guard (a.fx==nil)==(a.host==nil),a.fx==nil || (index>=3 && fxKinds.indices.contains(a.fx!) && hosts.contains(a.host!) && a.instrument==fxLane),
                  (a.extra ?? [:]).allSatisfy({$0.value.isFinite && (0...64).contains($0.value)}) else{throw Problem("Invalid effect lane")}
            guard a.rig==nil || (a.fx==clonesFX && a.rig!.valid) else{throw Problem("Invalid clones")}
            guard a.gone==nil || index<3 else{throw Problem("Invalid track data")}
            guard a.parent==nil || groupIDs.contains(a.parent!),
                  (a.curves ?? [:]).allSatisfy({parameters.contains($0.key) && $0.value.allSatisfy{(0...8200).contains($0.key) && (0...2).contains($0.value)}}) else{throw Problem("Invalid automation or stack")}
            guard (a.midi != nil)==(version>=3 || index>=3) else {throw Problem("Missing MIDI track data")}
            if let m=a.midi {
                guard m.validateRegions(length),ids.insert(m.id).inserted,(0...16).contains(m.input),
                      m.drum==(index<3 ? index:nil),
                      a.hits.isEmpty || (score && index<3 && a.hits.keys.allSatisfy{Double($0)/4>=length}),
                      Set(m.notes.map(\.id)).count==m.notes.count,
                      m.notes.compactMap(\.calibration).allSatisfy({(0...2048).contains($0.originalD) && (0...1000).contains($0.peak) && (0...3).contains($0.weight)}),
                      m.notes.allSatisfy({(0...127).contains($0.pitch) && (0...1).contains($0.velocity) && $0.start>=0 && $0.start<=2048 && $0.duration>0 && $0.duration<=2048 && abs($0.feel ?? 0)<=2048}) else {throw Problem("Invalid MIDI part")}
            }
            guard a.isFX || instruments.indices.contains(a.instrument),tones.indices.contains(a.color),
            [a.volume,a.height,a.width,a.drive,a.gap].allSatisfy({(0...3).contains($0)}),
            a.hits.allSatisfy({(0..<(score ? 2541:bars*16)).contains($0.key) && (0...1).contains($0.value.v) && (0...2048).contains($0.value.originalD) && (0...1000).contains($0.value.peak) && (0...3).contains($0.value.weight)}),
            a.envelope.allSatisfy({(0...8200).contains($0.key) && (0...2).contains($0.value)}) else {throw Problem("Invalid track data")}
        }
    }
}

// A prepared score keeps the original per-event calibration until a hit is edited.
struct Scene {
    var project:Project {didSet {cast=Cast(project)}}
    // What frames have worked out about this project so far.
    var cast:Cast
    var helixClock:Double?
    // Beats of written notes being previewed, by live event id.
    var placed=[UUID:Double]()
    // Pads that chose a look for Passage, and how far a paused flight has gone.
    var touches=[Touch](),coast=0.0
    var events=[[E]](), notes=[Note]()
    var spectrum=[Float](), audition=false
    // `bare` pictures stand on black. `nightly` is false when Rush leaves its
    // night sky out.
    var bare=false,nightly=true
    // All that is on stage, while only some of it is drawn.
    var company:Cast?
    // The editor passes its index, which has most of this from the last edit.
    init(_ input:Project,_ clip:Clip?=nil,_ index:EditIndex?=nil) {
        var p=input
        for r in p.tracks.indices {
            if let m=p.tracks[r].midi,m.regions?.contains(where:{$0.repeats})==true {
                let words=p.tracks[r].instrument==textID
                p.tracks[r].midi?.notes=index?.played(r,m) ?? m.performedNotes()
                p.tracks[r].midi?.regions=words ? m.laps:nil
            }
        }
        project=p;cast=Cast(p)
        if let clip,p.tracks.contains(where:{$0.instrument==8 && $0.bassSource==2}) {
            spectrum=clip.analysis.spectrum(clip)
        }
        (events,notes)=index?.drumRows(p){Scene.drums(p)} ?? Scene.drums(p)
    }
    // The kit's hits for the mixer and the crossings the first three lanes draw.
    static func drums(_ p:Project)->([[E]],[Note]) {
        var events=[[E]](),notes=[Note]()
        for (r,tr) in p.tracks.prefix(3).enumerated() {
            var row=[E]()
            let strikes=tr.drumNotes(r)
            if p.enabled(r) {
                // Chords sound together. A visual arm has one crossing per
                // onset and still accelerates towards the next distinct hit.
                var i=0
                while i<strikes.count {
                    let t=strikes[i].start
                    var strongest=strikes[i]
                    repeat {
                        let n=strikes[i]
                        if n.velocity>strongest.velocity {strongest=n}
                        if t<p.length && (tr.kitVoice != nil || (tr.midi==nil && tr.instrument != 8 && !tr.visualFX)) {
                            notes.append(Note(t:t,row:Int32(r),v:Float(n.velocity*tr.level(t)),tune:Int32(n.pitch-drumRoots[r]),duration:Float(n.duration),pan:Float(tr.pan ?? 0),lane:Int32(r)))
                        }
                        i+=1
                    }while i<strikes.count && strikes[i].start==t
                    let h=strongest.calibration.flatMap{$0.v==strongest.velocity ? $0:nil} ?? Hit(v:strongest.velocity)
                    let end=i<strikes.count ? strikes[i].start : (p.looping ? p.length+strikes[0].start : max(t+0.25,p.length))
                    let d=max(0.125,(p.score && i==strikes.count && h.originalD>0) ? h.originalD:end-t)
                    let original=d==h.originalD
                    let peak=original ? h.peak:min([410,470,245][r],d*[110,150,86][r]*(0.48+0.92*h.v))
                    let w=original ? h.weight:0.44+0.65*h.v
                    row.append(E(r:Int32(r),t:Float(t),d:Float(d),peak:Float(peak),w:Float(w)))
                }
            }
            events.append(row)
        }
        notes.sort{$0.t<$1.t}
        return (events,notes)
    }
    func nearby(_ r:Int,_ time:Double)->[E] {
        let t=Float(time), n=Float(project.length), row=events[r]
        if row.isEmpty {return []}
        let bars=cast.once("events \(r)",of:-1){Bars(row.map{(Double($0.t),Double($0.t+$0.d))})}
        var out=[E]()
        for loop in (project.looping ? -1...2 : 0...0) {
            let delta=Float(loop)*n,x=Double(t-delta)
            for i in bars.near(x-2.01,x+6.01) {
                var e=row[i]
                if e.t+delta<=t+6 && e.t+e.d+delta>=t-2 {e.t+=delta; out.append(e)}
            }
        }
        return out
    }
    func configure(_ mixer:UnsafeMutableRawPointer,_ ignore:Set<UUID>=[]) {
        let p=project
        let bass=synthNotes(ignore)
        updateMix(mixer,notes,Int32(notes.count),p.tempo,p.length,p.loops,Float(p.backing),Float(p.kit))
        loopRange(mixer,p.cycle?.start ?? 0,p.cycle?.end ?? 0)
        setBass(mixer,bass,Int32(bass.count))
        let gates=muteGates()
        setGates(mixer,gates,Int32(gates.count))
    }
}
struct Clip {
    let analysis=Analysis()
    let samples:[Float], rate:Double, peaks:[Float]
    init(_ url:URL)throws {
        let file=try AVAudioFile(forReading:url)
        rate=file.processingFormat.sampleRate
        guard file.length>0, Double(file.length)/rate<1800 else {throw Problem("Choose an audio file shorter than 30 minutes.")}
        let pcm=try Clip.parallel(url,Int(file.length)) ?? Clip.serial(file)
        let n=pcm.count/2
        samples=pcm
        // Bin k covers every sample with i*2400/n == k.
        peaks=(0..<2400).map{k in
            let from=(k*n+2399)/2400,to=min(n,((k+1)*n+2399)/2400)
            guard to>from else{return 0}
            var a:Float=0,b:Float=0
            pcm.withUnsafeBufferPointer{
                vDSP_maxmgv($0.baseAddress!+2*from,2,&a,vDSP_Length(to-from))
                vDSP_maxmgv($0.baseAddress!+2*from+1,2,&b,vDSP_Length(to-from))
            }
            return max(a,b)
        }
    }
    // Decode frames [from,to) into interleaved stereo at `out`.
    private static func read(_ file:AVAudioFile,_ from:Int,_ to:Int,_ out:UnsafeMutablePointer<Float>)throws->Int {
        file.framePosition=AVAudioFramePosition(from)
        guard let buffer=AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:AVAudioFrameCount(to-from)) else{throw Problem("Unsupported audio format")}
        try file.read(into:buffer,frameCount:AVAudioFrameCount(to-from))
        guard let data=buffer.floatChannelData else{throw Problem("Unsupported audio format")}
        var split=DSPSplitComplex(realp:data[0],imagp:data[file.processingFormat.channelCount>1 ? 1:0])
        out.withMemoryRebound(to:DSPComplex.self,capacity:Int(buffer.frameLength)){
            vDSP_ztoc(&split,1,$0,2,vDSP_Length(buffer.frameLength))
        }
        return Int(buffer.frameLength)
    }
    private static func serial(_ file:AVAudioFile)throws->[Float] {
        let n=Int(file.length)
        return try [Float](unsafeUninitializedCapacity:n*2){out,count in
            count=2*(try read(file,0,n,out.baseAddress!))
        }
    }
    // Decode long files in overlapping sections on all cores. Compressed
    // formats do not promise sample-exact seeking, so every seam is compared
    // and any difference falls back to one continuous decode.
    private static func parallel(_ url:URL,_ n:Int)->[Float]? {
        let parts=min(8,ProcessInfo.processInfo.activeProcessorCount),lap=4096
        guard parts>1,n>parts*lap*8 else{return nil}
        var exact=true
        let lock=NSLock()
        let pcm=[Float](unsafeUninitializedCapacity:n*2){out,count in
            let base=out.baseAddress!
            var seams=[[Float]](repeating:[],count:parts)
            DispatchQueue.concurrentPerform(iterations:parts){k in
                let from=n*k/parts,to=n*(k+1)/parts,early=k==0 ? 0:lap
                let good:Bool
                do {
                    // Check the overlap separately. It belongs to the previous section.
                    let file=try AVAudioFile(forReading:url)
                    let section=UnsafeMutablePointer<Float>.allocate(capacity:2*(to-from+early))
                    defer{section.deallocate()}
                    good=try read(file,from-early,to,section)==to-from+early
                    if good {
                        (base+2*from).initialize(from:section+2*early,count:2*(to-from))
                        let seam=Array(UnsafeBufferPointer(start:section,count:2*early))
                        lock.withLock{seams[k]=seam}
                    }
                }catch{lock.withLock{exact=false};return}
                if !good {lock.withLock{exact=false}}
            }
            if exact {
                for k in 1..<parts where memcmp(seams[k],base+2*(n*k/parts-lap),8*lap) != 0 {exact=false}
            }
            count=exact ? n*2:0
        }
        return exact ? pcm:nil
    }
    func load(_ mixer:UnsafeMutableRawPointer){soundtrack(mixer,samples,Int32(samples.count/2),rate)}
    var duration:Double {Double(samples.count/2)/rate}
}
final class Audio {
    let engine=AVAudioEngine(), mixer=newMixer()!
    var clip:Clip?, url:URL?
    // macOS can take seconds to hand over the output device. Open it away from
    // the main thread. Until then the engine belongs to `opener`.
    private(set) var opening=false
    private let opener=DispatchQueue(label:"studio.cabin.audio",qos:.userInitiated)
    func open(_ failed:@escaping (Error)->Void){
        guard !opening else{return}
        opening=true
        opener.async{ [self] in
            let result=Result{try start()}
            DispatchQueue.main.async{ [self] in
                opening=false
                if case .failure(let e)=result {failed(e)}
            }
        }
    }
    func wait(){opener.sync{}}
    // The first question to the sound hardware takes a third of a second, and
    // macOS asks one on the main thread as soon as the window is up. Asking
    // before AppKit starts means that nobody has to wait for the answer.
    static func wake() {
        var at=AudioObjectPropertyAddress(mSelector:kAudioHardwarePropertyDefaultOutputDevice,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        var id=AudioDeviceID(0),size=UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),&at,0,nil,&size,&id)
    }
    private var node:AVAudioSourceNode?
    private func start() throws {
        if node != nil {try engine.start();return}
        let ptr=mixer
        let format=AVAudioFormat(standardFormatWithSampleRate:48000,channels:2)!
        let node=AVAudioSourceNode(format:format) { _,_,count,list in
            let out=UnsafeMutableAudioBufferListPointer(list)
            audioBlock(ptr,out[0].mData!.assumingMemoryBound(to:Float.self),out[1].mData!.assumingMemoryBound(to:Float.self),Int32(count))
            return noErr
        }
        self.node=node
        engine.attach(node); engine.connect(node,to:engine.mainMixerNode,format:format)
        try engine.start()
    }
    func load(_ p:Project) throws {
        guard p.audioURL != url else{return}
        let c=try p.audioURL.map{try Clip($0)}
        if let c {c.load(mixer)} else {soundtrack(mixer,nil,0,48000)}
        clip=c;url=p.audioURL
    }
    deinit {engine.stop();freeMixer(mixer)}
}
func rowFor(_ note:UInt8)->Int {
    switch note {case 35,36:return 0;case 37...40:return 1;case 42,44,46,49,51:return 2;default:return Int(note)%3}
}
final class Midi {
    var client=MIDIClientRef(), port=MIDIPortRef(), count=0
    var tap:((Int,Int,Double)->Void)?,turn:((Int,Int,Double)->Void)?, changed:(()->Void)?
    // CoreMIDI can block while its server starts, and calls back on the run loop
    // that made the client. Give it a thread of its own.
    func start(){
        let thread=Thread{ [weak self] in
            self?.open()
            while true {autoreleasepool{_=RunLoop.current.run(mode:.default,before:.distantFuture)}}
        }
        thread.name="Cabin Studio MIDI";thread.qualityOfService = .userInteractive
        thread.start()
    }
    private func open(){
        RunLoop.current.add(Port(),forMode:.default)
        guard MIDIClientCreateWithBlock("Cabin Studio" as CFString,&client,{[weak self] n in
            if n.pointee.messageID == .msgSetupChanged {self?.connect()}
        }) == noErr else{return}
        MIDIInputPortCreateWithProtocol(client,"Pads" as CFString,._1_0,&port){ [weak self] list,_ in
            list.unsafeSequence().forEach { packet in
                for word in packet.words() where (word & 0xf0f00000)==0x20b00000 {
                    let ch=Int((word>>16)&15)+1,number=Int((word>>8)&127),v=Double(word&127)/127
                    DispatchQueue.main.async{self?.turn?(ch,number,v)}
                }
                for word in packet.words() where (word & 0xf0e00000)==0x20800000 {
                    let v=word&127, key=UInt8((word>>8)&127)
                    let ch=Int((word>>16)&15)+1, velocity=(word & 0x00100000)==0 ? 0:Double(v)/127
                    DispatchQueue.main.async{self?.tap?(ch,Int(key),velocity)}
                }
            }
        }
        connect()
    }
    private func connect(){
        guard port != 0 else{return}
        var count=0
        for i in 0..<MIDIGetNumberOfSources(){
            let src=MIDIGetSource(i)
            MIDIPortDisconnectSource(port,src)
            if MIDIPortConnectSource(port,src,nil)==noErr {count+=1}
        }
        DispatchQueue.main.async{ [weak self] in
            guard let self else{return}
            self.count=count;changed?()
        }
    }
    deinit {if client != 0 {MIDIClientDispose(client)}}
}

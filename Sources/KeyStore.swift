import AppKit
import CryptoKit
import ImageIO
import QuartzCore
import UniformTypeIdentifiers

// Finished clips, in memory and in a folder of limited size, and the list of
// those still to draw. The main thread only asks. Reading, drawing and writing
// happen on queues that nobody waits for.

// One look of a lane and what its clips are called.
final class KeyCast {
    let look:KeyLook,aspect:Double
    private let seal:SHA256
    private var names=[Int:String]()
    // Another build of the program may draw differently.
    private static let edition:Data = {
        let files=[Bundle.main.executableURL].compactMap{$0}+(Bundle.main.urls(forResourcesWithExtension:"metal",subdirectory:nil) ?? [])
        return Data(files.map{ url in
            let v=try? url.resourceValues(forKeys:[.fileSizeKey,.contentModificationDateKey])
            return "\(url.lastPathComponent) \(v?.fileSize ?? 0) \(v?.contentModificationDate?.timeIntervalSince1970 ?? 0)"
        }.sorted().joined(separator:"\n").utf8)
    }()
    init(_ look:KeyLook) {
        self.look=look;aspect=KeyFrame(look,60).aspect
        let coder=JSONEncoder();coder.outputFormatting = .sortedKeys
        var h=SHA256();h.update(data:Self.edition);h.update(data:(try? coder.encode(look)) ?? Data())
        seal=h
    }
    func name(_ action:Int)->String {
        if let n=names[action] {return n}
        var h=seal;h.update(data:Data("\(action)".utf8))
        let n=h.finalize().prefix(16).map{String(format:"%02x",$0)}.joined()
        names[action]=n
        return n
    }
    func order(_ action:Int,large:Bool=false)->KeyStore.Order {.init(name:name(action)+(large ? "L":""),look:look,action:action,large:large)}
}

extension KeySheet {
    convenience init?(_ file:URL) {
        guard let source=CGImageSourceCreateWithURL(file as CFURL,nil),CGImageSourceGetStatus(source) == .statusComplete,
              let image=CGImageSourceCreateImageAtIndex(source,0,nil),image.width>0,image.width%Self.across==0,image.height%Self.down==0 else{return nil}
        self.init(wide:image.width/Self.across,tall:image.height/Self.down)
        bitmap{$0.draw(image,in:R(x:0,y:0,width:image.width,height:image.height))}
        chooseStill()
        let notes=(CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any])?[kCGImagePropertyExifDictionary] as? [CFString:Any]
        let c=(notes?[kCGImagePropertyExifUserComment] as? String ?? "").split(separator:" ").compactMap{Double($0)}
        guard c.count==4 else{return nil}
        crop=R(x:c[0],y:c[1],width:c[2],height:c[3])
    }
    var jpeg:Data? {
        let data=NSMutableData()
        guard let image,let out=CGImageDestinationCreateWithData(data,UTType.jpeg.identifier as CFString,1,nil) else{return nil}
        CGImageDestinationAddImage(out,image,[kCGImageDestinationLossyCompressionQuality:0.86,
            kCGImagePropertyExifDictionary:[kCGImagePropertyExifUserComment:"\(crop.minX) \(crop.minY) \(crop.width) \(crop.height)"]] as CFDictionary)
        return CGImageDestinationFinalize(out) ? data as Data:nil
    }
}

final class KeyStore {
    struct Order {let name:String,look:KeyLook,action:Int,large:Bool}
    // Tests must not fill or read the folder of the real program.
    static let shared=KeyStore(Duo.testing ? FileManager.default.temporaryDirectory.appendingPathComponent("CabinKeys-\(getpid())"):
        FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask).first?.appendingPathComponent(Bundle.main.bundleIdentifier ?? "studio.cabin").appendingPathComponent("Keys"))
    let folder:URL?
    var limit=96<<20,room=64<<20    // bytes in memory, bytes on disk
    var ready:()->Void={}
    private(set) var busy=false,last=0.0,drawn=0,read=0
    private var sheets=[String:(sheet:KeySheet,used:Int)](),turn=0,bytes=0
    private var asked=[String](),wanted=[Order]()
    private var reading=Set<String>(),absent=Set<String>(),broken=Set<String>()
    private var painter:(name:String,work:KeyPainter)?
    private var costs=[0.002,0.006]
    private let files=DispatchQueue(label:"studio.cabin.keys",qos:.utility,autoreleaseFrequency:.workItem)
    private var stored:Int?         // on disk, known to `files` only
    init(_ folder:URL?) {self.folder=folder}

    func sheet(_ name:String)->KeySheet? {
        guard let s=sheets[name]?.sheet else{return nil}
        turn+=1;sheets[name]!.used=turn
        return s
    }
    // Everything on screen right now, the most urgent first.
    func want(_ list:[Order]) {
        let names=list.map(\.name)
        guard names != asked else{return}
        asked=names;wanted=list.filter{sheets[$0.name]==nil && !broken.contains($0.name)}
        for o in wanted where !o.large && !absent.contains(o.name) && !reading.contains(o.name) {fetch(o.name)}
    }
    private var next:Order? {wanted.first{!reading.contains($0.name)}}
    var waiting:Bool {next != nil}
    var settled:Bool {!busy && wanted.isEmpty}
    var missing:Int {wanted.count}
    // Seconds that one more moment of the next clip takes.
    var cost:Double {costs[next?.large==true ? 1:0]}
    // Draws up to `count` more moments of the most urgent clip and calls back when
    // the graphics processor is free again.
    func paint(_ count:Int,_ then:@escaping()->Void={}) {
        guard !busy,let o=next else{return}
        busy=true;last=CACurrentMediaTime()
        let begun=painter?.name==o.name ? painter?.work:nil
        Duo.queue.async { [self] in
            let work=begun ?? KeyPainter(KeyScene(o.look,o.action,large:o.large),tall:o.large ? 272:96)
            let begin=CACurrentMediaTime(),drew=work?.paint(count) ?? 0
            // The first one of all also builds shaders. Do not learn from that.
            let spent=min(0.05,(CACurrentMediaTime()-begin)/Double(max(1,drew)))
            DispatchQueue.main.async { [self] in
                busy=false;painter=nil
                if drew>0,let work {
                    costs[o.large ? 1:0]=costs[o.large ? 1:0]*0.5+spent*0.5
                    if work.finished {
                        drawn+=1;add(o.name,work.sheet)
                        if !o.large {write(o.name,work.sheet);absent.remove(o.name)}
                        ready()
                    }else{painter=(o.name,work)}
                }else{broken.insert(o.name);wanted.removeAll{$0.name==o.name}}
                then()
            }
        }
    }
    private func add(_ name:String,_ sheet:KeySheet) {
        turn+=1;sheets[name]=(sheet,turn);bytes+=sheet.bytes;wanted.removeAll{$0.name==name}
        let shown=Set(asked)
        func drop(_ n:String) {bytes-=sheets.removeValue(forKey:n)?.sheet.bytes ?? 0}
        let old=sheets.filter{!shown.contains($0.key)}.sorted{$0.value.used<$1.value.used}.map(\.key)
        // The large ones are for one key at a time and quickly drawn again.
        for n in old.filter({$0.hasSuffix("L")}).dropLast(3) {drop(n)}
        for n in old where bytes>limit {drop(n)}
    }

    // MARK: Folder
    private func url(_ name:String)->URL? {folder?.appendingPathComponent(name+".jpg")}
    private func fetch(_ name:String) {
        guard let url=url(name) else{absent.insert(name);return}
        reading.insert(name)
        files.async { [self] in
            let sheet=KeySheet(url)
            // What was looked at last is thrown away last.
            if sheet != nil {try? FileManager.default.setAttributes([.modificationDate:Date()],ofItemAtPath:url.path)}
            DispatchQueue.main.async { [self] in
                reading.remove(name)
                if let sheet {read+=1;add(name,sheet);ready()}else{absent.insert(name)}
            }
        }
    }
    private func write(_ name:String,_ sheet:KeySheet) {
        guard let folder,let url=url(name) else{return}
        files.async { [self] in
            guard let data=sheet.jpeg else{return}
            try? FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            guard (try? data.write(to:url,options:.atomic)) != nil else{return}
            stored=(stored ?? listing().reduce(0){$0+$1.size}-data.count)+data.count
            if stored!>room {sweep()}
        }
    }
    private func listing()->[(url:URL,size:Int,date:Date)] {
        let keys:[URLResourceKey]=[.fileSizeKey,.contentModificationDateKey]
        return (folder.flatMap{try? FileManager.default.contentsOfDirectory(at:$0,includingPropertiesForKeys:keys)} ?? []).map{
            let v=try? $0.resourceValues(forKeys:Set(keys))
            return ($0,v?.fileSize ?? 0,v?.contentModificationDate ?? .distantPast)
        }
    }
    // Makes room for a while, so that this does not happen with every clip.
    private func sweep() {
        var left=0
        for f in listing().sorted(by:{$0.date>$1.date}) {
            if left+f.size>room*4/5 {try? FileManager.default.removeItem(at:f.url)}else{left+=f.size}
        }
        stored=left
    }
    // For the tests. Waits until everything written so far is on disk.
    func flush() {files.sync{}}
    // For the tests. Everything has to be drawn again.
    func forget() {
        flush();if let folder {try? FileManager.default.removeItem(at:folder)}
        sheets=[:];bytes=0;painter=nil;asked=[];wanted=[];absent=[];stored=nil
    }
}

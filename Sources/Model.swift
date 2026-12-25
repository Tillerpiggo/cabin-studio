import AppKit
import Metal
import simd
import ImageIO

// A model from Blender, as the graphics processor draws it. A file has a short
// description in JSON, then the corners, the triangles, the poses of its
// motion and its pictures. Resources/Blender/export.py writes the same file.
struct ModelHead:Codable {
    struct Run:Codable {var material:Int,start:Int,count:Int}
    struct Paint:Codable {
        var name="Plain",base:[Float]=[0.8,0.8,0.8,1],metal:Float=0,rough:Float=0.5,coat:Float=0
        // 0 solid, 1 glass, 2 plain light
        var kind=0
        // The light it gives off, and how much of that only shows when played.
        var glow:[Float]=[0,0,0],played:Float=0
        var skin:[Float]=[1,1,1],thin:Float=0,film:[Float]=[0,1]
        // Color, normals, occlusion with roughness and metal, light: -1 for none.
        var maps=[-1,-1,-1,-1],double=true
    }
    // A lamp or an empty from the file. Lamps have a color.
    struct Mark:Codable {var name:String,at:[Float],color:[Float]}
    // The same model with fewer triangles, and how far that is from the whole.
    struct Step:Codable {var parts:[Run],error:Float}
    var version=1,name="Model",center:[Float]=[0,0,0],extent:[Float]=[1,1,1]
    var corners=0,indices=0,poses=0,baked=false,seconds=0.0
    var parts=[Run](),materials=[Paint](),images=[Int](),marks:[Mark]?,steps:[Step]?
}
struct ModelFile {
    static let magic=Data("CABINPRP".utf8),small=Data("CABINPRZ".utf8)
    var head:ModelHead,corners:Data,faces:Data,motion:Data,images:[Data]
    init(head:ModelHead,corners:Data,faces:Data,motion:Data=Data(),images:[Data]=[]) {
        self.head=head;self.corners=corners;self.faces=faces;self.motion=motion;self.images=images
    }
    init(_ file:Data) throws {
        var data=file
        if data.prefix(8)==ModelFile.small {
            guard let open=try? (data.dropFirst(8) as NSData).decompressed(using:.lzfse) else{throw Problem("This model is damaged")}
            data=open as Data
        }
        guard data.prefix(8)==ModelFile.magic,data.count>16 else{throw Problem("This is not a Cabin Studio model")}
        let bytes=[UInt8](data)
        let long=Int(bytes[8]) | Int(bytes[9])<<8 | Int(bytes[10])<<16 | Int(bytes[11])<<24
        guard long>0,12+long<=bytes.count else{throw Problem("This model is damaged")}
        head=try JSONDecoder().decode(ModelHead.self,from:Data(bytes[12..<12+long]))
        var at=12+long
        func take(_ n:Int)throws->Data {
            guard n>=0,at+n<=bytes.count else{throw Problem("This model is damaged")}
            defer{at+=n}
            return Data(bytes[at..<at+n])
        }
        guard (1...5_000_000).contains(head.corners),(3...30_000_000).contains(head.indices),(0...240).contains(head.poses),head.materials.count<=256 else{throw Problem("This model is damaged")}
        corners=try take(head.corners*24);faces=try take(head.indices*4);motion=try take(head.poses*head.corners*8)
        images=try head.images.map(take)
        let limit=UInt32(head.corners),fine=faces.withUnsafeBytes{$0.bindMemory(to:UInt32.self).allSatisfy{$0<limit}}
        guard fine,(head.parts+(head.steps ?? []).flatMap(\.parts)).allSatisfy({$0.start>=0 && $0.count>=0 && $0.start+$0.count<=head.indices && head.materials.indices.contains($0.material)}) else{throw Problem("This model is damaged")}
    }
    func data()throws->Data {
        // The same model is always written the same way, so it is only kept once.
        let pen=JSONEncoder();pen.outputFormatting = .sortedKeys
        var text=try pen.encode(head)
        while (12+text.count)%16 != 0 {text.append(32)}
        var out=ModelFile.magic,n=UInt32(text.count).littleEndian
        withUnsafeBytes(of:&n){out.append(contentsOf:$0)}
        out.append(text);out.append(corners);out.append(faces);out.append(motion)
        for i in images {out.append(i)}
        return ModelFile.small+((try? (out as NSData).compressed(using:.lzfse)) as Data? ?? out)
    }
}

final class Model {
    let head:ModelHead,corners:MTLBuffer,faces:MTLBuffer,motion:MTLBuffer?,materials:MTLBuffer,pictures:[MTLTexture]
    // For corners of hairs and blades, the way out from the middle of theirs.
    let strands:MTLBuffer?
    // The rows of `Shape` in Props.metal.
    let shape:[SIMD4<Float>]
    let center:SIMD3<Float>,extent:SIMD3<Float>
    // The whole model and then its lighter versions: the runs of triangles that
    // hide what is behind them, those that do not, and how far off it is.
    struct Step {let solid:[ModelHead.Run],clear:[ModelHead.Run],all:[ModelHead.Run],error:Float,faces:Int}
    let steps:[Step]
    init(_ file:ModelFile) throws {
        guard let gpu=Gpu.shared else{throw Problem("Missing Metal support")}
        head=file.head
        func buffer(_ d:Data)throws->MTLBuffer {
            guard let b=d.withUnsafeBytes({gpu.device.makeBuffer(bytes:$0.baseAddress!,length:$0.count,options:.storageModeShared)}) else{throw Problem("Not enough memory for this model")}
            return b
        }
        corners=try buffer(file.corners);faces=try buffer(file.faces);motion=file.motion.isEmpty ? nil:try buffer(file.motion)
        if !head.baked {Model.bake(gpu,file,corners,faces)}
        center=SIMD3(head.center[0],head.center[1],head.center[2]);extent=SIMD3(head.extent[0],head.extent[1],head.extent[2])
        var places=Model.places(head,corners),thin=[Float](repeating:0,count:places.count)
        CabinStudio.strands(&places,Int32(head.corners),faces.contents().assumingMemoryBound(to:UInt32.self),Int32(head.parts.map{$0.start+$0.count}.max() ?? 0),&thin)
        if thin.contains(where:{$0 != 0}) {
            var rows=[Float16](repeating:0,count:head.corners*4)
            for i in 0..<head.corners {for k in 0..<3 {rows[4*i+k]=Float16(thin[3*i+k])}}
            strands=try buffer(rows.withUnsafeBytes{Data($0)})
        }else{strands=nil}
        shape=[SIMD4(center,0),SIMD4(extent,0),SIMD4(Float(head.poses),Float(head.corners),strands==nil ? 0:1,0)]
        var rows=[SIMD4<Float>]()
        for m in head.materials {
            var bits=0
            for (i,k) in m.maps.enumerated() where head.images.indices.contains(k) {bits |= 1<<i}
            rows+=[SIMD4(m.base[0],m.base[1],m.base[2],m.base[3]),SIMD4(m.metal,m.rough,m.coat,Float(m.kind)),SIMD4(m.glow[0],m.glow[1],m.glow[2],m.played),
                   SIMD4(m.skin[0],m.skin[1],m.skin[2],m.thin),SIMD4(m.film[0],m.film[1],0,Float(bits))]
        }
        materials=try buffer(rows.withUnsafeBytes{Data($0)})
        let color=Set(head.materials.flatMap{[$0.maps[0],$0.maps[3]]})
        pictures=file.images.enumerated().map{Model.picture(gpu,$1,color:color.contains($0)) ?? gpu.blank}
        let paints=head.materials
        steps=([ModelHead.Step(parts:head.parts,error:0)]+(head.steps ?? [])).map{s in
            func clear(_ r:ModelHead.Run)->Bool {paints[r.material].kind==1 || paints[r.material].base[3]<0.99}
            return Step(solid:s.parts.filter{!clear($0)},clear:s.parts.filter(clear),all:s.parts,error:s.error,faces:s.parts.reduce(0){$0+$1.count}/3)
        }
    }
    // Where it breaks: the rows of `Shard` in Props.metal, one for each
    // triangle. It takes a while to work out, so whoever may break the model
    // asks for it early.
    private let gate=NSLock()
    private var pieces:MTLBuffer?,asked=false
    func prepare() {
        let go=gate.withLock{() in defer{asked=true};return !asked}
        if go {DispatchQueue.global(qos:.userInitiated).async{_=self.shards}}
    }
    var shards:MTLBuffer? {
        gate.withLock{
            asked=true
            if pieces==nil {pieces=broken()}
            return pieces
        }
    }
    private func broken()->MTLBuffer? {
        let ends=steps.map{Int32($0.all.map{$0.start+$0.count}.max() ?? 0)}
        guard let last=ends.last,last>0,zip(ends,ends.dropFirst()).allSatisfy({$0<$1}),
              let out=Gpu.shared?.device.makeBuffer(length:Int(last)/3*16,options:.storageModeShared) else{return nil}
        CabinStudio.shards(Model.places(head,corners),Int32(head.corners),faces.contents().assumingMemoryBound(to:UInt32.self),ends,Int32(ends.count),2*extent.max(),out.contents().assumingMemoryBound(to:Float.self))
        return out
    }
    private static func places(_ head:ModelHead,_ corners:MTLBuffer)->[Float] {
        let raw=corners.contents(),center=head.center,extent=head.extent
        return [Float](unsafeUninitializedCapacity:3*head.corners){out,n in
            for i in 0..<head.corners {for k in 0..<3 {out[3*i+k]=center[k]+Float(raw.loadUnaligned(fromByteOffset:24*i+2*k,as:Int16.self))/32767*extent[k]}}
            n=3*head.corners
        }
    }
    // Which version to draw where a unit is so many pixels wide.
    func step(_ pixels:Float,_ most:Float=0.6)->Int {steps.lastIndex{$0.error*pixels<=most*Model.slack} ?? 0}
    // 0 always draws the whole model, to see what the lighter ones change.
    static let slack=Float(ProcessInfo.processInfo.environment["CABIN_SLACK"] ?? "") ?? 1
    private static func picture(_ gpu:Gpu,_ data:Data,color:Bool)->MTLTexture? {
        guard let source=CGImageSourceCreateWithData(data as CFData,nil),let image=CGImageSourceCreateImageAtIndex(source,0,nil) else{return nil}
        let w=min(2048,image.width),h=min(2048,image.height)
        guard w>0,h>0,let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:rgbSpace,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else{return nil}
        // Numbers that are not colors must not go through a color profile.
        ctx.draw(color ? image:image.copy(colorSpace:rgbSpace) ?? image,in:CGRect(x:0,y:0,width:w,height:h))
        let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:color ? .rgba8Unorm_srgb:.rgba8Unorm,width:w,height:h,mipmapped:true)
        d.usage = .shaderRead
        guard let t=gpu.device.makeTexture(descriptor:d),let job=gpu.queue.makeCommandBuffer(),let pass=job.makeBlitCommandEncoder() else{return nil}
        t.replace(region:MTLRegionMake2D(0,0,w,h),mipmapLevel:0,withBytes:ctx.data!,bytesPerRow:w*4)
        if t.mipmapLevelCount>1 {pass.generateMipmaps(for:t)}
        pass.endEncoding();job.commit()
        return t
    }
    // Corners and folds get less light from the sky. Rays find out how much.
    private static let baker:MTLComputePipelineState? = {
        guard let gpu=Gpu.shared,gpu.device.supportsRaytracing,let lib=try? gpu.library("Openness"),let f=lib.makeFunction(name:"openness") else{return nil}
        return try? gpu.device.makeComputePipelineState(function:f)
    }()
    static func bake(_ gpu:Gpu,_ file:ModelFile,_ corners:MTLBuffer,_ faces:MTLBuffer,rays:Int=96) {
        guard let baker else{return}
        let n=file.head.corners,c=file.head.center,e=file.head.extent
        var places=[Float](repeating:0,count:n*3)
        file.corners.withUnsafeBytes{raw in
            for i in 0..<n {for k in 0..<3 {places[3*i+k]=c[k]+Float(raw.loadUnaligned(fromByteOffset:24*i+2*k,as:Int16.self))/32767*e[k]}}
        }
        guard let floats=gpu.device.makeBuffer(bytes:places,length:places.count*4,options:.storageModeShared) else{return}
        let g=MTLAccelerationStructureTriangleGeometryDescriptor(),d=MTLPrimitiveAccelerationStructureDescriptor()
        g.vertexBuffer=floats;g.vertexStride=12;g.indexBuffer=faces;g.indexType = .uint32;g.triangleCount=(file.head.parts.map{$0.start+$0.count}.max() ?? 0)/3;g.opaque=true
        d.geometryDescriptors=[g]
        let size=gpu.device.accelerationStructureSizes(descriptor:d)
        guard let tree=gpu.device.makeAccelerationStructure(size:size.accelerationStructureSize),let scratch=gpu.device.makeBuffer(length:max(16,size.buildScratchBufferSize),options:.storageModePrivate),
              let job=gpu.queue.makeCommandBuffer(),let build=job.makeAccelerationStructureCommandEncoder() else{return}
        build.build(accelerationStructure:tree,descriptor:d,scratchBuffer:scratch,scratchBufferOffset:0);build.endEncoding()
        guard let pass=job.makeComputeCommandEncoder() else{return}
        var u=SIMD4<Float>(max(e[0],max(e[1],e[2]))*0.7,Float(rays),0,0)
        pass.setComputePipelineState(baker);pass.setBuffer(corners,offset:0,index:0);pass.setBuffer(floats,offset:0,index:1)
        pass.setBytes(&u,length:16,index:2);pass.setAccelerationStructure(tree,bufferIndex:3)
        pass.dispatchThreads(MTLSize(width:n,height:1,depth:1),threadsPerThreadgroup:MTLSize(width:64,height:1,depth:1))
        pass.endEncoding();job.commit();job.waitUntilCompleted()
    }
    // The file with its lighter versions and with what was baked, so that both
    // are only worked out once.
    static func finished(_ file:ModelFile)throws->ModelFile {
        var out=file
        if file.head.steps==nil {lighten(&out)}
        guard !file.head.baked,let gpu=Gpu.shared,baker != nil else{return out}
        guard let a=file.corners.withUnsafeBytes({gpu.device.makeBuffer(bytes:$0.baseAddress!,length:$0.count,options:.storageModeShared)}),
              let b=file.faces.withUnsafeBytes({gpu.device.makeBuffer(bytes:$0.baseAddress!,length:$0.count,options:.storageModeShared)}) else{return file}
        bake(gpu,file,a,b,rays:256)
        out.corners=Data(bytes:a.contents(),count:a.length);out.head.baked=true
        return out
    }
    private static func lighten(_ file:inout ModelFile) {
        let h=file.head,n=h.corners,whole=h.parts.reduce(0){$0+$1.count}
        out:do {
            file.head.steps=[]
            guard whole>=3*240 else{break out}
            // A few moments of its motion count as well.
            let poses=min(5,h.poses+1)
            var places=[Float](repeating:0,count:n*3*poses),paint=[Float](repeating:0,count:n*5),faces=[UInt32]()
            // A change from black to white is as bad as being off by 3% of the size.
            let unit=0.03*max(h.extent[0],max(h.extent[1],h.extent[2]))/255
            file.corners.withUnsafeBytes{raw in
                for i in 0..<n {
                    for k in 0..<3 {
                        places[3*i+k]=Float(raw.loadUnaligned(fromByteOffset:24*i+2*k,as:Int16.self))/32767*h.extent[k]
                        paint[5*i+k]=Float(raw[24*i+12+k])*unit
                    }
                    paint[5*i+3]=Float(raw[24*i+16])*unit*1.5;paint[5*i+4]=Float(raw[24*i+17])*unit
                }
            }
            if poses>1 {
                file.motion.withUnsafeBytes{raw in
                    for m in 1..<poses {
                        let from=(m-1)*h.poses/(poses-1)*n*8
                        for i in 0..<n {for k in 0..<3 {places[3*(m*n+i)+k]=Float(raw.loadUnaligned(fromByteOffset:from+8*i+2*k,as:Int16.self))/32767*h.extent[k]}}
                    }
                }
            }
            file.faces.withUnsafeBytes{raw in
                let all=raw.bindMemory(to:UInt32.self)
                for r in h.parts {faces+=all[r.start..<r.start+r.count]}
            }
            let goals=[0.5,0.25,0.12,0.055,0.025].map{Int32(max(80,Double(whole/3)*$0))}
            var made=[UInt32](repeating:0,count:whole*goals.count),errors=[Float](repeating:0,count:goals.count)
            CabinStudio.lighten(places,Int32(poses),paint,Int32(n),faces,Int32(whole),goals,Int32(goals.count),&made,&errors)
            var last=whole
            for (k,e) in errors.enumerated() {
                var parts=[ModelHead.Run](),list=[UInt32](),at=k*whole
                for r in h.parts {
                    let start=list.count
                    for i in stride(from:at,to:at+r.count,by:3) where made[i] != .max {list+=made[i..<i+3]}
                    if list.count>start {parts.append(.init(material:r.material,start:file.head.indices+start,count:list.count-start))}
                    at+=r.count
                }
                if list.isEmpty || list.count>last*4/5 {continue}
                last=list.count
                list.withUnsafeBytes{file.faces.append(contentsOf:$0)}
                file.head.indices+=list.count;file.head.steps!.append(.init(parts:parts,error:e))
            }
        }
    }
}

// The models that come with the studio, and those people bring.
enum Models {
    // What an Exhibit shows until it is given something else.
    static let first="jelly"
    private static let gate=NSLock()
    private static var known=[String:Model](),missing=Set<String>()
    // Models that were imported. Tests use a folder of their own.
    static var folder=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("Cabin Studio/Models")
    static var own:[String] {
        ((try? FileManager.default.contentsOfDirectory(atPath:folder.path)) ?? []).filter{$0.hasSuffix(".prop")}.map{String($0.dropLast(5))}.sorted()
    }
    static func url(_ id:String)->URL? {
        guard !id.isEmpty,!id.contains("/") else{return nil}
        if let url=Bundle.main.url(forResource:id,withExtension:"prop",subdirectory:"Models") {return url}
        let mine=folder.appendingPathComponent(id+".prop")
        return FileManager.default.fileExists(atPath:mine.path) ? mine:nil
    }
    static func find(_ id:String)->Model? {
        gate.lock();defer{gate.unlock()}
        if let m=known[id] {return m}
        if missing.contains(id) {return nil}
        do {
            guard let url=url(id) else{throw Problem("There is no model called \(id)")}
            let m=try Model(ModelFile(Data(contentsOf:url)));known[id]=m
            return m
        }catch{print("Model",id,error.localizedDescription);missing.insert(id);return nil}
    }
    static func forget() {gate.withLock{known=[:];missing=[];from=nil}}
    // Which file each imported model came from.
    private static var from:[String:String]?
    static var sources:[String:String] {
        get {gate.withLock{
            if from==nil {from=(try? JSONDecoder().decode([String:String].self,from:Data(contentsOf:folder.appendingPathComponent("sources.json")))) ?? [:]}
            return from!
        }}
        set {gate.withLock{from=newValue;try? JSONEncoder().encode(newValue).write(to:folder.appendingPathComponent("sources.json"),options:.atomic)}}
    }
    static func forget(_ id:String) {gate.withLock{known[id]=nil;missing.remove(id)}}
}

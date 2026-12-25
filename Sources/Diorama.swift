import Metal
import simd

// A small film set for models: what stands where at one moment, how it is lit
// and where the camera is. An instrument describes it and the backlot shoots
// it. Colors are linear light. One unit is about a meter.
typealias V3=SIMD3<Float>
typealias V4=SIMD4<Float>
func light(_ hex:Int,_ k:Float=1)->V3 {
    func one(_ v:Int)->Float {let c=Float(v&255)/255;return c<=0.04045 ? c/12.92:pow((c+0.055)/1.055,2.4)}
    return V3(one(hex>>16),one(hex>>8),one(hex))*k
}
struct Prop {
    // The rows of a matrix, then color and opacity, light, and how the shape
    // moves: pose, sway, twist and melt.
    var x=V4(1,0,0,0),y=V4(0,1,0,0),z=V4(0,0,1,0),tint=V4(1,1,1,1),glow=V4(0,0,0,0),move=V4(0,0,0,0)
    // How much it is gold, glass, wire and wet. Below 0 the last is how much it
    // mirrors what stands on the floor. How far light has come along its stems,
    // how softly that ends, how bright the head of it is, and how much only the
    // outline glows.
    var skin=V4(0,0,0,0),run=V4(9,0.1,0,0)
    init() {}
    init(at p:V3,size:Float=1,turn q:simd_quatf=simd_quatf(ix:0,iy:0,iz:0,r:1),tint:V4=V4(1,1,1,1),glow:V4=V4(0,0,0,0),move:V4=V4(0,0,0,0)) {
        self.init(at:p,sizes:V3(repeating:size),turn:q,tint:tint,glow:glow,move:move)
    }
    init(at p:V3,sizes s:V3,turn q:simd_quatf=simd_quatf(ix:0,iy:0,iz:0,r:1),tint:V4=V4(1,1,1,1),glow:V4=V4(0,0,0,0),move:V4=V4(0,0,0,0)) {
        let m=simd_float3x3(q),a=m.columns.0*s.x,b=m.columns.1*s.y,c=m.columns.2*s.z
        x=V4(a.x,b.x,c.x,p.x);y=V4(a.y,b.y,c.y,p.y);z=V4(a.z,b.z,c.z,p.z)
        self.tint=tint;self.glow=glow;self.move=move
    }
}
func spin(_ a:Float,_ axis:V3=V3(0,1,0))->simd_quatf {simd_quatf(angle:a,axis:simd_normalize(axis))}

struct Diorama {
    struct Set {
        // How a model is drawn: as it is, in pieces that fly apart, or as glass.
        enum Style:Int {case whole,broken,glass}
        var model:Model,props:[Prop],style:Style = .whole,shadow=true
        // The props in view, each as light a version of the model as still
        // looks the same from there: runs of equal ones, those far away first.
        // `scale` is how many pixels wide a unit is at a distance of 1.
        func seen(_ take:Take,_ eye:V3,_ way:V3,_ scale:Float,_ spread:Float,most:Float=0.6,all:Bool=false)->Cast? {
            var list=[(p:Prop,step:Int,far:Float)]();list.reserveCapacity(props.count)
            let mesh=max(0,model.steps.firstIndex{$0.faces<2600} ?? model.steps.count-1)
            for p in props {
                let c=V4(model.center,1),at=V3(simd_dot(p.x,c),simd_dot(p.y,c),simd_dot(p.z,c))
                let size=max(simd_length(V3(p.x.x,p.y.x,p.z.x)),max(simd_length(V3(p.x.y,p.y.y,p.z.y)),simd_length(V3(p.x.z,p.y.z,p.z.z))))
                if size<=0 {continue}
                let radius=simd_length(model.extent)*size*(style == .broken ? 1.2+3.5*p.move.y:1.2+abs(p.move.y)*0.6+1.2*p.move.w)
                let far=simd_length(at-eye)
                if !all {
                    // Behind the camera, or outside of the cone it sees.
                    let ahead=simd_dot(at-eye,way),side=sqrt(max(0,far*far-ahead*ahead))
                    if ahead < -radius || side>ahead*spread+radius*sqrt(1+spread*spread) {continue}
                }
                let px=size*scale/max(0.25,far-radius*0.75)
                list.append((p,p.skin.z>0 ? mesh:model.step(px,most),far))
            }
            if list.isEmpty {return nil}
            if model.steps[0].clear.isEmpty && style != .glass {list.sort{$0.step<$1.step}}else{list.sort{$0.far>$1.far}}
            var runs=[(Int,Int,Int)]()
            for (i,x) in list.enumerated() {
                if let l=runs.last,l.0==x.step {runs[runs.count-1].2+=1}else{runs.append((x.step,i,1))}
            }
            let (b,at)=take.store(list.map(\.p))
            return Cast(set:self,buffer:b,offset:at,runs:runs)
        }
    }
    // Props as they are drawn: which version of the model, the first of them, and how many.
    struct Cast {let set:Set,buffer:MTLBuffer,offset:Int,runs:[(step:Int,first:Int,count:Int)]}
    // Lights that glow in reflections and light everything softly.
    // A card can be kept out of the floor, where it would be a bright patch.
    struct Card {var way:V3,up=V3(0,1,0),half=SIMD2<Float>(0.5,0.5),color:V3,soft:Float=0.15,floor=true}
    struct Lamp {var at:V3,reach:Float=4,color:V3,size:Float=0.05}
    enum Glint:Float {case glow,disc,star}

    var eye=V3(0,1.2,5),aim=V3(0,0.6,0),lean:Float=0,angle:Float=36,far:Float=400
    var beat:Float=0,seconds:Float=0,exposure:Float=1
    // A world of its own fills the picture. Without one the models stand in
    // front of whatever the other instruments drew.
    var world=true
    var key=simd_normalize(V3(0.5,0.8,0.4)),sun=V3(2.6,2.5,2.3),softness:Float=0.12,dark:Float=1
    // The part of the world that catches shadows.
    var middle=V3.zero,reach:Float=4
    // How far around `middle` the key light shines, for a spotlight, and how
    // softly it ends. 0 lets it shine everywhere.
    var pool:Float=0,poolSoft:Float=0.3
    var top=V3(0.10,0.13,0.20),horizon=V3(0.05,0.06,0.09),bottom=V3(0.02,0.02,0.03)
    var haze=V3(0.05,0.06,0.09),thick:Float=0,clear:Float=0,settle:Float=0
    // A floor whose edge is at 0 is not drawn. It is only the mirror for models
    // that are polished, see `Prop.skin`.
    var floor:Float?=nil,ground=V3(0.02,0.02,0.025),groundRough:Float=0.35,mirror:Float=0.6,ripple:Float=0,edge:Float=1000,glare:Float=1
    // Where a round floor ends sharply, for a stage. 0 lets it fade at its edge.
    var rim:Float=0
    var focus:Float=5,aperture:Float=0,bloom:Float=1,vignette:Float=0.25,grain:Float=0.4,corners:Float=0.8
    var cards=[Card](),lamps=[Lamp](),sets=[Set](),sparks=[V4](),beams=[V4]()
    // The sky at night: how many stars and how they twinkle, clouds of dust,
    // curtains of light in two colors, and a moon.
    struct Moon {var way:V3,size:Float,color:V3,halo:Float=1}
    var stars:Float=0,twinkle:Float=0,dust:Float=0,aurora:Float=0,wave:Float=0,low=V3(0.1,1,0.5),high=V3(0.5,0.2,1),moon:Moon?
    var wire=V3(0.4,0.8,1)
    // How far the water has moved, and rings on it: place, spread and height.
    var drift=SIMD2<Float>(0,0),rings=[V4]()

    mutating func add(_ name:String,_ props:[Prop],_ style:Set.Style = .whole,shadow:Bool=true) {
        if !props.isEmpty,let m=Models.find(name) {sets.append(Set(model:m,props:props,style:style,shadow:shadow))}
    }
    // A ring on the water, some beats after something touched it.
    mutating func ring(_ x:Float,_ z:Float,_ age:Float,_ height:Float,speed:Float=0.55,fade:Float=1.4) {
        let h=height*exp(-age/fade)*smooth(0,0.08,age)
        if age>=0,h>0.004 {rings.append(V4(x,z,speed*age,h))}
    }
    mutating func spark(_ at:V3,_ size:Float,_ color:V3,_ kind:Glint = .glow) {sparks+=[V4(at,size),V4(color,kind.rawValue)]}
    // A line of light. It fades towards `b` by `fade`.
    mutating func beam(_ a:V3,_ b:V3,_ ra:Float,_ rb:Float,_ color:V3,fade:Float=0) {beams+=[V4(a,ra),V4(b,rb),V4(color,fade)]}
    // A circle of light that lies flat.
    mutating func circle(_ at:V3,_ r:Float,_ width:Float,_ color:V3,_ pieces:Int=48) {
        var last=at+V3(r,0,0)
        for i in 1...pieces {
            let a=Float(i)/Float(pieces)*Float(tau),next=at+V3(cos(a)*r,0,sin(a)*r)
            beam(last,next,width,width,color);last=next
        }
    }
}

extension simd_float4x4 {
    static func looking(_ eye:V3,_ aim:V3,_ lean:Float)->simd_float4x4 {
        let z=simd_normalize(eye-aim),flat=abs(z.y)>0.999 ? V3(0,0,-1):V3(0,1,0),a=simd_normalize(simd_cross(flat,z)),b=simd_cross(z,a)
        let x=a*cos(lean)+b*sin(lean),y=b*cos(lean)-a*sin(lean)
        return simd_float4x4(V4(x.x,y.x,z.x,0),V4(x.y,y.y,z.y,0),V4(x.z,y.z,z.z,0),V4(-simd_dot(x,eye),-simd_dot(y,eye),-simd_dot(z,eye),1))
    }
    // Near things are 1 deep and far ones 0, which keeps distant depth exact.
    static func lens(_ degrees:Float,_ near:Float,_ far:Float)->simd_float4x4 {
        let f=1/tan(degrees*Float.pi/360),a=near/(far-near)
        return simd_float4x4(V4(f,0,0,0),V4(0,f,0,0),V4(0,0,a,-1),V4(0,0,far*a,0))
    }
}

final class Backlot {
    static let engine:Backlot? = {
        do{return try Backlot()}catch{print("Model shader error",error);return nil}
    }()
    private let gpu:Gpu
    private let whole:[MTLRenderPipelineState],glass:[MTLRenderPipelineState],shade:[MTLRenderPipelineState]
    private let sky:MTLRenderPipelineState,floor:MTLRenderPipelineState,spark:MTLRenderPipelineState,beam:MTLRenderPipelineState
    // The same without multisampling, for the picture in the floor.
    private let wholeBelow:[MTLRenderPipelineState],glassBelow:[MTLRenderPipelineState],skyBelow:MTLRenderPipelineState,sparkBelow:MTLRenderPipelineState,beamBelow:MTLRenderPipelineState
    private let hull:MTLRenderPipelineState,hullBelow:MTLRenderPipelineState
    private let near:MTLDepthStencilState,look:MTLDepthStencilState,any:MTLDepthStencilState
    private let down:MTLComputePipelineState,up:MTLComputePipelineState,occlude:MTLComputePipelineState,soften:MTLComputePipelineState,defocus:MTLComputePipelineState,develop:MTLComputePipelineState,unpack:MTLComputePipelineState
    private let bright:MTLTexture
    static let shadows=2048
    // While this is set, pixels that are not numbers are counted in it.
    static var faults:MTLBuffer?
    private let fault:MTLComputePipelineState
    init() throws {
        guard let gpu=Gpu.shared else{throw Problem("Missing Metal support")}
        self.gpu=gpu
        let lib=try gpu.library("Props")
        // The camera's pictures: color, distance, and light in the air.
        func pass(_ v:String,_ f:String?,_ samples:Int,add:Bool=false,over:Bool=false,color:Bool=true)throws->MTLRenderPipelineState {
            let d=MTLRenderPipelineDescriptor()
            d.vertexFunction=lib.makeFunction(name:v);d.fragmentFunction=f.flatMap{lib.makeFunction(name:$0)};d.rasterSampleCount=samples
            d.depthAttachmentPixelFormat = .depth32Float
            if f != nil || !color {
                let a=d.colorAttachments[0]!,b=d.colorAttachments[1]!
                a.pixelFormat = .rgba16Float;b.pixelFormat = .rg16Float
                if samples>1 {
                    let c=d.colorAttachments[2]!
                    c.pixelFormat = .rgba16Float
                    if add {
                        c.isBlendingEnabled=true;c.sourceRGBBlendFactor = .one;c.destinationRGBBlendFactor = .one
                        a.writeMask=[];b.writeMask=[]
                    }else{c.writeMask=[]}
                }
                if !color {a.writeMask=[];b.writeMask=[]}
                if add || over {
                    a.isBlendingEnabled=true;a.sourceRGBBlendFactor = .one;a.destinationRGBBlendFactor=add ? .one:.oneMinusSourceAlpha
                    a.sourceAlphaBlendFactor = .one;a.destinationAlphaBlendFactor=add ? .one:.oneMinusSourceAlpha
                    b.writeMask=[]
                }
            }
            return try gpu.device.makeRenderPipelineState(descriptor:d)
        }
        let shapes=["propCorner","brokenCorner","propCorner"],flat=["propShade","brokenShade"]
        whole=try shapes.map{try pass($0,"propSurface",4)};glass=try shapes.map{try pass($0,"propSurface",4,over:true)}
        wholeBelow=try shapes.map{try pass($0,"propSurface",1)};glassBelow=try shapes.map{try pass($0,"propSurface",1,over:true)}
        shade=try flat.map{try pass($0,nil,1)}
        sky=try pass("wholeFrame","backdrop",4);skyBelow=try pass("wholeFrame","backdrop",1);floor=try pass("floorCorner","floorSurface",4,over:true)
        spark=try pass("sparkCorner","sparkAir",4,add:true);sparkBelow=try pass("sparkCorner","sparkLight",1,add:true)
        hull=try pass("propCorner",nil,4,color:false);hullBelow=try pass("propCorner",nil,1,color:false)
        beam=try pass("beamCorner","beamAir",4,add:true);beamBelow=try pass("beamCorner","beamLight",1,add:true)
        func depth(_ compare:MTLCompareFunction,_ write:Bool)->MTLDepthStencilState {
            let d=MTLDepthStencilDescriptor();d.depthCompareFunction=compare;d.isDepthWriteEnabled=write
            return gpu.device.makeDepthStencilState(descriptor:d)!
        }
        near=depth(.greater,true);look=depth(.greaterEqual,false);any=depth(.always,false)
        func kernel(_ name:String)throws->MTLComputePipelineState {try gpu.device.makeComputePipelineState(function:lib.makeFunction(name:name)!)}
        down=try kernel("bloomDown");up=try kernel("bloomUp");occlude=try kernel("occlude");soften=try kernel("soften");defocus=try kernel("defocus");develop=try kernel("develop");fault=try kernel("faults");unpack=try kernel("unpack")
        let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.r8Unorm,width:1,height:1,mipmapped:false)
        bright=gpu.device.makeTexture(descriptor:d)!
        bright.replace(region:MTLRegionMake2D(0,0,1,1),mipmapLevel:0,withBytes:[UInt8(255)],bytesPerRow:1)
    }
    private func rows(_ s:Diorama,_ view:simd_float4x4,_ project:simd_float4x4,_ shade:simd_float4x4,_ eye:V3,_ n:Int,below:Bool)->[V4] {
        var out=[view,project,shade].flatMap{[$0.columns.0,$0.columns.1,$0.columns.2,$0.columns.3]}
        let cards=s.cards.prefix(8),lamps=s.lamps.sorted{simd_length_squared($0.color)*$0.reach>simd_length_squared($1.color)*$1.reach}.prefix(24)
        out+=[V4(eye,Float(n)),V4(s.beat,s.seconds,s.exposure,s.world ? 1:0),V4(s.key,s.softness),V4(s.sun,s.dark),V4(s.top,s.pool/max(0.01,s.reach)),V4(s.horizon,s.poolSoft),V4(s.bottom,s.rim),
              V4(s.haze,s.thick),V4(s.clear,s.settle,s.floor ?? -1000,below ? 1:0),V4(s.ground,s.groundRough),V4(s.mirror,s.ripple,s.edge,s.glare),
              V4(s.focus,s.aperture,s.bloom,s.vignette),V4(Float(cards.count),Float(lamps.count),s.grain,s.corners)]
        let rings=s.rings.sorted{$0.w>$1.w}.prefix(16)
        out+=[V4(s.stars,s.twinkle,s.dust,Float(rings.count)),V4(s.low,s.aurora),V4(s.high,s.wave),V4(s.moon.map{simd_normalize($0.way)} ?? .zero,s.moon?.size ?? 0),V4(s.moon?.color ?? .zero,s.moon?.halo ?? 0),
              V4(s.wire,0),V4(s.drift.x,s.drift.y,0,0)]
        out+=rings+[V4](repeating:.zero,count:16-rings.count)
        for c in cards {let w=simd_normalize(c.way),side=simd_normalize(simd_cross(c.up,w)),u=simd_cross(w,side);out+=[V4(w,c.half.x),V4(u,c.half.y),V4(c.color,c.floor ? c.soft:-c.soft)]}
        out+=[V4](repeating:.zero,count:3*(8-cards.count))
        for l in lamps {out+=[V4(l.at,l.reach),V4(l.color,l.size)]}
        return out+[V4](repeating:.zero,count:2*(24-lamps.count))
    }
    func encode(_ take:Take,_ s:Diorama,_ base:MTLTexture?,_ out:MTLTexture) {
        let n=out.width
        var s=s
        if base != nil {s.world=false}
        let view=simd_float4x4.looking(s.eye,s.aim,s.lean),project=simd_float4x4.lens(s.angle,0.05,s.far)
        // The key light looks at a ball around the middle of the scene.
        let r=s.reach,z=s.key,a=simd_normalize(simd_cross(abs(z.y)>0.99 ? V3(0,0,1):V3(0,1,0),z)),b=simd_cross(z,a),texel=2*r/Float(Backlot.shadows)
        func snapped(_ v:Float)->Float {(v/texel).rounded()*texel}
        let c=V3(snapped(simd_dot(s.middle,a)),snapped(simd_dot(s.middle,b)),simd_dot(s.middle,z)),deep=r*2.2
        let shadow=simd_float4x4(V4(a.x/r,b.x/r,z.x/(2*deep),0),V4(a.y/r,b.y/r,z.y/(2*deep),0),V4(a.z/r,b.z/r,z.z/(2*deep),0),V4(-c.x/r,-c.y/r,0.5-c.z/(2*deep),1))
        let way=simd_normalize(s.aim-s.eye),wide=tan(s.angle*Float.pi/360)*1.4143,scale=project.columns.0.x*0.5*Float(n)
        let sets=s.sets.compactMap{$0.seen(take,s.eye,way,scale,wide)}
        let sparks=s.sparks.isEmpty ? nil:take.store(s.sparks),beams=s.beams.isEmpty ? nil:take.store(s.beams)

        // What the key light sees.
        let shades=s.dark>0 && !sets.isEmpty
        let map=take.light(shades ? Backlot.shadows:1,.ink,.depth32Float)
        let world=rows(s,view,project,shadow,s.eye,n,below:false)
        func corners(_ pass:MTLRenderCommandEncoder,_ c:Diorama.Cast) {
            let set=c.set
            pass.setVertexBuffer(set.model.corners,offset:0,index:0);pass.setVertexBuffer(c.buffer,offset:c.offset,index:1)
            pass.setVertexBytes(set.model.shape,length:48,index:3);pass.setVertexBuffer(set.model.materials,offset:0,index:4)
            pass.setVertexBuffer(set.model.motion ?? set.model.corners,offset:0,index:5);pass.setVertexBuffer(set.model.strands ?? set.model.corners,offset:0,index:8)
            if set.style == .broken {pass.setVertexBuffer(set.model.faces,offset:0,index:6);pass.setVertexBuffer(set.model.shards,offset:0,index:7)}
        }
        func draw(_ pass:MTLRenderCommandEncoder,_ c:Diorama.Cast,_ start:Int,_ count:Int,_ first:Int,_ many:Int) {
            if c.set.style == .broken {pass.drawPrimitives(type:.triangle,vertexStart:start,vertexCount:count,instanceCount:many,baseInstance:first);return}
            pass.drawIndexedPrimitives(type:.triangle,indexCount:count,indexType:.uint32,indexBuffer:c.set.model.faces,indexBufferOffset:start*4,instanceCount:many,baseVertex:0,baseInstance:first)
        }
        take.enter("Models: shadow") {
            let d=MTLRenderPassDescriptor()
            d.depthAttachment.texture=map;d.depthAttachment.loadAction = .clear;d.depthAttachment.clearDepth=0;d.depthAttachment.storeAction = .store
            let pass=take.cmd.makeRenderCommandEncoder(descriptor:d)!
            if shades {
                pass.setDepthStencilState(near);pass.setDepthBias(-2,slopeScale:-1.5,clamp:-0.01);pass.setDepthClipMode(.clamp)
                world.withUnsafeBytes{pass.setVertexBytes($0.baseAddress!,length:$0.count,index:2)}
                for set in s.sets where set.shadow && set.style != .glass {
                    // The same versions as the camera sees, or edges would shade themselves.
                    guard let c=set.seen(take,s.eye,way,scale,wide,all:true) else{continue}
                    pass.setRenderPipelineState(shade[set.style == .broken ? 1:0]);corners(pass,c)
                    for r in c.runs {for run in set.model.steps[r.step].solid {draw(pass,c,run.start,run.count,r.first,r.count)}}
                }
            }
            pass.endEncoding()
        }
        func shoot(_ pass:MTLRenderCommandEncoder,_ sets:[Diorama.Cast],_ world:[V4],below:Bool) {
            world.withUnsafeBytes{pass.setVertexBytes($0.baseAddress!,length:$0.count,index:2);pass.setFragmentBytes($0.baseAddress!,length:$0.count,index:2)}
            // Seen in a mirror, everything turns the other way.
            pass.setFrontFacing(below ? .clockwise:.counterClockwise);pass.setCullMode(.none)
            pass.setFragmentTexture(map,index:0);pass.setFragmentTexture(below ? take.blank:mirror ?? take.blank,index:5)
            if s.world {
                pass.setRenderPipelineState(below ? skyBelow:sky);pass.setDepthStencilState(any);pass.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
            }
            func models(_ clear:Bool) {
                for c in sets {
                    let set=c.set
                    // Glass is drawn once its nearest surface is known, so that
                    // only that one shows.
                    let glassy=set.style == .glass
                    func runs(_ step:Int)->[ModelHead.Run] {let s=set.model.steps[step];return glassy ? (clear ? s.all:[]):clear ? s.clear:s.solid}
                    if runs(0).isEmpty {continue}
                    if glassy {
                        pass.setRenderPipelineState(below ? hullBelow:hull);pass.setDepthStencilState(near);corners(pass,c)
                        for r in c.runs {for run in runs(r.step) {draw(pass,c,run.start,run.count,r.first,r.count)}}
                    }
                    pass.setRenderPipelineState((clear ? (below ? glassBelow:glass):(below ? wholeBelow:whole))[set.style.rawValue])
                    pass.setDepthStencilState(clear ? look:near)
                    corners(pass,c);pass.setFragmentBuffer(set.model.materials,offset:0,index:4)
                    for r in c.runs {
                        let runs=runs(r.step)
                        var i=0
                        while i<runs.count {
                            // Runs without pictures of their own are drawn together.
                            func maps(_ r:ModelHead.Run)->[Int] {let m=set.model.head.materials[r.material];return m.maps+[m.double ? 1:0]}
                            var last=i
                            let own=maps(runs[i])
                            while last+1<runs.count && maps(runs[last+1])==own && runs[last+1].start==runs[last].start+runs[last].count {last+=1}
                            pass.setCullMode(own.last==1 || glassy ? .none:.back)
                            for (k,m) in own.dropLast().enumerated() {pass.setFragmentTexture(set.model.pictures.indices.contains(m) ? set.model.pictures[m]:take.blank,index:1+k)}
                            draw(pass,c,runs[i].start,runs[last].start+runs[last].count-runs[i].start,r.first,r.count)
                            i=last+1
                        }
                    }
                }
            }
            models(false)
            pass.setCullMode(.none)
            if !below,s.floor != nil,s.edge>0 {
                pass.setRenderPipelineState(floor);pass.setDepthStencilState(near);pass.setFragmentTexture(mirror ?? take.blank,index:1)
                pass.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:4)
            }
            models(true);pass.setCullMode(.none)
            pass.setDepthStencilState(look)
            for (list,state,size) in [(beams,below ? beamBelow:beam,3),(sparks,below ? sparkBelow:spark,2)] {
                guard let (buffer,at)=list else{continue}
                pass.setRenderPipelineState(state);pass.setVertexBuffer(buffer,offset:at,index:0)
                pass.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:4,instanceCount:(size==3 ? s.beams.count:s.sparks.count)/size)
            }
        }
        // The world upside down, for the floor to reflect.
        var mirror:MTLTexture?
        if let level=s.floor,s.mirror>0 {take.enter("Models: mirror") {
            let m=take.light(max(8,n/2),.mips),deep=take.light(m.width,.passing,.rg16Float),depth=take.light(m.width,.passing,.depth32Float)
            var flip=matrix_identity_float4x4;flip.columns.1.y = -1;flip.columns.3.y=2*level
            let d=MTLRenderPassDescriptor()
            d.colorAttachments[0].texture=m;d.colorAttachments[0].loadAction = .clear;d.colorAttachments[0].storeAction = .store
            d.colorAttachments[1].texture=deep;d.colorAttachments[1].loadAction = .clear;d.colorAttachments[1].storeAction = .dontCare
            d.depthAttachment.texture=depth;d.depthAttachment.loadAction = .clear;d.depthAttachment.clearDepth=0;d.depthAttachment.storeAction = .dontCare
            let under=V3(s.eye.x,2*level-s.eye.y,s.eye.z),up=V3(way.x,-way.y,way.z)
            let sets=s.sets.compactMap{$0.seen(take,under,up,scale*0.5,wide,most:1.2)}
            let pass=take.cmd.makeRenderCommandEncoder(descriptor:d)!
            shoot(pass,sets,rows(s,view*flip,project,shadow,under,m.width,below:true),below:true)
            pass.endEncoding();take.mips(m);take.done(deep,depth);mirror=m
        }}
        let raw=take.light(n),scene=take.light(n),far=take.light(n,.plain,.rg16Float),air=take.light(n)
        take.enter("Models: camera") {
            let color=take.light(n,.samples),deep=take.light(n,.samples,.rg16Float),lit=take.light(n,.samples),depth=take.light(n,.samples,.depth32Float),d=MTLRenderPassDescriptor()
            for (i,(t,to)) in [(color,raw),(deep,far),(lit,air)].enumerated() {
                let a=d.colorAttachments[i]!
                a.texture=t;a.resolveTexture=to;a.loadAction = .clear;a.storeAction = .multisampleResolve
                a.clearColor=i==1 ? MTLClearColorMake(1000,0,0,0):MTLClearColorMake(0,0,0,0)
            }
            d.depthAttachment.texture=depth;d.depthAttachment.loadAction = .clear;d.depthAttachment.clearDepth=0;d.depthAttachment.storeAction = .dontCare
            let pass=take.cmd.makeRenderCommandEncoder(descriptor:d)!
            shoot(pass,sets,world,below:false);pass.endEncoding();take.done(color,deep,lit,depth)
        }
        take.compute(unpack,[scene,raw]);take.done(raw)
        if let count=Backlot.faults {for t in [scene,far,air] {take.compute(fault,[t]){$0.setBuffer(count,offset:0,index:1)}}}
        take.done(map)
        if let mirror {take.done(mirror)}

        // The darkroom: corners, focus, glow, film.
        let half=max(8,n/2),lens=project.columns.0.x*0.5
        var open=bright,soft=take.blank
        if s.corners>0 {take.enter("Models: corners") {
            let raw=take.light(half,.plain,.r8Unorm),fine=take.light(half,.plain,.r8Unorm)
            take.compute(occlude,[raw,far],[V4(lens,0.45,0,0)]);take.compute(soften,[fine,raw,far]);take.done(raw);open=fine
        }}
        if s.aperture>0 {take.enter("Models: focus") {
            let wide=take.light(half);soft=take.light(half)
            take.compute(down,[wide,scene,take.blank],[V4(0,0,0,0)])
            take.compute(defocus,[soft,wide,far],[V4(s.aperture*lens/s.focus,s.focus,0.028,0)]);take.done(wide)
        }}
        var chain=[scene],size=n,glow=scene
        take.enter("Models: glow") {
        while size>12 && chain.count<8 {
            size/=2
            let next=take.light(max(4,size))
            take.compute(down,[next,chain.last!,chain.count==1 ? air:take.blank],[V4(chain.count==1 ? 1:0,chain.count==1 ? 1:0,0,0)]);chain.append(next)
        }
        glow=chain.last!
        for i in stride(from:chain.count-2,to:0,by:-1) {
            let next=take.light(chain[i].width)
            take.compute(up,[next,chain[i],glow],[V4(0.62,0,0,0)]);take.done(glow);glow=next
        }
        }
        take.enter("Models: print") {
        take.compute(develop,[out,scene,far,glow,open,soft,base ?? take.blank,air]){pass in
            world.withUnsafeBytes{pass.setBytes($0.baseAddress!,length:$0.count,index:0)}
        }
        }
        for t in chain.dropFirst() {take.done(t)}
        take.done(glow,scene,far,air)
        if open !== bright {take.done(open)}
        if soft !== take.blank {take.done(soft)}
    }
}

import AppKit
import CoreText
import Metal
import simd

// Letters for Text. CoreText sets a word and hands over the outline of every
// letter. The graphics processor gets those outlines as short straight lines and
// works out how far each pixel is from the nearest one. So type is crisp at any
// size, and can swell, stretch, split and turn without a picture of it anywhere.

// The faces on offer. They all come with macOS. "SF" ones are cuts of the system
// font, which is always there, so they also stand in for a face that is missing.
struct Typeface {let title:String,name:String,backup:String}
let typefaces=[
    Typeface(title:"Compressed",name:"SF Compressed Black",backup:"SF Compressed Black"),
    Typeface(title:"Impact",name:"Impact",backup:"SF Compressed Black"),
    Typeface(title:"DIN Condensed",name:"DINCondensed-Bold",backup:"SF Compressed Bold"),
    Typeface(title:"Futura Condensed",name:"Futura-CondensedExtraBold",backup:"SF Condensed Black"),
    Typeface(title:"Avenir Condensed",name:"AvenirNextCondensed-HeavyItalic",backup:"SF Condensed Black"),
    Typeface(title:"Expanded",name:"SF Expanded Black",backup:"SF Expanded Black"),
    Typeface(title:"Futura",name:"Futura-Bold",backup:"SF Black"),
    Typeface(title:"Helvetica",name:"HelveticaNeue-Bold",backup:"SF Bold"),
    Typeface(title:"Hairline",name:"HelveticaNeue-UltraLight",backup:"SF Thin"),
    Typeface(title:"Rounded",name:"SF Rounded Heavy",backup:"SF Rounded Heavy"),
    Typeface(title:"Gill Ultra",name:"GillSans-UltraBold",backup:"SF Expanded Black"),
    Typeface(title:"Phosphate",name:"Phosphate-Inline",backup:"SF Black"),
    Typeface(title:"Clarendon",name:"Superclarendon-Black",backup:"SF Serif Black"),
    Typeface(title:"Rockwell",name:"Rockwell-Bold",backup:"SF Serif Black"),
    Typeface(title:"New York",name:"SF Serif Black",backup:"SF Serif Black"),
    Typeface(title:"Didot",name:"Didot",backup:"SF Serif Thin"),
    Typeface(title:"Bodoni",name:"BodoniSvtyTwoITCTT-Bold",backup:"SF Serif Bold"),
    Typeface(title:"Typewriter",name:"AmericanTypewriter",backup:"SF Mono Regular"),
    Typeface(title:"Mono",name:"SF Mono Bold",backup:"SF Mono Bold"),
    Typeface(title:"Script",name:"SnellRoundhand-Black",backup:"SF Serif Bold"),
    Typeface(title:"Brush",name:"BrushScriptMT",backup:"SF Rounded Bold"),
    Typeface(title:"Marker",name:"MarkerFelt-Wide",backup:"SF Rounded Heavy"),
    Typeface(title:"Chalk",name:"Chalkduster",backup:"SF Rounded Bold")]

// The outline of a letter or of a plain shape, in ems: 1 is the size of the type.
final class Outline {
    // What the shader reads. The lines come once as a whole, and once filed by
    // height: a pixel only has to look at those near its own.
    final class Cut {
        let all:[SIMD4<Float>]
        private(set) var filed=[SIMD4<Float>](),bands=[SIMD2<UInt32>]()
        let low:Float,step:Float
        init(_ lines:[SIMD4<Float>],_ box:SIMD4<Float>,_ reach:Float) {
            all=lines;low=box.y;step=max(1e-4,(box.w-box.y)/8)
            for b in 0..<8 {
                let from=b==0 ? -Float.infinity:low+step*Float(b)-reach,to=b==7 ? Float.infinity:low+step*Float(b+1)+reach
                let start=filed.count
                filed+=lines.filter{max($0.y,$0.w)>=from && min($0.y,$0.w)<=to}
                bands.append(SIMD2(UInt32(start),UInt32(filed.count-start)))
            }
        }
    }
    let box:SIMD4<Float>,picture:MTLTexture?
    private let path:CGPath?,gate=NSLock()
    private var cuts=[Cut?](repeating:nil,count:4)
    private static let errors=[0.004,0.001,0.00025,0.00006],reaches:[Float]=[0.3,0.1,0.07,0.065]
    init(_ path:CGPath) {
        // Overlapping parts would show their edges inside the letter.
        let clean=path.normalized(using:.winding),b=clean.boundingBoxOfPath
        self.path=clean;picture=nil
        box=b.isNull ? .zero:SIMD4(Float(b.minX),Float(b.minY),Float(b.maxX),Float(b.maxY))
    }
    init(_ picture:MTLTexture,_ box:SIMD4<Float>) {self.picture=picture;self.box=box;path=nil}
    // Several outlines as one, for what goes by the distance to a whole word.
    init(_ lines:[SIMD4<Float>]) {
        var b=SIMD4<Float>(.infinity,.infinity,-.infinity,-.infinity)
        for l in lines {b=SIMD4(min(b.x,l.x,l.z),min(b.y,l.y,l.w),max(b.z,l.x,l.z),max(b.w,l.y,l.w))}
        box=lines.isEmpty ? .zero:b;path=nil;picture=nil
        let cut=Cut(lines,box,0.08)
        cuts=Array(repeating:cut,count:4)
    }
    static func rect(_ x:Float,_ y:Float,_ w:Float,_ h:Float)->Outline {
        Outline([SIMD4(x,y,x+w,y),SIMD4(x+w,y,x+w,y+h),SIMD4(x+w,y+h,x,y+h),SIMD4(x,y+h,x,y)])
    }
    static let block=rect(0,0,1,1)
    var empty:Bool {box.z<=box.x && picture==nil}
    // `size` is how many pixels an em takes. Curves turn into as many lines as it
    // needs for them to look round, in four steps.
    func cut(_ size:Float)->Cut {
        let k=size<48 ? 0:size<192 ? 1:size<768 ? 2:3
        return gate.withLock {
            if let ready=cuts[k] {return ready}
            let made=Cut(path.map{flat($0,Self.errors[k])} ?? [],box,Self.reaches[k])
            cuts[k]=made
            return made
        }
    }
    private func flat(_ path:CGPath,_ error:Double)->[SIMD4<Float>] {
        var out=[SIMD4<Float>](),at=SIMD2<Double>(),start=at
        func line(_ p:SIMD2<Double>) {
            let l=SIMD4<Float>(Float(at.x),Float(at.y),Float(p.x),Float(p.y))
            if l.x != l.z || l.y != l.w {out.append(l)}
            at=p
        }
        // How far a curve through these three leaves its chord.
        func bend(_ a:SIMD2<Double>,_ b:SIMD2<Double>,_ c:SIMD2<Double>)->Double {simd_length(a+c-b*2)}
        path.applyWithBlock{e in
            func q(_ i:Int)->SIMD2<Double> {let p=e.pointee.points[i];return SIMD2(Double(p.x),Double(p.y))}
            let a=at
            switch e.pointee.type {
            case .moveToPoint:line(start);at=q(0);start=at
            case .addLineToPoint:line(q(0))
            case .addQuadCurveToPoint:
                let c=q(0),b=q(1),n=max(1,Int(ceil(sqrt(bend(a,c,b)/(4*error)))))
                for i in 1..<n {
                    let t=Double(i)/Double(n),u=simd_mix(a,c,SIMD2(repeating:t)),v=simd_mix(c,b,SIMD2(repeating:t))
                    line(simd_mix(u,v,SIMD2(repeating:t)))
                }
                line(b)
            case .addCurveToPoint:
                let c=q(0),d=q(1),b=q(2),n=max(1,Int(ceil(sqrt(0.75*max(bend(a,c,d),bend(c,d,b))/error))))
                for i in 1..<n {
                    let t=Double(i)/Double(n),s=1-t,k=SIMD4<Double>(s*s*s,3*s*s*t,3*s*t*t,t*t*t)
                    line(a*k.x+c*k.y+d*k.z+b*k.w)
                }
                line(b)
            case .closeSubpath:line(start)
            @unknown default:break
            }
        }
        line(start)
        return out
    }
}

// A word set in one face, from its first letter at 0, on the baseline.
final class TypeWord {
    // `at` is the character of the word it belongs to, `wide` the room it takes.
    struct Letter {let shape:Outline,x:Double,wide:Double,at:Int}
    let letters:[Letter],face:Face,count:Int
    // The ink, from its left edge to its right one and from top to bottom.
    let left:Double,right:Double,low:Double,high:Double
    init(_ letters:[Letter],_ face:Face,_ count:Int) {
        self.letters=letters;self.face=face;self.count=count
        let ink=letters.filter{!$0.shape.empty}
        left=ink.map{$0.x+Double($0.shape.box.x)}.min() ?? 0;right=ink.map{$0.x+Double($0.shape.box.z)}.max() ?? 0.3
        low=ink.map{Double($0.shape.box.y)}.min() ?? 0;high=ink.map{Double($0.shape.box.w)}.max() ?? 0
    }
    // With extra room between the letters.
    func width(_ track:Double)->Double {max(0.05,right-left+track*Double(max(0,letters.count-1)))}
    // What counts as its height. Scripts taller than capitals count in full.
    var tall:Double {high-low>face.cap*1.45 ? high-low:face.cap}
    var foot:Double {high-low>face.cap*1.45 ? low:0}
}
// A typeface that has been opened.
final class Face {
    let font:CTFont,cap:Double
    // How thick the thinnest strokes are, so that light type does not vanish.
    let hair:Double
    init(_ font:CTFont) {
        self.font=font
        let c=Double(CTFontGetCapHeight(font))/1000
        cap=c>0.3 ? c:0.7
        var g=[CGGlyph(0)],letter=[UniChar(72)],bar=0.1
        if CTFontGetGlyphsForCharacters(font,&letter,&g,1),let path=CTFontCreatePathForGlyph(font,g[0],nil) {
            // The bar of an H, measured down its middle.
            let b=path.boundingBoxOfPath,rows=200
            let hits=(0..<rows).filter{path.contains(CGPoint(x:b.midX,y:b.minY+b.height*(Double($0)+0.5)/Double(rows)))}.count
            if hits>0 {bar=Double(b.height)/1000*Double(hits)/Double(rows)}
        }
        hair=bar
    }
    // What the Weight dial adds all round, in ems.
    func grow(_ weight:Double)->Double {
        weight>1 ? (weight-1)*clamp(0.05-0.2*hair,0.018,0.045):(weight-1)*min(0.03,0.36*hair)
    }
}

// Every word and letter that was set, up to a limit. What nobody asked for since
// the last time it was full goes first.
final class TypeCase {
    static let shared=TypeCase()
    private struct Pair:Hashable {let a:String,b:String}
    private struct Sort:Hashable {let font:CTFont,glyph:CGGlyph}
    private struct Shelf<Key:Hashable,Value> {
        let limit:Int
        var young=[Key:Value](),old=[Key:Value]()
        mutating func find(_ k:Key)->Value? {
            if let v=young[k] {return v}
            guard let v=old[k] else{return nil}
            keep(k,v);return v
        }
        mutating func keep(_ k:Key,_ v:Value) {
            if young.count>=limit {old=young;young=[:]}
            young[k]=v
        }
    }
    private let gate=NSLock()
    private var faces=[String:Face](),words=Shelf<Pair,TypeWord>(limit:2000),letters=Shelf<Sort,Outline>(limit:1500)

    func face(_ name:String)->Face {
        if let ready=gate.withLock({faces[name]}) {return ready}
        let backup=typefaces.first{$0.name==name}?.backup ?? "SF Black"
        let made=Face((Self.open(name) ?? Self.open(backup)!) as CTFont)
        gate.withLock{faces[name]=made}
        return made
    }
    // At a size where the system font shows its cut for headlines.
    private static func open(_ name:String)->NSFont? {
        guard name.hasPrefix("SF ") else{return NSFont(name:name,size:1000)}
        let words=name.split(separator:" ").map(String.init)
        let weight:NSFont.Weight=["Black":.black,"Heavy":.heavy,"Bold":.bold,"Regular":.regular,"Thin":.thin][words.last!] ?? .black
        let widths:[String:NSFont.Width]=["Compressed":.compressed,"Condensed":.condensed,"Expanded":.expanded]
        if let w=words.lazy.compactMap({widths[$0]}).first {return .systemFont(ofSize:1000,weight:weight,width:w)}
        let base=NSFont.systemFont(ofSize:1000,weight:weight)
        let designs:[String:NSFontDescriptor.SystemDesign]=["Rounded":.rounded,"Serif":.serif,"Mono":.monospaced]
        guard let d=words.lazy.compactMap({designs[$0]}).first,let cut=base.fontDescriptor.withDesign(d) else{return base}
        return NSFont(descriptor:cut,size:1000)
    }
    func word(_ text:String,_ name:String)->TypeWord {
        let key=Pair(a:text,b:name)
        if let ready=gate.withLock({words.find(key)}) {return ready}
        let made=set(text,face(name))
        gate.withLock{words.keep(key,made)}
        return made
    }
    func knows(_ text:String,_ name:String)->Bool {gate.withLock{words.find(Pair(a:text,b:name)) != nil}}
    private func set(_ text:String,_ face:Face)->TypeWord {
        // Joined letters could not move apart, so only those a script needs join.
        let line=CTLineCreateWithAttributedString(NSAttributedString(string:text,attributes:[.font:face.font as NSFont,.ligature:0]))
        // CoreText counts in UTF-16, people in characters.
        var place=[Int]()
        for (i,c) in text.enumerated() {place+=Array(repeating:i,count:c.utf16.count)}
        var out=[TypeWord.Letter]()
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let n=CTRunGetGlyphCount(run),all=CFRange(location:0,length:0)
            var glyphs=[CGGlyph](repeating:0,count:n),spots=[CGPoint](repeating:.zero,count:n)
            var room=[CGSize](repeating:.zero,count:n),index=[CFIndex](repeating:0,count:n)
            CTRunGetGlyphs(run,all,&glyphs);CTRunGetPositions(run,all,&spots);CTRunGetAdvances(run,all,&room);CTRunGetStringIndices(run,all,&index)
            let font=(CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] as! CTFont
            for i in 0..<n {
                let raised=spots[i].y != 0,shape=letter(font,glyphs[i])
                let x=Double(spots[i].x)/1000,wide=Double(room[i].width)/1000,at=place.indices.contains(index[i]) ? place[index[i]]:0
                // Marks above or below a letter are part of its shape for good.
                if raised,!shape.empty,let lines=Optional(shape.cut(300).all) {
                    let y=Float(spots[i].y/1000)
                    out.append(.init(shape:Outline(lines.map{$0+SIMD4(0,y,0,y)}),x:x,wide:wide,at:at))
                }else{out.append(.init(shape:shape,x:x,wide:wide,at:at))}
            }
        }
        return TypeWord(out,face,text.count)
    }
    private func letter(_ font:CTFont,_ glyph:CGGlyph)->Outline {
        let key=Sort(font:font,glyph:glyph)
        if let ready=gate.withLock({letters.find(key)}) {return ready}
        let made:Outline
        if CTFontGetSymbolicTraits(font).contains(.traitColorGlyphs) {made=Self.emoji(font,glyph)}
        else{
            var small=CGAffineTransform(scaleX:0.001,y:0.001)
            made=Outline(CTFontCreatePathForGlyph(font,glyph,&small) ?? CGMutablePath())
        }
        gate.withLock{letters.keep(key,made)}
        return made
    }
    // Emoji are pictures. They keep smaller copies of themselves, so they stay
    // clean at any size.
    private static func emoji(_ font:CTFont,_ glyph:CGGlyph)->Outline {
        let side=512,d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:side,height:side,mipmapped:true)
        d.usage = .shaderRead;d.storageMode = .shared
        guard let picture=Gpu.shared?.device.makeTexture(descriptor:d) else{return Outline(CGMutablePath())}
        var g=glyph
        let b=CTFontGetBoundingRectsForGlyphs(font,.default,&g,nil,1),size=max(b.width,b.height)
        guard size>0 else{return Outline(CGMutablePath())}
        for level in 0..<picture.mipmapLevelCount {
            let n=max(1,side>>level),ctx=bitmap(n),k=CGFloat(n)/size
            ctx.scaleBy(x:k,y:k);ctx.translateBy(x:-b.minX,y:-b.minY)
            var at=CGPoint.zero
            CTFontDrawGlyphs(font,&g,&at,1,ctx)
            picture.replace(region:MTLRegionMake2D(0,0,n,n),mipmapLevel:level,withBytes:ctx.data!,bytesPerRow:ctx.bytesPerRow)
        }
        let s=Float(size/1000),x=Float(b.minX/1000),y=Float(b.minY/1000)
        return Outline(picture,SIMD4(x,y,x+s,y+s))
    }
}

// One letter or plain shape on the stage, which reaches from −1 to 1 with y up.
struct Mark {
    enum Kind:UInt32 {case flat,solid,rings,hole,picture}
    var shape:Outline,m:simd_float3x3,ink:SIMD4<Float>
    var edge=SIMD4<Float>(),kind=Kind.flat,more=SIMD4<Float>()
    // Weight in ems, the width of a line on the stage or 0 for solid ink, how
    // far the edge blurs, and how much taller than `cap` the letter stretches.
    var grow:Float=0,line:Float=0,soft:Float=0,tall:Float=0,cap:Float=0.7
    // Only this much of its plane, from left and bottom to right and top.
    var part=SIMD4<Float>(-1e4,-1e4,1e4,1e4)
}
struct WordPage {var marks=[Mark](),paper=false}

final class Typesetter {
    static let engine:Typesetter? = {
        do{return try Typesetter()}catch{print("Text shader error",error);return nil}
    }()
    // Ink for a finished picture, and for a layer that is laid over one later.
    private let under:MTLRenderPipelineState,ink:MTLRenderPipelineState,apart:MTLRenderPipelineState
    init() throws {
        guard let shared=Gpu.shared else{throw Problem("Missing Metal support")}
        let lib=try shared.library("Words")
        func pipeline(_ v:String,_ f:String,_ blend:Bool,_ format:MTLPixelFormat = .bgra8Unorm)throws->MTLRenderPipelineState {
            let d=MTLRenderPipelineDescriptor(),color=d.colorAttachments[0]!
            d.vertexFunction=lib.makeFunction(name:v);d.fragmentFunction=lib.makeFunction(name:f)
            color.pixelFormat=format;color.isBlendingEnabled=blend
            // Ink covers what is under it. Light covers nothing, and adds.
            color.sourceRGBBlendFactor = .one;color.destinationRGBBlendFactor = .oneMinusSource1Alpha
            color.sourceAlphaBlendFactor = .one;color.destinationAlphaBlendFactor = .oneMinusSource1Alpha
            return try shared.device.makeRenderPipelineState(descriptor:d)
        }
        under=try pipeline("wordSheet","wordUnder",false)
        ink=try pipeline("wordCorner","wordInk",true)
        apart=try pipeline("wordCorner","wordInk",true,.rgba16Float)
    }
    // See Mark in Words.metal.
    private struct Row {
        var a:SIMD4<Float>,b:SIMD4<Float>,c:SIMD4<Float>,box:SIMD4<Float>,ink:SIMD4<Float>,edge:SIMD4<Float>
        var form:SIMD4<Float>,more:SIMD4<Float>,list:SIMD4<UInt32>
    }
    // Paints the words over the picture so far. As a `layer` they stand on nothing,
    // and alpha says how much they hide of what will be behind them, from 0 to −1.
    func encode(_ take:Take,_ page:WordPage,_ base:MTLTexture?,_ out:MTLTexture,layer:Bool=false) {
        struct Cast:Hashable {let id:ObjectIdentifier,far:Bool}
        let n=Float(out.width)
        var rows=[Row](),lines=[SIMD4<Float>](),bands=[SIMD2<UInt32>](),seen=[Cast:(Outline.Cut,UInt32)]()
        // Pictures need a draw of their own. Everything else goes in one.
        var runs=[(from:Int,count:Int,picture:MTLTexture?)]()
        rows.reserveCapacity(page.marks.count)
        for k in page.marks where !k.shape.empty {
            let m=k.m,size=sqrt(abs(m[0].x*m[1].y-m[1].x*m[0].y))*n/2
            // What needs its distance to a far edge has to look at all of them.
            let far=k.kind == .solid || k.kind == .rings || k.soft>0
            var list=SIMD4<UInt32>(0,0,k.kind.rawValue,0),low:Float=0,step:Float=0
            if k.shape.picture==nil {
                let cut=k.shape.cut(size),key=Cast(id:ObjectIdentifier(cut),far:far)
                if seen[key]==nil {
                    if far {
                        seen[key]=(cut,UInt32(bands.count))
                        bands.append(SIMD2(UInt32(lines.count),UInt32(cut.all.count)));lines+=cut.all
                    }else{
                        seen[key]=(cut,UInt32(bands.count))
                        let first=UInt32(lines.count)
                        bands+=cut.bands.map{SIMD2($0.x+first,$0.y)};lines+=cut.filed
                    }
                }
                list.x=seen[key]!.1;list.y=far ? 1:0;low=cut.low;step=cut.step
            }else{list.y=1;list.z=Mark.Kind.picture.rawValue}
            // Room for the soft edge of a pixel, and for whatever reaches further.
            let edge=k.kind == .picture ? 0:max(0,k.grow)+k.soft+(1.5+k.line*n/2)/max(size,1)
            var b=k.shape.box+SIMD4(-edge,-edge,edge,edge)
            b.w+=k.tall
            switch k.kind {
            case .solid:
                // The far side of the letter, as seen on the plane of its front.
                let eye=SIMD2(k.more.x,k.more.y),s=1/(1+k.more.z)
                let p=eye+(SIMD2(b.x,b.y)-eye)*s,q=eye+(SIMD2(b.z,b.w)-eye)*s
                b=SIMD4(min(b.x,p.x),min(b.y,p.y),max(b.z,q.x),max(b.w,q.y))
            case .rings:b+=SIMD4(-k.more.z,-k.more.z,k.more.z,k.more.z)
            case .hole:b=SIMD4(-1e4,-1e4,1e4,1e4)
            default:break
            }
            b=SIMD4(max(b.x,k.part.x),max(b.y,k.part.y),min(b.z,k.part.z),min(b.w,k.part.w))
            guard b.z>b.x,b.w>b.y else{continue}
            if runs.isEmpty || runs.last!.picture !== k.shape.picture || k.shape.picture != nil {runs.append((rows.count,0,k.shape.picture))}
            runs[runs.count-1].count+=1
            rows.append(Row(a:SIMD4(m[0].x,m[1].x,m[2].x,low),b:SIMD4(m[0].y,m[1].y,m[2].y,step),c:SIMD4(m[0].z,m[1].z,m[2].z,k.cap),box:b,
                            ink:k.ink,edge:k.edge,form:SIMD4(k.grow,k.line*n/2,k.soft,k.tall),more:k.more,list:list))
        }
        take.render([out],clear:MTLClearColorMake(0,0,0,layer ? 0:1)){pass in
            if let base,!layer {
                pass.setRenderPipelineState(under);pass.setFragmentTexture(base,index:0)
                pass.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
            }
            guard !rows.isEmpty else{return}
            var way=layer ? Float(1):0
            pass.setRenderPipelineState(layer ? apart:ink);pass.setFragmentBytes(&way,length:4,index:2)
            let (a,x)=take.store(rows),(b,y)=take.store(lines.isEmpty ? [.zero]:lines),(c,z)=take.store(bands.isEmpty ? [.zero]:bands)
            pass.setVertexBuffer(a,offset:x,index:0);pass.setVertexBuffer(c,offset:z,index:1)
            pass.setFragmentBuffer(a,offset:x,index:0);pass.setFragmentBuffer(b,offset:y,index:1)
            for run in runs {
                pass.setFragmentTexture(run.picture ?? take.blank,index:0)
                pass.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:4,instanceCount:run.count*8,baseInstance:run.from*8)
            }
        }
    }
}

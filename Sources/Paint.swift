import AppKit
import IOSurface

// Painting a pane takes two passes. The first runs the drawing code, and each
// box, shape, line of text and picture becomes one step in a list. The second
// puts the steps into pixels on several cores, and only in the tiles of the
// pane that show something else now. So an edit costs what it changes, not
// what is on screen.

@inline(__always) func mixed(_ h:UInt64,_ x:UInt64)->UInt64 {
    let y=(h ^ x) &* 0x9e3779b97f4a7c15
    return y ^ (y>>32)
}
@inline(__always) func mixed(_ h:UInt64,_ x:Double)->UInt64 {mixed(h,x.bitPattern)}
private func mixed(_ h:UInt64,_ c:Cut)->UInt64 {
    mixed(mixed(h,UInt64(UInt32(bitPattern:c.x0))<<32 | UInt64(UInt32(bitPattern:c.y0))),UInt64(UInt32(bitPattern:c.x1))<<32 | UInt64(UInt32(bitPattern:c.y1)))
}
extension Cut {
    var isEmpty:Bool {x0>=x1 || y0>=y1}
    @inline(__always) func met(_ c:Cut)->Cut {Cut(x0:max(x0,c.x0),y0:max(y0,c.y0),x1:min(x1,c.x1),y1:min(y1,c.y1))}
    func holds(_ c:Cut)->Bool {x0<=c.x0 && y0<=c.y0 && x1>=c.x1 && y1>=c.y1}
    // From 1/256 of a pixel to the pixels touched, and to those covered whole.
    var touched:Cut {Cut(x0:x0>>8,y0:y0>>8,x1:(x1+255)>>8,y1:(y1+255)>>8)}
    var whole:Cut {Cut(x0:(x0+255)>>8,y0:(y0+255)>>8,x1:x1>>8,y1:y1>>8)}
}
// A color as pixels hold it, already multiplied by its opacity.
@inline(__always) func dye(_ color:Int,_ alpha:Double=1)->UInt32 {
    let a=clamp(alpha,0,1)
    func part(_ shift:Int)->UInt32 {UInt32((Double(color>>shift & 255)*a).rounded())<<UInt32(shift)}
    return UInt32((a*255).rounded())<<24 | part(16) | part(8) | part(0)
}

// One shape, line of text or picture at one place between pixels: how far it
// covers each pixel, or its finished pixels. They are kept, because most of
// what a pane shows was there the last time.
final class Stamp {
    let serial:UInt64,w:Int,h:Int,midX:Int,midY:Int,dense:Bool
    let data:UnsafeMutableRawPointer
    // Keeps the address that names a picture from being used again.
    var owner:AnyObject?
    private static var made:UInt64=0
    var size:Int {w*h*(dense ? 4:1)}
    init(_ w:Int,_ h:Int,_ midX:Int,_ midY:Int,_ dense:Bool) {
        self.w=w;self.h=h;self.midX=midX;self.midY=midY;self.dense=dense
        Self.made+=1;serial=Self.made
        data=calloc(max(1,w*h),dense ? 4:1)
    }
    deinit {free(data)}
    static func colors(_ data:UnsafeMutableRawPointer?,_ w:Int,_ h:Int,_ stride:Int?=nil)->CGContext? {
        CGContext(data:data,width:w,height:h,bitsPerComponent:8,bytesPerRow:stride ?? w*4,space:rgbSpace,bitmapInfo:flags)
    }
}
// The bitmaps one thread draws its stamps in. Making a bitmap takes a lock
// that all threads share, and there can be a hundred new stamps in a frame.
final class Easel {
    private var mask:CGContext?,colors:CGContext?
    private static func make(_ w:Int,_ h:Int,_ dense:Bool)->CGContext? {
        dense ? Stamp.colors(nil,w,h):CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.alphaOnly.rawValue)
    }
    // Draws with rows from the top and one unit for each pixel. The coverage
    // of text comes from drawing it in its own color, since Core Graphics
    // makes light letters a little thinner than dark ones.
    func fill(_ s:Stamp,_ text:Bool,_ draw:(CGContext)->Void) {
        let deep=s.dense || text
        var ctx:CGContext?
        if s.w<=512 && s.h<=64 {
            if deep {colors=colors ?? Self.make(512,64,true);ctx=colors}else{mask=mask ?? Self.make(512,64,false);ctx=mask}
        }else{ctx=Self.make(s.w,s.h,deep)}
        guard let ctx,let from=ctx.data else{return}
        ctx.saveGState()
        ctx.translateBy(x:0,y:Double(ctx.height));ctx.scaleBy(x:1,y:-1);draw(ctx)
        ctx.restoreGState()
        let row=ctx.bytesPerRow
        for y in 0..<s.h {
            if text && !s.dense {
                let a=(from+y*row).assumingMemoryBound(to:UInt8.self),b=(s.data+y*s.w).assumingMemoryBound(to:UInt8.self)
                for x in 0..<s.w {b[x]=a[x*4+3]}
            }else{
                let n=s.w*(deep ? 4:1);memcpy(s.data+y*n,from+y*row,n)
            }
        }
        memset(from,0,row*ctx.height)
    }
}
// Stamps that were used lately. When the newer half is full, the older goes.
final class StampBook {
    private var fresh=[UInt64:Stamp](),old=[UInt64:Stamp](),bytes=0
    let room:Int
    init(_ room:Int) {self.room=room}
    func find(_ key:UInt64)->Stamp? {
        if let s=fresh[key] {return s}
        guard let s=old.removeValue(forKey:key) else{return nil}
        keep(key,s);return s
    }
    func keep(_ key:UInt64,_ s:Stamp) {fresh[key]=s;bytes+=s.size+200}
    // Only between two sketches, since the steps point into the stamps.
    func clear() {fresh=[:];old=[:];bytes=0}
    func tidy() {if bytes>room/2 {old=fresh;fresh=[:];bytes=0}}
}

// A line of text, laid out once.
final class Typeset {
    let line:CTLine,width:Double,baseline:Double,serial:UInt64,ink:R,colored:Bool
    let attributes:[NSAttributedString.Key:Any]
    private var short=[Double:Typeset?]()
    private static var made:UInt64=0
    init(_ line:CTLine,_ baseline:Double,_ attributes:[NSAttributedString.Key:Any]) {
        self.line=line;self.baseline=baseline;self.attributes=attributes
        var up:CGFloat=0,down:CGFloat=0
        width=CTLineGetTypographicBounds(line,&up,&down,nil)
        let shape=CTLineGetBoundsWithOptions(line,.useGlyphPathBounds)
        ink=R(x:0,y:-down,width:width,height:up+down).union(shape.isNull ? .zero:shape).insetBy(dx:-1.5,dy:-1.5)
        colored=(CTLineGetGlyphRuns(line) as! [CTRun]).contains{
            guard let font=(CTRunGetAttributes($0) as NSDictionary)[kCTFontAttributeName] else{return false}
            return CTFontGetSymbolicTraits(font as! CTFont).contains(.traitColorGlyphs)
        }
        Self.made+=1;serial=Self.made
    }
    // The same line cut to a width, with an ellipsis.
    func cut(_ limit:Double)->Typeset? {
        guard width>limit else{return self}
        if let known=short[limit] {return known}
        let dots=CTLineCreateWithAttributedString(NSAttributedString(string:"…",attributes:attributes))
        let made=CTLineCreateTruncatedLine(line,limit,.end,dots).map{Typeset($0,baseline,attributes)}
        if short.count>=16 {short.removeAll()}
        short[limit]=made
        return made
    }
}

// What a lane's notes look like in one place. The tables hold the notes.
struct NoteLook {
    var from=0.0,to=0.0,start=0.0,scale=1.0
    // Added to the left edge, taken off the width, and the least width.
    var dx=0.0,gap=0.0,least=1.0
    // The middle of the band of pitches, the height of one, and of a note.
    var middle=0.0,unit=1.0,high=1.0,corner=0.0
}

final class Sketch {
    static let tile=64
    // The pane that is being drawn right now. Only the main thread draws.
    static var live:Sketch?
    // Drawing calls that are not steps leave marks in this empty bitmap at an
    // eighth of the size. It also holds the transform and the clip.
    private(set) var scan:CGContext!
    private(set) var w=0,h=0,cols=0,rows=0
    // What each tile shows, as one number for all the steps that touch it.
    private(set) var prints=[UInt64]()
    // The last step that covers a tile entirely. Nothing before it shows.
    private var first=[Int32]()
    private var steps=[Step](),crops=[Crop]()
    private var pending=[(Easel)->Void](),kept=[AnyObject](),rowsOfNotes=[UnsafeMutablePointer<NoteRow>]()
    private var blank=[UInt8](),marks=[Int](),turn:UInt64=0
    // About how many notes there are to draw.
    private var crowd=0
    private let book=StampBook(48<<20),easels=(0..<8).map{_ in Easel()}
    // Where the last step was drawn.
    private var ctm=CGAffineTransform.identity,clip=R.null,plain=false
    private var s=1.0,tx=0.0,ty=0.0,crop=Int32(0),edge=Cut(),soft=false
    static let shared=Sketch()

    // MARK: First pass
    func record(_ rect:R,_ scale:Double,_ w:Int,_ h:Int,_ body:()->Void) {
        reset(w,h)
        let sw=(w+7)/8,sh=(h+7)/8
        if blank.count<sw*sh*4 {blank=[UInt8](repeating:0,count:sw*sh*4)}
        blank.withUnsafeMutableBytes{p in
            scan=CGContext(data:p.baseAddress,width:sw,height:sh,bitsPerComponent:8,bytesPerRow:sw*4,space:rgbSpace,bitmapInfo:flags)
            scan.translateBy(x:0,y:Double(h)/8);scan.scaleBy(x:scale/8,y:-scale/8);scan.translateBy(x:-rect.minX,y:-rect.minY)
            let before=Sketch.live
            Sketch.live=self
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current=NSGraphicsContext(cgContext:scan,flipped:true)
            body()
            NSGraphicsContext.restoreGraphicsState()
            Sketch.live=before
            findMarks(p.baseAddress!.assumingMemoryBound(to:UInt8.self),sw,sh)
            scan=nil
        }
        // New stamps are filled even when nothing is painted now, since later
        // sketches will find them.
        let jobs=pending,hands=min(easels.count,jobs.count/3)
        if hands<2 {for draw in jobs {draw(easels[0])}}
        else{DispatchQueue.concurrentPerform(iterations:hands){k in for i in stride(from:k,to:jobs.count,by:hands) {jobs[i](easels[k])}}}
        pending.removeAll(keepingCapacity:true)
    }
    private func reset(_ w:Int,_ h:Int) {
        for p in rowsOfNotes {p.deallocate()}
        rowsOfNotes.removeAll(keepingCapacity:true);kept.removeAll(keepingCapacity:true)
        steps.removeAll(keepingCapacity:true);crops.removeAll(keepingCapacity:true);pending.removeAll(keepingCapacity:true)
        marks.removeAll(keepingCapacity:true);book.tidy();crowd=0
        self.w=w;self.h=h;cols=(w+Self.tile-1)/Self.tile;rows=(h+Self.tile-1)/Self.tile
        prints=[UInt64](repeating:1,count:cols*rows);first=[Int32](repeating:0,count:cols*rows)
        edge=Cut(x0:0,y0:0,x1:Int32(w*256),y1:Int32(h*256));soft=false;crop=0;clip = .null
        crops.append(Crop(edge:edge,soft:false))
        // A surface keeps its last picture, so every tile starts black.
        put(edge,0xff000000)
    }
    // Reads the transform and the clip. False when the step would be turned
    // or mirrored, and then it is drawn like anything else.
    private func look()->Bool {
        let m=scan.ctm,c=scan.boundingBoxOfClipPath
        if m==ctm && c==clip {return plain}
        ctm=m;clip=c;plain=m.b==0 && m.c==0 && m.a>0 && m.a == -m.d
        guard plain else{return false}
        s=m.a*8;tx=m.tx*8;ty=Double(h)-m.ty*8
        let all=crops[0].edge
        edge=c.isNull ? Cut():edges(s*c.minX+tx,s*c.minY+ty,s*c.maxX+tx,s*c.maxY+ty).met(all)
        if edge.isEmpty {edge=Cut()}
        soft=(edge.x0|edge.y0|edge.x1|edge.y1)&255 != 0
        crop=Int32(crops.count)
        crops.append(Crop(edge:edge,soft:soft))
        return true
    }
    // Whether the drawing code draws into this sketch, and not into a picture
    // of its own.
    @inline(__always) func takes(_ ctx:CGContext)->Bool {ctx===scan && look()}

    // Adds the last step to every tile it touches.
    private func touch(_ seen:Cut,_ print:UInt64) {
        let t=Int32(Self.tile)
        prints.withUnsafeMutableBufferPointer{p in
            for j in Int(seen.y0/t)...Int((seen.y1-1)/t) {
                for k in j*cols+Int(seen.x0/t)...j*cols+Int((seen.x1-1)/t) {p[k]=mixed(p[k],print)}
            }
        }
    }
    func box(_ r:R,_ color:Int,_ alpha:Double) {
        let c=dye(color,alpha)
        let e=edges(s*r.minX+tx,s*r.minY+ty,s*r.maxX+tx,s*r.maxY+ty)
        if c>>24 != 0 {put(e,c)}
    }
    // A plain rectangle. A clip along whole pixels simply cuts it.
    private func put(_ box:Cut,_ c:UInt32) {
        let e=box.met(edge)
        guard !e.isEmpty else{return}
        let blurred=soft && !edge.whole.holds(e.touched),n=Int32(steps.count),seen=e.touched
        var step=Step();step.kind=Int32(stepBox);step.area=seen;step.dye=c
        step.box=blurred ? box:e;step.crop=blurred ? crop:0
        steps.append(step)
        let solid=c>>24==255 ? (blurred ? box.whole.met(edge.whole):e.whole):Cut(),t=Int32(Self.tile)
        let look=blurred ? mixed(UInt64(c),edge):UInt64(c)
        prints.withUnsafeMutableBufferPointer{p in
            first.withUnsafeMutableBufferPointer{first in
                for j in seen.y0/t...(seen.y1-1)/t {
                    for i in seen.x0/t...(seen.x1-1)/t {
                        let k=Int(j)*cols+Int(i),area=Cut(x0:i*t,y0:j*t,x1:min(Int32(w),i*t+t),y1:min(Int32(h),j*t+t))
                        if solid.holds(area) {p[k]=mixed(7,UInt64(c));first[k]=n;continue}
                        // What it does outside a tile does not matter there.
                        let part=step.box.met(Cut(x0:area.x0<<8,y0:area.y0<<8,x1:area.x1<<8,y1:area.y1<<8))
                        p[k]=mixed(mixed(p[k],look),part)
                    }
                }
            }
        }
    }
    // Adds a step that shows a stamp in `area`.
    private func lay(_ stamp:Stamp,_ area:Cut,_ c:UInt32=0) {
        let seen=area.met(edge.touched)
        guard !seen.isEmpty else{return}
        let cuts = !edge.whole.holds(area)
        var step=Step();step.kind=Int32(stamp.dense ? stepDecal:stepShape);step.area=area;step.dye=c;step.crop=cuts ? crop:0
        step.data=UnsafeRawPointer(stamp.data);step.w=Int32(stamp.w);step.h=Int32(stamp.h);step.midX=Int32(stamp.midX);step.midY=Int32(stamp.midY)
        steps.append(step)
        let look=mixed(mixed(mixed(3,stamp.serial),area),UInt64(c))
        touch(seen,cuts ? mixed(look,edge):look)
    }
    // Finds a stamp, or starts one that is drawn before the second pass.
    private func stamp(_ key:UInt64,_ w:Int,_ h:Int,_ midX:Int=0,_ midY:Int=0,dense:Bool=false,text:Bool=false,_ draw:@escaping(CGContext)->Void)->Stamp {
        if let known=book.find(key) {return known}
        let new=Stamp(w,h,midX,midY,dense)
        book.keep(key,new);pending.append{$0.fill(new,text,draw)}
        return new
    }
    // Fractions of a pixel are the same wherever a shape stands.
    @inline(__always) private func snap(_ x:Double)->Double {(x*1048576).rounded()/1048576}

    // A shape that is the same all along its middle, given by its frame. The
    // middle column and row are kept once, so size hardly matters. `corner` is
    // how far in from the frame it changes.
    private func stretch(_ r:R,_ kind:UInt64,_ corner:Double,_ out:Double,_ c:UInt32,_ path:@escaping(R)->(CGContext)->Void) {
        guard c>>24 != 0 else{return}
        let left=snap(s*(r.minX-out)+tx),top=snap(s*(r.minY-out)+ty),right=snap(s*(r.maxX+out)+tx),foot=snap(s*(r.maxY+out)+ty)
        let area=Cut(x0:Int32(floor(left)),y0:Int32(floor(top)),x1:Int32(ceil(right)),y1:Int32(ceil(foot)))
        guard !area.met(edge.touched).isEmpty else{return}
        let reach=Int(ceil((corner+out)*s))+2,wide=Int(area.x1-area.x0),high=Int(area.y1-area.y0)
        let lessX=max(0,wide-2*reach-1),lessY=max(0,high-2*reach-1),scale=s
        let x=left-floor(left),y=top-floor(top),w=right-left-Double(lessX),h=foot-top-Double(lessY)
        var key=mixed(mixed(mixed(mixed(mixed(kind,x),y),w),h),s)
        key=mixed(mixed(key,corner),out)
        let mark=stamp(key,wide-lessX,high-lessY,reach,reach) {ctx in
            ctx.scaleBy(x:scale,y:scale)
            path(R(x:x/scale+out,y:y/scale+out,width:w/scale-2*out,height:h/scale-2*out))(ctx)
        }
        lay(mark,area,c)
    }
    func round(_ r:R,_ color:Int,_ corner:Double,_ alpha:Double) {
        stretch(r,11,corner,0,dye(color,alpha)){r in {ctx in
            ctx.addPath(CGPath(roundedRect:r,cornerWidth:corner,cornerHeight:corner,transform:nil));ctx.fillPath()
        }}
    }
    func outline(_ r:R,_ color:Int,_ radius:Double,_ alpha:Double,_ line:Double) {
        stretch(r,mixed(12,line),radius+line,0,dye(color,alpha)){r in {ctx in
            // AppKit strokes its paths with this flatness, and a radius that is
            // too large in one direction only makes the corners oval.
            ctx.setFlatness(0.6);ctx.setLineWidth(line)
            ctx.addPath(NSBezierPath(roundedRect:r.insetBy(dx:line/2,dy:line/2),xRadius:radius,yRadius:radius).cgPath);ctx.strokePath()
        }}
    }
    func slab(_ b:Slab,_ color:Int,_ alpha:Double,_ line:Double?) {
        let corners=[b.topLeft,b.right.top,b.right.bottom,b.bottomLeft]
        var kind=corners.reduce(13){mixed($0,$1)}
        if let line {kind=mixed(kind,line)}
        stretch(b.r,kind,corners.max()!,(line ?? 0)/2,dye(color,alpha)){r in {ctx in
            var b=b;b.r=r;ctx.addPath(b.path)
            if let line {ctx.setLineWidth(line);ctx.strokePath()}else{ctx.fillPath()}
        }}
    }
    // Any other path, filled, or stroked when it has a line.
    func path(_ path:CGPath,_ color:Int,_ alpha:Double,_ line:Double?,_ cap:CGLineCap,_ flat:Double?) {
        let c=dye(color,alpha),bounds=path.boundingBoxOfPath
        guard c>>24 != 0,!bounds.isNull else{return}
        // Sharp corners of a stroke reach further out than its width.
        let out=(line ?? 0)*(cap == .round ? 0.5:5)+1/s
        let left:Double=s*(Double(bounds.minX)-out)+tx,top:Double=s*(Double(bounds.minY)-out)+ty
        let right:Double=s*(Double(bounds.maxX)+out)+tx,foot:Double=s*(Double(bounds.maxY)+out)+ty
        func whole(_ v:Double)->Int32 {Int32(clamp(v,-1e6,1e6))}
        let all=Cut(x0:whole(floor(left)),y0:whole(floor(top)),x1:whole(ceil(right)),y1:whole(ceil(foot)))
        let area=all.met(edge.touched)
        guard !area.isEmpty else{return}
        let x=tx-Double(area.x0),y=ty-Double(area.y0),scale=s
        var key=mixed(mixed(mixed(mixed(14,line ?? -1),flat ?? -1),scale),UInt64(cap.rawValue))
        key=mixed(key,UInt64(area.x1-area.x0)<<32 | UInt64(area.y1-area.y0))
        func add(_ p:P){
            let u:Double=(scale*Double(p.x)+x)*65536,v:Double=(scale*Double(p.y)+y)*65536
            key=mixed(mixed(key,UInt64(bitPattern:Int64(u))),UInt64(bitPattern:Int64(v)))
        }
        path.applyWithBlock{e in
            key=mixed(key,UInt64(e.pointee.type.rawValue)+1)
            let n=[1,1,2,3,0][Int(e.pointee.type.rawValue)]
            for i in 0..<n {add(e.pointee.points[i])}
        }
        let mark=stamp(key,Int(area.x1-area.x0),Int(area.y1-area.y0)){ctx in
            ctx.concatenate(CGAffineTransform(a:scale,b:0,c:0,d:scale,tx:x,ty:y))
            if let flat {ctx.setFlatness(flat)}
            ctx.addPath(path)
            if let line {ctx.setLineWidth(line);ctx.setLineCap(cap);ctx.strokePath()}else{ctx.fillPath()}
        }
        lay(mark,area,c)
    }
    // `x` and `y` are where the line begins.
    func text(_ t:Typeset,_ color:Int,_ x:Double,_ y:Double) {
        let px=snap(s*x+tx),py=snap(s*y+ty),ix=floor(px),iy=floor(py),fx=px-ix,fy=py-iy,scale=s
        let left=floor(fx+s*t.ink.minX),top=floor(fy-s*t.ink.maxY),right=ceil(fx+s*t.ink.maxX),foot=ceil(fy-s*t.ink.minY)
        let area=Cut(x0:Int32(ix+left),y0:Int32(iy+top),x1:Int32(ix+right),y1:Int32(iy+foot))
        guard !area.met(edge.touched).isEmpty else{return}
        let key=mixed(mixed(mixed(mixed(15,t.serial),fx),fy),s)
        let mark=stamp(key,Int(right-left),Int(foot-top),dense:t.colored,text:true){ctx in
            ctx.textMatrix = .identity
            ctx.translateBy(x:fx-left,y:fy-top);ctx.scaleBy(x:scale,y:-scale)
            ctx.textPosition = .zero;CTLineDraw(t.line,ctx)
        }
        lay(mark,area,dye(color))
    }
    // A picture, or anything else that `draw` paints into the unit it is given.
    private func decal(_ key:UInt64,_ r:R,_ owner:AnyObject?,_ draw:@escaping(CGContext,R)->Void) {
        let left=snap(s*r.minX+tx),top=snap(s*r.minY+ty),right=snap(s*r.maxX+tx),foot=snap(s*r.maxY+ty)
        let area=Cut(x0:Int32(floor(left)),y0:Int32(floor(top)),x1:Int32(ceil(right)),y1:Int32(ceil(foot)))
        guard !area.met(edge.touched).isEmpty else{return}
        let x=left-floor(left),y=top-floor(top),w=right-left,h=foot-top,scale=s
        let mark=stamp(mixed(mixed(mixed(mixed(mixed(key,x),y),w),h),s),Int(area.x1-area.x0),Int(area.y1-area.y0),dense:true){ctx in
            ctx.scaleBy(x:scale,y:scale);draw(ctx,R(x:x/scale,y:y/scale,width:w/scale,height:h/scale))
        }
        mark.owner=owner
        lay(mark,area)
    }
    func picture(_ image:CGImage,_ r:R,_ radius:Double,_ quality:CGInterpolationQuality) {
        let id=UInt64(UInt(bitPattern:Unmanaged.passUnretained(image).toOpaque()))
        decal(mixed(mixed(mixed(16,id),radius),UInt64(quality.rawValue)),r,image){ctx,r in
            if radius>0 {ctx.addPath(NSBezierPath(roundedRect:r,xRadius:radius,yRadius:radius).cgPath);ctx.clip()}
            ctx.translateBy(x:r.minX,y:r.maxY);ctx.scaleBy(x:1,y:-1)
            ctx.interpolationQuality=quality
            ctx.draw(image,in:R(origin:.zero,size:r.size))
        }
    }
    func art(_ r:R,_ look:[Int],_ draw:@escaping(CGContext,R)->Void) {
        decal(look.reduce(17){mixed($0,UInt64(bitPattern:Int64($1)))},r,nil,draw)
    }
    // All the notes of a lane in one step.
    func notes(_ t:NoteTable,_ look:NoteLook,_ dyes:NoteDyes,_ marked:NoteMarks?) {
        guard t.count>0 else{return}
        let band=Double(t.high-t.low+1)*look.unit/2+look.high
        let area=edges(Double(edge.x0)/256,s*(look.middle-band)+ty,Double(edge.x1)/256,s*(look.middle+band)+ty).met(edge).touched
        guard !area.isEmpty else{return}
        let row=UnsafeMutablePointer<NoteRow>.allocate(capacity:1)
        row.initialize(to:NoteRow(count:Int32(t.count),begin:t.start,length:t.length,end:t.end,first:t.first,last:t.last,pitch:t.pitch,
            dyes:dyes.list,marked:marked?.on,dye:dyes.plain,mark:marked?.dye ?? 0,
            from:look.from,to:look.to,start:look.start,scale:look.scale,dx:look.dx,gap:look.gap,least:look.least,
            middle:look.middle,unit:look.unit,rise:look.high/2,high:look.high,corner:look.corner,sum:Int32(t.low+t.high)))
        for b in 0..<(t.count+63)/64 where t.first[b]<look.to && t.last[b]>look.from {crowd+=64}
        rowsOfNotes.append(row);kept.append(t);kept.append(dyes);if let marked {kept.append(marked)}
        var step=Step();step.kind=Int32(stepNotes);step.area=area;step.crop=crop;step.data=UnsafeRawPointer(row)
        step.scale=s;step.tx=tx;step.ty=ty
        steps.append(step)
        var print=mixed(mixed(mixed(18,dyes.print),UInt64(marked?.dye ?? 0)),UInt64(t.low+t.high))
        for x in [look.from,look.to,look.start,look.scale,look.dx,look.gap,look.least,look.middle,look.unit,look.high,look.corner,s,tx,ty] {print=mixed(print,x)}
        print=mixed(print,edge)
        // A tile shows the runs that reach into it, by the rule of the brush.
        let wide=Int32(Self.tile),pad=(look.least+2)/look.scale
        func beat(_ x:Int32)->Double {look.start+((Double(x)-tx)/s-look.dx)/look.scale}
        for i in area.x0/wide...(area.x1-1)/wide {
            let from=max(look.from,beat(i*wide)-pad),to=min(look.to,beat(i*wide+wide)+pad)
            var own=print
            for b in 0..<(t.count+63)/64 where !(t.first[b]>=look.to || t.last[b]<=look.from || t.first[b]>to || t.last[b]<from) {
                own=mixed(own,t.prints[b])
                if let marked {own=mixed(own,marked.runs[b])}
            }
            for j in area.y0/wide...(area.y1-1)/wide {let k=Int(j)*cols+Int(i);prints[k]=mixed(prints[k],own)}
        }
    }
    // Tiles where something was drawn that is not a step.
    private func findMarks(_ p:UnsafeMutablePointer<UInt8>,_ sw:Int,_ sh:Int) {
        let n=sw*sh*4
        guard p[0] != 0 || memcmp(p,p+1,n-1) != 0 else{return}
        let t=Self.tile/8
        for k in 0..<cols*rows {
            // One pixel around the tile as well, for its faintest edge.
            let x0=max(0,k%cols*t-1),x1=min(sw,(k%cols+1)*t+1),y0=max(0,k/cols*t-1),y1=min(sh,(k/cols+1)*t+1)
            guard (y0..<y1).contains(where:{y in (y*sw*4+x0*4..<y*sw*4+x1*4).contains{p[$0] != 0}}) else{continue}
            marks.append(k);turn+=1;prints[k]=mixed(prints[k],turn &+ 0x5151)
        }
        memset(p,0,n)
    }

    func forget() {book.clear()}
    // Pixels that the edge of a clip runs through, for the tests.
    func rims(_ visit:(Cut)->Void) {
        for c in crops where c.soft {
            let e=c.edge,t=e.touched
            if e.x0&255 != 0 {visit(Cut(x0:t.x0,y0:t.y0,x1:t.x0+1,y1:t.y1))}
            if e.x1&255 != 0 {visit(Cut(x0:t.x1-1,y0:t.y0,x1:t.x1,y1:t.y1))}
            if e.y0&255 != 0 {visit(Cut(x0:t.x0,y0:t.y0,x1:t.x1,y1:t.y0+1))}
            if e.y1&255 != 0 {visit(Cut(x0:t.x0,y0:t.y1-1,x1:t.x1,y1:t.y1))}
        }
    }
    // MARK: Second pass
    // Brings a surface up to date. `shown` is what its tiles show. `again` runs
    // the drawing code once more, for whatever was not a step.
    func paint(_ pixels:UnsafeMutableRawPointer,_ stride:Int,_ shown:[UInt64],_ rect:R,_ scale:Double,_ again:()->Void) {
        // Runs of tiles next to each other, one tile high.
        // With many notes the runs are short, so that the cores share the work.
        var runs=[(area:Cut,first:Int32)](),count=0
        let most=crowd>3000 ? 3:16
        let t=Self.tile,fresh=shown.count != prints.count
        for j in 0..<rows {
            var i=0
            while i<cols {
                guard fresh || shown[j*cols+i] != prints[j*cols+i] else{i+=1;continue}
                let from=i;var need=first[j*cols+i]
                while i<cols && i-from<most && (fresh || shown[j*cols+i] != prints[j*cols+i]) {need=min(need,first[j*cols+i]);i+=1}
                runs.append((Cut(x0:Int32(from*t),y0:Int32(j*t),x1:Int32(min(w,i*t)),y1:Int32(min(h,j*t+t))),need));count+=i-from
            }
        }
        guard !runs.isEmpty else{return}
        let bytes=pixels.assumingMemoryBound(to:UInt8.self)
        steps.withUnsafeBufferPointer{steps in
            crops.withUnsafeBufferPointer{crops in
                func one(_ k:Int){brush(bytes,Int32(stride),steps.baseAddress!,runs[k].first,Int32(steps.count),crops.baseAddress!,runs[k].area)}
                if count<=48 && crowd<1500 {for k in runs.indices {one(k)}}
                else{DispatchQueue.concurrentPerform(iterations:runs.count,execute:one)}
            }
        }
        if !marks.isEmpty {
            guard let ctx=CGContext(data:pixels,width:w,height:h,bitsPerComponent:8,bytesPerRow:stride,space:rgbSpace,bitmapInfo:flags) else{return}
            ctx.clip(to:marks.map{k in
                let x=k%cols*t,y=k/cols*t,b=min(h,y+t)
                return R(x:x,y:h-b,width:min(w,x+t)-x,height:b-y)
            })
            Sketch.direct(ctx,rect,scale,h,again)
        }
    }
    // Draws straight into a bitmap, without steps.
    static func direct(_ ctx:CGContext,_ rect:R,_ scale:Double,_ h:Int,_ body:()->Void) {
        ctx.translateBy(x:0,y:Double(h));ctx.scaleBy(x:scale,y:-scale);ctx.translateBy(x:-rect.minX,y:-rect.minY)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx,flipped:true)
        body()
        NSGraphicsContext.restoreGraphicsState()
        ctx.flush()
    }
}

// The bitmaps a pane shows in turn. The render server keeps a reference to
// the one on screen, so that one and any still in use are never written to.
final class PaneSurfaces {
    private final class Leaf {
        let surface:IOSurface
        var prints=[UInt64]()
        init(_ s:IOSurface) {surface=s}
    }
    private var pool=[Leaf](),current:Leaf?
    // Tests look at every pane that was painted.
    static var check:((IOSurface,R,Double,()->Void)->Void)?
    private func acquire(_ w:Int,_ h:Int)->Leaf? {
        if let s=pool.first?.surface,IOSurfaceGetWidth(s) != w || IOSurfaceGetHeight(s) != h {pool.removeAll()}
        if let ready=pool.first(where:{$0 !== current && !IOSurfaceIsInUse($0.surface)}) {return ready}
        let options:[CFString:Any]=[kIOSurfaceWidth:w,kIOSurfaceHeight:h,kIOSurfaceBytesPerElement:4,kIOSurfacePixelFormat:kCVPixelFormatType_32BGRA]
        guard let s=IOSurfaceCreate(options as CFDictionary) else{return nil}
        if let profile=rgbSpace.copyPropertyList() {IOSurfaceSetValue(s,kIOSurfaceColorSpace,profile)}
        let leaf=Leaf(s)
        if pool.count<3 {pool.append(leaf)}
        return leaf
    }
    // Runs the drawing code for one pane and returns what its layer shows.
    func paint(_ rect:R,_ scale:Double,_ body:()->Void)->Any? {
        let w=Int(ceil(rect.width*scale)),h=Int(ceil(rect.height*scale))
        guard w>0,h>0 else{return nil}
        let sketch=Sketch.shared
        sketch.record(rect,scale,w,h,body)
        // Nothing in the pane changed.
        if let s=current,s.prints==sketch.prints,IOSurfaceGetWidth(s.surface)==w,IOSurfaceGetHeight(s.surface)==h {Self.check?(s.surface,rect,scale,body);return s.surface}
        guard let leaf=acquire(w,h),IOSurfaceLock(leaf.surface,[],nil)==0 else{
            guard let ctx=Stamp.colors(nil,w,h) else{return nil}
            Sketch.direct(ctx,rect,scale,h,body)
            return ctx.makeImage()
        }
        let s=leaf.surface
        sketch.paint(IOSurfaceGetBaseAddress(s),IOSurfaceGetBytesPerRow(s),leaf.prints,rect,scale,body)
        leaf.prints=sketch.prints
        IOSurfaceUnlock(s,[],nil)
        current=leaf
        Self.check?(s,rect,scale,body)
        return s
    }
}

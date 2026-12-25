import AppKit

// The window is painted as independent panes. An input event repaints only
// the panes whose pixels it can change, and hovering repaints nothing until
// the pointer crosses the edge of something that reacts to it.
enum Pane:Int {
    case top,tracks,piano,dividers,footer
    var bits:Int {
        switch self {
        case .top:return 8
        case .tracks:return 1
        case .piano:return 2
        case .dividers:return 11
        case .footer:return 16
        }
    }
}
struct ThumbKey:Hashable {let name:String,side:Double,radius:Double}

// Pre-rendered artwork in the pane's own pixel format, aligned to whole
// device pixels, so that drawing it is a plain copy.
struct Plate {
    let image:CGImage,rect:R
    func draw(){
        let ctx=NSGraphicsContext.current!.cgContext
        ctx.saveGState()
        ctx.translateBy(x:rect.minX,y:rect.maxY);ctx.scaleBy(x:1,y:-1)
        ctx.interpolationQuality = .none
        ctx.setBlendMode(.copy)
        ctx.draw(image,in:R(origin:.zero,size:rect.size))
        ctx.restoreGState()
    }
}
extension Editor {
    // `body` draws in the coordinates of `area`, over an opaque background.
    func plate(_ area:R,_ background:Int,_ body:()->Void)->Plate? {
        let scale=Double(window?.backingScaleFactor ?? 2)
        let x=floor(area.minX*scale)/scale,y=floor(area.minY*scale)/scale
        let w=Int(ceil((area.maxX-x)*scale)),h=Int(ceil((area.maxY-y)*scale))
        guard w>0,h>0,let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:rgbSpace,bitmapInfo:flags) else{return nil}
        ctx.translateBy(x:0,y:Double(h));ctx.scaleBy(x:scale,y:-scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx,flipped:true)
        let size=NSSize(width:Double(w)/scale,height:Double(h)/scale)
        box(R(origin:.zero,size:size),background)
        ctx.translateBy(x:area.minX-x,y:area.minY-y)
        ctx.clip(to:R(origin:.zero,size:area.size))
        body()
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage().map{Plate(image:$0,rect:R(origin:P(x:x,y:y),size:size))}
    }
    func thumbnail(_ index:Int,_ rect:R,_ radius:Double){thumbnail(thumbs[index],String(index),rect,radius)}
    func thumbnail(_ image:CGImage,_ name:String,_ rect:R,_ radius:Double){
        let key=ThumbKey(name:name,side:rect.width,radius:radius)
        if thumbCache[key]==nil {
            let scale=Double(window?.backingScaleFactor ?? 2),n=Int(ceil(rect.width*scale))
            guard n>0,let ctx=CGContext(data:nil,width:n,height:n,bitsPerComponent:8,bytesPerRow:n*4,space:rgbSpace,bitmapInfo:flags) else{return}
            let area=R(x:0,y:0,width:n,height:n),corner=min(radius*scale,Double(n)/2)
            ctx.addPath(CGPath(roundedRect:area,cornerWidth:corner,cornerHeight:corner,transform:nil));ctx.clip()
            ctx.interpolationQuality = .high
            ctx.draw(image,in:area)
            thumbCache[key]=ctx.makeImage()
        }
        if let image=thumbCache[key] {picture(image,rect)}
    }
    func beginHover(_ pane:Pane){hoverPane=pane;hoverRects[pane.rawValue].removeAll(keepingCapacity:true)}
    // Every pointer-dependent highlight goes through here, so refreshHover
    // knows exactly which rectangles can change the picture.
    func hot(_ r:R)->Bool {
        if !r.isEmpty {hoverRects[hoverPane.rawValue].append(r)}
        return r.contains(pointer)
    }
    func repaint(_ pane:Pane){display.panels |= pane.bits;needsDisplay=true}
    // The bar highlight in an empty stretch of a lane follows the pointer.
    func hoverBar(_ pt:P)->[Int] {
        guard arranging,trackGrid.contains(pt),let row=rowAt(pt),strips[row].parameter==nil,let r=strips[row].track else{return []}
        let beat=viewStart+(pt.x-timelineX)/beatScale
        return regionAt(r,beat)==nil ? [row,Int(floor(beat/4))]:[]
    }
    func refreshHover(_ previous:P){
        var bits=0
        for pane in [Pane.top,.tracks,.piano,.dividers] where hoverRects[pane.rawValue].contains(where:{$0.contains(previous) != $0.contains(pointer)}) {bits |= pane.bits}
        if hoverBar(previous) != hoverBar(pointer) {bits |= Pane.tracks.bits}
        if hoverHint != drawnHint {bits |= Pane.footer.bits}
        guard bits != 0 else{return}
        if arranging && upperZones>0 {display.panels |= bits;needsDisplay=true}else{redraw()}
    }
    // Knobs change the stage, the inspector and the mixer. The timeline and
    // piano roll keep their pixels.
    func syncKnob(){
        let tracks=trackCache,overview=overviewCache,panels=display.panels,kit=drawnKit
        sync()
        trackCache=tracks;overviewCache=overview
        guard arranging,!perform,upperZones>0 else{return}
        display.panels=panels | Pane.top.bits | Pane.footer.bits | (docked && kit != (p.kit==0) ? Pane.piano.bits:0)
        knobDrag=true
    }
}

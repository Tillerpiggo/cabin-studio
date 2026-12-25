import AppKit
import Metal
import IOSurface
import CoreVideo
import QuartzCore

// One producer and one outstanding frame. Mouse and keyboard input only
// change the desired state. They never acquire a renderer lock, ask Metal
// for a drawable, wait for the GPU, or rescale a preview bitmap.
final class LiveDisplay {
    let renderer=DispatchQueue(label:"studio.cabin.preview",qos:.userInitiated,autoreleaseFrequency:.workItem)
    let image=CALayer(),metal=CAMetalLayer(),tracks=CALayer(),piano=CALayer()
    let counter=CATextLayer(),meters=CALayer()
    // Above every pane and the stage: the recording countdown and a dragged library item.
    let count=CATextLayer(),ghost=CALayer()
    var litKeys=[CALayer]()
    let topGrid=CALayer(),upperGrid=CALayer(),lowerGrid=CALayer(),footGrid=CALayer()
    let wholePool=PaneSurfaces(),topPool=PaneSurfaces(),tracksPool=PaneSurfaces(),pianoPool=PaneSurfaces(),footPool=PaneSurfaces()
    var panels=4
    var lastBounds=R.zero
    var backing=0.0
    var busy=false,pending=true,step = -1
    var frames=0,directFrames=0
    var lastSize=0
    var captureImage:CGImage?
    var average=0.0,lastSubmit=0.0
    var refine=0,fastMotionUntil=0.0,pressureUntil=0.0
    var motionCost=0.0
    let lowPriority=DispatchQueue(label:"studio.cabin.preview.navigation",qos:.utility,autoreleaseFrequency:.workItem)
    var lastFrame=0.0
    var showMetal=false
    var metalAvailable:Bool {metal.device != nil}
    func attach(_ parent:CALayer) {
        metal.device=MTLCreateSystemDefaultDevice()
        metal.pixelFormat = .bgra8Unorm
        metal.framebufferOnly=false
        metal.colorspace=rgbSpace
        metal.maximumDrawableCount=3
        metal.allowsNextDrawableTimeout=true
        metal.isHidden=true
        image.minificationFilter = .trilinear
        image.backgroundColor=rgb(0x090c13)
        for head in [tracks,piano] {
            head.backgroundColor=rgb(white,0.92)
            let cap=CALayer()
            cap.frame=R(x:-3.5,y:0,width:8.5,height:6)
            cap.backgroundColor=rgb(white)
            cap.cornerRadius=1.5
            head.addSublayer(cap)
        }
        counter.font=NSFont.monospacedSystemFont(ofSize:15,weight:.medium)
        counter.fontSize=15;counter.foregroundColor=rgb(white)
        counter.alignmentMode = .center
        counter.contentsScale=2
        count.alignmentMode = .center;count.contentsScale=2;count.zPosition=800
        count.shadowOpacity=0.8;count.shadowRadius=18;count.shadowOffset = .zero
        ghost.zPosition=900
        for plane:CALayer in [topGrid,footGrid,upperGrid,lowerGrid,image,metal,tracks,piano,counter,meters,count,ghost] {
            plane.isHidden=true
            parent.addSublayer(plane)
        }
    }
}

extension Editor {
    var stageRect:R {
        if perform {
            let n=min(width,height)
            return R(x:(width-n)/2,y:(height-n)/2,width:n,height:n)
        }
        let a=stage,n=floor(min(a.width-32,a.height-36))
        return R(x:floor(a.midX-n/2),y:floor(a.midY-n/2),width:n,height:n)
    }
    func installDisplay() {
        if let layer {display.attach(layer)}
        let blank=bitmap(2).makeImage()!
        thumbs=Array(repeating:blank,count:instruments.count)
        let work={ () -> [CGImage] in
            instruments.indices.map { i in
                var q=Project.beat()
                for r in 0..<3 {q.tracks[r].instrument=i}
                return Scene(q).render(i==6 ? 0.78:i==loomID ? 1:0.27,size:160)
            }
        }
        if CommandLine.arguments.contains("--screens") {thumbs=work();return}
        // This also warms the shaders. Do it away from the event loop.
        DispatchQueue.global(qos:.utility).async {
            let icons=work()
            DispatchQueue.main.async { [weak self] in self?.thumbs=icons;self?.redraw();trace("library thumbnails",quit: !CommandLine.arguments.contains("--play")) }
        }
    }
    func updateCursors(){
        if printingFrame {return}
        let d=display
        CATransaction.begin();CATransaction.setDisableActions(true)
        defer{CATransaction.commit()}
        d.counter.isHidden=perform
        if !perform {
            let step=Int(pos*4+0.0001)
            if step != d.step {
                d.step=step
                d.counter.string=String(format:"%03d.%d.%02d",step/16+1,step%16/4+1,step%4+1)
            }
            d.counter.frame=convertToLayer(R(x:round(width/2)+10,y:21,width:98,height:22))
        }
        func move(_ head:CALayer,_ visible:Bool,_ x:Double,_ y:Double,_ end:Double) {
            let show=visible && !perform && x>=timelineX && x<=timelineX+timelineWidth
            head.isHidden = !show
            if show {
                head.frame=convertToLayer(R(x:x-0.75,y:y,width:1.5,height:max(1,end-y)))
                head.sublayers?.first?.frame.origin.y=layer?.isGeometryFlipped==true ? 0:max(0,end-y-6)
            }
        }
        move(d.tracks,arranging,timelineX+(pos-viewStart)*beatScale,bottom+44,dockY-22)
        move(d.piano,docked,timelineX+(pos-rollStart)*rollScale,dockY+38,keyArea.maxY)
        showCount()
        if rasterUI {lightKeys()}
    }
    func lightKeys(){
        let d=display
        var count=0
        func highlight(_ rect:R,_ color:CGColor,_ radius:Double=0) {
            if count==d.litKeys.count {
                let lit=CALayer();layer?.addSublayer(lit);d.litKeys.append(lit)
            }
            let lit=d.litKeys[count]
            lit.backgroundColor=color;lit.cornerRadius=radius
            lit.frame=convertToLayer(rect);lit.isHidden=false
            count+=1
        }
        if !perform,let lane=scene.project.tracks[selected].midi {
            let tr=p.tracks[selected]
            let pads=tr.visualFX && !tracksOnly
            var active=Set<Int>()
            if playing && (docked || pads) {
                let grid=keyArea,h=pitchStep
                let w=min(103,(grid.minX-18)*0.48)
                for note in lane.notes where note.start<=pos && note.end>pos {
                    if pads {active.insert(note.pitch)}
                    guard docked else {continue}
                    let y=grid.maxY-(Double(note.pitch+1)-keyOffset)*h
                    let black=[1,3,6,8,10].contains(note.pitch%12)
                    let bar=R(x:grid.minX-6-w,y:y,width:w*(black ? 0.66:1),height:max(1,h-0.5))
                    let rect=bar.intersection(R(x:grid.minX-w-6,y:grid.minY,width:w,height:grid.height))
                    if !rect.isEmpty {highlight(rect,rgb(accentColor))}
                }
            }
            if pads {
                for key in held where key.lane==lane.id {active.insert(key.event.pitch)}
                for key in active {
                    if let pad=effectPads[key] ?? effectPads[tr.padKey(min(11,tr.defaultEffect(key)))] {highlight(pad,rgb(helixColors[tr.effect(key)],0.31),6)}
                }
            }
        }
        for extra in d.litKeys.dropFirst(count) {extra.isHidden=true}
    }
    func updateMeters(){
        guard rasterUI,!tracksOnly,!perform,p.tracks[selected].instrument==8 else{return}
        let a=stage,rect=stageRect,margin=rect.minX-a.minX
        let compact=margin<93 || a.height<260
        let band=compact ? R(x:a.midX-55,y:a.maxY-17,width:110,height:15):
            R(x:a.minX+floor(margin/2)-min(64,margin/2-3),y:a.midY-118,width:min(128,margin-6),height:228)
        let scale=window?.backingScaleFactor ?? 2
        let w=Int(ceil(band.width*scale)),h=Int(ceil(band.height*scale))
        guard let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:rgbSpace,bitmapInfo:flags) else{return}
        ctx.translateBy(x:0,y:Double(h));ctx.scaleBy(x:scale,y:-scale)
        ctx.translateBy(x:-band.minX,y:-band.minY)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx,flipped:true)
        box(band,0x0c0d11)
        drawSeismic(rect,a,meterOnly:true)
        NSGraphicsContext.restoreGraphicsState()
        CATransaction.begin();CATransaction.setDisableActions(true)
        display.meters.frame=convertToLayer(band);display.meters.contents=ctx.makeImage()
        display.meters.isHidden=false
        CATransaction.commit()
    }
    func layoutDisplay(){
        guard !printingFrame else{return}
        let d=display,hidden=tracksOnly && !perform
        CATransaction.begin();CATransaction.setDisableActions(true)
        let rect=convertToLayer(stageRect)
        if d.image.frame != rect {
            d.image.frame=rect;d.metal.frame=rect;d.pending=true
        }
        d.meters.isHidden=true
        d.image.isHidden=hidden || d.showMetal
        d.metal.isHidden=hidden || !d.showMetal
        CATransaction.commit()
        updateCursors()
        if tracksOnly || perform,shelves.field != nil {DispatchQueue.main.async{[weak self] in self?.endSearch()}}
    }
    func requestPreview(){
        let d=display
        let external=previewWindow?.isVisible==true
        guard !d.busy,d.pending,!printingFrame else{return}
        if !external && !perform && tracksOnly {return}
        let clock=now
        let navigating=clock<navigationUntil || drag != nil
        // Defer preview work before giving up any editor input. Never queue
        // catch-up frames. Each render samples the latest audio clock.
        let pressure=navigating && (clock<d.pressureUntil || d.average>0.021)
        if pressure && playing && clock-d.lastSubmit<0.029 {return}
        let realtime=playing || coastSpeed>0 || navigating || !held.isEmpty || !tails.isEmpty || !padFlashes.isEmpty
        let mirrored=perform || external
        let pixels=stageRect.width*(window?.backingScaleFactor ?? 2)
        let size:Int
        if mirrored {size=1080}
        else if !realtime {size=pixels>720 ? 960:720}
        else if pixels<=480 || pressure {size=480}
        else if pixels<=600 || (navigating && d.average>0.014) {size=600}
        else {size=pixels>800 && !navigating ? 960:720}
        let p=scene.project
        let direct=d.metalAvailable && !external && window?.isVisible==true &&
            p.spin==0 && p.glow==0 && scene.layers.isEmpty && (scene.visualOnly || p.tracks.allSatisfy{$0.instrument>=6 && !$0.visualFX})
        let plane=direct ? d.metal:nil
        if direct && d.lastSize != size {
            d.metal.drawableSize=CGSize(width:size,height:size)
            d.lastSize=size
        }
        d.pending=false;d.busy=true;d.lastSubmit=clock
        let snapshot=liveScene(scene),revision=previewRevision
        let time=pos,bursts=flashes(),parts=liveParts(),ages=live.map{(clock-$0)*p.tempo/60}
        let worker=navigating ? d.lowPriority:d.renderer
        worker.async { [weak self] in
            let begin=CACurrentMediaTime()
            let drawable=plane.flatMap{snapshot.renderDirect($0,time,size,ages,parts,bursts)}
            let image=drawable==nil ? snapshot.render(time,size:size,live:ages,midi:parts,pads:bursts):nil
            let elapsed=CACurrentMediaTime()-begin
            DispatchQueue.main.async { [weak self] in
                guard let self else{return}
                let d=self.display
                d.busy=false
                guard revision==self.previewRevision else{d.pending=true;return}
                d.average=d.average==0 ? elapsed:d.average*0.85+elapsed*0.15
                d.frames+=1;d.lastFrame=time
                if d.frames==1 {trace("first stage frame")}
                let changed=d.showMetal != (drawable != nil)
                d.showMetal=drawable != nil
                CATransaction.begin();CATransaction.setDisableActions(true)
                if let drawable {
                    d.directFrames+=1;drawable.present()
                }else if let image {
                    d.image.contents=image
                    if let view=self.previewWindow?.contentView as? StageView,view.window?.isVisible==true {
                        view.present(image)
                    }
                }
                CATransaction.commit()
                if changed {self.layoutDisplay()}
                if d.pending && self.now>=self.navigationUntil {self.requestPreview()}
            }
        }
    }
}

extension Scene {
    // Pure Metal stages write BGRA directly into the display surface. Mixed
    // vector/Metal scenes and a second monitor share a single immutable image.
    func renderDirect(_ layer:CAMetalLayer,_ t:Double,_ n:Int,_ ages:[Double],_ parts:[UUID:[Pitch]],_ pads:[Int:[Pitch]])->CAMetalDrawable? {
        precondition(!Thread.isMainThread)
        // Rift needs the finished stage first, so it takes the shared image.
        if project.usesRift || project.usesMasque {return nil}
        if !layers.isEmpty {return nil}
        if visualOnly,project.allRosette {
            guard let page=rosettePage(t,parts,pads),let engine=Rosette.engine,let dst=layer.nextDrawable(),dst.texture.width==n else{return nil}
            return engine.draw(page,nil,output:dst.texture) ? dst:nil
        }
        if visualOnly,project.allLoom {
            guard let page=loomPage(t,parts,pads),let engine=Loom.engine,let dst=layer.nextDrawable(),dst.texture.width==n else{return nil}
            return engine.draw(page,nil,output:dst.texture) ? dst:nil
        }
        if visualOnly,project.allPassage {
            guard let view=passageView(t,parts,pads),let engine=TunnelEngine.shared,let dst=layer.nextDrawable(),dst.texture.width==n else{return nil}
            return engine.draw(view,nil,output:dst.texture) ? dst:nil
        }
        if visualOnly,project.allMurmur {
            guard let sky=murmurSky(t,parts,pads),let engine=Murmur.engine,let dst=layer.nextDrawable(),dst.texture.width==n else{return nil}
            return engine.draw(sky,nil,output:dst.texture) ? dst:nil
        }
        for id in [solidsID,popID] where visualOnly && project.only(id) {
            guard let stage=shapeStage(id,t,parts,pads),let engine=Solids.engine,let dst=layer.nextDrawable(),dst.texture.width==n else{return nil}
            return engine.draw(stage,nil,pop:id==popID,output:dst.texture) ? dst:nil
        }
        if visualOnly,let engine=Helix.engine {
            let a=visualData(helixID,t,parts,pads),b=visualData(latticeID,t,parts,pads)
            guard a==nil || b==nil,!project.usesRosette,!project.usesLoom,!project.usesMurmur,!project.uses(solidsID),!project.uses(popID),!project.usesPassage,let data=a ?? b,let dst=layer.nextDrawable(),dst.texture.width==n else{return nil}
            return engine.draw(data,nil,symmetry:b != nil,output:dst.texture) ? dst:nil
        }
        if let data=water(t,ages,parts,pads),let engine=Tide.engine {
            let bursts=novaBursts(t,ages,parts,pads,sky:true)
            guard let dst=layer.nextDrawable(),dst.texture.width==n else{return nil}
            return engine.draw(data,nil,false,bursts,output:dst.texture) ? dst:nil
        }
        let bursts=novaBursts(t,ages,parts,pads)
        guard !bursts.isEmpty,let engine=Nova.engine,let dst=layer.nextDrawable(),dst.texture.width==n else{return nil}
        let base=bitmap(n),styles=Array(repeating:Style(),count:3)
        rush(base.data!.assumingMemoryBound(to:UInt8.self),Int32(n),Int32(base.bytesPerRow),nil,0,Float(t),styles,false)
        return engine.draw(bursts,base,output:dst.texture) ? dst:nil
    }
}


// Avoid re-converting a large CGImage to the display profile on every
// scroll. The render server retains its own reference to the surface.
// Never write to the layer's current surface or a surface still in use.
final class PaneSurfaces {
    private var pool=[IOSurface]()
    private var current:IOSurface?
    func acquire(_ w:Int,_ h:Int)->IOSurface? {
        if let s=pool.first,IOSurfaceGetWidth(s) != w || IOSurfaceGetHeight(s) != h {pool.removeAll()}
        if let ready=pool.first(where:{$0 !== current && !IOSurfaceIsInUse($0)}) {
            current=ready;return ready
        }
        let options:[CFString:Any]=[kIOSurfaceWidth:w,kIOSurfaceHeight:h,kIOSurfaceBytesPerElement:4,kIOSurfacePixelFormat:kCVPixelFormatType_32BGRA]
        guard let s=IOSurfaceCreate(options as CFDictionary) else{return nil}
        if let profile=rgbSpace.copyPropertyList() {IOSurfaceSetValue(s,kIOSurfaceColorSpace,profile)}
        if pool.count<3 {pool.append(s)}
        current=s;return s
    }
}

// macOS can replay an AppKit display list into a full-window, floating-point
// backing store after draw returns. Explicit opaque BGRA pane surfaces keep
// that deferred cost out of the input loop, even on wide-gamut Retina screens.
extension Editor {
    func redraw() {
        display.panels=4
        needsDisplay=true
    }
    func updateBacking(){
        guard let parent=layer,!bounds.isEmpty else{return}
        let d=display,scale=window?.backingScaleFactor ?? 2
        let panels=d.panels
        if panels==0 && d.lastBounds==bounds && d.backing==scale {return}
        d.panels=0
        CATransaction.begin();CATransaction.setDisableActions(true)
        defer{CATransaction.commit()}
        let fast=now<navigationUntil && now<d.fastMotionUntil && scale>1
        func render(_ rect:R,_ target:CALayer,_ pane:Pane?=nil){
            paintPane=pane;defer{paintPane=nil}
            let moving=fast && (target===d.upperGrid || target===d.lowerGrid)
            let scale=moving ? 1.0:d.backing
            if moving {d.refine |= target===d.lowerGrid ? 2:1}
            let w=Int(ceil(rect.width*scale)),h=Int(ceil(rect.height*scale))
            guard w>0,h>0 else{return}
            let pool=target===parent ? d.wholePool:target===d.lowerGrid ? d.pianoPool:target===d.topGrid ? d.topPool:target===d.footGrid ? d.footPool:d.tracksPool
            var surface=pool.acquire(w,h)
            if let s=surface,IOSurfaceLock(s,[],nil) != 0 {surface=nil}
            let bytes=surface.map(IOSurfaceGetBytesPerRow) ?? ((w*4+63) & ~63)
            guard let ctx=CGContext(data:surface.map(IOSurfaceGetBaseAddress),width:w,height:h,bitsPerComponent:8,bytesPerRow:bytes,space:rgbSpace,bitmapInfo:flags) else{
                if let s=surface {IOSurfaceUnlock(s,[],nil)}
                return
            }
            ctx.translateBy(x:0,y:CGFloat(h))
            ctx.scaleBy(x:scale,y:-scale)
            ctx.translateBy(x:-rect.minX,y:-rect.minY)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx,flipped:true)
            drawEditor(rect)
            NSGraphicsContext.restoreGraphicsState()
            if target !== parent {target.frame=convertToLayer(rect);target.isHidden=false}
            target.contentsScale=scale
            if let s=surface {
                ctx.flush();IOSurfaceUnlock(s,[],nil)
                target.contents=s
            }else{target.contents=ctx.makeImage()}
        }
        if panels==0 || panels&4 != 0 || d.lastBounds != bounds || d.backing != scale || !arranging || perform || upperZones==0 {
            d.lastBounds=bounds;d.backing=scale;d.refine=0
            for pane in [d.topGrid,d.upperGrid,d.lowerGrid,d.footGrid] {pane.isHidden=true;pane.contents=nil}
            render(bounds,parent)
        }else{
            let begin=now
            let top=floor(bottom*scale)/scale
            let split=round(dockY*scale)/scale
            if panels&8 != 0 && top>0 {render(R(x:0,y:0,width:width,height:top),d.topGrid,.top)}
            if panels&1 != 0 {
                render(R(x:0,y:top,width:width,height:split-top),d.upperGrid)
            }
            if panels&2 != 0 && docked {
                render(R(x:0,y:split,width:width,height:height-26-split),d.lowerGrid)
            }
            if panels&16 != 0 {render(R(x:0,y:height-26,width:width,height:26),d.footGrid,.footer)}
            if panels&3 != 0 && begin<navigationUntil {
                let elapsed=now-begin
                d.motionCost=d.motionCost==0 ? elapsed:0.7*d.motionCost+0.3*elapsed
                if elapsed>0.009 || d.motionCost>0.006 {
                    d.fastMotionUntil=begin+0.5
                }else if fast {d.fastMotionUntil=begin+0.16}
                if elapsed>0.014 || d.motionCost>0.010 {d.pressureUntil=begin+0.4}
            }
        }
    }
}

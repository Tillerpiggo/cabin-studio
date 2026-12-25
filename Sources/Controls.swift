import AppKit

let panelFill=0x17191f, ground=0x101116, border=0x2c2e37, button=0x252831, stackFill=0x353845
let white=0xf0f2f8, soft=0xb9bfce, dim=0x8c93a6, violet=0xb6abff, red=0xff657d
func ink(_ c:Int,_ a:Double=1)->NSColor {NSColor(cgColor:rgb(c,a))!}
private struct Paint:Hashable {let color:Int,opacity:Double}
private var paints=[Paint:CGColor]()
func box(_ r:R,_ color:Int,_ radius:Double=0,_ alpha:Double=1){
    guard r.width>0 && r.height>0 else{return}
    let context=NSGraphicsContext.current!.cgContext
    let key=Paint(color:color,opacity:alpha)
    if let cached=paints[key] {context.setFillColor(cached)}
    else {
        let fill=rgb(color,alpha)
        if paints.count<1024 {paints[key]=fill}
        context.setFillColor(fill)
    }
    if radius==0 || min(r.height,r.width)<2.2 {context.fill(r)}
    else {
        let corner=min(radius,r.width*0.5,r.height*0.5)
        context.addPath(CGPath(roundedRect:r,cornerWidth:corner,cornerHeight:corner,transform:nil))
        context.fillPath()
    }
}
func outline(_ r:R,_ color:Int,_ radius:Double=0,_ alpha:Double=1,_ line:Double=1){
    let path=NSBezierPath(roundedRect:r.insetBy(dx:line/2,dy:line/2),xRadius:radius,yRadius:radius)
    path.lineWidth=line;ink(color,alpha).setStroke();path.stroke()
}
private struct Label:Hashable {
    let value:String,size:Double,color:Int,weight:CGFloat,mono:Bool
}
private struct Typeset {
    let line:CTLine,width:Double,baseline:Double
    let attributes:[NSAttributedString.Key:Any]
}
private var labels=[Label:Typeset]()
func text(_ value:String,_ x:Double,_ y:Double,_ size:Double=12,_ color:Int=white,_ weight:NSFont.Weight = .medium,_ align:Double=0,_ mono:Bool=false,_ limit:Double=1000) {
    if value.isEmpty || limit<=0 {return}
    let key=Label(value:value,size:size,color:color,weight:weight.rawValue,mono:mono)
    let run:Typeset
    if let cached=labels[key]{run=cached}
    else{
        let font=mono ? NSFont.monospacedSystemFont(ofSize:size,weight:weight):NSFont.systemFont(ofSize:size,weight:weight)
        let attr:[NSAttributedString.Key:Any]=[.font:font,.foregroundColor:ink(color)]
        let line=CTLineCreateWithAttributedString(NSAttributedString(string:value,attributes:attr))
        run=Typeset(line:line,width:CTLineGetTypographicBounds(line,nil,nil,nil),baseline:(font.ascender+font.descender)/2,attributes:attr)
        if labels.count>=2048 {labels.removeAll(keepingCapacity:true)}
        labels[key]=run
    }
    let context=NSGraphicsContext.current!.cgContext
    var line=run.line
    if run.width>limit {
        let dots=CTLineCreateWithAttributedString(NSAttributedString(string:"…",attributes:run.attributes))
        guard let short=CTLineCreateTruncatedLine(line,limit,.end,dots) else{return}
        line=short
    }
    context.saveGState()
    context.textMatrix = .identity
    context.translateBy(x:round(x-min(run.width,limit)*align),y:round(y+run.baseline))
    context.scaleBy(x:1,y:-1)
    context.textPosition = .zero
    CTLineDraw(line,context)
    context.restoreGState()
}
func title(_ value:String,_ x:Double,_ y:Double){
    text(value.uppercased(),x,y,10.5,dim,.bold,0,true)
}
// AppKit symbol configuration and vector rasterization are expensive at
// trackpad rates. Cache the small set of colored glyphs at Retina scale.
private struct Glyph:Hashable {let name:String,size:Double,color:Int}
private var glyphs=[Glyph:CGImage]()
func symbol(_ name:String,_ x:Double,_ y:Double,_ size:Double=14,_ color:Int=white){
    let key=Glyph(name:name,size:size,color:color)
    let result:CGImage
    if let image=glyphs[key] {result=image}
    else {
        guard let im=NSImage(systemSymbolName:name,accessibilityDescription:nil)?
            .withSymbolConfiguration(.init(pointSize:size,weight:.medium))?
            .withSymbolConfiguration(.init(paletteColors:[ink(color)])) else{return}
        let w=Int(ceil(im.size.width*2)),h=Int(ceil(im.size.height*2))
        guard w>0,h>0,let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:rgbSpace,bitmapInfo:flags) else{return}
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx,flipped:false)
        im.draw(in:R(x:0,y:0,width:w,height:h),from:.zero,operation:.copy,fraction:1)
        NSGraphicsContext.restoreGraphicsState()
        guard let image=ctx.makeImage() else{return}
        glyphs[key]=image;result=image
    }
    let w=Double(result.width)/2,h=Double(result.height)/2
    picture(result,R(x:x-w/2,y:y-h/2,width:w,height:h))
}
func picture(_ image:CGImage,_ r:R,_ radius:Double=0){
    let ctx=NSGraphicsContext.current!.cgContext
    ctx.saveGState()
    if radius>0 {NSBezierPath(roundedRect:r,xRadius:radius,yRadius:radius).addClip()}
    ctx.translateBy(x:r.minX,y:r.maxY);ctx.scaleBy(x:1,y:-1)
    ctx.interpolationQuality = r.width<96 ? .low:.high
    ctx.draw(image,in:R(origin:.zero,size:r.size));ctx.restoreGState()
}
func logo(_ x:Double,_ y:Double,_ n:Double){
    let g=NSGraphicsContext.current!.cgContext
    g.saveGState();g.translateBy(x:x,y:y);g.scaleBy(x:n/32,y:n/32)
    for j in 0..<4 {
        let a=CGMutablePath()
        a.move(to:P(x:0,y:1.4));a.addCurve(to:P(x:0,y:16),control1:P(x:0.6,y:6),control2:P(x:9,y:10))
        a.addCurve(to:P(x:0,y:1.4),control1:P(x:-9,y:10),control2:P(x:-0.6,y:6))
        g.addPath(a);g.setFillColor(rgb([0x88d9ff,0xcabaff,0x6bf3d3,0xffbb78][j]));g.fillPath()
        g.rotate(by:.pi/2)
    }
    g.restoreGState()
}
extension Editor {
    func zone(_ r:R,_ help:String,resizeAt:((P)->Bool)?=nil,_ action:@escaping(P,Bool)->Void){
        let target=zoneClip.map{r.intersection($0)} ?? r
        if !target.isEmpty {zones.append(Zone(rect:target,help:help,action:action,resizeAt:resizeAt))}
    }
    func tap(_ r:R,_ help:String,_ action:@escaping Action){
        zone(r,help){_,first in if first{self.drag=nil;action()}}
    }
    func icon(_ name:String,_ x:Double,_ y:Double,_ help:String,_ tint:Int=soft,_ bg:Int?=nil,_ n:Double=30,_ action:@escaping Action){
        let r=R(x:x-n/2,y:y-n/2,width:n,height:n)
        if bg==starlit {glow(r,n>32 ? 9:7,n>32 ? .lit:.on)}else{
            if let bg{box(r,bg,7)}
            sheen(r,7,0.09)
        }
        symbol(name,x,y,n>32 ? 16:13,tint)
        tap(r,help,action)
    }
    func pill(_ r:R,_ label:String,_ help:String,_ active:Bool=false,_ tint:Int=violet,_ action:@escaping Action){
        // A pill with a color of its own keeps it, sky and words.
        let own=tint==violet ? nil:tint
        if active {glow(r,6,.on,own)}else{box(r,button,6);sheen(r,6)}
        text(label,r.midX,r.midY,11.5,active ? own.map{mix($0,white,0.35)} ?? white:soft,.semibold,0.5)
        tap(r,help,action)
    }
    var cursorLayout:[Double] {
        perform ? []:[bottom,side,width-right,docked ? dockY:0,arranging && !p.score ? endX:0,docked && !p.score ? pianoEndX:0]
    }
    func drawEditor(_ dirty:R){
        let layout=cursorLayout
        if layout != previousLayout {previousLayout=layout;window?.invalidateCursorRects(for:self)}
        let partial=arranging && !perform && dirty.minY>=floor(bottom) && upperZones>0 && upperZones<=zones.count
        if !printingFrame {
            if partial {updateCursors()}else if paintPane != .footer {layoutDisplay()}
        }
        if paintPane == .footer {drawFooter();return}
        if paintPane == .top {
            // Replace only the hit targets that belong to the upper pane.
            let retained=Array(zones[upperZones..<dividerZones])
            let tracks=pianoZones-upperZones
            zones.removeAll(keepingCapacity:true)
            drawUpper()
            upperZones=zones.count;pianoZones=upperZones+tracks
            zones+=retained;dividerZones=zones.count;drawDividers()
            return
        }
        // The untouched pane keeps both its backing store and its hit targets.
        if partial && docked && pianoZones>=upperZones && dividerZones>=pianoZones && dividerZones<=zones.count {
            if dirty.minY>=floor(dockY) {
                zones.removeLast(zones.count-pianoZones)
                drawDock();dividerZones=zones.count;drawDividers()
                return
            }
            if dirty.maxY<=ceil(dockY) {
                let retained=Array(zones[pianoZones..<dividerZones])
                zones.removeLast(zones.count-upperZones)
                timeline()
                zones+=retained;dividerZones=zones.count;drawDividers()
                return
            }
        }
        if partial {
            zones.removeLast(zones.count-upperZones)
        }else{
            upperZones=0
            zones.removeAll(keepingCapacity:true)
            box(bounds,ground)
            if perform {
                box(bounds,0x000000)
                if printingFrame,let image=display.captureImage {picture(image,stageRect)}
                return
            }
            drawUpper()
            upperZones=zones.count
        }
        timeline();if docked {drawDock()};dividerZones=zones.count;drawDividers()
        drawFooter()
        if printingFrame {printOverlays()}
    }
    func drawUpper(){
        beginHover(.top)
        box(R(x:0,y:0,width:width,height:bottom),ground)
        toolbar()
        if !tracksOnly {drawStage();library();inspector()}
    }
    var hoverHint:String? {zones.last{$0.rect.contains(pointer)}?.help}
    func drawFooter(){
        let hint=hoverHint
        drawnHint=hint
        box(R(x:0,y:height-26,width:width,height:26),ground)
        let hintKeys=typing != nil ? "Musical Typing    ·    Z X   Octave    ·    C V   Velocity    ·    Tab   Sustain    ·    R   Record    ·    ⌘K   Close keyboard":"⌘K   Keyboard     /     " + (p.tracks[selected].visualFX ? p.tracks[selected].instrumentName+"  ·  Visual only     /     Z X C V B N M , . / Q W   Play     ·     R   Record     ·     Click a row name to assign an effect":docked ? "⌥ Scroll   ↔ Time  ↕ Height    ·    ⇧ Scroll   Pan    ·    Scroll down on Piano header to hide    ·    0   Fit MIDI":arranging ? "⌥ Scroll   ↔ Time  ↕ Height    ·    ⇧ Scroll   Pan    ·    Tab   Piano roll    ·    0   Fit song    ·    G   Expand":isPart ? "Z X C V B N M   Play MIDI      ·      R   Record      ·      Scroll   Pitches      ·      ⌥ Drag   Copy":"Space   Play / pause      ·      A  S  D   Strike pads      ·      R   Record      ·      F   Perform")
        let helper=until>now ? notice:hint ?? hintKeys
        text(helper,18,height-13,11,until>now ? violet:dim,.medium,0,false,width-230)
        box(R(x:width-147,y:height-16,width:6,height:6),midi.count>0 ? tones[2]:dim,3)
        text(midi.count>0 ? "MIDI · Connected":"MIDI · No input",width-134,height-13,11,dim)
    }
    func drawStage(){
        let a=stage
        box(a,0x0c0d11)
        let n=floor(min(a.width-32,a.height-36))
        let rect=R(x:floor(a.midX-n/2),y:floor(a.midY-n/2),width:n,height:n)
        if printingFrame,let image=display.captureImage {picture(image,rect)}
        outline(rect,white,0,0.09)
        for x in [rect.minX-4,rect.maxX+3] {for y in [rect.minY-4,rect.maxY+3] {
            box(R(x:x<rect.midX ? x:x-9,y:y,width:10,height:1),dim,0,0.55)
            box(R(x:x,y:y<rect.midY ? y:y-9,width:1,height:10),dim,0,0.55)
        }}
        if rect.minX-a.minX>56 {
            icon("arrow.up.left.and.arrow.down.right",a.maxX-26,a.minY+26,"Fullscreen performance  ·  ⌘F",soft,button){self.togglePerformance()}
            icon("macwindow.on.rectangle",a.maxX-26,a.minY+57,"Resizable stage window · ⇧⌘J",soft,button){self.togglePreview()}
            if !p.tracks[selected].visualFX {text("1:1",a.minX+23,a.maxY-21,10,dim,.medium,0.5,true)}
        }
        if p.tracks[selected].visualFX {helixPads(rect,a)}
        if p.tracks[selected].instrument==8 {
            drawSeismic(rect,a)
        }
        zone(rect,"Double-click the stage for fullscreen  ·  ⌘F or Esc to return"){_,first in
            if first {self.drag=nil;if self.clicks==2 {self.togglePerformance()}}
        }
    }
    func toolbar(){
        box(R(x:0,y:0,width:width,height:top),panelFill)
        box(R(x:0,y:top-1,width:width,height:1),border)
        if hot(Editor.logoArea) {box(Editor.logoArea,white,8,0.06)}
        drawLogo()
        tap(Editor.logoArea,"All projects"){self.toggleHome()}
        let x=round(width/2)-201.0
        icon("slider.vertical.3",x-62,31,"Mixer  ·  ⇧⌘X",mixerPanel==nil ? soft:white,mixerPanel==nil ? nil:starlit){self.toggleMixer()}
        icon("metronome",x-24,31,"Metronome  ·  K  ·  Recording countdown is in the tempo menu",clickOn ? white:soft,clickOn ? starlit:nil){self.toggleClick()}
        icon("backward.end.fill",x+15,31,"Return to the first beat  ·  Enter"){self.seek(0)}
        icon(playing ? "pause.fill":"play.fill",x+57,31,"Play / pause  ·  Space",white,starlit,38){self.play()}
        icon("stop.fill",x+98,31,"Stop and rewind  ·  Esc"){self.stop()}
        icon(record ? "record.circle.fill":"circle.fill",x+133,31,"Record on the selected track  ·  R",red,record ? 0x492832:nil){self.arm()}
        icon("repeat",x+170,31,(p.loopArea==nil ? "Loop arrangement":"Loop the highlighted area")+"  ·  L  ·  Drag along the top of the ruler to choose an area",p.loops ? white:dim,p.loops ? starlit:nil){self.toggleLoop()}
        let time=R(x:x+201,y:12,width:212,height:38)
        box(time,ground,7);outline(time,border,7)
        let step=Int(pos*4+0.0001)
        if printingFrame {text(String(format:"%03d.%d.%02d",step/16+1,step%16/4+1,step%4+1),x+260,31,15,white,.medium,0.5,true)}
        box(R(x:x+313,y:20,width:1,height:22),border)
        text(bpmText(p.tempo),x+349,31,p.tempo.rounded()==p.tempo ? 15:12,white,.medium,0.5,true)
        text("BPM",x+370,32,10,violet,.bold)
        symbol("chevron.down",x+401,31,8,violet)
        tap(R(x:x+314,y:12,width:99,height:38),"Set BPM, detect tempo, halve or double"){self.tempoMenu()}
        icon("arrow.uturn.backward",width-253,31,"Undo  ·  ⌘Z",history.isEmpty ? dim:soft){self.restore()}
        icon("arrow.uturn.forward",width-221,31,"Redo  ·  ⇧⌘Z",future.isEmpty ? dim:soft){self.restore(true)}
        icon("folder",width-180,31,"Open project  ·  ⌘O"){self.open()}
        icon("square.and.arrow.down",width-146,31,"Save project  ·  ⌘S"){self.save()}
        let r=R(x:width-119,y:14,width:101,height:34)
        glow(r,8,movie==nil ? .lit:.on)
        if movie==nil {
            symbol("square.and.arrow.up",r.minX+22,30,13,white)
            text("Export",r.minX+39,31,13,white,.semibold)
        }else{
            // The same sky lights up from the left as the movie is written.
            let ctx=NSGraphicsContext.current!.cgContext
            ctx.saveGState();ctx.clip(to:R(x:r.minX,y:r.minY,width:r.width*clamp(progress,0,1),height:r.height))
            Galaxy.draw(r,8,.lit,.hover);ctx.restoreGState()
            text("×  \(Int(progress*100))%",r.midX,31,13,white,.semibold,0.5)
        }
        tap(r,movie==nil ? (scene.visualOnly && audio.clip==nil ? "Export silent MP4":"Export MP4 with stereo audio")+"  ·  1080 × 1080 at 60 fps":"Click to cancel export"){self.export()}
    }
    func library(){
        let h=bottom-top
        box(R(x:0,y:top,width:side,height:h),panelFill)
        box(R(x:side-1,y:top,width:1,height:h),border)
        let wide=side-30,part=wide*0.41
        pill(R(x:15,y:top+10,width:part-3,height:25),"Instruments","Browse instruments",shelf==0){self.shelf=0;self.redraw()}
        pill(R(x:15+part,y:top+10,width:wide*0.32-3,height:25),"Effects","Browse effects you play with MIDI",shelf==1){self.shelf=1;self.redraw()}
        if shelf==0 {
            pill(R(x:15+part+wide*0.32,y:top+10,width:wide*0.27,height:25),all ? "All tracks":"1 track",all ? "Instruments load on every track · Click for the selected track only":"Instruments load on the selected track · Click to change every track",all,tones[1]){self.all.toggle();self.redraw()}
        }
        let count=shelf==0 ? instruments.count:fxKinds.count
        let row=min(shelf==0 ? 82:64,floor((h-54)/Double(count))),size=min(row<24 ? row-3:row-12,shelf==0 ? 60:44)
        let r0=stripTrack
        for i in 0..<count {
            let r=R(x:9,y:top+46+Double(i)*row,width:side-18,height:row-(row<20 ? 0:3))
            let on=shelf==0 && (all ? p.tracks.allSatisfy{$0.isFX || $0.instrument==i}:p.tracks[r0].instrument==i)
            if on {box(r,violet,8,0.115);outline(r,violet,8,0.42)}
            else if hot(r) {box(r,button,8)}
            let art=R(x:17,y:r.midY-size/2,width:size,height:size),x=28+size
            if shelf==0 {thumbnail(i,art,5)}else{
                let c=tones[fxKinds[i].color]
                box(art,c,7,0.18);outline(art,c,7,0.4);symbol(fxKinds[i].icon,art.midX,art.midY,max(11,size*0.42),c)
            }
            let name=shelf==0 ? instruments[i]:fxKinds[i].name,family=shelf==0 ? families[i]:fxKinds[i].family+" · "+fxKinds[i].actions.prefix(3).joined(separator:", ")
            text(name,x,r.midY-(row>=35 ? 8:0),min(12.5,row*0.86),on ? 0xd6ceff:white,.semibold)
            if row>=35 {text(family,x,r.midY+9,10.5,dim,.medium,0,false,r.maxX-x-30)}
            if shelf==1 {symbol("plus",r.maxX-15,r.midY,11,soft)}
            else if i>=helixID {text("Pads",r.maxX-13,r.midY,min(10,row*0.76),on ? violet:dim,.medium,1)}
            // A click loads. A drag carries the item to the tracks.
            if shelf==1 {source(r,"Insert \(name) on \(p.tracks[r0].name)  ·  Drag onto any track",Carry(kind:i,effect:true))}
            else {source(r,(i==riftID && all ? "Rift · Visual only · Adds a track that warps everything else on stage":i==masqueID && all ? "Masque · Visual only · Adds a track of dancing masks that restyle everything else on stage":(i>=helixID ? name+" · Visual only · Load on ":"Load \(name) on ")+(all ? "all tracks":p.tracks[r0].name))+"  ·  Drag to add a track",Carry(kind:i,effect:false))}
        }
        if shelf==1 {
            let y=top+46+Double(count)*row+10
            if y+34<bottom {
                text("Each effect gets its own MIDI lane",17,y+6,11,soft,.medium,0,false,side-30)
                text("under the instrument it changes.",17,y+21,11,soft,.medium,0,false,side-30)
            }
        }
    }
}

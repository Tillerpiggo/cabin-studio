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
        if let bg{box(r,bg,7)}
        if hot(r){box(r,white,7,0.09)}
        symbol(name,x,y,n>32 ? 16:13,tint)
        tap(r,help,action)
    }
    func pill(_ r:R,_ label:String,_ help:String,_ active:Bool=false,_ tint:Int=violet,_ action:@escaping Action){
        box(r,active ? tint:button,6,active ? 0.17:1)
        if hot(r){box(r,white,6,0.07)}
        text(label,r.midX,r.midY,11.5,active ? tint:soft,.semibold,0.5)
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
        let hintKeys=typing != nil ? "Musical Typing    ·    Z X   Octave    ·    C V   Velocity    ·    Tab   Sustain    ·    R   Record    ·    ⌘K   Close keyboard":"⌘K   Keyboard     /     " + (p.tracks[selected].visualFX ? instruments[p.tracks[selected].instrument]+"  ·  Visual only     /     Z X C V B N M , . / Q W   Play     ·     R   Record     ·     Click a row name to assign an effect":docked ? "⌥ Scroll   ↔ Time  ↕ Height    ·    ⇧ Scroll   Pan    ·    Scroll down on Piano header to hide    ·    0   Fit MIDI":arranging ? "⌥ Scroll   ↔ Time  ↕ Height    ·    ⇧ Scroll   Pan    ·    Tab   Piano roll    ·    0   Fit song    ·    G   Expand":isPart ? "Z X C V B N M   Play MIDI      ·      R   Record      ·      Scroll   Pitches      ·      ⌥ Drag   Copy":"Space   Play / pause      ·      A  S  D   Strike pads      ·      R   Record      ·      F   Perform")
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
        tap(rect,"Click the stage for fullscreen  ·  ⌘F or Esc to return"){self.togglePerformance()}
    }
    func toolbar(){
        box(R(x:0,y:0,width:width,height:top),panelFill)
        box(R(x:0,y:top-1,width:width,height:1),border)
        if hot(Editor.logoArea) {box(Editor.logoArea,white,8,0.06)}
        drawLogo()
        tap(Editor.logoArea,"All projects"){self.toggleHome()}
        let x=round(width/2)-201.0
        icon("backward.end.fill",x+15,31,"Return to the first beat  ·  Enter"){self.seek(0)}
        icon(playing ? "pause.fill":"play.fill",x+57,31,"Play / pause  ·  Space",ground,violet,38){self.play()}
        icon("stop.fill",x+98,31,"Stop and rewind  ·  Esc"){self.stop()}
        icon(record ? "record.circle.fill":"circle.fill",x+133,31,"Record quantized pad and MIDI hits  ·  R",red,record ? 0x492832:nil){self.arm()}
        icon("repeat",x+170,31,(p.loopArea==nil ? "Loop arrangement":"Loop the highlighted area")+"  ·  L  ·  ⌃ drag a ruler to choose an area",p.loops ? violet:dim,p.loops ? 0x302c46:nil){self.toggleLoop()}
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
        box(r,hot(r) ? 0xd0c9ff:violet,7)
        if movie==nil {
            symbol("square.and.arrow.up",r.minX+22,30,13,ground)
            text("Export",r.minX+39,31,13,ground,.semibold)
        }else{text("×  \(Int(progress*100))%",r.midX,31,13,ground,.semibold,0.5)}
        tap(r,movie==nil ? (scene.visualOnly && audio.clip==nil ? "Export silent MP4":"Export MP4 with stereo audio")+"  ·  1080 × 1080 at 60 fps":"Click to cancel export"){self.export()}
    }
    func library(){
        let h=bottom-top
        box(R(x:0,y:top,width:side,height:h),panelFill)
        box(R(x:side-1,y:top,width:1,height:h),border)
        let inset=h<321 ? 8.0:43.0
        if inset>10 {title("Instruments",17,top+23)}
        let w=(side-32)/2
        pill(R(x:15,y:top+inset,width:w-2,height:25),"All tracks","Change the instrument on every track",all){self.all=true}
        pill(R(x:17+w,y:top+inset,width:w-2,height:25),"Selected","Apply instruments only to the selected voice",!all){self.all=false}
        let row=min(82,floor((h-inset-44)/Double(instruments.count)))
        let size=min(row-12,60)
        for i in instruments.indices {
            let r=R(x:9,y:top+inset+36+Double(i)*row,width:side-18,height:row-3)
            let on=all ? p.tracks.allSatisfy{$0.instrument==i}:p.tracks[selected].instrument==i
            let hover=hot(r)
            if on {box(r,violet,8,0.115);outline(r,violet,8,0.42)}
            else if hover {box(r,button,8)}
            thumbnail(i,R(x:17,y:r.midY-size/2,width:size,height:size),5)
            let x=28+size
            text(instruments[i],x,r.midY-(row>=35 ? 8:0),12.5,on ? 0xd6ceff:white,.semibold)
            if row>=35 {text(families[i],x,r.midY+9,10.5,dim)}
            text(i>=helixID ? "FX":"\(i+1)",r.maxX-13,r.midY,10,on ? violet:dim,.medium,0.5,true)
            tap(r,i==riftID && all ? "Rift · Visual only · Adds a track that warps everything else on stage":i>=helixID ? instruments[i]+" · Visual only · Load on "+(all ? "all tracks":p.tracks[selected].name):"Load \(instruments[i]) on \(all ? "all voices":p.tracks[selected].name)  ·  \(i+1)"){self.choose(i)}
        }
    }
    func slider(_ y:Double,_ label:String,_ v:Double,_ maxV:Double,_ tint:Int,_ help:String,_ apply:@escaping(Double)->Void){
        let x=width-right+18, start=x+75, end=width-67
        text(label,x,y,12,soft)
        let a=clamp(v/maxV,0,1)
        box(R(x:start,y:y-2,width:end-start,height:4),0x393b45,2)
        box(R(x:start,y:y-2,width:(end-start)*a,height:4),tint,2)
        let r=R(x:start-7,y:y-9,width:end-start+14,height:18)
        let d=hot(r) ? 6.0:4.5
        box(R(x:start+(end-start)*a-d,y:y-d,width:2*d,height:2*d),white,d)
        text("\(Int((v*100).rounded()))%",width-16,y,11,soft,.medium,1,true)
        zone(r,help){pt,first in
            if first{self.checkpoint()}
            apply(round(100*maxV*clamp((pt.x-start)/(end-start),0,1))/100)
            self.syncKnob()
        }
    }
    func inspector(){
        let x=width-right,y=top,h=bottom-top, r=selected, tr=p.tracks[r], c=accentColor
        box(R(x:x,y:y,width:right,height:h),panelFill);box(R(x:x,y:y,width:1,height:h),border)
        if tr.midi != nil {
            let q=R(x:x+14,y:y+10,width:right-128,height:25)
            pill(q,tr.visualFX ? "Visual only  ·  Map ⌄":"♫  "+tr.soundTitle+" ⌄",tr.visualFX ? "Assign MIDI effects":"MIDI note sound",tr.visualFX || tr.sounding,c){
                self.soundMenu(P(x:q.minX,y:q.maxY))
            }
        }else{title("Inspector",x+18,y+23)}
        pill(R(x:width-73,y:y+10,width:56,height:25),"Reset","Reset this voice’s controls"){self.edit{q in
            var blank=Track(name:tr.name,color:r%tones.count,instrument:tr.instrument,mute:tr.mute,solo:tr.solo,hits:tr.hits,envelope:tr.envelope,midi:tr.midi,parent:tr.parent,laneOrder:tr.laneOrder,curves:tr.curves)
            blank.bassMode=tr.bassMode;blank.loomPlay=tr.loomPlay;blank.riftBuild=tr.riftBuild;blank.shapeMap=tr.shapeMap
            q.tracks[r]=blank
        }}
        box(R(x:x+18,y:y+46,width:9,height:9),c,5)
        text(tr.name,x+36,y+50,14,white,.semibold,0,false,right-165)
        if isPart {
            icon("trash",width-95,y+22,"Delete selected MIDI track · Undo available",red,nil,24){self.removePart()}
        }
        tap(R(x:x+12,y:y+38,width:right-24,height:25),"Rename MIDI track and set input"){self.settings()}
        text(instruments[tr.instrument],width-17,y+51,11,dim,.medium,1)
        let compact=h<330
        if compact {
            pill(R(x:width-78,y:y+66,width:62,height:23),compactMixer ? "Track":"Master","Switch between track and master controls",compactMixer){
                self.compactMixer.toggle()
            }
        }
        for j in tones.indices {
            let q=R(x:x+16+floor((right-(compact ? 117:50))/6)*Double(j),y:y+68,width:20,height:20)
            box(q.insetBy(dx:3,dy:3),tones[j],8)
            let hover=hot(q)
            if j==tr.color || hover {outline(q,tones[j],10)}
            tap(q,"Voice color"){self.edit{$0.tracks[r].color=j}}
        }
        let nova=tr.instrument==6,tide=tr.instrument==7,bass=tr.instrument==8
        let offset=nova || tide || bass || tr.visualFX ? (tr.instrument==loomID || tr.instrument==riftID ? 56.0:28.0):0
        let gap=compact ? min(31,floor((h-119-offset)/4)):min(40,floor((h-133-offset)/9.3))
        if !compact || !compactMixer {
            if tr.visualFX {
                let w=(right-30)/3
                for i in 0..<3 {
                    pill(R(x:x+16+w*Double(i),y:y+93,width:w-4,height:22),(tr.instrument==riftID ? riftLooks:tr.instrument==loomID ? loomPapers:tr.instrument==rosetteID ? ["Cream","Indigo","Onyx"]:tr.instrument==latticeID ? ["Vault","Globes","Portal"]:["Silk","Petals","Facets"])[i],tr.instrument==riftID ? ["Bend the picture and leave its colors alone","Outlines light up in the voice color while a hit rings","Scan lines and noise while a hit rings"][i]:tr.drumPads ? "Paper stock":"Base geometry · Combine with notes",(tr.helixMode ?? 0)==i,c){self.edit{$0.tracks[r].helixMode=i}}
                }
                if tr.instrument==riftID {
                    let half=(right-30)/2
                    for i in 0..<2 {
                        pill(R(x:x+16+half*Double(i),y:y+121,width:half-4,height:22),riftModes[i],["Each hit springs back to the clean picture","Hits leave damage behind until a crash clears it"][i],tr.riftBuilds==(i==1),c){
                            self.edit{$0.tracks[r].riftBuild=i==1 ? true:nil}
                        }
                    }
                }
                if tr.instrument==loomID {
                    // The menus spell these out. The pills have room for a word.
                    let labels=[["Full kit","K + S","Poses"][tr.loomPlayMode],["Inner","Eyes","Both"][tr.loomInnerMode],loomTurns[tr.loomTurnSteps]]
                    let hints=["How the drums play the threads","Where every second kick draws the threads","How far the two layers turn against each other on each hit"]
                    for i in 0..<3 {
                        let q=R(x:x+16+w*Double(i),y:y+121,width:w-4,height:22)
                        pill(q,labels[i]+" ⌄",hints[i]){self.loomMenu(i,P(x:q.minX,y:q.maxY))}
                    }
                }
            }else if bass {
                let w=(right-38)/3
                for i in 0..<3 {
                    let hint=["Play audible bass and drive the lake","Follow notes silently","Follow low frequencies in the backing audio"][i]
                    pill(R(x:x+16+w*Double(i),y:y+93,width:w-3,height:22),bassNames[i],hint,tr.bassSource==i,c){
                        self.edit{$0.tracks[r].bassMode=i}
                        if i==2 && self.audio.clip==nil {self.message("Drop a song or press ⌘I to drive the lake with audio")}
                    }
                }
            }else if nova || tide {
                let w=(right-38)/3
                for i in 0..<3 {
                    pill(R(x:x+16+w*Double(i),y:y+93,width:w-3,height:22),tide ? ["Swell","Flare","Drops"][i]:["Blast","Vortex","Crown"][i],tide ? "Water shockwave, eclipse pulse or rain impact":"Particle motion · Metal GPU",(tr.burstMode ?? (tide ? min(2,r):0))==i,c){self.edit{$0.tracks[r].burstMode=i}}
                }
            }
            let rows:[(String,WritableKeyPath<Track,Double>,Double,String)]=[
                ("Height",\.height,2,"Scale each arc’s height and the depth of the other shapes"),
                ("Weight",\.width,2,"Adjust tube thickness or stroke weight"),
                ("Bounce",\.drive,1.5,"Change the acceleration into each hit"),
                ("Travel",\.gap,1.5,"Set the opening around the vanishing point"),
                (isPart ? "Intensity":"Level",\.volume,1,isPart ? "Track level for MIDI sound and visuals":"Set this pad’s drum volume")]
            for (j,row) in rows.enumerated(){
                let label = !bass && isPart && j==4 && tr.patch>=0 ? "Level":bass && j==4 ? ["Volume","Intensity","Input"][tr.bassSource]:tr.parameterTitle(row.0)
                let hint=tr.instrument==riftID ? ["How hard every hit bends the picture","How far colors come apart along a bend","How fast the picture springs back","How much of the stage a hit reaches","Blend with the untouched picture"][j]:tr.instrument==loomID ? ["Size of the figure","Thread thickness","Number of threads in each corner","How far the edges swing in and out","Thread opacity"][j]:tr.instrument==rosetteID ? ["Size of every figure","Pen width","How fast finished figures turn","How far the pens fan apart","Ink density"][j]:tr.instrument==latticeID ? ["Effect sensitivity","Line weight","Motion speed","Spacing of mirrored centers","Visual brightness"][j]:tr.visualFX ? ["Effect sensitivity","Stack thickness","Spiral speed","Space between arms","Visual brightness"][j]:tide && j<4 ? ["Impact strength","Light emitted on impact","Surface chop","Impact decay"][j]:row.3
                slider(y+104+offset+gap*Double(j),label,tr[keyPath:row.1],row.2,c,bass ? (j<4 ? bassHints[j]:["Bass synth volume","MIDI sensitivity","Audio analysis sensitivity"][tr.bassSource]):nova && j<4 ? ["Explosion size","Particle size and brightness","Turbulence","Ember lifetime"][j]:hint){self.p.tracks[r][keyPath:row.1]=$0}
            }
        }
        if compact && !compactMixer {return}
        let z=compact ? y+106:y+114+offset+gap*5
        box(R(x:x+17,y:z-14,width:right-34,height:1),border)
        title("Master",x+18,z+2)
        let fx:[(String,WritableKeyPath<Project,Double>,String)]=[
            ("Glow",\.glow,"Add soft light around bright shapes"),("Spin",\.spin,"Rotate and crop the whole stage in time"),
            ("Kit",\.kit,"Mix the sequenced drums"),("Audio",\.backing,"Mix the backing audio")]
        for (j,row) in fx.enumerated(){
            slider(z+gap*Double(j+1),row.0,p[keyPath:row.1],1,violet,row.2){self.p[keyPath:row.1]=$0}
        }
    }
}

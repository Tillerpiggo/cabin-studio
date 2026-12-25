import AppKit
import Metal
import QuartzCore

// Two pictures share the stage. On the right is the finished one. On the left is
// what the selected track, effect or stack brings to it, alone.
//
// The finished picture always goes first. The left one starts when it is done,
// on a queue of its own, and gives up size and then rate when frames run late.
struct Subject:Equatable {
    var keep=Set<Int>()             // the lanes that draw
    var name="",note="",color=violet
    var card=false                  // nothing to restyle: Rift and Masque show their test card
    var star:Int?                   // the lane of the instrument, when it is about a single one
    var same=false                  // the finished picture is already this one
}
struct SoloKey:Equatable {var serial=0,lane:UUID?,stack:UUID?}

// The scene behind the left picture. The drawing queue builds it, once for each
// change of the project or the selection.
final class SoloSource {
    let subject:Subject
    private let project:Project,clip:Clip?
    private var built:Scene?
    // The first picture also builds the scene. Its time says nothing about the next.
    var warm=false
    init(_ p:Project,_ s:Subject,_ c:Clip?) {project=p;subject=s;clip=c}
    // The only place that turns a project into the left picture, straight into
    // `plane` or as an image. `state` is the finished picture's scene, for the
    // hands on the keys and the paused clock.
    func picture(_ t:Double,_ n:Int,_ state:Scene,_ ages:[Double],_ parts:[UUID:[Pitch]],_ pads:[Int:[Pitch]],into plane:CAMetalLayer?=nil)->(direct:CAMetalDrawable?,image:CGImage?) {
        if built==nil {built=Scene(project.featuring(subject),clip)}
        var s=built!
        s.helixClock=state.helixClock;s.audition=state.audition;s.placed=state.placed;s.touches=state.touches;s.coast=state.coast
        if let plane {return (s.renderDirect(plane,t,n,ages,parts,pads),nil)}
        return (nil,s.render(t,size:n,live:ages,midi:parts,pads:pads))
    }
}
extension Project {
    // Only what the subject needs. Everything else is emptied first, so a large
    // project costs no more than its selected track.
    func featuring(_ s:Subject)->Project {
        var q=self
        if let r=s.star {q.tracks[r]=q.tracks[r].inSight}
        for r in q.tracks.indices where s.card || !s.keep.contains(r) {
            q.tracks[r].midi?.notes=[];q.tracks[r].midi?.regions=nil;q.tracks[r].hits=[:]
        }
        return q.alone(s.keep)
    }
}

extension Track {
    // The instrument stays in its own picture where the song turns it down to
    // nothing. On the Exhibit it would even wait under the floor.
    var inSight:Track {
        let least=0.5,points=curves?["Level"]
        guard volume*min(1,points?.values.min() ?? 1)<least else{return self}
        var t=self;t.volume=max(least,volume)
        if let points {t.curves!["Level"]=points.mapValues{max(least,$0*volume)/t.volume}}
        return t
    }
}

final class Duo {
    let screen=CALayer(),metal=CAMetalLayer()
    // Key clips are drawn here too, so at most one picture that can wait is on
    // its way when the finished one wants the graphics processor.
    static let queue=DispatchQueue(label:"studio.cabin.solo",qos:.utility,autoreleaseFrequency:.workItem)
    static var store=UserDefaults.standard
    // Tests keep their window behind the others, where nobody can see it.
    static let testing=CommandLine.arguments.contains("--screens") || CommandLine.arguments.contains("--latency")
    var on=Duo.testing || (Duo.store.object(forKey:"InstrumentView") as? Bool ?? true) {didSet{Duo.store.set(on,forKey:"InstrumentView")}}
    var serial=0,key=SoloKey(serial:-1),source:SoloSource?
    var busy=false,pending=false,showMetal=false
    var shown:MTLTexture?           // on the Metal layer
    var frames=0,size=0,last=0.0
    private var costs=[Int:Double]()
    func attach(_ parent:CALayer,_ like:CAMetalLayer) {
        metal.device=like.device;metal.pixelFormat=like.pixelFormat;metal.colorspace=like.colorspace
        metal.framebufferOnly=false;metal.maximumDrawableCount=3;metal.allowsNextDrawableTimeout=true
        screen.minificationFilter = .trilinear;screen.backgroundColor=rgb(0x090c13)
        for plane:CALayer in [screen,metal] {plane.isHidden=true;parent.addSublayer(plane)}
    }
    // The layer for frames that never leave the graphics processor.
    func plane(_ n:Int)->CAMetalLayer {
        if size != n {metal.drawableSize=CGSize(width:n,height:n);size=n}
        return metal
    }
    // The largest size that is done before the next finished frame is due, or nil
    // when it is too soon for another one.
    func fit(_ full:Int,_ spare:Double,_ clock:Double)->Int? {
        let sizes=[full]+[480,360,240].filter{$0<full}
        if let n=sizes.first(where:{costs[$0,default:0]<=spare}) {return n}
        // Nothing fits. Take so little of the time that nobody can tell.
        let n=sizes.last!
        return clock-last>=costs[n,default:0]*14 ? n:nil
    }
    func learn(_ n:Int,_ cost:Double) {
        costs[n]=costs[n].map{$0*0.8+cost*0.2} ?? cost
        // Larger sizes get another chance after a while.
        for k in costs.keys where k>n {costs[k]!*=0.996}
    }
    func forget() {costs=[:]}
    var cost:Double {costs[size,default:0]}
    // What the layer shows right now, for the tests.
    var photo:CGImage? {showMetal ? shown?.photo:screen.contents.map{$0 as! CGImage}}
}
extension MTLTexture {
    var photo:CGImage? {Take.still(width){$0.copy(self,$1)}?.makeImage()}
}
extension CAMetalLayer {
    // The same finished picture for a second layer, without drawing it again.
    func twin(of picture:MTLTexture,_ take:Take)->CAMetalDrawable? {
        guard let dst=nextDrawable(),dst.texture.width==picture.width,dst.texture.height==picture.height else{return nil}
        take.copy(picture,dst.texture)
        return dst
    }
}

extension Editor {
    var soloVisible:Bool {
        duo.on && !perform && !tracksOnly && !printingFrame && home==nil && (Duo.testing || window?.occlusionState.contains(.visible)==true)
    }
    // A stack that was clicked in the track list stands in for the selected track.
    var soloStack:UUID? {
        guard case .rows(let ids)=picked,ids.count==1,let id=ids.first,p.group(id) != nil else{return nil}
        return id
    }
    var soloKey:SoloKey {SoloKey(serial:duo.serial,lane:p.tracks[selected].midi?.id,stack:soloStack)}
    var solo:SoloSource {
        let key=soloKey
        if let s=duo.source,duo.key==key {return s}
        if key.lane != duo.key.lane || key.stack != duo.key.stack {duo.forget()}
        // Whoever asks first, the caption or the clock, the picture is out of date.
        let s=SoloSource(p,subject,audio.clip)
        duo.source=s;duo.key=key;duo.pending=true
        return s
    }
    private var subject:Subject {
        let heard=p.heard(),on=p.tracks.indices.filter{heard[$0]}
        func chain(_ host:Int,_ last:Int?=nil)->[Int] {
            var out=[host]
            for i in p.rack(host) {
                if !p.tracks[i].mute {out.append(i)}
                if i==last {break}
            }
            return out
        }
        var s=Subject()
        if let id=soloStack,let g=p.group(id) {
            let all=p.members(id).filter{!p.tracks[$0].isFX},heard=all.filter(on.contains)
            s.keep=Set((heard.isEmpty ? all.filter{!p.tracks[$0].mute}:heard).flatMap{chain($0)})
            s.name=g.name;s.note=heard.isEmpty ? "muted":"\(all.count) track\(all.count==1 ? "":"s")"
        }else{
            let host=p.hostIndex(selected) ?? selected,tr=p.tracks[host]
            s.color=tones[tr.color];s.name=tr.name
            if tr.instrument==riftID || tr.instrument==masqueID {
                // Alone they have nothing to restyle, so show the stage they are
                // given. Rift comes last and also bends what Masque did.
                func before(_ i:Int)->Bool {
                    let k=p.tracks[p.hostIndex(i) ?? i].instrument
                    return k != riftID && (k != masqueID || tr.instrument==riftID)
                }
                s.keep=Set(on.filter(before));s.name="Before "+instruments[tr.instrument]
                if !s.keep.contains(where:{!p.tracks[$0].isFX && p.tracks[$0].volume>0}) {s.keep=[host];s.card=true}
                return s
            }
            s.keep=Set(chain(host,host==selected ? nil:selected))
            s.star=host
            if host != selected {s.name+="  ›  "+p.tracks[selected].instrumentName}
            if !on.contains(selected) {s.note=host != selected && p.tracks[selected].mute ? "off":"muted"}
            else if tr.instrument==8 && tr.bassSource==2 {s.note=audio.clip==nil ? "drop audio":"audio in"}
        }
        s.same=p.glow==0 && p.spin==0 && s.keep==Set(on) && s.star.map{p.tracks[$0].inSight==p.tracks[$0]} != false
        return s
    }

    // MARK: Layout
    // Both squares are the same size, as large as the captions allow.
    var stagePair:(solo:R?,final:R) {
        let a=stage,head=24.0,foot=10.0,gap=16.0
        let one=min(a.width-24,a.height-head-foot),n=floor(duo.on ? min(one,(a.width-24-gap)/2):one)
        let y=floor(a.midY-(n+head+foot)/2+head)
        guard duo.on else{return (nil,R(x:floor(a.midX-n/2),y:y,width:n,height:n))}
        let x=floor(a.midX-n-gap/2)
        return (R(x:x,y:y,width:n,height:n),R(x:x+n+gap,y:y,width:n,height:n))
    }
    // Called inside the transaction that places the finished picture.
    func layoutSolo() {
        let u=duo,show=soloVisible
        if let r=stagePair.solo {
            let frame=convertToLayer(r)
            if u.screen.frame != frame {u.screen.frame=frame;u.metal.frame=frame;u.pending=true}
        }
        u.screen.isHidden = !show || u.showMetal
        u.metal.isHidden = !show || !u.showMetal
    }
    func drawStage() {
        let a=stage,pair=stagePair,rect=pair.final
        box(a,0x0c0d11)
        if let left=pair.solo {
            let s=solo.subject,y=left.minY-13
            // One instrument is drawn once and shown twice, in a screenshot too.
            if printingFrame {picture(s.same ? display.captureImage ?? soloPicture(720):soloPicture(720),left)}
            outline(left,white,0,0.09)
            box(R(x:left.minX+1,y:y-3,width:6,height:6),s.color,3)
            let meter=p.tracks[selected].instrument==8 && meterBand.compact ? 74.0:0
            let note=s.note.isEmpty ? 0:min(80,Double(s.note.count)*6+8)
            text(s.name,left.minX+13,y,11,soft,.semibold,0,false,left.width-13-note-meter)
            if note>0 {text(s.note,left.maxX-meter,y,10.5,dim,.medium,1)}
            let device=soloStack==nil && p.tracks.indices.contains(selected)
            zone(left,s.card ? "What "+p.tracks[selected].instrumentName+" does to a test card, because nothing else is on stage":s.name+" on its own"+(device ? "  ·  Double-click for its device window":"")){_,first in
                if first {self.drag=nil;if device && self.clicks==2 {self.openPlugin(self.selected)}}
            }
        }
        if printingFrame,let image=display.captureImage {picture(image,rect)}
        outline(rect,white,0,0.09)
        let y=rect.minY-13
        text("Final",rect.minX+1,y,11,soft,.semibold)
        icon("arrow.up.left.and.arrow.down.right",rect.maxX-9,y,"Fullscreen performance  ·  ⌘F",dim,nil,20){self.togglePerformance()}
        icon("macwindow.on.rectangle",rect.maxX-32,y,"Resizable stage window  ·  ⇧⌘J",previewWindow?.isVisible==true ? white:dim,nil,20){self.togglePreview()}
        icon(duo.on ? "rectangle.split.2x1.fill":"rectangle.split.2x1",rect.maxX-56,y,duo.on ? "Hide the picture of the selected track":"Show the selected track beside the final picture",duo.on ? soft:dim,nil,20){self.toggleSolo()}
        if p.tracks[selected].instrument==8 {drawSeismic()}
        zone(rect,"Double-click the stage for fullscreen  ·  ⌘F or Esc to return"){_,first in
            if first {self.drag=nil;if self.clicks==2 {self.togglePerformance()}}
        }
    }
    func toggleSolo() {
        duo.on.toggle();duo.pending=true
        // The finished picture changes size, so it needs a frame of its own.
        invalidate()
    }

    // MARK: Frames
    func soloPicture(_ n:Int)->CGImage {
        let s=solo,card=s.subject.card
        let state=liveScene(scene),ages=live.map{(now-$0)*beatRate},parts=card ? [:]:liveParts(),pads=card ? [:]:flashes()
        return Duo.queue.sync{s.picture(pos,n,state,ages,parts,pads).image!}
    }
    // The second Metal layer, when the next finished frame is also the left one.
    func twinLayer(_ n:Int)->CAMetalLayer? {
        soloVisible && solo.subject.same ? duo.plane(n):nil
    }
    // Every finished frame ends here, inside its transaction.
    func followFinal(_ copy:CAMetalDrawable?,_ image:CGImage?) {
        defer{paintKeys(true)}
        guard soloVisible,solo.subject.same else{duo.pending=true;requestSolo();return}
        duo.pending=false
        if copy != nil || image != nil {showSolo(copy,image)}
    }
    private func showSolo(_ direct:CAMetalDrawable?,_ image:CGImage?) {
        duo.frames+=1
        if let direct {direct.present();duo.shown=direct.texture}else{duo.screen.contents=image}
        let metal=direct != nil
        if duo.showMetal != metal {duo.showMetal=metal;layoutSolo()}
    }
    // A new selection changes the left picture while the finished one stays.
    func tickSolo() {
        guard soloVisible else{return}
        let same=solo.subject.same
        guard duo.pending else{return}
        if !same {requestSolo()}else if !display.busy {display.pending=true}
    }
    func requestSolo() {
        let u=duo,clock=now
        guard u.pending,!u.busy,soloVisible else{return}
        let source=solo,key=u.key,card=source.subject.card
        if source.subject.same {return}
        let navigating=clock<navigationUntil || drag != nil
        if navigating && clock<display.pressureUntil {return}
        let moving=playing || coastSpeed>0 || navigating || !held.isEmpty || !tails.isEmpty || !padFlashes.isEmpty
        let pixels=stageRect.width*(window?.backingScaleFactor ?? 2)
        var size=pixels>720 ? 960:720
        if moving {
            guard let n=u.fit(pixels<=480 ? 480:pixels<=600 ? 600:720,0.0145-display.average,clock) else{return}
            size=n
        }
        u.pending=false;u.busy=true;u.last=clock
        let state=liveScene(scene),time=pos,ages=live.map{(clock-$0)*beatRate},parts=card ? [:]:liveParts(),pads=card ? [:]:flashes()
        let plane=display.metalAvailable && window?.isVisible==true ? u.plane(size):nil
        Duo.queue.async { [weak self] in
            let begin=CACurrentMediaTime()
            let (direct,image)=source.picture(time,size,state,ages,parts,pads,into:plane)
            let cost=CACurrentMediaTime()-begin
            DispatchQueue.main.async {
                guard let self else{return}
                u.busy=false
                // A picture of another track is worse than an old one.
                guard u.key.lane==key.lane,u.key.stack==key.stack,direct != nil || image != nil else{u.pending=true;return}
                if source.warm {u.learn(size,cost)}
                source.warm=true
                CATransaction.begin();CATransaction.setDisableActions(true)
                self.showSolo(direct,image)
                CATransaction.commit()
                self.paintKeys(true)
            }
        }
    }
}

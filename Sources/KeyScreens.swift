import AppKit
import QuartzCore

// The small screens on the keys of the piano roll and of Musical Typing, and the
// large one beside the pointer. Each is a layer that steps through its sheet by
// itself, so the main thread has nothing to do while they run.

struct KeyPace:Equatable {var seconds=1.4,still=false}
extension KeySheet {
    // The pixels of moment `i` that a screen of this shape shows: the middle, where
    // there is no room for the whole width. The edge keeps neighbors out when it is
    // made small.
    func view(_ i:Int,_ aspect:Double)->R {
        let e=Double(Self.edge),r=place(i).insetBy(dx:e,dy:e)
        return r.insetBy(dx:max(0,(r.width-r.height*aspect)/2),dy:0)
    }
    // The same as the part of a layer's contents. `down` says that the layer counts
    // from the top.
    func part(_ i:Int,_ down:Bool,_ aspect:Double)->R {
        let r=view(i,aspect),w=Double(wide*Self.across),h=Double(tall*Self.down)
        return R(x:r.minX/w,y:(down ? r.minY:h-r.maxY)/h,width:r.width/w,height:r.height/h)
    }
}
final class KeyFilm {
    let layer=CALayer()
    var action = -1
    private(set) var sheet:KeySheet?
    private var pace:KeyPace?,aspect=1.0
    // All clips run from here, so every key is pressed at the same moment.
    private static let start=CACurrentMediaTime()
    init(_ radius:Double=2) {
        layer.isHidden=true;layer.cornerRadius=radius;layer.masksToBounds=true
        layer.minificationFilter = .trilinear
    }
    func show(_ s:KeySheet,_ p:KeyPace,fade:Bool) {
        // Sizes are whole pixels, so the shape is never quite the same twice.
        let shape=layer.bounds.width/max(1,layer.bounds.height),fits=abs(shape-aspect)<0.08
        guard s !== sheet || p != pace || !fits else{return}
        let new=s !== sheet
        sheet=s;pace=p;aspect=shape
        if new {layer.contents=s.surface}
        let down=layer.contentsAreFlipped()
        layer.contentsRect=s.part(s.still,down,shape)
        layer.removeAnimation(forKey:"film")
        if !p.still {
            let a=CAKeyframeAnimation(keyPath:"contentsRect")
            a.calculationMode = .discrete;a.values=(0..<KeySheet.count).map{NSValue(rect:s.part($0,down,shape))}
            a.duration=p.seconds;a.repeatCount = .infinity;a.beginTime=Self.start;a.isRemovedOnCompletion=false
            a.preferredFrameRateRange=CAFrameRateRange(minimum:15,maximum:30,preferred:30)
            layer.add(a,forKey:"film")
        }
        if new && fade {
            let a=CABasicAnimation(keyPath:"opacity");a.fromValue=0;a.duration=0.25;layer.add(a,forKey:"fade")
        }
        layer.isHidden=false
    }
    func clear() {
        guard sheet != nil else{return}
        sheet=nil;pace=nil;layer.isHidden=true;layer.contents=nil;layer.removeAllAnimations()
    }
}

// The screens of one keyboard. Only keys that can be seen have one.
final class KeyScreens {
    struct Place {let pitch:Int,action:Int,rect:R}
    let glass=CALayer()
    private(set) var films=[Int:KeyFilm](),places=[Place]()
    private var spare=[KeyFilm]()
    func show(_ list:[Place],in area:R,of view:NSView,_ deck:KeyDeck) {
        guard let parent=view.layer else{return}
        CATransaction.begin();CATransaction.setDisableActions(true);defer{CATransaction.commit()}
        if glass.superlayer !== parent {glass.masksToBounds=true;glass.zPosition=1;parent.addSublayer(glass)}
        let frame=view.convertToLayer(area)
        if glass.frame != frame {glass.frame=frame}
        glass.isHidden=false;places=list
        var gone=films
        for p in list {gone[p.pitch]=nil}
        for (pitch,f) in gone {f.clear();films[pitch]=nil;spare.append(f)}
        for p in list {
            let f=films[p.pitch] ?? spare.popLast() ?? KeyFilm()
            if films[p.pitch]==nil {films[p.pitch]=f;if f.layer.superlayer==nil {glass.addSublayer(f.layer)}}
            // Another effect was put on this key. Its old clip would be wrong.
            if f.action != p.action {f.clear();f.action=p.action}
            let r=view.convertToLayer(p.rect).offsetBy(dx:-frame.minX,dy:-frame.minY)
            if f.layer.frame != r {f.layer.frame=r}
        }
        refresh(deck,false)
    }
    // Keys whose clip is not there yet keep the one from before the last turn of a
    // knob, or stay dark.
    func refresh(_ deck:KeyDeck,_ fade:Bool=true) {
        guard let cast=deck.cast else{return}
        CATransaction.begin();CATransaction.setDisableActions(true)
        for f in films.values {if let s=deck.store.sheet(cast.name(f.action)) {f.show(s,deck.pace,fade:fade)}}
        CATransaction.commit()
    }
    func blank() {
        CATransaction.begin();CATransaction.setDisableActions(true)
        for f in films.values {f.clear()}
        CATransaction.commit()
    }
    // Says whether there was anything to hide.
    @discardableResult func hide()->Bool {
        guard !glass.isHidden else{return false}
        CATransaction.begin();CATransaction.setDisableActions(true)
        glass.isHidden=true;places=[]
        for f in films.values {f.clear();spare.append(f)}
        films=[:]
        CATransaction.commit()
        return true
    }
}

// The whole picture of one key, with its name.
struct KeySpot:Equatable {
    // `at` is the corner next to the key, on the screen. Above a key the card is
    // centered on it.
    let pitch:Int,action:Int,cast:KeyCast,at:P,above:Bool,window:NSWindow
    static func ==(a:KeySpot,b:KeySpot)->Bool {a.pitch==b.pitch && a.action==b.action && a.cast===b.cast && a.at==b.at && a.window===b.window}
}
final class KeyCard:NSPanel {
    override var canBecomeKey:Bool {false}
    override var canBecomeMain:Bool {false}
    let face=KeyFace(frame:R(x:0,y:0,width:166,height:190))
    private(set) var spot:KeySpot?
    init() {
        super.init(contentRect:face.bounds,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:true)
        isOpaque=false;backgroundColor = .clear;hasShadow=true;ignoresMouseEvents=true
        isReleasedWhenClosed=false;animationBehavior = .none;collectionBehavior=[.fullScreenAuxiliary,.transient,.ignoresCycle]
        contentView=face
    }
    func show(_ s:KeySpot,_ track:Track,_ deck:KeyDeck) {
        if spot?.action != s.action || spot?.cast !== s.cast {face.near.clear();face.far.clear()}
        spot=s
        face.title=track.visualFX ? track.effectLabel(s.pitch):pitchName(s.pitch)
        face.detail=track.visualFX ? pitchName(s.pitch):track.instrumentName
        face.color=track.visualFX ? helixColors[track.effect(s.pitch)]:tones[track.color]
        face.needsDisplay=true;refresh(deck)
        var o=s.above ? P(x:s.at.x-frame.width/2,y:s.at.y):P(x:s.at.x,y:s.at.y-frame.height/2)
        if let screen=(s.window.screen ?? NSScreen.main)?.visibleFrame {
            o.x=clamp(o.x,screen.minX+4,screen.maxX-frame.width-4);o.y=clamp(o.y,screen.minY+4,screen.maxY-frame.height-4)
        }
        setFrameOrigin(o)
        // The window of a screenshot is never on the screen.
        guard s.window.isVisible,parent !== s.window else{return}
        parent?.removeChildWindow(self);s.window.addChildWindow(self,ordered:.above)
    }
    func refresh(_ deck:KeyDeck) {
        guard let s=spot else{return}
        CATransaction.begin();CATransaction.setDisableActions(true);defer{CATransaction.commit()}
        if let large=deck.store.sheet(s.cast.name(s.action)+"L") {
            face.far.layer.frame=face.convertToLayer(face.picture);face.far.show(large,deck.pace,fade:true)
        }else if let small=deck.store.sheet(s.cast.name(s.action)) {
            // The small clip stands in, where it belongs, until the large one is there.
            let c=small.crop,n=face.picture.width
            face.near.layer.frame=face.convertToLayer(R(x:face.picture.minX+c.minX*n,y:face.picture.minY+c.minY*n,width:c.width*n,height:c.height*n))
            face.near.show(small,deck.pace,fade:true)
        }
    }
    func hide() {
        guard spot != nil else{return}
        spot=nil;parent?.removeChildWindow(self);orderOut(nil)
        face.near.clear();face.far.clear()
    }
}
final class KeyFace:NSView {
    override var isFlipped:Bool {true}
    let near=KeyFilm(5),far=KeyFilm(5)
    var title="",detail="",color=violet
    var picture:R {R(x:8,y:8,width:bounds.width-16,height:bounds.width-16)}
    override init(frame:R) {
        super.init(frame:frame);wantsLayer=true
        for f in [near,far] {layer?.addSublayer(f.layer)}
    }
    required init?(coder:NSCoder) {nil}
    override func draw(_ dirty:R) {
        box(bounds,0x22252e,10);outline(bounds,white,10,0.18)
        box(picture,0x090b10,5);box(picture,color,5,0.12)
        let y=picture.maxY+16,wide=min(70,Double(detail.count)*6.4)
        box(R(x:10,y:y-3.5,width:7,height:7),color,3.5)
        text(title,23,y,12.5,white,.semibold,0,false,bounds.width-23-wide-16)
        text(detail,bounds.width-10,y,11,soft,.medium,1)
    }
}

// What the keys of the selected lane have in common.
final class KeyDeck {
    let store=KeyStore.shared,roll=KeyScreens(),typing=KeyScreens()
    fileprivate(set) var cast:KeyCast?,card:KeyCard?
    fileprivate(set) var pace=KeyPace()
    // The key the mouse holds down.
    fileprivate(set) var finger:(pitch:Int,key:String,start:Double)?
    var hush=false                  // no card until the pointer is on another key
    fileprivate var lane:UUID?,serial=0,stale:Double?,looked=0.0,awake=false
    fileprivate var hover:Int?,since=0.0,shown=0.0
    fileprivate var picked:(marks:NoteMarks,rows:Set<Int>)?
    fileprivate var acts=(serial:-1,lane:0,keys:[Int:Int?]())
    // How wide a name is for each point of its size.
    private var names=[String:Double]()
    func breadth(_ s:String)->Double {
        if let w=names[s] {return w}
        let w=(s as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:11,weight:.semibold)]).width/11
        names[s]=w
        return w
    }
    // For the tests, which time how long finding them takes.
    func forgetRows() {picked=nil}
    // Tests decide for themselves whether things may move.
    static var still:Bool? = Duo.testing ? false:nil
}

extension Editor {
    // Clips are for eyes. Nothing runs where nobody can see it.
    private var watched:Bool {!perform && home==nil && (Duo.testing || window?.occlusionState.contains(.visible)==true)}
    // What a key of the selected lane does. Drum lanes do the same on every key.
    // Every row asks with every repaint, so it is worked out once for each change.
    func keyAction(_ pitch:Int)->Int? {
        let d=deck
        if d.acts.serial != duo.serial || d.acts.lane != selected {d.acts=(duo.serial,selected,[:])}
        if let a=d.acts.keys[pitch] {return a}
        let t=p.tracks[selected],a=selected<3 && t.instrument<6 ? 60:t.action(pitch)
        d.acts.keys[pitch] = .some(a)
        return a
    }
    // The letter that plays a key from the computer's keyboard.
    func keyLetter(_ pitch:Int)->String? {
        let t=p.tracks[selected]
        if let typing {let s=typing.label(for:pitch);return s=="–" ? nil:s}
        if t.visualFX {return t.padIndex(pitch).map{String(helixKeys[$0]).uppercased()}}
        guard isPart,t.instrument==8,t.bassSource != 2 else{return nil}
        return bassKeys.firstIndex(of:pitch).map{["Q","W","E"][$0]}
    }
    // The clips of the selected lane. A knob would ask for new ones with every
    // step, so those wait until it is let go. Another lane does not wait.
    func castKeys()->KeyCast? {
        let d=deck
        guard let id=p.tracks[selected].midi?.id,Gpu.shared != nil else{return nil}
        if d.lane != id {
            d.lane=id;d.serial=duo.serial;d.stale=nil
            d.roll.blank();d.typing.blank();d.cast=KeyCast(p.keyLook(selected))
        }
        return d.cast
    }
    // Where the clip of a key goes, or nil when the key is too low for one. White
    // and black keys have it in the same place. A narrow key gets a square of it.
    func keyScreen(_ key:R,_ room:Double,_ aspect:Double)->R? {
        let full=min(key.height-2,(room-3)/aspect),square=full<12 && aspect>1
        let tall=square ? min(key.height-2,room-3):full
        guard key.height>=15.99,tall>=12 else{return nil}
        return R(x:key.minX+3,y:(key.midY*2-tall).rounded()/2,width:(tall*(square ? 1:aspect)*2).rounded()/2,height:(tall*2).rounded()/2)
    }
    func showKeys(_ list:[KeyScreens.Place],in area:R,_ keys:TypingKeys?=nil) {
        guard watched,!printingFrame else{return}
        (keys==nil ? deck.roll:deck.typing).show(list,in:area,of:keys ?? self,deck);wantKeys()
    }
    // One moment, painted. Screenshots do not see layers.
    func printKey(_ action:Int,_ r:R) {
        guard let cast=deck.cast,let s=deck.store.sheet(cast.name(action)),let image=s.image else{return}
        picture(image.cropping(to:s.view(s.still,r.width/r.height))!,r,2)
    }
    func wantKeys() {
        let d=deck
        guard let cast=d.cast else{d.store.want([]);return}
        var list=[KeyStore.Order](),seen=Set<Int>()
        if let s=d.card?.spot {list=[cast.order(s.action),cast.order(s.action,large:true)];seen=[s.action]}
        for p in d.roll.places+d.typing.places where seen.insert(p.action).inserted {list.append(cast.order(p.action))}
        d.store.want(list)
    }
    func freshKeys() {
        deck.roll.refresh(deck);deck.typing.refresh(deck);deck.card?.refresh(deck)
    }
    // Called with every new layout, so no screen outlives its keyboard.
    // Nothing is drawn for one that is gone.
    func restKeys() {
        let d=deck,roll=(!watched || !showingNotes) && d.roll.hide(),keys=(!watched || typing==nil) && d.typing.hide()
        if roll || keys {wantKeys()}
    }
    func tickKeys() {
        let d=deck,clock=now
        if d.finger != nil,drag==nil {liftKey()}
        if watched != d.awake {
            d.awake.toggle();restKeys()
            if d.awake {repaint(.piano);typing?.needsDisplay=true}else{d.store.want([])}
        }
        guard d.awake else{d.card?.hide();return}
        if clock>=d.looked {
            d.looked=clock+0.5
            let pace=KeyPace(seconds:clamp(120/p.tempo,1.4,2.4),still:KeyDeck.still ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
            if pace != d.pace {d.pace=pace;freshKeys()}
        }
        if d.serial != duo.serial {d.serial=duo.serial;d.stale=clock}
        if let t=d.stale,drag==nil,clock-t>0.25 {
            d.stale=nil
            if d.lane != nil,d.lane==p.tracks[selected].midi?.id {
                let look=p.keyLook(selected)
                if look != d.cast?.look {d.cast=KeyCast(look);freshKeys();wantKeys()}
            }
        }
        hoverKeys(clock)
        paintKeys()
    }
    // Draws a little more of the clips that are missing. The finished picture and
    // the one beside it go first. While anything moves, clips only get the time
    // left before the next frame, or one moment now and then when there is none.
    func paintKeys(_ between:Bool=false) {
        let s=deck.store,clock=now
        guard s.waiting,!s.busy,!duo.busy,!display.busy,between || !display.pending,clock>=navigationUntil,drag==nil || deck.finger != nil else{return}
        var count=clamp(Int(0.03/s.cost),7,KeySheet.count)
        if playing || movie != nil || coastSpeed>0 || !held.isEmpty || !tails.isEmpty || !padFlashes.isEmpty {
            let beside=soloVisible && !solo.subject.same ? duo.cost:0
            count=min(KeySheet.count,Int((0.0145-display.average-beside)/s.cost))
            if count<1 {
                guard clock-s.last>=s.cost*25 else{return}
                count=1
            }
        }
        s.paint(count){[weak self] in self?.paintKeys()}
    }

    // MARK: Marks
    // The rows of the selected notes. The timeline marks these notes too, so where
    // they are in the lane is known, and only the marked ones are looked at.
    var pickedPitches:Set<Int> {
        if selection.isEmpty {return []}
        let table=index.table(selected,scene.project.tracks[selected].midi?.notes ?? [])
        guard let marks=index.marks(selected,table,selection) else{return []}
        if let known=deck.picked,known.marks===marks {return known.rows}
        var rows=Set<Int>()
        for (run,on) in marks.runs.enumerated() {
            var rest=on
            while rest != 0 {rows.insert(Int(table.pitch[run*64+rest.trailingZeroBitCount]));rest&=rest-1}
        }
        deck.picked=(marks,rows)
        return rows
    }
    // Filled once in the mixed color. Blending every row a second time shows when
    // many are marked.
    func markRow(_ r:R,_ bed:Int,_ color:Int) {
        box(r,mix(bed,color,0.11));box(R(x:r.minX,y:r.minY,width:2.5,height:r.height),color,0,0.9)
    }

    // MARK: Card
    // The key of the piano under a point, and its whole row.
    func pianoKey(_ pt:P)->(pitch:Int,rect:R)? {
        guard showingNotes else{return nil}
        let a=docked ? keyArea:rollBounds(),x=docked ? 12.0:a.minX,w=docked ? a.minX-18:41
        let dy=docked ? pitchStep:a.height/Double(pitchCount),base=docked ? keyOffset:Double(low)
        guard pt.x>=x,pt.x<x+w,pt.y>=a.minY,pt.y<a.maxY else{return nil}
        let pitch=Int(floor(base+(a.maxY-pt.y)/dy))
        return (0...127).contains(pitch) ? (pitch,R(x:x,y:a.maxY-(Double(pitch+1)-base)*dy,width:w,height:dy)):nil
    }
    private func hoveredSpot()->KeySpot? {
        guard let window,window.isKeyWindow || Duo.testing,let cast=castKeys() else{return nil}
        func spot(_ pitch:Int,_ key:R,_ view:NSView,_ above:Bool)->KeySpot? {
            guard let host=view.window,let action=keyAction(pitch) else{return nil}
            let s=host.convertToScreen(view.convert(key,to:nil))
            return KeySpot(pitch:pitch,action:action,cast:cast,at:above ? P(x:s.midX,y:s.maxY+6):P(x:s.maxX+16,y:s.midY),above:above,window:host)
        }
        if let t=typing,let i=t.over {return spot(t.base+i,t.keyRect(i),t,true)}
        return pianoKey(pointer).flatMap{spot($0.pitch,$0.rect,self,false)}
    }
    func hoverKeys(_ clock:Double) {
        let d=deck
        guard clock>=navigationUntil,drag==nil || d.finger != nil,let s=hoveredSpot() else{
            if d.card?.spot != nil {d.shown=clock;d.card?.hide();wantKeys()}
            d.hover=nil;d.hush=false
            return
        }
        if d.hover != s.pitch {d.hover=s.pitch;d.since=clock;d.hush=false}
        if d.hush {d.card?.hide();return}
        // Once one card was up, the next follows at once.
        guard d.card?.spot != s,d.card?.spot != nil || clock-d.since>=(clock-d.shown<0.5 ? 0:0.25) else{return}
        if d.card==nil {d.card=KeyCard()}
        d.card!.show(s,p.tracks[selected],d);wantKeys()
    }

    // MARK: Mouse
    // A key plays for as long as the mouse holds it, and never so short that it
    // goes unnoticed. Sliding to the next key plays that one instead.
    func strikeKey(_ pitch:Int,_ first:Bool,_ velocity:Double=0.86) {
        if !first && deck.finger?.pitch==pitch {return}
        liftKey()
        let key=UUID().uuidString
        deck.finger=(pitch,key,now)
        press(selected,pitch,velocity,key)
    }
    func liftKey() {
        guard let f=deck.finger else{return}
        deck.finger=nil
        let rest=0.32-(now-f.start)
        if rest<=0 {release(f.key)}else{DispatchQueue.main.asyncAfter(deadline:.now()+rest){self.release(f.key)}}
    }
}

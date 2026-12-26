import AppKit

// The floating keyboard takes mouse input without stealing first responder
// from the editor, so track selection and menu key equivalents still work.
final class TypingPanel:NSPanel {
    override var canBecomeKey:Bool {false}
    override var canBecomeMain:Bool {false}
    let keys=TypingKeys(frame:R(x:0,y:0,width:816,height:300))
    init(_ editor:Editor) {
        super.init(contentRect:keys.bounds,styleMask:[.titled,.closable,.resizable,.nonactivatingPanel],backing:.buffered,defer:false)
        title="Musical Typing    ·    ⌘K"
        isReleasedWhenClosed=false;isFloatingPanel=true;hidesOnDeactivate=true
        collectionBehavior=[.fullScreenAuxiliary,.moveToActiveSpace]
        appearance=NSAppearance(named:.darkAqua)
        titlebarAppearsTransparent=true;backgroundColor=ink(panelFill)
        contentMinSize=NSSize(width:650,height:226)
        contentMaxSize=NSSize(width:1600,height:520)
        keys.editor=editor;contentView=keys
        if let parent=editor.window {
            setFrameOrigin(P(x:parent.frame.midX-frame.width/2,y:parent.frame.minY+38))
        }else{center()}
        if !CommandLine.arguments.contains("--screens") {
            let tall=frame.height,store=UserDefaults.standard
            setFrameAutosaveName("CabinStudio.musicalTyping")
            // A frame saved before the keys had screens is too low for them.
            if !store.bool(forKey:"TypingClips") {
                store.set(true,forKey:"TypingClips")
                if frame.height<tall {setFrame(R(x:frame.minX,y:frame.minY,width:frame.width,height:tall),display:false)}
            }
        }
    }
    override func close(){
        keys.reset()
        super.close()
        keys.editor?.redraw()
    }
}
extension Editor {
    func toggleTyping(){
        if typing != nil {typingPanel?.close();return}
        if typingPanel==nil {typingPanel=TypingPanel(self)}
        window?.makeFirstResponder(self)
        typingPanel?.keys.needsDisplay=true
        typingPanel?.orderFront(nil)
        until=0;redraw()
    }
}

final class TypingKeys:NSView {
    weak var editor:Editor?
    override var isFlipped:Bool {true}
    override var acceptsFirstResponder:Bool {false}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    // Physical ANSI positions in chromatic order, C through F.
    static let codes:[UInt16]=[0,13,1,14,2,3,17,5,16,4,32,38,40,31,37,35,41,39]
    static let letters=Array("AWSEDFTGYHUJKOLP;'")
    static let whites=[0,2,4,5,7,9,11,12,14,16,17]
    static let blacks=[1,3,6,8,10,13,15]
    var velocity=96
    var sustain=false
    private var deferred=Set<String>()
    private var octaves=[UUID:Int]()
    private var dragging=false
    private var mousePitch:Int?
    // The key under the pointer, counted from the first.
    private(set) var over:Int?
    private var controls=[(R,UInt16)]()
    private var lane:Track {editor!.p.tracks[editor!.selected]}
    var base:Int {
        let track=lane
        if let id=track.midi?.id,let offset=octaves[id] {return offset}
        if track.visualFX {return track.drumPads ? 36:track.padKey(0)}
        if track.instrument==8 {return editor!.selected<3 ? bassKeys[editor!.selected]:24}
        if track.kitVoice != nil || track.patch==0 {return 36}
        return 60
    }
    func label(for pitch:Int)->String {
        let offset=pitch-base
        return Self.letters.indices.contains(offset) ? String(Self.letters[offset]):"–"
    }
    private func change(_ code:UInt16) {
        guard let e=editor,let id=lane.midi?.id else{return}
        switch code {
        case 6,7:octaves[id]=clamp(base+(code==6 ? -12:12),0,120)
        case 8,9:velocity=clamp(velocity+(code==8 ? -8:8),1,127)
        case 48:
            sustain.toggle()
            if !sustain {for key in deferred {e.release(key)};deferred.removeAll()}
        case 15:e.arm()
        default:return
        }
        needsDisplay=true;e.redraw()
    }
    func reset(){
        dragging=false;mousePitch=nil;sustain=false;deferred.removeAll()
        if let e=editor {
            for key in Set(e.held.map(\.key)) where key.hasPrefix("type:") {e.release(key)}
        }
        needsDisplay=true
    }
    private func start(_ pitch:Int,_ key:String,_ soft:Bool){
        guard let e=editor,pitch<=127 else{return}
        if lane.instrument==8 && lane.bassSource==2 {
            e.message("Seismic follows audio · Choose Synth or MIDI to play the keyboard")
            return
        }
        deferred.remove(key)
        e.release(key)
        e.press(e.selected,pitch,Double(velocity)/127*(soft ? 0.5:1),key)
    }
    private func end(_ key:String){
        guard let e=editor,e.held.contains(where:{$0.key==key}) else{return}
        if sustain {deferred.insert(key)}else{e.release(key)}
    }
    func handle(_ event:NSEvent)->Bool {
        guard event.modifierFlags.intersection([.command,.control,.option]).isEmpty else{return false}
        let code=event.keyCode
        if let offset=Self.codes.firstIndex(of:code) {
            start(base+offset,"type:"+String(code),event.modifierFlags.contains(.shift))
            return true
        }
        switch code {
        case 6,7,8,9,48:change(code);return true
        // Suppress the old pad and instrument bindings during musical typing.
        case 12,11,45,46,43,47,44,18,19,20,21,22,23,25,26,28:return true
        default:return false
        }
    }
    func lift(_ event:NSEvent)->Bool {
        let key="type:"+String(event.keyCode)
        guard editor?.held.contains(where:{$0.key==key})==true else{return false}
        end(key);return true
    }
    override func updateTrackingAreas(){
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect:.zero,options:[.activeAlways,.mouseMoved,.mouseEnteredAndExited,.inVisibleRect],owner:self))
    }
    override func mouseMoved(with event:NSEvent){point(convert(event.locationInWindow,from:nil))}
    override func mouseExited(with event:NSEvent){over=nil}
    func point(_ pt:P){
        over=hit(pt).map{$0-base}
        // The pointer is no longer over the editor, even where this lies on top.
        if let e=editor,e.pointer.x>=0 {let old=e.pointer;e.pointer=P(x:-1,y:-1);e.refreshHover(old)}
    }
    // The keyboard is built like a device. The keys lie in a dark case, and above
    // them runs a strip with one small screen a key, all alike and in the order of
    // the keys, where no hand covers them.
    var housing:R {R(x:14,y:44,width:bounds.width-28,height:bounds.height-102)}
    private var pitchWidth:Double {housing.width/Double(Self.whites.count)}
    // Below this the keys have no room for their letters and names.
    private static let lowest=120.0,gap=5.0
    // How large a screen is, or 0 where the panel is too low for them.
    var glass:Double {
        let s=(min(pitchWidth/2-3,housing.height-Self.lowest-Self.gap)*2).rounded(.down)/2
        return s<20 ? 0:s
    }
    private var bed:R {
        let h=housing,strip=glass>0 ? glass+Self.gap:0
        return R(x:h.minX,y:h.minY+strip,width:h.width,height:h.height-strip)
    }
    // The middle of a key. That of a black one is where two white keys meet.
    private func middle(_ offset:Int)->Double {
        let i=Self.whites.firstIndex(of:offset).map{Double($0)+0.5} ?? Double(Self.whites.firstIndex(of:offset-1)!+1)
        return housing.minX+pitchWidth*i
    }
    func keyRect(_ offset:Int)->R {
        let b=bed,x=middle(offset),w=pitchWidth
        return Self.blacks.contains(offset) ? R(x:x-w*0.328,y:b.minY,width:w*0.656,height:b.height*0.584):R(x:x-w/2+1,y:b.minY,width:w-2,height:b.height)
    }
    func screenRect(_ offset:Int)->R? {
        let s=glass
        return s>0 ? R(x:(middle(offset)*2-s).rounded()/2,y:housing.minY,width:s,height:s):nil
    }
    // A screen belongs to its key and plays it, too.
    func hit(_ point:P)->Int? {
        let b=bed,w=pitchWidth
        guard housing.contains(point) else{return nil}
        let offset=point.y<b.minY ? Self.letters.indices.first{abs(middle($0)-point.x)<=w/4}:
            Self.blacks.first{keyRect($0).contains(point)} ?? Self.whites[clamp(Int((point.x-b.minX)/w),0,10)]
        return offset.flatMap{base+$0<=127 ? base+$0:nil}
    }
    private func glide(_ pt:P,_ soft:Bool){
        let next=hit(pt)
        over=next.map{$0-base}
        guard mousePitch != next else{return}
        if let old=mousePitch {end("type:mouse"+String(old))}
        mousePitch=next
        if let pitch=next {start(pitch,"type:mouse"+String(pitch),soft)}
    }
    override func mouseDown(with event:NSEvent){
        let pt=convert(event.locationInWindow,from:nil)
        if let control=controls.first(where:{$0.0.contains(pt)}) {change(control.1);return}
        dragging=housing.contains(pt)
        if dragging {glide(pt,event.modifierFlags.contains(.shift))}
    }
    override func mouseDragged(with event:NSEvent){
        if dragging {glide(convert(event.locationInWindow,from:nil),event.modifierFlags.contains(.shift))}
    }
    override func mouseUp(with event:NSEvent){
        dragging=false;glide(P(x:-1,y:-1),false)
    }
    override func draw(_ dirtyRect:R){
        guard let e=editor else{return}
        let tr=lane,tint=e.accentColor,w=bounds.width
        let held=Set(e.held.filter{$0.lane==tr.midi?.id}.map{$0.event.pitch})
        box(bounds,panelFill)
        box(R(x:16,y:15,width:9,height:9),tint,5)
        let instrument=tr.instrumentName
        let title=tr.name==instrument ? tr.name:tr.name+"  /  "+instrument
        text(title,34,19,14,white,.semibold,0,false,w*0.43-38)
        let state = !e.p.enabled(e.selected) ? "Muted or excluded by solo":tr.instrument==8 && tr.bassSource==2 ? "Choose Synth or MIDI":tr.soundTitle
        text(state,w*0.44,19,12,soft,.medium,0,false,w*0.26)
        let pitches=held.sorted().map(pitchName).joined(separator:"  ")
        text(held.isEmpty ? pitchName(base)+" – "+pitchName(min(base+17,127)):pitches,w-16,19,13,tint,.semibold,1,true,w*0.28)
        box(housing.insetBy(dx:-4,dy:-4),0x08090c,8)
        let cast=e.castKeys()
        var screens=[KeyScreens.Place]()
        for offset in Self.whites+Self.blacks {
            let black=Self.blacks.contains(offset),r=keyRect(offset)
            let pitch=base+offset
            let down=held.contains(pitch)
            let effect=tr.effect(pitch)
            let color=tr.visualFX ? helixColors[effect]:tint
            let active=down || !black
            let fg=active ? 0x171b25:white
            let face=down ? color:black ? 0x252833:0xf2f3f8
            if black {box(r.insetBy(dx:-2,dy:-1.5),0x090b11,5)}
            box(r,down ? color:black ? 0x080a0e:0xa4a9ba,5)
            var top=r;top.size.height-=down ? 1:4
            box(top,face,5)
            if black && !down {outline(top,0x464a58,5)}
            let screen=screenRect(offset)
            if let r=screen {box(r,0x12141b,4)}
            if pitch>127 {box(r,ground,4,0.85);continue}
            if let r=screen {
                box(r,color,4,0.12)
                if cast != nil,let action=e.keyAction(pitch) {
                    screens.append(.init(pitch:pitch,action:action,rect:r))
                    if e.printingFrame {e.printKey(action,r)}
                }
                // The frame lights up with its key.
                outline(down ? r.insetBy(dx:-2,dy:-2):r.insetBy(dx:-1,dy:-1),color,5,down ? 1:0.30,down ? 2:1)
            }
            let capY=top.maxY-35
            let cap=R(x:r.midX-11,y:capY-10,width:22,height:21)
            box(cap,fg,5,down ? 0.90:0.105)
            text(String(Self.letters[offset]),r.midX,cap.midY,14,down ? color:fg,.bold,0.5,true)
            let label=tr.visualFX ? tr.effectNames[effect]:pitchName(pitch)
            let limit=Double(r.width)-3
            var size=black ? 10.5:11.0
            if tr.visualFX {
                let measured=(label as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:size,weight:.semibold)]).width
                if measured>limit {size=max(7,floor(size*(limit-1)/Double(measured)*2)/2)}
            }
            text(label,r.midX,top.maxY-13,size,black && !down && tr.visualFX ? color:fg,.semibold,0.5,false,limit)
            if tr.visualFX || (tr.kitVoice != nil && pitch==drumRoots[e.selected]) {
                box(R(x:r.midX-10,y:top.maxY-5,width:20,height:2.5),down ? fg:color,1)
            }
        }
        e.showKeys(screens,in:housing,self)
        controls.removeAll(keepingCapacity:true)
        let y=bounds.height-28
        func buttonKey(_ x:Double,_ width:Double,_ label:String,_ code:UInt16,_ on:Bool=false,_ c:Int=violet){
            let rect=R(x:x,y:y-14,width:width,height:28)
            controls.append((rect,code))
            box(rect,on ? c:button,6);outline(rect,c,6,on ? 1:0.19)
            text(label,rect.midX,y,12,on ? ground:white,.semibold,0.5)
        }
        func pair(_ x:Double,_ title:String,_ value:String,_ lhs:String,_ rhs:String,_ code:UInt16){
            text(title,x,y,12,soft,.medium)
            buttonKey(x+56,35,lhs,code)
            text(value,x+111,y,13,tint,.semibold,0.5,true)
            buttonKey(x+131,35,rhs,code+1)
        }
        pair(15,"Octave",pitchName(base),"Z −","X +",6)
        pair(15+w*0.286,"Velocity",String(velocity),"C −","V +",8)
        buttonKey(w-244,118,"Tab   Sustain",48,sustain,tint)
        buttonKey(w-116,100,e.record ? "●   Recording":"R   Record",15,e.record,red)
    }
}

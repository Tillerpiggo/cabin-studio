import AppKit

// The floating keyboard takes mouse input without stealing first responder
// from the editor, so track selection and menu key equivalents still work.
final class TypingPanel:NSPanel {
    override var canBecomeKey:Bool {false}
    override var canBecomeMain:Bool {false}
    let keys=TypingKeys(frame:R(x:0,y:0,width:816,height:340))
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
            // A frame saved before the keys had clips is too low for them.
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
    private var bed:R {R(x:14,y:44,width:bounds.width-28,height:bounds.height-102)}
    func keyRect(_ offset:Int)->R {
        let b=bed,w=b.width/Double(Self.whites.count)
        if let i=Self.whites.firstIndex(of:offset) {
            return R(x:Double(b.minX)+w*Double(i)+1,y:b.minY,width:w-2,height:b.height)
        }
        let i=Self.whites.firstIndex(of:offset-1)!+1
        return R(x:b.minX+w*(Double(i)-0.328),y:b.minY,width:w*0.656,height:b.height*0.584)
    }
    // Between the letter of a key and the edge, or the end of the black keys.
    func screenRect(_ offset:Int,_ aspect:Double)->R? {
        let r=keyRect(offset),black=Self.blacks.contains(offset)
        let head=black ? r.minY+5:bed.minY+bed.height*0.584+6,foot=r.maxY-55
        let tall=min(foot-head,(r.width-8)/aspect)
        guard tall>=16 else{return nil}
        return R(x:(r.midX*2-tall*aspect).rounded()/2,y:((head+foot-tall)).rounded()/2,width:(tall*aspect*2).rounded()/2,height:(tall*2).rounded()/2)
    }
    func hit(_ point:P)->Int? {
        guard bed.contains(point) else{return nil}
        let offset=Self.blacks.first{keyRect($0).contains(point)} ??
            Self.whites[clamp(Int((point.x-bed.minX)/bed.width*11),0,10)]
        return base+offset<=127 ? base+offset:nil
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
        dragging=bed.contains(pt)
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
        box(bed.insetBy(dx:-3,dy:-3),0x08090c,7)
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
            if pitch>127 {box(r,ground,4,0.85);continue}
            if let cast,let action=e.keyAction(pitch),let r=screenRect(offset,cast.aspect) {
                box(r,0x0a0c11,4);box(r,tr.visualFX ? color:tint,4,0.16)
                screens.append(.init(pitch:pitch,action:action,rect:r))
                if e.printingFrame {e.printKey(action,r)}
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
        e.showKeys(screens,in:bed,self)
        controls.removeAll(keepingCapacity:true)
        let y=bounds.height-28
        func buttonKey(_ x:Double,_ width:Double,_ label:String,_ code:UInt16,_ on:Bool=false,_ c:Int=violet){
            let rect=R(x:x,y:y-14,width:width,height:28)
            controls.append((rect,code))
            // Recording stays plain red. Everything else that is on shows the sky.
            if on && c != red {Galaxy.draw(rect,6,.lit)}else{box(rect,on ? c:button,6);outline(rect,c==red || !on ? c:border,6,on ? 1:0.19)}
            text(label,rect.midX,y,12,on && c==red ? ground:white,.semibold,0.5)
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

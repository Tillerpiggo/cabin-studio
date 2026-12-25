import AppKit

// Every track side by side: instrument, inserts, pan, fader and meter.
final class MixerPanel:NSPanel {
    override var canBecomeKey:Bool {true}
    override var canBecomeMain:Bool {false}
    let board:MixerView
    init(_ e:Editor) {
        let count=Double(e.p.shown.filter{!e.p.tracks[$0].isFX}.count+1)
        board=MixerView(e,NSSize(width:clamp(count*MixerView.strip+14,420,1180),height:430))
        super.init(contentRect:board.bounds,styleMask:[.titled,.closable,.resizable,.nonactivatingPanel],backing:.buffered,defer:false)
        title="Mixer";isReleasedWhenClosed=false;isFloatingPanel=true;hidesOnDeactivate=true;becomesKeyOnlyIfNeeded=true
        collectionBehavior=[.fullScreenAuxiliary,.moveToActiveSpace]
        appearance=NSAppearance(named:.darkAqua);titlebarAppearsTransparent=true;backgroundColor=ink(panelFill)
        contentMinSize=NSSize(width:330,height:340);contentMaxSize=NSSize(width:2400,height:900)
        contentView=board
        if let parent=e.window {setFrameOrigin(P(x:parent.frame.midX-frame.width/2,y:parent.frame.minY+60))}
    }
    override func close() {super.close();board.desk.mixerPanel=nil;board.desk.redraw()}
}
extension Editor {
    func toggleMixer() {
        if let m=mixerPanel {m.close();return}
        mixerPanel=MixerPanel(self)
        if !CommandLine.arguments.contains("--screens") {mixerPanel?.orderFront(nil)}
        redraw()
    }
}
final class MixerView:Desk {
    static let strip=112.0
    private var offset=0.0
    override func setFrameSize(_ size:NSSize) {super.setFrameSize(size);needsDisplay=true}
    override func scrollWheel(with e:NSEvent) {
        let d=abs(e.scrollingDeltaX)>abs(e.scrollingDeltaY) ? e.scrollingDeltaX:e.scrollingDeltaY
        offset-=d*(e.hasPreciseScrollingDeltas ? 1:12);needsDisplay=true
    }
    override func paint() {
        let e=desk,h=bounds.height,n=Self.strip,lanes=e.p.rows([],[]).compactMap(\.track).filter{!e.p.tracks[$0].isFX}
        box(bounds,panelFill)
        let room=bounds.width-n-10
        offset=clamp(offset,0,max(0,Double(lanes.count)*n-room))
        let ctx=NSGraphicsContext.current!.cgContext
        let foot=170.0,rows=max(1,Int((h-94-foot)/22))
        ctx.saveGState();ctx.clip(to:R(x:0,y:0,width:room+4,height:h))
        for (k,r) in lanes.enumerated() {
            let x=6+Double(k)*n-offset
            // A strip that is partly out of view would leave its controls
            // under the master, so only whole strips can be used.
            if x+n<0 || x>room {continue}
            let usable=x>=0 && x+n<=room+6,mark=(zones.count,menuZones.count)
            let tr=e.p.tracks[r],c=tones[tr.color],left=x+7,w=n-18
            let area=R(x:x+1,y:6,width:n-4,height:h-28)
            box(area,e.stripTrack==r ? 0x282b36:0x1e2027,7);if e.stripTrack==r {outline(area,c,7,0.5)}
            if e.isPicked(.lane(r)) {outline(area,white,7,0.55)}
            press(area,"Select "+tr.name+" · Shift-click or ⌘-click for several · Delete removes it"){e.pressRow(.lane(r))}
            menuZones.append((area,{e.trackMenu(r,$0,self,.zero)}))
            slot(r,R(x:left,y:14,width:w,height:23),e.selected==r)
            let inserts=e.p.rack(r)
            for j in 0..<rows {
                let b=R(x:left,y:42+Double(j)*22,width:w,height:20)
                if j<inserts.count && (j<rows-1 || inserts.count<=rows) {slot(inserts[j],b,inserts[j]==e.selected)}
                else {
                    box(b,ground,5,0.6);if hot(b) {box(b,violet,5,0.14)}
                    text(j<inserts.count ? "\(inserts.count-j) more…":j==inserts.count ? "＋  Effect":"",b.midX,b.midY,10.5,hot(b) ? white:dim,.semibold,0.5)
                    if j==inserts.count {press(b,"Insert an effect on "+tr.name){e.effectAdder(r,self,P(x:b.minX,y:b.maxY+2))}}
                }
            }
            let y=h-22-foot
            if let id=tr.midi?.id {
                if tr.sounding || tr.kitVoice != nil {dial(.pan(id),P(x:left+22,y:y+18),13,"Pan","Place the sound between left and right · Option-click to center",c,9.5)}
                else {text("Visual",left+22,y+19,10,dim,.medium,0.5)}
                fader(.track(id,4),R(x:left+w-44,y:y-2,width:44,height:foot-30),r,tr.knobHint(4,r),c)
                text(e.knobText(.track(id,4)),left+w-22,y+foot-26,10,soft,.medium,0.5,true)
            }
            for j in 0...1 {
                let b=R(x:left+Double(j)*23,y:y+66,width:20,height:19),on=j==0 ? tr.mute:tr.solo
                box(b,on ? (j==0 ? red:tones[5]):button,4);if hot(b) {box(b,white,4,0.08)}
                text(j==0 ? "M":"S",b.midX,b.midY,10.5,on ? ground:soft,.bold,0.5,true)
                press(b,(j==0 ? "Mute ":"Solo ")+tr.name){e.edit{if j==0 {$0.tracks[r].mute.toggle()}else{$0.tracks[r].solo.toggle()}}}
            }
            let tag=R(x:left,y:y+foot-16,width:w,height:20)
            box(tag,c,5,0.24);text(tr.name,tag.midX,tag.midY,11,white,.semibold,0.5,false,w-10)
            if !usable {zones.removeLast(zones.count-mark.0);menuZones.removeLast(menuZones.count-mark.1)}
        }
        ctx.restoreGState()
        let x=bounds.width-n-2,left=x+9,w=n-18,y=h-22-foot
        let area=R(x:x,y:6,width:n-4,height:h-28)
        box(area,0x14161c,7);outline(area,border,7)
        text("Stage",area.midX,24,12,white,.bold,0.5)
        for j in 0..<2 {dial(.master(j),P(x:left+22+Double(j)*48,y:58),15,masterNames[j],masterHints[j],violet,9.5)}
        text("Sound",area.midX,y-14,12,white,.bold,0.5)
        for j in 2..<4 {
            let r=R(x:left+Double(j-2)*46,y:y-2,width:42,height:foot-30)
            fader(.master(j),r,nil,masterHints[j],violet,j==3)
            text(masterNames[j],r.midX,y+foot-26,10,soft,.semibold,0.5)
        }
        drawSlotLanding()
        text(hint.isEmpty ? "Click a slot to open it · Drag an effect to reorder it or move it to another track · ⌥ drag to copy it":hint,12,h-10,10.5,dim,.medium,0,false,bounds.width-24)
    }
}

import AppKit
import AVFoundation

// A highlighted stretch of the song that playback repeats. It is separate from
// Project.looping, which joins the ends of the whole song on the stage and in
// movies, so drawing an area never changes a picture.
struct LoopArea:Codable,Equatable {
    var start:Double,end:Double
    var on=true
    var length:Double {end-start}
    func contains(_ t:Double)->Bool {t>=start && t<end}
}
extension Project {
    var loops:Bool {loopArea?.on ?? looping}
    var cycle:LoopArea? {loopArea?.on==true ? loopArea:nil}
    // The beats that play again and again, if any do.
    var turn:ClosedRange<Double>? {loops ? cycle.map{$0.start...max($0.start,$0.end)} ?? 0...length:nil}
    // Shortening the song trims the area, or removes it once nothing is left.
    mutating func trimLoopArea(){
        guard let a=loopArea,a.end>length else{return}
        loopArea=length-a.start<0.25 ? nil:LoopArea(start:a.start,end:length,on:a.on)
    }
    // "Bars 3–4" for whole bars, otherwise bar.beat positions.
    func rangeLabel(_ start:Double,_ end:Double)->String {
        func whole(_ t:Double)->Bool {t.truncatingRemainder(dividingBy:4)==0}
        if whole(start) && (whole(end) || end==length) {
            let a=Int(start/4)+1,b=Int(ceil(end/4))
            return a==b ? "Bar \(a)":"Bars \(a)–\(b)"
        }
        func place(_ t:Double)->String {"\(Int(t/4)+1).\(Int(t.truncatingRemainder(dividingBy:4))+1)"}
        return place(start)+" – "+place(end)
    }
}
struct LoopDrag {
    var anchor:Double,piano:Bool
    var area:LoopArea?
    var moved=false
}

extension Editor {
    // The bar ruler of the pane under the pointer, if there is one.
    func loopRuler(_ pt:P)->(rect:R,piano:Bool)? {
        guard arranging,!perform else{return nil}
        let tracks=R(x:timelineX,y:bottom+44,width:timelineWidth,height:Self.ruler)
        if tracks.contains(pt) {return (tracks,false)}
        let piano=R(x:timelineX,y:dockY+36,width:timelineWidth,height:23)
        return docked && piano.contains(pt) ? (piano,true):nil
    }
    func rulerBeat(_ x:Double,_ piano:Bool)->Double {
        (piano ? rollStart:viewStart)+clamp(x-timelineX,0,timelineWidth)/(piano ? rollScale:beatScale)
    }
    func loopZone(_ pt:P)->Zone? {
        guard let (rect,piano)=loopRuler(pt) else{return nil}
        return Zone(rect:rect,help:""){[unowned self] pt,first in
            if first {beginLoopDrag(pt,piano)}else{updateLoopDrag(pt)}
        }
    }
    func beginLoopDrag(_ pt:P,_ piano:Bool){
        var anchor=clamp(rulerBeat(pt.x,piano).rounded(),0,p.length)
        // Grab an edge of the current area to adjust just that side.
        if let a=p.loopArea {
            let scale=piano ? rollScale:beatScale,t=rulerBeat(pt.x,piano)
            let left=abs(t-a.start)*scale,right=abs(t-a.end)*scale
            if min(left,right)<=6 {anchor=left<right ? a.end:a.start}
        }
        loopDrag=LoopDrag(anchor:anchor,piano:piano)
    }
    func updateLoopDrag(_ pt:P){
        guard var d=loopDrag,d.moved || abs(pt.x-origin.x)>3 else{return}
        d.moved=true
        let t=rulerBeat(pt.x,d.piano)
        var edge=clamp(t.rounded(),0,p.length)
        // Always keep at least a beat, on the side the pointer is on.
        if abs(edge-d.anchor)<0.25 {
            edge=t<d.anchor || d.anchor>=p.length ? d.anchor-1:d.anchor+1
            edge=clamp(edge,0,p.length)
        }
        d.area=LoopArea(start:min(edge,d.anchor),end:max(edge,d.anchor))
        loopDrag=d
        message("Loop · "+p.rangeLabel(d.area!.start,d.area!.end)+" · Esc to cancel")
    }
    func finishLoopDrag(){
        guard let d=loopDrag else{return}
        loopDrag=nil
        if let area=d.area {
            if area != p.loopArea {edit{$0.loopArea=area}}
            joinLoop();choose(.loop)
            message("Looping "+p.rangeLabel(area.start,area.end)+" · L turns it on or off · ⌃-click it to remove")
        }else if let a=p.loopArea,a.contains(rulerBeat(origin.x,d.piano)) {clearLoopArea()}
        else {message("⌃ drag along the ruler to loop an area")}
    }
    func clearLoopArea(){
        guard p.loopArea != nil else{message("There is no loop area · ⌃ drag along the ruler to make one");return}
        edit{$0.loopArea=nil}
        message("Loop area removed · ⌘Z to undo")
    }
    func toggleLoop(){
        edit{q in if q.loopArea != nil {q.loopArea?.on.toggle()}else{q.looping.toggle()}}
        joinLoop()
    }
    // Playback that is already running moves into a newly chosen area.
    func joinLoop(){
        if playing,let a=p.cycle,!a.contains(positionOf(audio.mixer)) {seek(a.start)}
    }
    // The bar above the bar numbers. Its area is solid, with a grip at each end.
    func drawLoopBar(_ y:Double){
        let bar=R(x:timelineX,y:y,width:timelineWidth,height:Self.loopBar-2)
        box(bar,ground,4)
        guard let a=loopDrag?.area ?? p.loopArea else{
            text("Drag here to loop part of the song",bar.minX+8,bar.midY,10,dim,.medium,0,false,bar.width-16);return
        }
        let x=timelineX+(a.start-viewStart)*beatScale,whole=R(x:x,y:y,width:a.length*beatScale,height:bar.height),area=whole.intersection(bar)
        guard !area.isEmpty else{return}
        box(area,a.on ? violet:dim,4,a.on ? hot(area) ? 1:0.9:0.45)
        for grip in [whole.minX+4,whole.maxX-5.5] where area.width>20 && grip>=area.minX && grip<area.maxX {box(R(x:grip,y:y+4,width:1.5,height:bar.height-8),ground,0.75,0.6)}
        if area.width>90 {text(p.rangeLabel(a.start,a.end),area.midX,area.midY,10,a.on ? ground:white,.semibold,0.5,false,area.width-24)}
    }
    func drawLoopArea(_ y:Double,_ ruler:Double,_ base:Double,_ piano:Bool=false){
        guard let a=loopDrag?.area ?? p.loopArea else{return}
        let start=piano ? rollStart:viewStart,scale=piano ? rollScale:beatScale
        let x=timelineX+(a.start-start)*scale
        let grid=R(x:timelineX,y:y,width:timelineWidth,height:base-y)
        let rect=R(x:x,y:y,width:a.length*scale,height:base-y).intersection(grid)
        guard !rect.isEmpty else{return}
        let tint=a.on ? violet:dim
        let head=piano ? 0:Self.loopBar
        box(R(x:rect.minX,y:y+head,width:rect.width,height:ruler-head),tint,0,piano ? a.on ? 0.30:0.20:a.on ? 0.14:0.08)
        if piano {box(R(x:rect.minX,y:y,width:rect.width,height:4),tint,0,a.on ? 1:0.6)}
        if a.on {box(R(x:rect.minX,y:y+ruler,width:rect.width,height:base-y-ruler),violet,0,0.05)}
        for edge in [x,x+a.length*scale] where edge>=grid.minX && edge<=grid.maxX {
            box(R(x:edge-0.75,y:y+head,width:1.5,height:base-y-head),tint,0,a.on ? 0.75:0.35)
        }
        if !piano && picked == .loop {outline(R(x:rect.minX,y:y,width:rect.width,height:Self.loopBar-2),white,4,0.9,1.5)}
        // While the music is being copied, the place it comes from stays marked.
        if !piano,copying,let from=cycleBase {
            let old=R(x:timelineX+(from.start-start)*scale,y:y,width:from.length*scale,height:Self.loopBar-2).intersection(grid)
            if !old.isEmpty {box(old,tint,3,0.18);outline(old,tint,3,0.9)}
        }
    }
}

// The part of the song an export covers, chosen in the save panel.
final class ExportArea:NSObject,NSOpenSavePanelDelegate {
    let project:Project,view=NSView(frame:R(x:0,y:0,width:480,height:108))
    let menu=NSPopUpButton(frame:R(x:112,y:72,width:348,height:26)),rate=NSPopUpButton(frame:R(x:112,y:4,width:348,height:26)),first=NSTextField(),last=NSTextField()
    let detail=NSTextField(labelWithString:"")
    init(_ p:Project){
        project=p
        super.init()
        func label(_ s:String,_ x:Double,_ y:Double,_ w:Double,_ align:NSTextAlignment = .right){
            let t=NSTextField(labelWithString:s);t.frame=R(x:x,y:y,width:w,height:18);t.alignment=align;view.addSubview(t)
        }
        label("Export area:",8,76,98)
        menu.addItem(withTitle:"Whole song")
        if let a=p.loopArea {menu.addItem(withTitle:"Loop area · "+p.rangeLabel(a.start,a.end));menu.lastItem?.tag=1}
        menu.addItem(withTitle:"Choose bars…");menu.lastItem?.tag=2
        menu.target=self;menu.action=#selector(choose)
        view.addSubview(menu)
        label("Bars:",8,45,98);label("to",172,45,28,.center)
        for (field,x) in [(first,114.0),(last,202.0)] {
            field.frame=R(x:x,y:42,width:56,height:23);field.alignment = .center
            field.target=self;field.action=#selector(refresh)
            NotificationCenter.default.addObserver(self,selector:#selector(refresh),name:NSControl.textDidChangeNotification,object:field)
            view.addSubview(field)
        }
        detail.frame=R(x:274,y:45,width:196,height:18);detail.textColor = .secondaryLabelColor
        view.addSubview(detail)
        label("Frame rate:",8,8,98)
        for n in Movie.rates {rate.addItem(withTitle:n==60 ? "60 fps · plays everywhere":"\(n) fps · smoother, for \(n) Hz screens");rate.lastItem?.tag=n}
        if !rate.selectItem(withTag:UserDefaults.standard.integer(forKey:"ExportRate")) {rate.selectItem(at:0)}
        view.addSubview(rate)
        // An active loop area is the likely target. Otherwise export everything.
        menu.selectItem(withTag:p.cycle==nil ? 0:1)
        fill(p.cycle);refresh()
    }
    private func fill(_ a:LoopArea?){
        first.stringValue=String(Int((a?.start ?? 0)/4)+1)
        last.stringValue=String(Int(ceil((a?.end ?? project.length)/4)))
    }
    @objc func choose(){
        let tag=menu.selectedTag()
        if tag<2 {fill(tag==1 ? project.loopArea:nil)}
        refresh()
        if tag==2 {view.window?.makeFirstResponder(first)}
    }
    @objc func refresh(){
        let custom=menu.selectedTag()==2
        first.isEnabled=custom;last.isEnabled=custom
        guard let r=range else{detail.stringValue="Choose bars 1–\(project.bars)";return}
        let seconds=(r.upperBound-r.lowerBound)*60/project.tempo
        detail.stringValue=seconds<60 ? String(format:"%.1f seconds",seconds):String(format:"%d:%02d",Int(seconds)/60,Int(seconds)%60)
    }
    var fps:Int {rate.selectedTag()}
    // Beats, or nil when the typed bars do not fit the song.
    var range:ClosedRange<Double>? {
        switch menu.selectedTag() {
        case 0:return 0...project.length
        case 1:return project.loopArea.map{$0.start...$0.end}
        default:
            func bar(_ f:NSTextField)->Int? {Int(f.stringValue.trimmingCharacters(in:.whitespaces))}
            guard let a=bar(first),let b=bar(last),a>=1,b>=a,b<=project.bars else{return nil}
            return Double(a-1)*4...min(project.length,Double(b)*4)
        }
    }
    func panel(_ sender:Any,validate url:URL)throws {
        if range==nil {throw Problem("Choose a first and last bar between 1 and \(project.bars).")}
    }
}

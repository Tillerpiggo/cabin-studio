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
extension Editor {
    func clearLoopArea(){
        guard p.loopArea != nil else{message("There is no loop area · Drag along the bar numbers to make one");return}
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
    // Every how many bars there is room for a number.
    func barInterval(_ piano:Bool)->Int {
        let bar=4*(piano ? rollScale:beatScale)
        var n=1
        while Double(n)*bar<(piano ? 42:55) {n*=2}
        return n
    }
    // Bars are "3", and the beats inside them "3.2" where there is room.
    func barNumbers(_ bar:R,_ piano:Bool,_ area:ClosedRange<Double>,_ ink:Int?=nil){
        let scale=piano ? rollScale:beatScale,start=piano ? rollStart:viewStart,every=barInterval(piano)
        let from=max(area.lowerBound,start),to=min(area.upperBound,start+bar.width/scale)
        guard to>from else{return}
        for beat in stride(from:Int(ceil(from-1e-6)),to:Int(ceil(to-1e-6)),by:1) where beat%4==0 ? beat/4%every==0:scale>60 {
            let x=bar.minX+(Double(beat)-start)*scale+5,whole=beat%4==0,name=whole ? "\(beat/4+1)":"\(beat/4+1).\(beat%4+1)"
            // Clear of the grip at the start of a loop.
            let left=ink != nil && Double(beat)-area.lowerBound<0.01 ? x+4:x
            if left+Double(name.count)*7<bar.minX+(area.upperBound-start)*scale && x<bar.maxX-20 {
                text(name,left,bar.midY,(piano ? 10.5:11.5)-(whole ? 0:1),ink ?? (whole ? white:dim),whole ? .semibold:.medium,0,true)
            }
        }
    }
    // A loop is a solid strip behind the bar numbers, with a grip at each end.
    func drawLoopBar(_ bar:R,_ piano:Bool){
        guard let a=p.loopArea else{return}
        let start=piano ? rollStart:viewStart,scale=piano ? rollScale:beatScale
        let whole=R(x:bar.minX+(a.start-start)*scale,y:bar.minY,width:a.length*scale,height:bar.height),area=whole.intersection(bar)
        guard !area.isEmpty else{return}
        box(area,a.on ? mix(loopTint(piano),ground,hot(area) ? 0:0.1):dim,4,a.on ? 1:0.45)
        for grip in [whole.minX+4,whole.maxX-5.5] where area.width>20 && grip>=area.minX && grip<area.maxX {box(R(x:grip,y:bar.minY+4,width:1.5,height:bar.height-8),ground,0.75,0.6)}
        if a.on {barNumbers(bar,piano,a.start...a.end,ground)}
        if !piano && picked == .loop {outline(area,white,4,0.9,1.5)}
        // While the music is being copied, the place it comes from stays marked.
        if copying,let from=cycleBase {
            let old=R(x:bar.minX+(from.start-start)*scale,y:bar.minY,width:from.length*scale,height:bar.height).intersection(bar)
            if !old.isEmpty {box(old,violet,3,0.18);outline(old,violet,3,0.9)}
        }
    }
    // In the piano roll the loop has the color of the blocks there.
    func loopTint(_ piano:Bool)->Int {piano ? accentColor:violet}
    func drawLoopArea(_ y:Double,_ ruler:Double,_ base:Double,_ piano:Bool=false){
        guard let a=p.loopArea else{return}
        let start=piano ? rollStart:viewStart,scale=piano ? rollScale:beatScale
        let x=timelineX+(a.start-start)*scale
        let grid=R(x:timelineX,y:y,width:timelineWidth,height:base-y)
        let rect=R(x:x,y:y,width:a.length*scale,height:base-y).intersection(grid)
        guard !rect.isEmpty else{return}
        let tint=a.on ? loopTint(piano):dim,head=piano ? Self.rollNumbers:Self.numbers
        box(R(x:rect.minX,y:y+head,width:rect.width,height:ruler-head),tint,0,a.on ? 0.14:0.08)
        if a.on {box(R(x:rect.minX,y:y+ruler,width:rect.width,height:base-y-ruler),tint,0,0.05)}
        for edge in [x,x+a.length*scale] where edge>=grid.minX && edge<=grid.maxX {
            box(R(x:edge-0.75,y:y+head,width:1.5,height:base-y-head),tint,0,a.on ? 0.75:0.35)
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

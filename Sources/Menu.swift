import AppKit

// One row of a menu. A row with children opens a submenu. A row that has
// neither children nor an action is a heading, or only dim when it is not
// enabled, and MenuItem.line is a divider.
// A row with both runs its action on a click and shows its children on hover.
struct MenuItem {
    enum Art {case symbol(String),instrument(Int),effect(Int),color(Int),model(String)}
    var title:String,detail:String?,art:Art?,shortcut:String?
    var on=false,enabled=true
    var children=[MenuItem]()
    var action:Action?
    static let line=MenuItem("")
    init(_ title:String,_ detail:String?=nil,art:Art?=nil,shortcut:String?=nil,on:Bool=false,enabled:Bool=true,children:[MenuItem]=[],_ action:Action?=nil) {
        self.title=title;self.detail=detail;self.art=art;self.shortcut=shortcut
        self.on=on;self.enabled=enabled;self.children=children;self.action=action
    }
    var isLine:Bool {title.isEmpty}
    var isHeading:Bool {!title.isEmpty && enabled && action==nil && children.isEmpty}
    var usable:Bool {enabled && !title.isEmpty && !isHeading}
    // Instruments and effects to choose from say what they do on a second line.
    var tall:Bool {
        guard detail != nil,action != nil,let art else{return false}
        switch art {case .instrument,.effect,.model:return true;default:return false}
    }
    var height:Double {isLine ? 9:isHeading ? 25:tall ? 48:27}
}
extension Array where Element==MenuItem {
    // Every row that does something, with the names of the menus around it.
    func leaves(_ path:[String]=[])->[(item:MenuItem,path:[String])] {
        filter(\.usable).flatMap{i in (i.action==nil ? []:[(i,path)])+i.children.leaves(path+[i.title])}
    }
    // Drops dividers that ended up first, last or doubled, at every level.
    var tidy:[MenuItem] {
        var out=[MenuItem]()
        for var i in self where !(i.isLine && out.last?.isLine ?? true) {
            if !i.children.isEmpty {i.children=i.children.tidy}
            out.append(i)
        }
        if out.last?.isLine==true {out.removeLast()}
        return out
    }
}

// How well a name fits what was typed: 0 is best and nil is not at all. Words
// that are not in the name can be anywhere in the text about it.
func fits(_ typed:String,_ name:String,_ about:[String])->Int? {
    let q=typed.lowercased().trimmingCharacters(in:.whitespaces),t=name.lowercased()
    if t.hasPrefix(q) {return 0}
    if t.split(whereSeparator:{!$0.isLetter && !$0.isNumber}).contains(where:{$0.hasPrefix(q)}) {return 1}
    if t.contains(q) {return 2}
    let all=([t]+about).joined(separator:" ").lowercased().split(whereSeparator:{!$0.isLetter && !$0.isNumber})
    return q.split(separator:" ").allSatisfy{w in all.contains{$0.hasPrefix(w)}} ? 3:nil
}

// One open level.
final class MenuPanel:NSPanel {
    override var canBecomeKey:Bool {false}
    override var canBecomeMain:Bool {false}
    let view:MenuView
    init(_ view:MenuView) {
        self.view=view
        super.init(contentRect:view.bounds,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        isReleasedWhenClosed=false;isOpaque=false;backgroundColor = .clear;hasShadow=true
        level = .popUpMenu;hidesOnDeactivate=true;animationBehavior = .none
        collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle,.transient]
        appearance=NSAppearance(named:.darkAqua);contentView=view
    }
}
private func breadth(_ s:String,_ size:Double,_ weight:NSFont.Weight = .medium)->Double {
    ceil((s as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:size,weight:weight)]).width)
}
final class MenuView:NSView {
    static let pad=6.0,field=36.0
    unowned let editor:Editor
    private(set) var items=[MenuItem](),rows=[R]()
    // The row under the pointer or the arrow keys, and the row whose submenu is open.
    var lit:Int? {didSet{if lit != oldValue {needsDisplay=true}}}
    var open:Int? {didSet{if open != oldValue {needsDisplay=true}}}
    var offset=0.0 {didSet{if offset != oldValue {needsDisplay=true}}}
    // What is being typed. nil when this menu has no search row.
    var query:String? {didSet{needsDisplay=true}}
    private var marks=0.0,arts=0.0,keys=0.0,letters=false,full=0.0,size=NSSize.zero
    var tracked:Action?
    init(_ editor:Editor,_ items:[MenuItem],_ query:String?) {
        self.editor=editor;self.query=query
        super.init(frame:.zero)
        wantsLayer=true
        show(items)
    }
    required init?(coder:NSCoder) {nil}
    override var isFlipped:Bool {true}
    var head:Double {query==nil ? 0:Self.field}
    // The size this menu would like to have.
    var ideal:NSSize {NSSize(width:size.width,height:full+head+2*Self.pad)}
    func show(_ list:[MenuItem],_ atLeast:Double=0) {
        items=list;lit=nil;open=nil;offset=0
        marks=list.contains{$0.on} ? 18:0
        arts=list.contains(where:\.tall) ? 47:list.contains{$0.art != nil} ? 25:0
        let hints=list.compactMap(\.shortcut)
        keys=hints.map{breadth($0,11.5)}.max() ?? 0;letters=hints.allSatisfy{$0.count==1}
        var words=0.0,tail=0.0
        for i in list where !i.isLine {
            let title=i.isHeading ? Double(i.title.count)*6-marks-arts:breadth(i.title,12.5,i.tall ? .semibold:.medium)
            words=max(words,title,i.tall ? breadth(i.detail!,11):0)
            tail=max(tail,(i.children.isEmpty ? 0:16)+(i.shortcut==nil ? 0:keys+16)+(i.tall ? 0:i.detail.map{breadth($0,11)+18} ?? 0))
        }
        size.width=ceil(clamp(2*Self.pad+20+marks+arts+words+tail,max(176,atLeast),372))
        var y=0.0
        rows=list.map{i in defer{y+=i.height};return R(x:Self.pad,y:y,width:size.width-2*Self.pad,height:i.height)}
        full=y;needsDisplay=true
    }
    // Where row `i` is now, in this view.
    func place(_ i:Int)->R {rows[i].offsetBy(dx:0,dy:Self.pad+head-offset)}
    private var port:R {R(x:0,y:head+Self.pad,width:bounds.width,height:max(0,bounds.height-head-2*Self.pad))}
    var reach:Double {max(0,full-port.height)}
    func row(_ at:P)->Int? {
        guard port.contains(at) else{return nil}
        return rows.indices.first{items[$0].usable && place($0).contains(at)}
    }
    func reveal(_ i:Int) {
        // The heading above the first row comes along.
        let r=rows[i],top=items[..<i].contains(where:\.usable) ? r.minY:0
        if top<offset {offset=top}
        if r.maxY-offset>port.height {offset=min(reach,r.maxY-port.height)}
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect:.zero,options:[.activeAlways,.mouseMoved,.mouseEnteredAndExited,.inVisibleRect],owner:self))
    }
    override func mouseMoved(with e:NSEvent) {editor.activeMenu?.moved(NSEvent.mouseLocation)}
    override func mouseExited(with e:NSEvent) {editor.activeMenu?.moved(NSEvent.mouseLocation)}
    override func draw(_ dirty:NSRect) {
        let ctx=NSGraphicsContext.current!.cgContext,w=Double(bounds.width)
        box(bounds,0x1b1d26,10);outline(bounds,0x3c4050,10)
        if let query {
            let f=R(x:Self.pad+1,y:Self.pad+1,width:w-2*Self.pad-2,height:27)
            box(f,ground,6)
            symbol("magnifyingglass",f.minX+14,f.midY,11,query.isEmpty ? dim:white)
            if query.isEmpty {text("Type to search",f.minX+26,f.midY,12,dim)}
            else {
                let long=min(breadth(query,12.5),f.width-44)
                text(query,f.minX+26,f.midY,12.5,white,.medium,0,false,f.width-40)
                box(R(x:f.minX+28+long,y:f.midY-7,width:1.5,height:14),violet)
            }
        }
        let window=port
        ctx.saveGState();ctx.clip(to:window)
        for (i,item) in items.enumerated() {
            let r=place(i)
            guard r.maxY>window.minY,r.minY<window.maxY else{continue}
            if item.isLine {box(R(x:r.minX+8,y:r.midY-0.5,width:r.width-16,height:1),0x343744);continue}
            if item.isHeading {text(item.title.uppercased(),r.minX+10,r.midY+2,9.5,dim,.bold,0,true,r.width-20);continue}
            row(item,r,i==lit,i==open)
        }
        ctx.restoreGState()
        // More rows above or below fade out under a small arrow.
        for up in [true,false] where up ? offset>0.5:offset<reach-0.5 {
            let y=up ? window.minY:window.maxY-22
            let g=CGGradient(colorsSpace:rgbSpace,colors:[rgb(0x1b1d26),rgb(0x1b1d26,0)] as CFArray,locations:[0.35,1])!
            ctx.saveGState();ctx.clip(to:R(x:1,y:y,width:w-2,height:22))
            ctx.drawLinearGradient(g,start:P(x:0,y:up ? y:y+22),end:P(x:0,y:up ? y+22:y),options:[]);ctx.restoreGState()
            symbol(up ? "chevron.up":"chevron.down",w/2,up ? y+6:y+16,9,soft)
        }
    }
    private func row(_ item:MenuItem,_ r:R,_ lit:Bool,_ open:Bool) {
        if lit {box(r,violet,6,0.22)}else if open {box(r,0x2b2e3b,6)}
        let able=item.enabled,c=able ? white:0x646979,quiet=lit ? soft:able ? dim:0x555a68
        var x=r.minX+10
        if marks>0 {if item.on {symbol("checkmark",x+4,r.midY,10,violet)};x+=marks}
        if arts>0 {
            if let art=item.art {picture(art,P(x:x+(arts-(arts>30 ? 11:9))/2,y:r.midY),item.tall,able)}
            x+=arts
        }
        let end=r.maxX-10-(item.children.isEmpty ? 0:16)
        if !item.children.isEmpty {symbol("chevron.right",r.maxX-12,r.midY,8,lit ? white:able ? soft:0x555a68)}
        // Single letters stand in the middle of their column.
        if let s=item.shortcut {text(s,letters ? end-keys/2:end,r.midY,11.5,quiet,.medium,letters ? 0.5:1)}
        if item.tall {
            text(item.title,x,r.midY-8,12.5,c,.semibold,0,false,end-x)
            text(item.detail!,x,r.midY+8.5,11,quiet,.medium,0,false,end-x)
        }else{
            text(item.title,x,r.midY,12.5,c,.medium,0,false,end-x)
            if let d=item.detail {text(d,end-(item.shortcut==nil ? 0:keys+16),r.midY,11,quiet,.medium,1)}
        }
    }
    private func picture(_ art:MenuItem.Art,_ at:P,_ tall:Bool,_ able:Bool) {
        let n=tall ? 36.0:18,r=R(x:at.x-n/2,y:at.y-n/2,width:n,height:n),radius=tall ? 7.0:4
        switch art {
        case .symbol(let name):symbol(name,at.x,at.y,12.5,able ? soft:0x555a68)
        case .instrument(let i):
            if editor.thumbs.indices.contains(i) {
                editor.thumbnail(i,r,radius)
                outline(r,white,radius,0.10)
            }else{box(r,button,radius);symbol("sparkles",at.x,at.y,tall ? 15:9,soft)}
        case .effect(let i):
            let c=tones[fxKinds.indices.contains(i) ? fxKinds[i].color:4]
            box(r,c,radius,0.16);outline(r,c,radius,0.38)
            symbol(fxKinds.indices.contains(i) ? fxKinds[i].icon:"sparkles",at.x,at.y,tall ? 15:9.5,c)
        case .model(let id):
            if let image=editor.modelThumb(id) {editor.thumbnail(image,"model "+id,r,radius);outline(r,white,radius,0.10)}
            else{box(r,button,radius);symbol("shippingbox",at.x,at.y,tall ? 15:9,soft)}
        case .color(let c):
            // A small number is one of the track colors. Any other is the color itself.
            let c=tones.indices.contains(c) ? tones[c]:c
            box(R(x:at.x-5.5,y:at.y-5.5,width:11,height:11),c,5.5)
            outline(R(x:at.x-5.5,y:at.y-5.5,width:11,height:11),white,5.5,0.25)
        }
    }
    // VoiceOver reads the rows and can press them.
    final class Cell:NSAccessibilityElement {
        var press:Action?
        override func accessibilityPerformPress()->Bool {press?();return press != nil}
    }
    override func isAccessibilityElement()->Bool {true}
    override func accessibilityRole()->NSAccessibility.Role? {.menu}
    override func accessibilityChildren()->[Any]? {
        items.indices.filter{!items[$0].isLine}.map{i in
            let c=Cell(),item=items[i]
            c.setAccessibilityRole(.menuItem);c.setAccessibilityParent(self);c.setAccessibilityEnabled(item.usable)
            c.setAccessibilityLabel(item.title+(item.detail.map{", "+$0} ?? "")+(item.on ? ", on":""))
            c.setAccessibilityFrameInParentSpace(place(i))
            if item.usable {c.press={[weak self] in self?.editor.activeMenu?.press(self!,i)}}
            return c
        }
    }
}

// An open menu and its submenus. Nothing blocks while it is open: the song
// plays on, and one event monitor hands it every key and click until it closes.
final class StudioMenu {
    unowned let editor:Editor
    let items:[MenuItem]
    private(set) var panels=[MenuPanel]()
    private(set) var query=""
    // The tests place menus on a screen of their own and never show them.
    static var room:R?
    static var hidden=CommandLine.arguments.contains("--screens")
    private let room:R,start:P,corner:P,flips:Bool
    private var focus=0,trail=[P](),timer:Timer?,monitors=[Any](),watch=[NSObjectProtocol](),still=[NSWindow]()
    // The button that opened the menu is still down, so letting go can choose.
    private var fresh:Bool,draining=false
    // The search row shows from the start in long menus. Anywhere else it
    // appears with the first letter.
    private let long:Bool

    init(_ editor:Editor,_ items:[MenuItem],_ corner:P,_ pointer:P,_ fresh:Bool,_ flips:Bool,_ search:Bool=false) {
        self.editor=editor;self.items=items;long=search || items.filter(\.usable).count>=14;self.corner=corner;start=pointer;self.fresh=fresh;self.flips=flips
        let screen=NSScreen.screens.first{$0.frame.contains(corner)} ?? NSScreen.main
        room=(Self.room ?? screen?.visibleFrame ?? R(x:0,y:0,width:1440,height:900)).insetBy(dx:8,dy:8)
        let view=MenuView(editor,items,long ? "":nil)
        add(view,frame(view,corner,flips))
    }
    // The top left corner goes to `at`. A menu at the pointer opens upwards when
    // there is no room below, and every menu stays on the screen.
    private func frame(_ view:MenuView,_ at:P,_ flips:Bool)->R {
        let want=view.ideal,h=min(want.height,room.height)
        var y=at.y-h
        if y<room.minY,flips,at.y+h<=room.maxY {y=at.y}
        return R(x:clamp(at.x,room.minX,max(room.minX,room.maxX-want.width)),y:clamp(y,room.minY,max(room.minY,room.maxY-h)),width:want.width,height:h)
    }
    private func add(_ view:MenuView,_ frame:R) {
        view.frame=R(origin:.zero,size:frame.size)
        let panel=MenuPanel(view)
        panel.setFrame(frame,display:false)
        panels.append(panel)
        if !Self.hidden {panel.orderFrontRegardless()}
    }
    // Submenus open beside their row, on the side that has room.
    @discardableResult private func expand(_ k:Int,_ i:Int)->MenuView? {
        let parent=panels[k],view=parent.view
        guard view.items.indices.contains(i),view.items[i].enabled,!view.items[i].children.isEmpty else{return nil}
        if view.open==i,panels.count>k+1 {return panels[k+1].view}
        trim(k+1)
        let child=MenuView(editor,view.items[i].children,nil),want=child.ideal
        let r=view.place(i),top=parent.frame.maxY-r.minY+MenuView.pad
        var x=parent.frame.maxX-4
        // Once a menu had to open to the left, the next ones follow it.
        let left=k>0 && parent.frame.minX<panels[k-1].frame.minX
        if x+want.width>room.maxX || left && parent.frame.minX-want.width+4>=room.minX {x=parent.frame.minX-want.width+4}
        if x<room.minX {x=clamp(parent.frame.maxX-4,room.minX,max(room.minX,room.maxX-want.width))}
        view.open=i;view.lit=i
        add(child,frame(child,P(x:x,y:top),false))
        return child
    }
    // Keeps the first `count` levels.
    private func trim(_ count:Int) {
        while panels.count>count {panels.removeLast().orderOut(nil)}
        panels.last?.view.open=nil
        focus=min(focus,panels.count-1)
    }
    private func later(_ wait:Double,_ action:@escaping Action) {
        timer?.invalidate()
        let t=Timer(timeInterval:wait,repeats:false){_ in action()}
        RunLoop.main.add(t,forMode:.common);timer=t
    }

    // MARK: Pointer
    private func over(_ at:P)->Int? {panels.lastIndex{$0.frame.contains(at)}}
    private func spot(_ k:Int,_ at:P)->Int? {
        let f=panels[k].frame
        return panels[k].view.row(P(x:at.x-f.minX,y:f.maxY-at.y))
    }
    // On the way to an open submenu the pointer crosses other rows. They wait
    // while it stays inside the triangle that ends at the submenu's near edge.
    private func heading(_ at:P,_ f:R)->Bool {
        guard let from=trail.first else{return false}
        let edge=f.midX>from.x ? f.minX:f.maxX,far=abs(edge-from.x),near=abs(edge-at.x)
        guard near<far-1 else{return false}
        let t=(far-near)/far
        return at.y<=from.y+(f.maxY+12-from.y)*t && at.y>=from.y+(f.minY-12-from.y)*t
    }
    func moved(_ at:P) {
        guard at != trail.last else{return}
        // Coming back from a submenu starts a new way.
        if let last=trail.last,over(last) != over(at) {trail=[]}
        let waits=over(at).map{k in panels.count>k+1 && panels[k].view.open != spot(k,at) && heading(at,panels[k+1].frame)} ?? false
        trail.append(at);if trail.count>4 {trail.removeFirst()}
        if waits {later(0.24){[weak self] in self?.settle(at)}}else{settle(at)}
        if fresh,hypot(at.x-start.x,at.y-start.y)<5 {return}
        glide(at)
    }
    private func settle(_ at:P) {
        guard let k=over(at) else{
            // Off the menu. Only the way to an open submenu stays lit.
            timer?.invalidate()
            if let v=panels.last?.view {v.lit=v.open}
            return
        }
        let view=panels[k].view,i=spot(k,at)
        focus=k
        for panel in panels[..<k] {panel.view.lit=nil}
        if i==nil {view.lit=view.open;return}
        if view.lit==i && (view.open==i || view.items[i!].children.isEmpty && view.open==nil) {return}
        view.lit=i
        if view.open != nil && view.open != i {trim(k+1);view.lit=i}
        if view.items[i!].children.isEmpty {timer?.invalidate()}
        else {later(0.1){[weak self] in guard let self,self.panels.count>k,self.panels[k].view===view,view.lit==i else{return};self.expand(k,i!)}}
    }
    // The ends of a long menu scroll while the pointer rests on them.
    private func glide(_ at:P) {
        guard let k=over(at) else{return}
        let view=panels[k].view,f=panels[k].frame,y=f.maxY-at.y,top=MenuView.pad+view.head
        let by=y>top-4 && y<top+18 && view.offset>0 ? -5.0:y>f.height-MenuView.pad-18 && view.offset<view.reach ? 5:0
        guard by != 0 else{return}
        later(1.0/60){[weak self] in
            guard let self,self.trail.last==at,self.panels.count>k,self.panels[k].view===view else{return}
            view.offset=clamp(view.offset+by,0,view.reach);view.lit=self.spot(k,at);self.glide(at)
        }
    }
    func scroll(_ at:P,_ by:Double) {
        guard let k=over(at) else{return}
        let view=panels[k].view
        guard view.reach>0 else{return}
        trim(k+1);view.offset=clamp(view.offset-by,0,view.reach);view.lit=spot(k,at)
    }
    // A press on a row: a submenu opens at once, anything else happens.
    func press(_ view:MenuView,_ i:Int) {
        guard let k=panels.firstIndex(where:{$0.view===view}),view.items.indices.contains(i),view.items[i].usable else{return}
        if view.items[i].action==nil {expand(k,i);return}
        choose(view.items[i])
    }
    private func choose(_ item:MenuItem) {
        guard item.enabled,let action=item.action else{return}
        close()
        // After this event, because an action can open a dialog.
        RunLoop.main.perform(inModes:[.common]){action()}
    }

    // MARK: Keys
    private func step(_ by:Int) {
        let view=panels[focus].view,list=view.items.indices.filter{view.items[$0].usable}
        guard !list.isEmpty else{return}
        let at=(view.lit ?? view.open).flatMap{list.firstIndex(of:$0)}
        let first=by>0 ? 0:list.count-1,next=list[at.map{(i:Int)->Int in (i+by+list.count)%list.count} ?? first]
        trim(focus+1);view.lit=next;view.reveal(next)
    }
    private func enter(_ inside:Bool) {
        let view=panels[focus].view
        guard let i=view.lit else{if inside {step(1)};return}
        if !inside,view.items[i].action != nil {choose(view.items[i]);return}
        guard let child=expand(focus,i) else{return}
        view.lit=nil;focus+=1
        if let first=child.items.firstIndex(where:\.usable) {child.lit=first}
    }
    func search(_ value:String) {
        guard let panel=panels.first else{return}
        trim(1);timer?.invalidate()
        let view=panel.view,top=panel.frame.maxY
        query=value
        if value.isEmpty {view.query=long ? "":nil;view.show(items)}
        else {
            view.query=value
            let found=matches(value)
            view.show(found.isEmpty ? [MenuItem("No match")]:found,panel.frame.width)
            view.lit=found.isEmpty ? nil:0
        }
        var f=frame(view,corner,flips)
        // The search row stays where it is while the list under it changes.
        if !value.isEmpty {
            f.size.height=min(view.ideal.height,max(180,top-room.minY))
            f.origin=P(x:panel.frame.minX,y:top-f.height)
        }
        view.frame=R(origin:.zero,size:f.size);panel.setFrame(f,display:!Self.hidden)
        panel.invalidateShadow()
    }
    // Rows from every level whose words match, best first.
    private func matches(_ value:String)->[MenuItem] {
        items.leaves().compactMap{f in fits(value,f.item.title,[f.item.detail ?? ""]+f.path).map{(f,$0)}}.enumerated()
            .sorted{($0.element.1,$0.offset)<($1.element.1,$1.offset)}.prefix(40).map{_,m in
                var item=m.0.item
                // A plain row says which menu it comes from.
                if !item.tall {item.detail=m.0.path.last ?? item.detail}
                return item
            }
    }
    private func key(_ e:NSEvent)->NSEvent? {
        // A shortcut means what it always means.
        if e.modifierFlags.contains(.command) {close();return e}
        switch e.keyCode {
        case 53:if query.isEmpty {close()}else{search("")}
        case 125:step(1)
        case 126:step(-1)
        case 124:enter(true)
        case 123 where focus>0:
            let parent=panels[focus-1].view
            parent.lit=parent.open;trim(focus)
        case 36,76:enter(false)
        case 49 where query.isEmpty:enter(false)
        case 115,116:trim(focus+1);panels[focus].view.lit=nil;step(1)
        case 119,121:trim(focus+1);panels[focus].view.lit=nil;step(-1)
        case 51:if !query.isEmpty {search(String(query.dropLast()))}
        default:
            guard let s=e.characters,!s.isEmpty,!e.modifierFlags.contains(.control),
                  s.unicodeScalars.allSatisfy({$0.value>=32 && $0.value != 127 && !(0xf700...0xf8ff).contains($0.value)}) else{break}
            search(query+s)
        }
        return nil
    }

    // MARK: Events
    func listen() {
        // The windows below would still turn the pointer into a resize arrow.
        NSCursor.arrow.set()
        still=NSApp.windows.filter(\.areCursorRectsEnabled);still.forEach{$0.disableCursorRects()}
        let all:NSEvent.EventTypeMask=[.keyDown,.leftMouseDown,.rightMouseDown,.otherMouseDown,.leftMouseUp,.rightMouseUp,.leftMouseDragged,.rightMouseDragged,.mouseMoved,.scrollWheel,.magnify]
        if let m=NSEvent.addLocalMonitorForEvents(matching:all,handler:{[self] in handle($0)}) {monitors.append(m)}
        if let m=NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown],handler:{[weak self] _ in self?.close()}) {monitors.append(m)}
        for name in [NSApplication.didResignActiveNotification,NSMenu.didBeginTrackingNotification,NSWindow.willCloseNotification] {
            watch.append(NotificationCenter.default.addObserver(forName:name,object:nil,queue:.main){[weak self] n in
                if !(n.object is MenuPanel) {self?.close()}
            })
        }
    }
    // nil means that nobody else gets the event.
    func handle(_ e:NSEvent)->NSEvent? {
        let at=e.window?.convertPoint(toScreen:e.locationInWindow) ?? e.locationInWindow
        if draining {
            // The rest of the click that closed the menu.
            if [.leftMouseDown,.rightMouseDown,.otherMouseDown,.keyDown].contains(e.type) {deaf();return e}
            if [.leftMouseUp,.rightMouseUp].contains(e.type) {deaf()}
            return nil
        }
        switch e.type {
        case .keyDown:return key(e)
        case .mouseMoved,.leftMouseDragged,.rightMouseDragged:moved(at)
        case .scrollWheel:scroll(at,e.scrollingDeltaY*(e.hasPreciseScrollingDeltas ? 1:12))
        case .leftMouseDown,.rightMouseDown,.otherMouseDown:
            fresh=false
            guard let k=over(at) else{draining=true;close();return nil}
            if let i=spot(k,at),panels[k].view.items[i].action==nil {expand(k,i)}
        case .leftMouseUp,.rightMouseUp:
            let first=fresh;fresh=false
            let far=hypot(at.x-start.x,at.y-start.y)>=5
            if !first || far {
                if let k=over(at) {if let i=spot(k,at) {press(panels[k].view,i)}}
                else if first {close()}
            }
            // The view that opened the menu still has to hear the end of its click.
            return first ? e:nil
        default:break
        }
        return nil
    }
    private func deaf() {
        for m in monitors {NSEvent.removeMonitor(m)}
        monitors=[];draining=false
    }
    func close() {
        guard !panels.isEmpty else{return}
        timer?.invalidate();timer=nil
        for w in watch {NotificationCenter.default.removeObserver(w)}
        watch=[]
        for panel in panels.reversed() {panel.orderOut(nil)}
        panels=[]
        still.forEach{$0.enableCursorRects();$0.resetCursorRects()};still=[]
        if !draining {deaf()}
        if editor.activeMenu===self {editor.activeMenu=nil}
        editor.wake()
    }

    // MARK: Tests
    // Rows by title, outermost first, as a reader would find them.
    func find(_ path:[String])->MenuItem? {
        var list=items,found:MenuItem?
        for name in path {
            found=list.first{$0.title==name} ?? list.first{$0.title.hasPrefix(name)}
            guard let found else{return nil}
            list=found.children
        }
        return found
    }
    @discardableResult func open(_ path:[String])->Bool {
        for (k,name) in path.enumerated() {
            let view=panels[k].view
            guard let i=view.items.firstIndex(where:{$0.title==name}) ?? view.items.firstIndex(where:{$0.title.hasPrefix(name)}) else{return false}
            view.reveal(i);view.lit=i
            if view.items[i].children.isEmpty {return k==path.count-1}
            expand(k,i);focus=k
        }
        return true
    }
}
extension Editor {
    // Opens at the event, or at a point of `view`. Without a view that is the editor.
    func showMenu(_ items:[MenuItem],_ event:NSEvent?=nil,_ view:NSView?=nil,_ at:P = .zero,search:Bool=false) {
        activeMenu?.close()
        let list=items.tidy,host=view ?? self
        guard !list.isEmpty,let window=host.window ?? self.window else{return}
        func screen(_ p:P)->P {window.convertPoint(toScreen:p)}
        let pointer=event.map{screen($0.locationInWindow)} ?? (StudioMenu.hidden ? screen(host.convert(at,to:nil)):NSEvent.mouseLocation)
        let corner=event==nil ? screen(host.convert(P(x:at.x,y:at.y+3),to:nil)):P(x:pointer.x+1,y:pointer.y+3)
        let m=StudioMenu(self,list,corner,pointer,!StudioMenu.hidden && NSEvent.pressedMouseButtons != 0,event != nil,search)
        activeMenu=m
        if !StudioMenu.hidden {m.listen()}
    }
    // The pointer may have gone anywhere while the menu had it.
    func wake() {
        guard let window,!StudioMenu.hidden else{return}
        let previous=pointer
        pointer=convert(window.mouseLocationOutsideOfEventStream,from:nil);refreshHover(previous)
        for panel in plugins.values {panel.view.needsDisplay=true}
        mixerPanel?.board.needsDisplay=true
    }
    // Chooses a row of the open menu by its titles, outermost first. The tests
    // use it in place of a mouse.
    @discardableResult func pick(_ path:String...)->Bool {
        guard let item=activeMenu?.find(path),item.usable,let action=item.action else{return false}
        activeMenu?.close();action();return true
    }
    func menuRow(_ path:String...)->MenuItem? {activeMenu?.find(path)}
}

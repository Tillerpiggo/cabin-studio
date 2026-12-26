import AppKit

// The library on the left. Instruments and effects sit in groups that open and
// close, below a search field, in a list that scrolls. A click loads an
// instrument on the selected track, and a drag adds a track with it.
struct Shelves {
    var query="",lit=0,offset=[0.0,0.0]
    // The scroll that is under way began over the library.
    var grabbed=false
    // Groups opened or closed by hand, by tab and name. Any other group is open
    // while it holds the instrument of the selected track.
    var open=CommandLine.arguments.contains("--screens") ? [:]:UserDefaults.standard.dictionary(forKey:"LibraryGroups") as? [String:Bool] ?? [:]
    var field:NSTextField?,keys:ShelfKeys?
    fileprivate var shown:Int?
}
// Keys of the search field that do more than type.
final class ShelfKeys:NSObject,NSTextFieldDelegate {
    unowned let editor:Editor
    init(_ editor:Editor) {self.editor=editor}
    func controlTextDidChange(_ n:Notification) {if let f=n.object as? NSTextField {editor.searchLibrary(f.stringValue)}}
    func controlTextDidEndEditing(_ n:Notification) {editor.endSearch()}
    func control(_ c:NSControl,textView:NSTextView,doCommandBy s:Selector)->Bool {
        switch s {
        case #selector(NSResponder.cancelOperation(_:)):editor.searchLibrary("");editor.endSearch()
        case #selector(NSResponder.insertNewline(_:)):editor.loadMatch()
        case #selector(NSResponder.moveDown(_:)):editor.stepMatch(1)
        case #selector(NSResponder.moveUp(_:)):editor.stepMatch(-1)
        default:return false
        }
        return true
    }
}
private enum ShelfRow {
    case group(Catalog.Group,Bool),item(Int),note([String])
    var height:Double {
        switch self {case .group:return 30;case .item:return 47;case .note:return 44}
    }
}
extension Editor {
    private var groups:[Catalog.Group] {shelf==0 ? Catalog.visuals:Catalog.effects}
    private var current:Int? {shelf==0 ? p.tracks[stripTrack].instrument:p.tracks[selected].fx}
    private func isOpen(_ g:Catalog.Group)->Bool {
        shelves.open["\(shelf) "+g.name] ?? current.map(g.ids.contains) ?? (g==groups[0])
    }
    private func setOpen(_ g:Catalog.Group,_ on:Bool) {
        shelves.open["\(shelf) "+g.name]=on
        if !CommandLine.arguments.contains("--screens") {UserDefaults.standard.set(shelves.open,forKey:"LibraryGroups")}
    }
    // What the search finds, best first. It also knows the names of the pads.
    var shelfMatches:[Int] {
        groups.flatMap{g in g.ids.compactMap{i -> (Int,Int)? in
            let words=shelf==0 ? [Catalog.about(i),families[i],g.name]+Track.visual(i).effectNames.dropLast():[Catalog.about(effect:i),fxKinds[i].family,g.name]+fxKinds[i].actions.dropLast()
            return fits(shelves.query,shelf==0 ? instruments[i]:fxKinds[i].name,words).map{(i,$0)}
        }}.enumerated().sorted{($0.element.1,$0.offset)<($1.element.1,$1.offset)}.map(\.element.0)
    }
    private var shelfRows:[ShelfRow] {
        if !shelves.query.isEmpty {
            let found=shelfMatches
            return found.isEmpty ? [.note(["Nothing matches.",shelf==0 ? "Effects have their own tab.":"Instruments have their own tab."])]:found.map{.item($0)}
        }
        let list=groups.flatMap{g -> [ShelfRow] in
            let open=isOpen(g)
            return [.group(g,open)]+(open ? g.ids.map{.item($0)}:[])
        }
        return shelf==0 ? list:list+[.note(["Each effect gets its own MIDI lane","under the instrument it changes."])]
    }
    // A low window gives its height to the list.
    private var snug:Bool {bottom-top<270}
    private var searchRect:R {R(x:10,y:top+(snug ? 34:43),width:side-21,height:snug ? 25:27)}
    private var shelfPort:R {let y=searchRect.maxY+(snug ? 4:7);return R(x:0,y:y,width:side-1,height:max(0,bottom-y))}
    private var shelfReach:Double {max(0,shelfRows.reduce(6){$0+$1.height}-shelfPort.height)}

    func library() {
        menuZones=[]
        box(R(x:0,y:top,width:side,height:bottom-top),panelFill)
        box(R(x:side-1,y:top,width:1,height:bottom-top),border)
        let wide=side-21,part=wide*0.42,y=top+(snug ? 6:10)
        pill(R(x:10,y:y,width:part-3,height:25),"Instruments","Browse instruments",shelf==0){self.showShelf(0)}
        pill(R(x:10+part,y:y,width:wide*0.3-3,height:25),"Effects","Browse effects you play with MIDI",shelf==1){self.showShelf(1)}
        if shelf==0 {
            pill(R(x:10+part+wide*0.3,y:y,width:wide*0.28,height:25),all ? "All tracks":"1 track",all ? "Instruments load on every track · Click for the selected track only":"Instruments load on the selected track · Click to change every track",all,tones[1]){self.all.toggle();self.redraw()}
        }
        searchBox(searchRect)
        // The list follows the selected track to its instrument.
        if shelves.shown != current {shelves.shown=current;if let current {reveal(current)}}
        let port=shelfPort,reach=shelfReach
        shelves.offset[shelf]=clamp(shelves.offset[shelf],0,reach)
        let offset=shelves.offset[shelf],ctx=NSGraphicsContext.current!.cgContext
        ctx.saveGState();ctx.clip(to:port);zoneClip=port
        var line=port.minY-offset,match=0
        for row in shelfRows {
            let r=R(x:8,y:line,width:side-18,height:row.height-2)
            line+=row.height
            if case .item=row {match+=1}
            guard r.maxY>port.minY,r.minY<port.maxY else{continue}
            switch row {
            case .group(let g,let open):header(g,open,r,hot(r.intersection(port)))
            case .item(let i):item(i,r,hot(r.intersection(port)),shelves.field != nil && !shelves.query.isEmpty && match-1==shelves.lit)
            case .note(let lines):for (j,s) in lines.enumerated() {text(s,r.minX+9,r.minY+14+Double(j)*15,11,dim,.medium,0,false,r.width-12)}
            }
        }
        ctx.restoreGState();zoneClip=nil
        for up in [true,false] where up ? offset>0.5:offset<reach-0.5 {
            art(R(x:0,y:up ? port.minY:port.maxY-16,width:side-1,height:16),[2,up ? 1:0]) {ctx,r in
                let g=CGGradient(colorsSpace:rgbSpace,colors:[rgb(panelFill),rgb(panelFill,0)] as CFArray,locations:[0,1])!
                ctx.clip(to:r)
                ctx.drawLinearGradient(g,start:P(x:0,y:up ? r.minY:r.maxY),end:P(x:0,y:up ? r.maxY:r.minY),options:[])
            }
        }
        if hot(R(x:0,y:top,width:side-4,height:bottom-top)),reach>0 {
            let long=port.height-10,size=max(22,long*port.height/(port.height+reach))
            box(R(x:side-7,y:port.minY+5+(long-size)*offset/reach,width:3,height:size),dim,1.5,0.55)
        }
    }
    private func searchBox(_ f:R) {
        let typing=shelves.field != nil,empty=shelves.query.isEmpty
        box(f,ground,7)
        outline(f,typing ? violet:white,7,typing ? 0.7:hot(f) ? 0.16:0.06)
        symbol("magnifyingglass",f.minX+14,f.midY,11,empty && !typing ? dim:soft)
        if let field=shelves.field {if field.frame != fieldRect {field.frame=fieldRect}}
        else {text(empty ? shelfPrompt:shelves.query,f.minX+27,f.midY,12,empty ? dim:white,.medium,0,false,f.width-52)}
        tap(f,"Search by name, look or pad  ·  Return loads the first match"){self.startSearch()}
        if !empty {icon("xmark",f.maxX-14,f.midY,"Clear the search",dim,nil,20){self.searchLibrary("");self.endSearch()}}
    }
    // A closed group shows what is inside in miniature.
    private func header(_ g:Catalog.Group,_ open:Bool,_ r:R,_ hover:Bool) {
        if hover {box(r,button,7)}
        let here=current.map(g.ids.contains) ?? false
        symbol(open ? "chevron.down":"chevron.right",r.minX+11,r.midY,8,hover ? white:dim)
        text(g.name,r.minX+22,r.midY,12,open || here || hover ? white:soft,.semibold)
        if open {text("\(g.ids.count)",r.maxX-9,r.midY,10.5,dim,.medium,1)}else{
            let room=r.width-150,n=min(g.ids.count,Int(room/21)+1)
            // The one in use is always among them.
            var list=Array(g.ids.prefix(n))
            if let current,here,!list.contains(current),n>0 {list[n-1]=current}
            for (j,i) in list.enumerated() {
                let a=R(x:r.maxX-9-18-Double(list.count-1-j)*21,y:r.midY-9,width:18,height:18)
                if shelf==0 {thumbnail(i,a,4)}else{
                    let c=tones[fxKinds[i].color]
                    box(a,c,4,0.16);symbol(fxKinds[i].icon,a.midX,a.midY,9,c)
                }
                if i==current {outline(a.insetBy(dx:-1.5,dy:-1.5),violet,5,0.9,1)}else{outline(a,white,4,0.10)}
            }
        }
        let names=g.ids.map{shelf==0 ? instruments[$0]:fxKinds[$0].name}.joined(separator:", ")
        tap(r,(open ? "Close ":"Open ")+g.name+"  ·  "+names){self.setOpen(g,!open);self.redraw()}
    }
    private func item(_ i:Int,_ r:R,_ hover:Bool,_ lit:Bool) {
        let fx=shelf==1,r0=stripTrack,name=fx ? fxKinds[i].name:instruments[i]
        let on = !fx && (all ? p.tracks.allSatisfy{$0.isFX || $0.gone==true || $0.instrument==i}:p.tracks[r0].instrument==i)
        if on {box(r,violet,8,hover ? 0.17:0.115);outline(r,violet,8,0.42)}
        else if hover || lit {box(r,button,8)}
        if lit {outline(r,violet,8,0.7)}
        let n=side<240 ? 34.0:37,art=R(x:r.minX+7,y:r.midY-n/2,width:n,height:n),x=art.maxX+10,plus=hover ? 26.0:6
        if fx {
            let c=tones[fxKinds[i].color]
            box(art,c,8,0.16);outline(art,c,8,0.36);symbol(fxKinds[i].icon,art.midX,art.midY,15,c)
        }else{thumbnail(i,art,7);outline(art,white,7,on ? 0.3:0.10)}
        text(name,x,r.midY-8,12.5,white,.semibold,0,false,r.maxX-x-plus)
        text(fx ? Catalog.about(effect:i):Catalog.about(i),x,r.midY+8.5,10.5,on ? soft:dim,.medium,0,false,r.maxX-x-6)
        // A click loads. A drag carries the item to the tracks.
        if fx {source(r,"Insert \(name) on \(p.tracks[r0].name)  ·  Drag onto any track",Carry(kind:i,effect:true))}
        else {source(r,(i==riftID && all ? "Rift · Visual only · Adds a track that warps everything else on stage":i==masqueID && all ? "Masque · Visual only · Adds a track of dancing masks that restyle everything else on stage":i==chromaID && all ? "Chroma · Visual only · Adds a track that colors the others, or the whole stage":(i>=helixID ? name+" · Visual only · Load on ":"Load \(name) on ")+(all ? "all tracks":p.tracks[r0].name))+"  ·  Drag to add a track",Carry(kind:i,effect:false))}
        if hover {
            // Beside the name, so the line below keeps its full width.
            let b=R(x:r.maxX-25,y:r.midY-19,width:20,height:20),over=b.contains(pointer) && !fx
            _=hot(b)
            if over {box(b,white,6,0.16)}
            symbol("plus",b.midX,b.midY,11,over || on ? white:soft)
            if !fx {tap(b,"Add \(name) as a new track"){self.addAtEnd(i)}}
        }
        let area=zoneClip.map{r.intersection($0)} ?? r
        menuZones.append((area,{e in self.showMenu(self.shelfMenu(i),e,self)}))
    }
    private func shelfMenu(_ i:Int)->[MenuItem] {
        let r=stripTrack
        if shelf==1 {
            let on=p.tracks[selected].isFX ? selected:r
            return [MenuItem("Insert on \(p.tracks[r].name)",art:.effect(i)){self.addEffect(i,on:on)},
                    MenuItem("Insert with Preset",art:.symbol("slider.horizontal.3"),children:Track.effect(i,on:UUID()).factory.map{d in MenuItem(d.name){self.addEffect(i,on:on,preset:d.state)}})]
        }
        return [MenuItem("Load on \(p.tracks[r].name)",art:.instrument(i)){self.load(i,on:r)},
                MenuItem("Load on All Tracks",art:.symbol("square.stack.3d.up")){let was=self.all;self.all=true;self.choose(i);self.all=was},.line,
                MenuItem("Add as New Track",art:.symbol("plus.rectangle")){self.addAtEnd(i)}]
    }

    // MARK: Moving around
    func showShelf(_ tab:Int) {
        shelf=tab;shelves.lit=0;shelves.shown=nil
        shelves.field?.placeholderAttributedString=shelfHint
        redraw()
    }
    // Scrolls a row into view when its group is open.
    private func reveal(_ i:Int) {
        var y=0.0,above=0.0
        for row in shelfRows {
            if case .item(i)=row {
                let port=shelfPort.height,o=shelves.offset[shelf]
                // The name of the group comes along when there is room for both.
                shelves.offset[shelf]=clamp(o,min(y+row.height+8-port,above),above)
                return
            }
            if case .group=row {above=y}
            y+=row.height
            if case .item=row,y-above+row.height+8>shelfPort.height {above=y}
        }
    }
    // Opens whatever hides an item, and scrolls to it.
    func showInLibrary(_ i:Int,effect:Bool=false) {
        shelf=effect ? 1:0;shelves.query=""
        if let g=groups.first(where:{$0.ids.contains(i)}),!isOpen(g) {setOpen(g,true)}
        shelves.shown=current;reveal(i);redraw()
    }
    // A scroll belongs to the pane where it began, with all of its inertia.
    func scrollLibrary(_ e:NSEvent,_ pt:P)->Bool {
        if e.phase.contains(.began) || e.phase.isEmpty && e.momentumPhase.isEmpty {
            shelves.grabbed = !perform && !tracksOnly && pt.x<side && pt.y>=top && pt.y<bottom
        }
        guard shelves.grabbed,!perform,!tracksOnly else{return false}
        let to=clamp(shelves.offset[shelf]-e.scrollingDeltaY*(e.hasPreciseScrollingDeltas ? 1:16),0,shelfReach)
        if to != shelves.offset[shelf],carry==nil {shelves.offset[shelf]=to;repaint(.top)}
        return true
    }

    // MARK: Search
    private var shelfPrompt:String {shelf==0 ? "Search instruments":"Search effects"}
    private var shelfHint:NSAttributedString {
        NSAttributedString(string:shelfPrompt,attributes:[.font:NSFont.systemFont(ofSize:12,weight:.medium),.foregroundColor:ink(dim)])
    }
    private var fieldRect:R {let f=searchRect;return R(x:f.minX+25,y:f.midY-8,width:f.width-50,height:16)}
    func startSearch() {
        guard shelves.field==nil else{return}
        finishRename()
        let f=NSTextField(frame:fieldRect)
        f.stringValue=shelves.query;f.font = .systemFont(ofSize:12,weight:.medium);f.textColor=ink(white)
        f.isBordered=false;f.drawsBackground=false;f.focusRingType = .none
        f.usesSingleLineMode=true;f.cell?.isScrollable=true;f.cell?.wraps=false
        f.placeholderAttributedString=shelfHint
        let keys=ShelfKeys(self)
        f.delegate=keys;addSubview(f);f.wantsLayer=true;f.layer?.zPosition=50
        shelves.field=f;shelves.keys=keys;shelves.lit=0
        window?.makeFirstResponder(f);redraw()
    }
    func searchLibrary(_ value:String) {
        shelves.query=value.trimmingCharacters(in:.whitespaces);shelves.lit=0;shelves.offset[shelf]=0;shelves.shown=nil
        repaint(.top)
    }
    // Leaves the words where they are, so the list stays filtered.
    func endSearch() {
        guard let f=shelves.field else{redraw();return}
        shelves.field=nil;shelves.keys=nil
        f.delegate=nil;f.removeFromSuperview()
        window?.makeFirstResponder(self);redraw()
    }
    func stepMatch(_ by:Int) {
        let n=shelfMatches.count
        guard !shelves.query.isEmpty,n>0 else{return}
        shelves.lit=(shelves.lit+by+n)%n;reveal(shelfMatches[shelves.lit]);repaint(.top)
    }
    func loadMatch() {
        let found=shelfMatches
        guard !shelves.query.isEmpty,found.indices.contains(shelves.lit) else{endSearch();return}
        let i=found[shelves.lit]
        endSearch()
        if shelf==1 {addEffect(i,on:selected)}else{choose(i)}
    }
}

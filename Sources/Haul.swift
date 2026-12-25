import AppKit

// Tracks, stacks and effects on their way to another place. The track list,
// the slots of a channel strip and the library all ask the same question,
// where would this land, so the line on screen always tells the truth.
struct Haul {
    var rows:[Node],ids:[UUID?],effects:Bool,copy=false
    // The slots or the list it was picked up from.
    weak var board:NSView?
}
enum Landing:Equatable {
    // Between two rows: the folder, the row it goes before, and the line that shows it.
    case gap(UUID?,Node?,line:Double,depth:Int)
    // On a row: into a stack, into a new stack with a track, or in place of its instrument.
    case into(UUID),join(Int),swap(Int)
    // Among the effects of a track, before one of them or last. Without a line the whole row is meant.
    case insert(Int,Int?,line:Double?,depth:Int)
    // The same between the slots of a channel strip.
    case slot(Int,Int?,R)
}

extension Editor {
    func rowTop(_ i:Int)->Double {laneStart+(Double(i)-stripOffset)*arrangementRow}
    // The first row below one and everything that belongs to it.
    private func after(_ head:Int)->Int {
        var next=head+1
        while next<strips.count,strips[next].depth>strips[head].depth {next+=1}
        return next
    }
    func rowLanding(_ pt:P,_ moving:[Node]=[],copy:Bool=false,swap:Bool=false)->Landing? {
        guard !perform,pt.x>=0,pt.x<width else{return nil}
        let end=Landing.gap(nil,nil,line:rowTop(strips.count),depth:0)
        guard arranging else{return pt.y>=bottom && pt.y<height-26 ? end:nil}
        guard pt.y>=laneStart,pt.y<dockY else{return nil}
        guard let i=rowAt(pt) else{return end}
        // Automation and effects stand for their track.
        var n=strips[i].node
        if let r=strips[i].track,let host=p.hostIndex(r) {n = .lane(host)}
        guard let head=strips.firstIndex(where:{$0.node==n && $0.parameter==nil}) else{return nil}
        // Nothing moves onto itself or into itself. A copy goes right under its original.
        if let own=moving.first(where:{m in m==n || p.lineage(n).contains{m == .stack($0)}}) {
            guard copy,let i=strips.firstIndex(where:{$0.node==own && $0.parameter==nil}) else{return nil}
            let kids=p.children(p.parent(own)),at=(kids.firstIndex(of:own) ?? kids.count-1)+1
            return .gap(p.parent(own),at<kids.count ? kids[at]:nil,line:rowTop(after(i)),depth:strips[i].depth)
        }
        var folder=p.parent(n),depth=strips[head].depth
        let u=i==head ? (pt.y-rowTop(i))/arrangementRow:1
        if u<0.25 {return .gap(folder,n,line:rowTop(head),depth:depth)}
        switch n {
        case .stack(let id):
            if u<=0.75 {return .into(id)}
            if !folded.contains(id) {return .gap(id,p.children(id).first,line:rowTop(head+1),depth:depth+1)}
        case .lane(let r):if u<=0.75 {return swap ? .swap(r):.join(r)}
        }
        // Below the last row of a stack, the pointer left of its rail means outside.
        while let id=folder,p.children(id).last==n,pt.x<nestX(depth) {n = .stack(id);folder=p.parent(n);depth-=1}
        let kids=p.children(folder),at=(kids.firstIndex(of:n) ?? kids.count-1)+1
        return .gap(folder,at<kids.count ? kids[at]:nil,line:rowTop(after(head)),depth:depth)
    }
    func takesQuietly(_ host:Int)->Bool {p.tracks[host].midi != nil && p.tracks[host].instrument != riftID && p.tracks[host].instrument != masqueID}
    // A moved effect goes above or below the one under the pointer. One from
    // the library goes after it, unless the pointer is at its upper edge.
    func effectLanding(_ pt:P,_ split:Double)->Landing? {
        guard !perform,pt.x>=0,pt.x<width,let i=rowAt(pt),let r=strips[i].track else{return nil}
        let host=p.hostIndex(r) ?? r,rack=p.rack(host)
        guard takesQuietly(host),let head=strips.firstIndex(where:{$0.track==r && $0.parameter==nil}) else{return nil}
        let depth=strips[head].depth,u=i==head ? (pt.y-rowTop(i))/arrangementRow:1
        if let k=rack.firstIndex(of:r) {
            if u<split {return .insert(host,r,line:rowTop(head),depth:depth)}
            return .insert(host,k+1<rack.count ? rack[k+1]:nil,line:rowTop(after(head)),depth:depth)
        }
        // The lower edge of an instrument is the top of its effects, when they are in view.
        if u>0.75,let first=strips.firstIndex(where:{$0.track==rack.first && $0.parameter==nil}) {
            return .insert(host,rack[0],line:rowTop(first),depth:depth+1)
        }
        return .insert(host,nil,line:nil,depth:depth)
    }
    // The slots of one strip are a column. Below the last is the end of its rack.
    func slotLanding(_ board:Board)->Landing? {
        if board===self && (tracksOnly || perform) {return nil}
        let pt=board.pointer,column=board.slotRects.filter{pt.x>$0.rect.minX-8 && pt.x<$0.rect.maxX+8}
        guard let over=column.min(by:{abs($0.rect.midY-pt.y)<abs($1.rect.midY-pt.y)}),
              pt.y>over.rect.minY-8,pt.y<over.rect.maxY+34,p.tracks.indices.contains(over.lane) else{return nil}
        let host=p.hostIndex(over.lane) ?? over.lane,rack=p.rack(host)
        guard takesQuietly(host) else{return nil}
        func line(_ y:Double)->R {R(x:over.rect.minX,y:y-1.5,width:over.rect.width,height:3)}
        guard let k=rack.firstIndex(of:over.lane) else{
            let first=column.first{$0.lane==rack.first}?.rect
            return .slot(host,rack.first,line(first.map{$0.minY-1.5} ?? over.rect.maxY+2))
        }
        if pt.y<over.rect.midY {return .slot(host,over.lane,line(over.rect.minY-1.5))}
        return .slot(host,k+1<rack.count ? rack[k+1]:nil,line(over.rect.maxY+1.5))
    }
    // Where the thing in hand would go right now.
    var landing:Landing? {
        if let h=haul {
            if !h.effects {return rowLanding(pointer,h.rows,copy:h.copy)}
            if let board=h.board as? Board,board !== self {return slotLanding(board)}
            return slotLanding(self) ?? effectLanding(pointer,0.5)
        }
        guard let c=carry,c.moved else{return nil}
        return c.effect ? slotLanding(self) ?? effectLanding(pointer,0.25):rowLanding(pointer,swap:true)
    }
    var haul:Haul? {get {direct.haul} set {direct.haul=newValue}}

    // MARK: Moving
    // The second half of a press on a row or a slot: pulling it away.
    func pull(_ n:Node,_ pt:P,_ from:P,_ board:Board) {
        if haul==nil {
            guard hypot(pt.x-from.x,pt.y-from.y)>=4 else{return}
            // Effects live in racks and tracks in folders. A mixed choice moves
            // the kind that was grabbed.
            let kind=isEffect(n),rows=isPicked(n) ? chosenRows.filter{isEffect($0)==kind}:[n]
            direct.alone=nil
            let up=rows.isEmpty ? [n]:rows
            haul=Haul(rows:up,ids:up.map(rowID),effects:kind,board:board)
        }
        haul?.copy=board.option
        showCard()
    }
    // Another edit, a paste for example, can take away what is in hand.
    func checkHaul() {
        guard let h=haul else{return}
        let same=zip(h.rows,h.ids).allSatisfy{n,id in
            if case .stack(let g)=n {return p.group(g) != nil}
            return rowID(n)==id
        }
        if !same {dropHaul()}
    }
    func dropHaul() {haul=nil;drag=nil;hideCard();mixerPanel?.board.needsDisplay=true;redraw()}
    func finishHaul() {
        guard let h=haul else{return}
        let spot=landing
        dropHaul()
        if let spot {settle(h.rows,h.copy,spot)}
        else{message(h.effects ? "Drop an effect on a track or between its effects":"Drop it between two rows, on a stack or on a track")}
    }
    func settle(_ rows:[Node],_ copy:Bool,_ spot:Landing) {
        var q=p,open:UUID?,said=""
        let moved=copy ? rows.map{q.clone($0)}:rows,title=rowTitle(rows)
        switch spot {
        case .gap(let folder,let mark,_,_):q.place(moved,in:folder,before:mark)
        case .into(let id):q.place(moved,in:id,before:nil);open=id;said=" into "+(p.group(id)?.name ?? "the stack")
        case .join(let r):q.makeStack([.lane(r)]+moved,name:q.stackName);said=" into a stack with "+p.tracks[r].name
        case .insert(let host,let mark,_,_),.slot(let host,let mark,_):
            q.rack(moved.compactMap{n in if case .lane(let i)=n {return i};return nil},on:host,before:mark)
            open=p.tracks[host].midi?.id;said=" onto "+p.tracks[host].name
        case .swap:return
        }
        if q==p {redraw();return}
        if let open {folded.remove(open)}
        change{$0=q}
        if copy {showCopies(moved)}else{pickRows(Set(moved.compactMap(rowID)));if case .lane(let r)=moved[0] {ensureRow(r)}}
        message((copy ? "Copied ":"Moved ")+title+said+" · ⌘Z to undo")
    }
    // One row, dropped at a point of the track list.
    func finishDrop(_ from:Node,at point:P) {
        guard let spot=isEffect(from) ? effectLanding(point,0.5):rowLanding(point,[from]) else{redraw();return}
        settle([from],false,spot)
    }

    // MARK: What the drag shows
    // Rows on their way out are dimmed. The originals of a copy stay as they are.
    func leaving(_ n:Node)->Bool {
        guard let h=haul,!h.copy else{return false}
        var up=[n]
        if case .lane(let r)=n,let host=p.hostIndex(r) {up.append(.lane(host))}
        return (up+p.lineage(n).map(Node.stack)).contains{h.rows.contains($0)}
    }
    func drawLanding(_ base:Double) {
        guard let spot=landing else{return}
        func ring(_ i:Int?) {
            guard let i,strips.indices.contains(i) else{return}
            let x=nestX(strips[i].depth),top=max(laneStart,rowTop(i)),area=R(x:x,y:top,width:width-22-x,height:min(base,rowTop(i)+arrangementRow-3)-top)
            guard area.height>0 else{return}
            box(area,violet,5,0.10);outline(area,violet,5,1,2)
        }
        func line(_ y:Double,_ depth:Int) {
            let x=nestX(depth),y=clamp(y-2,laneStart,base-3)
            box(R(x:x,y:y-1,width:width-22-x,height:3),violet,1.5)
            box(R(x:x-4,y:y-4,width:9,height:9),violet,4.5)
        }
        switch spot {
        case .gap(_,_,let y,let depth):line(y,depth)
        case .into(let id):ring(strips.firstIndex{$0.group==id})
        case .join(let r),.swap(let r):ring(strips.firstIndex{$0.track==r && $0.parameter==nil})
        case .insert(let host,_,let y,let depth):if let y {line(y,depth)}else{ring(strips.firstIndex{$0.track==host && $0.parameter==nil})}
        case .slot:break
        }
    }
    // What letting go would do, in the words of the card under the pointer.
    func landingNote(_ spot:Landing?)->String {
        let copy=haul?.copy==true
        func say(_ s:String)->String {copy ? "Copy · "+s:s}
        switch spot {
        case .none:return haul?.effects==true || carry?.effect==true ? "Drop it on a track":"Drop it on the tracks"
        case .gap:return carry != nil ? "New track":copy ? "Copy here":"Move here"
        case .into(let id):return say("Into "+(p.group(id)?.name ?? "stack"))
        case .join(let r):return say("Stack with "+p.tracks[r].name)
        case .swap(let r):return (p.tracks[r].instrument==carry?.kind ? "Already plays ":"Replaces ")+p.tracks[r].instrumentName
        case .insert(let host,_,_,_),.slot(let host,_,_):return say("On "+p.tracks[host].name)
        }
    }
    private var cardRect:R {
        let size=NSSize(width:190,height:48)
        return R(origin:P(x:clamp(pointer.x+12,4,width-size.width-4),y:clamp(pointer.y+10,4,height-size.height-4)),size:size)
    }
    // An icon, a name, and what would happen. The plus is a copy.
    func drawCard(_ r:R) {
        box(r,button,8);outline(r,violet,8,0.8)
        let art=R(x:r.minX+7,y:r.minY+7,width:34,height:34)
        func badge(_ name:String,_ tint:Int) {box(art,tint,6,0.18);symbol(name,art.midX,art.midY,15,tint)}
        var name=""
        if let c=carry {
            if c.effect {badge(fxKinds[c.kind].icon,tones[fxKinds[c.kind].color])}else{thumbnail(c.kind,art,5)}
            name=c.effect ? fxKinds[c.kind].name:instruments[c.kind]
        }else if let h=haul {
            name=rowTitle(h.rows)
            switch h.rows[0] {
            case .stack:badge("folder.fill",violet)
            case .lane(let i):
                let tr=p.tracks[i]
                if let kind=tr.kind {badge(kind.icon,tones[tr.color])}else{thumbnail(tr.instrument,art,5)}
            }
            if h.rows.count>1 {
                let b=R(x:art.maxX-9,y:art.minY-4,width:17,height:15)
                box(b,violet,7);text("\(h.rows.count)",b.midX,b.midY,10,ground,.bold,0.5,true)
            }
        }
        let x=art.maxX+10,room=r.maxX-x-(haul?.copy==true ? 26:8)
        text(name,x,r.midY-8,12.5,white,.semibold,0,false,room)
        text(landingNote(landing),x,r.midY+9,10.5,landing==nil ? dim:soft,.medium,0,false,room)
        if haul?.copy==true {
            box(R(x:r.maxX-24,y:r.midY-8,width:16,height:16),tones[2],8)
            symbol("plus",r.maxX-16,r.midY,9,ground)
        }
    }
    func showCard() {
        guard haul != nil || carry?.moved==true else{return}
        let g=display.ghost,r=cardRect,spot=landing
        // The windows of the mixer and the devices draw their own.
        guard haul?.board==nil || haul?.board===self else{g.isHidden=true;return}
        let key="\(landingNote(spot))|\(haul?.copy==true)"
        CATransaction.begin();CATransaction.setDisableActions(true)
        if g.contents==nil || key != direct.card {
            direct.card=key
            g.contents=plate(R(origin:.zero,size:r.size),button){drawCard(R(origin:.zero,size:r.size))}?.image
            g.cornerRadius=8;g.masksToBounds=true
        }
        g.frame=convertToLayer(r);g.isHidden=false
        g.opacity=spot==nil ? 0.6:0.96
        CATransaction.commit()
    }
    func hideCard() {display.ghost.isHidden=true;display.ghost.contents=nil;direct.card=""}
    func printCard() {if haul?.board===self || carry?.moved==true {drawCard(cardRect)}}
    // Holding a row near the end of a long list brings the next ones.
    func scrollHaul(_ seconds:Double) {
        guard arranging,haul != nil && haul?.board===self || carry?.moved==true,now-dragStart>0.17 else{return}
        let grid=trackGrid,y=pointer.y
        guard y>grid.minY-26,y<grid.maxY+40 else{return}
        let edge=y>grid.maxY-16 ? y-grid.maxY+16:min(0,y-grid.minY-16),old=stripOffset
        guard edge != 0 else{return}
        positionTracks(old+seconds*clamp(edge*0.5,-14,14))
        if old != stripOffset {showCard();refreshTimeline()}
    }
}
extension Board {
    // The line between two slots, and the card of a window that has no layer for it.
    func drawSlotLanding() {
        let e=desk
        guard e.haul==nil ? self===e && e.carry?.moved==true:e.haul?.board===self else{return}
        if case .slot(_,_,let line)=e.landing {box(line,violet,1.5)}
        if self !== e {
            let size=NSSize(width:190,height:48)
            e.drawCard(R(origin:P(x:clamp(pointer.x+12,4,max(4,bounds.width-size.width-4)),y:clamp(pointer.y+10,4,max(4,bounds.height-size.height-4))),size:size))
        }
    }
}

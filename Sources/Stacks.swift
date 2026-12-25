import AppKit

// The arrangement tree controls routing and visual order. The three original
// voice indices stay fixed for the sample mixer, score and Rush renderer.
struct Stack:Codable,Equatable {
    var id=UUID()
    var name:String, parent:UUID?, order:Double
    var mute=false,solo=false
}
enum Node:Hashable {
    case lane(Int), stack(UUID)
}
struct Strip {
    let node:Node,depth:Int
    var parameter:String?=nil
    var track:Int? {if case .lane(let i)=node{return i};return nil}
    var group:UUID? {if case .stack(let id)=node{return id};return nil}
}
let parameters=["Height","Weight","Bounce","Travel","Level"]
extension Track {
    func parameterTitle(_ key:String)->String {
        if instrument==riftID {return ["Height":"Force","Weight":"Color","Bounce":"Spring","Travel":"Reach"][key] ?? "Mix"}
        if instrument==masqueID {return ["Height":"Punch","Weight":"Detail","Bounce":"Drift","Travel":"Carry"][key] ?? "Mix"}
        if key=="Level" {return kind?.labels[4] ?? key}
        if let kind,let i=parameters.firstIndex(of:key) {return kind.labels[i]}
        if oneShape,let i=parameters.firstIndex(of:key) {return ["Size",instrument==popID ? "Count":"Detail","Motion","Spread"][i]}
        if instrument==passageID,let i=parameters.firstIndex(of:key) {return ["Size","Weight","Speed","Twist"][i]}
        if instrument==murmurID,let i=parameters.firstIndex(of:key) {return ["Size","Grain","Motion","Silk"][i]}
        if instrument==loomID,let i=parameters.firstIndex(of:key) {return ["Size","Weight","Threads","Bow"][i]}
        if instrument==rosetteID,let i=parameters.firstIndex(of:key) {return ["Size","Nib","Drift","Lace"][i]}
        if visualFX,let i=parameters.firstIndex(of:key) {return ["Depth","Width","Speed","Spacing"][i]}
        if instrument==8,let i=parameters.firstIndex(of:key) {return bassLabels[i]}
        if instrument==7,let i=parameters.firstIndex(of:key) {return ["Force","Light","Wind","Decay"][i]}
        if instrument==6,let i=parameters.firstIndex(of:key) {return ["Radius","Grain","Swirl","Decay"][i]}
        return key
    }
    func points(_ name:String)->[Int:Double] {
        name=="Height" ? envelope:curves?[name] ?? [:]
    }
    mutating func setPoint(_ name:String,_ key:Int,_ value:Double?){
        if name=="Height" {envelope[key]=value;return}
        if curves==nil {curves=[:]}
        curves?[name,default:[:]][key]=value
    }
    // Track level with its automation, for the sound.
    func level(_ beat:Double)->Double {curves?["Level"]==nil ? volume:min(1,volume*value(beat,"Level"))}
    func animated(_ beat:Double)->Track {
        guard curves != nil else{return self}
        var copy=self
        copy.width*=value(beat,"Weight")
        copy.drive=min(1.5,drive*value(beat,"Bounce"))
        copy.gap=min(1.5,gap*value(beat,"Travel"))
        copy.volume=min(1,volume*value(beat,"Level"))
        return copy
    }
}
// A header panel. Only the corners at the edge of a stack are rounded.
private func slab(_ r:R,_ topLeft:Double,_ right:(Double,Double),_ bottomLeft:Double)->CGPath {
    let path=CGMutablePath(),limit=min(r.width,r.height)/2
    path.move(to:P(x:r.minX,y:r.midY))
    for (corner,next,radius) in [
        (P(x:r.minX,y:r.minY),P(x:r.maxX,y:r.minY),topLeft),
        (P(x:r.maxX,y:r.minY),P(x:r.maxX,y:r.maxY),right.0),
        (P(x:r.maxX,y:r.maxY),P(x:r.minX,y:r.maxY),right.1),
        (P(x:r.minX,y:r.maxY),P(x:r.minX,y:r.midY),bottomLeft)] {
        path.addArc(tangent1End:corner,tangent2End:next,radius:min(radius,limit))
    }
    path.closeSubpath()
    return path
}
extension Project {
    var groups:[Stack] {stacks ?? []}
    func group(_ id:UUID)->Stack? {groups.first{$0.id==id}}
    func parent(_ n:Node)->UUID? {
        switch n {case .lane(let i):return hostIndex(i).map{tracks[$0].parent} ?? tracks[i].parent;case .stack(let id):return group(id)?.parent}
    }
    func order(_ n:Node)->Double {
        switch n {case .lane(let i):return tracks[i].laneOrder ?? Double(i);case .stack(let id):return group(id)?.order ?? 0}
    }
    func lineage(_ n:Node)->[UUID] {
        var chain=[UUID](),next=parent(n)
        while let id=next,!chain.contains(id) {
            chain.append(id);next=group(id)?.parent
        }
        return chain
    }
    func children(_ id:UUID?)->[Node] {
        let nodes=tracks.indices.filter{tracks[$0].host==nil && tracks[$0].parent==id}.map{Node.lane($0)} + groups.filter{$0.parent==id}.map{Node.stack($0.id)}
        return nodes.sorted{order($0)<order($1)}
    }
    func members(_ id:UUID)->[Int] {
        var inside:Set<UUID>=[id]
        for g in groups where lineage(.stack(g.id)).contains(id) {inside.insert(g.id)}
        return tracks.indices.filter{parent(.lane($0)).map(inside.contains) ?? false}
    }
    func rows(_ folded:Set<UUID>,_ controls:Set<Int>)->[Strip] {
        var out=[Strip]()
        func curves(_ r:Int,_ depth:Int) {
            guard controls.contains(r) else{return}
            for key in parameters where key=="Height" || tracks[r].curves?[key] != nil {
                out.append(Strip(node:.lane(r),depth:depth+1,parameter:key))
            }
        }
        func append(_ id:UUID?,_ depth:Int){
            for n in children(id) {
                out.append(Strip(node:n,depth:depth))
                switch n {
                case .lane(let r):
                    curves(r,depth)
                    // Effects sit under the instrument they process.
                    if let id=tracks[r].midi?.id,!folded.contains(id) {
                        for i in rack(r) {out.append(Strip(node:.lane(i),depth:depth+1));curves(i,depth+1)}
                    }
                case .stack(let uuid):
                    if !folded.contains(uuid){append(uuid,depth+1)}
                }
            }
        }
        append(nil,0)
        return out
    }
    mutating func place(_ n:Node,in folder:UUID?,at index:Int=Int.max){
        if let folder, n == .stack(folder) || lineage(.stack(folder)).map(Node.stack).contains(n) {return}
        let old=parent(n)
        var siblings=children(folder).filter{$0 != n}
        siblings.insert(n,at:clamp(index,0,siblings.count))
        for (j,child) in siblings.enumerated() {
            switch child {
            case .lane(let i):tracks[i].parent=folder;tracks[i].laneOrder=Double(j)
            case .stack(let id):
                if let k=groups.firstIndex(where:{$0.id==id}) {stacks?[k].parent=folder;stacks?[k].order=Double(j)}
            }
        }
        if old != folder {prune()}
    }
    mutating func prune(){
        while let g=groups.first(where:{children($0.id).isEmpty}) {stacks?.removeAll{$0.id==g.id}}
    }
    mutating func makeStack(_ nodes:[Node],name:String){
        guard let first=nodes.first else{return}
        let root=parent(first)
        let fresh=Stack(name:name,parent:root,order:order(first))
        stacks=groups+[fresh]
        for (i,n) in nodes.enumerated(){
            switch n {
            case .lane(let r):tracks[r].parent=fresh.id;tracks[r].laneOrder=Double(i)
            case .stack(let id):
                if let k=groups.firstIndex(where:{$0.id==id}){stacks?[k].parent=fresh.id;stacks?[k].order=Double(i)}
            }
        }
        prune()
    }
    mutating func dissolve(_ id:UUID){
        guard let g=group(id),let i=children(g.parent).firstIndex(of:.stack(id)) else{return}
        for (j,n) in children(id).enumerated(){place(n,in:g.parent,at:i+j)}
        prune()
    }
}

extension Editor {
    var rowCount:Int {arranging ? strips.count:p.tracks.count}
    func rebuildStrips(){
        if !index.keepsRows(p,folded,openControls) {
            strips=p.rows(folded,openControls)
            nesting=p.tracks.indices.map{p.lineage(.lane($0)).count}.max() ?? 0
        }
        positionTracks(Double(trackTop)+trackFraction)
        trackCache=nil;redraw()
    }
    func ensureRow(_ r:Int){
        let slot=arranging ? strips.firstIndex{$0.track==r}:r
        guard let i=slot else{return}
        let count=arranging ? max(1,trackExtent):Double(laneCount)
        positionTracks(clamp(Double(trackTop)+trackFraction,max(0,Double(i+1)-count),Double(i)))
    }
    func newStack(){
        if !arranging {showTracks()}
        let indices=Set(marked.union([selected]))
        let nodes=strips.compactMap{row -> Node? in
            guard let r=row.track,row.parameter==nil,!p.tracks[r].isFX,indices.contains(r) else{return nil}
            return row.node
        }
        if nodes.isEmpty {message("Expand the stack and select a track first");return}
        edit{$0.makeStack(nodes,name:"Stack \($0.groups.count+1)")}
        marked=[];ensureRow(selected)
        message("Drag another track onto the folder to add it · Double-click the stack name to rename")
    }
    func toggleControls(_ r:Int){
        if openControls.contains(r){openControls.remove(r)}else{openControls.insert(r)}
        rebuildStrips()
        if let i=strips.lastIndex(where:{$0.track==r}) {trackTop=max(trackTop,i-laneCount+1)}
    }
    func renameStack(_ id:UUID){
        guard let k=p.groups.firstIndex(where:{$0.id==id}) else{return}
        let a=NSAlert();a.messageText="Rename stack"
        let field=NSTextField(frame:R(x:0,y:0,width:240,height:26));field.stringValue=p.groups[k].name
        a.accessoryView=field;a.window.initialFirstResponder=field
        a.addButton(withTitle:"Rename");a.addButton(withTitle:"Cancel")
        if a.runModal() == .alertFirstButtonReturn && !field.stringValue.isEmpty {
            edit{$0.stacks?[k].name=field.stringValue}
        }
    }
    func rowAt(_ point:P)->Int? {
        guard arranging,point.y>=laneStart,point.y<dockY-21 else{return nil}
        let i=trackTop+Int((point.y-laneStart)/arrangementRow+trackFraction)
        return strips.indices.contains(i) ? i:nil
    }
    func finishDrop(_ from:Node,at point:P) {
        defer{moving=nil;redraw()}
        guard let index=rowAt(point) else{return}
        var target=strips[index].node
        if case .lane(let lane)=from,p.tracks[lane].isFX {
            // An effect can move along its rack or onto another instrument.
            guard let over=strips[index].track,over != lane else{return}
            let host=p.hostIndex(over) ?? over
            let later=(point.y-laneStart)/arrangementRow+trackFraction-Double(index-trackTop)>0.5
            let place=p.rack(host).filter{$0 != lane}.firstIndex(of:over).map{$0+(later ? 1:0)} ?? 0
            moveEffect(lane,to:host,at:place);return
        }
        if let over=strips[index].track,let host=p.hostIndex(over) {target = .lane(host)}
        guard target != from,!p.lineage(target).map(Node.stack).contains(from) else{return}
        let fraction=(point.y-laneStart)/arrangementRow+trackFraction-Double(index-trackTop)
        if fraction<0.25 || fraction>0.75 {
            let root=p.parent(target)
            let siblings=p.children(root).filter{$0 != from}
            guard let i=siblings.firstIndex(of:target) else{return}
            edit{$0.place(from,in:root,at:i+(fraction>0.75 ? 1:0))}
        }else if case .stack(let id)=target {
            folded.remove(id);edit{$0.place(from,in:id)}
        }else {
            edit{$0.makeStack([target,from],name:"Stack \($0.groups.count+1)")}
        }
        marked=[]
    }
    // Left edge of a header panel. Deep trees use narrower steps, so every
    // level stays visible and names keep their room.
    func nestX(_ depth:Int)->Double {16+Double(depth)*min(10,40/Double(max(1,nesting)))}
    // Stacks look like Logic's. The surface of a stack continues down the left
    // of its contents as a rail and each level is a panel inset on that rail.
    // Icons, names and buttons share one column at every depth.
    private func headerPanel(_ i:Int,_ y:Double,_ h:Double,_ tint:Int?){
        let strip=strips[i],depth=strip.depth,right=side-8
        let first=depth==0,last=i+1>=strips.count || strips[i+1].depth==0
        let bottom=last ? y+h-4:y+h
        let ctx=NSGraphicsContext.current!.cgContext
        func fill(_ path:CGPath,_ color:Int,_ alpha:Double=1){
            ctx.addPath(path);ctx.setFillColor(rgb(color,alpha));ctx.fillPath()
        }
        for level in 0..<depth {
            let x=nestX(level)
            let path=slab(R(x:x,y:y,width:right-x,height:bottom-y),0,(0,last ? 5:0),last && level==0 ? 5:0)
            // Automation hangs from its track, so that rail matches the track.
            let lane=strip.parameter != nil && level==depth-1
            fill(path,lane ? button:stackFill)
            if lane,let tint {fill(path,tint,0.16)}
            if level>0 {box(R(x:x-1,y:y,width:1,height:bottom-y),ground,0,0.55)}
        }
        let x=nestX(depth),opens=first || strips[i-1].depth<depth
        let left=opens ? 5.0:0,foot=last && first ? 5.0:0
        if !first {fill(slab(R(x:x-1,y:y-1,width:right-x+1,height:bottom-y+1),left,(0,last ? 5:0),0),ground,0.55)}
        let area=R(x:x,y:y,width:right-x,height:bottom-y)
        let path=slab(area,left,(first ? 5:0,last ? 5:0),foot)
        fill(path,strip.group==nil ? button:stackFill)
        if let tint {
            fill(path,tint,0.16)
            // The next row draws its separator over the last pixel of this one.
            let edge=R(x:x+0.5,y:y+0.5,width:right-x-1,height:bottom-y-(last ? 1:2))
            ctx.addPath(slab(edge,left,(first ? 5:0,last ? 5:0),foot))
            ctx.setStrokeColor(rgb(tint,0.5));ctx.setLineWidth(1);ctx.strokePath()
        }
    }
    func stripHeader(_ index:Int,_ y:Double,_ h:Double){
        let strip=strips[index],n=strip.node, mid=y+(h-4)/2
        let rect=R(x:10,y:y,width:side-18,height:h-4)
        let color=strip.track.map{tones[p.tracks[$0].color]} ?? violet
        let on=strip.track.map{$0==selected || marked.contains($0)} ?? false
        let x=nestX(strip.depth)+9,art=nestX(nesting)+21,label=art+26
        headerPanel(index,y,h,on ? color:nil)
        box(R(x:rect.minX,y:y,width:4,height:rect.height),color,1.5,strip.parameter==nil ? 1:0.45)
        if let param=strip.parameter,let r=strip.track {
            symbol("point.3.connected.trianglepath.dotted",art+10,mid,12,color)
            text(p.tracks[r].parameterTitle(param)+" ×",label,mid,11,soft)
            text(String(format:"%.2f",p.tracks[r].value(pos,param)),side-18,mid,11,color,.medium,1,true)
            tap(rect,"Edit the curve in the timeline · Shift-drag to erase"){self.selectLane(r)}
            return
        }
        zone(rect,"Drag to reorder or stack · Shift-click to select several · Right-click for track options"){pt,first in
            if first {
                if let r=strip.track {
                    if self.shift {self.marked.insert(self.selected);self.marked.insert(r)}else{self.marked=[]}
                    self.selectLane(r)
                    if self.clicks==2 {self.drag=nil;if pt.x>label-4 && pt.x<self.side-98 {self.renameInline(r,R(x:label-4,y:mid-11,width:max(60,self.side-label-94),height:22))}else{self.openDock(r)}}
                }else if let id=strip.group,self.clicks==2 {self.drag=nil;self.renameStack(id)}
            }else if hypot(pt.x-self.origin.x,pt.y-self.origin.y)>4 {self.moving=n}
        }
        let name:String, mute:Bool,solo:Bool
        if let r=strip.track {
            let tr=p.tracks[r]
            name=tr.name;mute=tr.mute;solo=tr.solo
            symbol(openControls.contains(r) ? "chevron.down":"chevron.right",x,mid,9,color)
            tap(R(x:x-10,y:mid-11,width:19,height:22),"Show or hide automation"){self.toggleControls(r)}
            if let kind=tr.kind {
                box(R(x:art,y:mid-10,width:20,height:20),color,4,mute ? 0.08:0.22)
                symbol(kind.icon,art+10,mid,11,mute ? dim:color)
            }else{thumbnail(tr.instrument,R(x:art,y:mid-10,width:20,height:20),4)}
        }else if let id=strip.group,let g=p.group(id) {
            name=g.name;mute=g.mute;solo=g.solo
            symbol(folded.contains(id) ? "chevron.right":"chevron.down",x,mid,10,violet)
            symbol("folder.fill",art+10,mid,13,violet)
            tap(R(x:x-10,y:mid-11,width:art+30-x,height:22),"Collapse or expand \(name)"){
                if self.folded.contains(id){self.folded.remove(id)}else{self.folded.insert(id)}
                self.rebuildStrips()
            }
        }else{return}
        let inserts=strip.track.map{p.tracks[$0].isFX ? 0:p.rack($0).count} ?? 0
        text(name,label,mid,12,color,.semibold,0,false,max(30,side-70-label-(inserts>0 ? 28:0)))
        if inserts>0,let r=strip.track,let id=p.tracks[r].midi?.id {
            let b=R(x:side-95,y:mid-8,width:27,height:16),shut=folded.contains(id)
            box(b,color,4,shut ? 0.10:0.24)
            text("fx\(inserts)",b.midX,mid,9.5,shut ? soft:white,.bold,0.5,true)
            tap(b,shut ? "Show the effects on \(name)":"Hide the effects on \(name)"){
                if shut {self.folded.remove(id)}else{self.folded.insert(id)}
                self.rebuildStrips()
            }
        }
        if let r=strip.track,p.tracks[r].isFX {
            // Effects have a power switch and a window instead of mute and solo.
            icon("power",side-53,mid,(mute ? "Turn on ":"Bypass ")+name,mute ? dim:color,mute ? ground:nil,22){self.edit{$0.tracks[r].mute.toggle()}}
            icon("arrow.up.forward.square",side-28,mid,"Open the \(p.tracks[r].instrumentName) window",soft,nil,22){self.selectLane(r);self.openPlugin(r)}
            return
        }
        for j in 0...1 {
            let active=j==0 ? mute:solo
            let b=R(x:side-64+Double(j*25),y:mid-10,width:22,height:20)
            box(b,active ? (j==0 ? red:tones[5]):ground,4)
            text(j==0 ? "M":"S",b.midX,mid,10,active ? ground:soft,.bold,0.5,true)
            tap(b,(j==0 ? "Mute ":"Solo ")+name){
                self.edit{q in
                    if let r=strip.track {
                        if j==0 {q.tracks[r].mute.toggle()}else{q.tracks[r].solo.toggle()}
                    }else if let k=q.groups.firstIndex(where:{$0.id==strip.group}){
                        if j==0 {q.stacks?[k].mute.toggle()}else{q.stacks?[k].solo.toggle()}
                    }
                }
            }
        }
    }
    override func rightMouseDown(with event:NSEvent) {
        let pt=convert(event.locationInWindow,from:nil)
        guard !perform else{return}
        if pt.y<bottom,!tracksOnly {menuZones.last{$0.rect.contains(pt)}?.open(event);return}
        if rulerMenu(event,pt) {return}
        guard let index=rowAt(pt) else{return}
        let strip=strips[index], n=strip.node
        let menu=NSMenu();stackActions=[]
        func entry(_ name:String,_ action:@escaping Action) {
            let item=menu.addItem(withTitle:name,action:#selector(stackCommand(_:)),keyEquivalent:"")
            item.target=self;item.tag=stackActions.count;stackActions.append(action)
        }
        if let r=strip.track {
            let group=regionKeys
            selectLane(r)
            let t=viewStart+(pt.x-timelineX)/beatScale
            if pt.x>=timelineX,strip.parameter==nil,let c=regionAt(r,t) {
                if group.count>1 && group.contains(RegionKey(r,c)) {
                    regionKeys=group
                    quantizeEntries(entry,pt)
                    entry("Delete \(group.count) Regions"){self.removeRegions()}
                }else{
                    selectRegion(r,c)
                    entry("Split Region Here"){self.splitRegion(r,c,t)}
                    quantizeEntries(entry,pt)
                    if c.repeats {
                        entry("Remove Loops"){self.stopLoop(r,c)}
                        entry("Make Repeats Independent"){self.separateRepeats(r,c)}
                    }
                    entry("Delete Region"){self.removeRegions()}
                }
                menu.addItem(.separator())
            }
            if pt.x>=timelineX,strip.parameter==nil,t<p.length,regionAt(r,t)==nil {
                entry("Create MIDI Region Here"){self.newRegion(r,t)}
            }
            entry("Open in Piano Roll"){self.openDock(r)}
            entry("Open \(p.tracks[r].instrumentName) Window"){self.openPlugin(r)}
            if !p.tracks[r].isFX {for j in fxKinds.indices {entry("Insert \(fxKinds[j].name)"){self.addEffect(j,on:r)}}}
            entry("Rename"){self.renameInline(r)}
            entry("Rename & MIDI Input…"){self.settings()}
            entry(p.tracks[r].isFX ? "Duplicate Effect":"Duplicate Track"){self.duplicateTrack(r)}
            entry("Group Selected Tracks"){self.newStack()}
            menu.addItem(.separator())
            for key in parameters {
                entry("Show \(p.tracks[r].parameterTitle(key)) Automation"){self.showAutomation(r,key)}
            }
            if let key=strip.parameter {
                entry("Clear \(p.tracks[r].parameterTitle(key)) Automation"){
                    self.edit{q in if key=="Height" {q.tracks[r].envelope=[:]}else{q.tracks[r].curves?[key]=nil}}
                }
            }
            if r>=3 {entry(p.tracks[r].isFX ? "Remove Effect":"Delete MIDI Track"){self.removePart()}}
        }else if let id=strip.group {
            entry("Rename Stack…"){self.renameStack(id)}
            entry("Ungroup Stack"){self.edit{$0.dissolve(id)}}
        }
        if let id=p.parent(n),strip.track.map({!p.tracks[$0].isFX}) ?? true {
            entry("Move Out of Stack"){self.edit{q in let outer=q.group(id)?.parent;q.place(n,in:outer)}}
        }
        NSMenu.popUpContextMenu(menu,with:event,for:self)
        stackActions=[]
    }
    @objc func stackCommand(_ item:NSMenuItem){stackActions[item.tag]()}
}

extension Project {
    static func stackedDemo()->Project {
        var q=glassGarden()
        q.name="Afterglow";q.bars=16;q.tempo=120
        for bar in 4..<16 {
            let part=BarSlice(q,bar%4)
            part.paste(&q,bar)
        }
        q.tracks[1].hits=q.tracks[1].hits.filter{$0.key>=32 && $0.key<240}
        q.tracks[2].hits=q.tracks[2].hits.filter{$0.key<112 || $0.key>=128}
        q.tracks[4].midi?.notes.removeAll{$0.start<8 || (24..<(32.0)).contains($0.start) || $0.start>=60}
        q.tracks[3].midi?.notes.removeAll{(16..<24.0).contains($0.start) || $0.start>=56}
        for bar in [3,7,11,15] {
            for k in [10,12,14,15] {q.tracks[1].hits[bar*16+k]=Hit(v:0.42+0.1*Double(k-10))}
        }
        q.tracks[3].envelope=[0:0.6,24:1.45,58:0.8,110:1.7,156:0.52,206:1.5,224:0.6,252:1]
        q.makeStack([.lane(0),.lane(1),.lane(2)],name:"Rhythm")
        q.makeStack([.lane(3),.lane(4)],name:"Light")
        return q
    }
}

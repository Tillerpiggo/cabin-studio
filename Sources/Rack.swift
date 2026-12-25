import AppKit

// Channel strips, insert slots and knobs. The inspector, the mixer and the
// plugin windows are all boards: they share these controls and their gestures.
protocol Board:NSView {
    var desk:Editor {get}
    var shift:Bool {get}
    var option:Bool {get}
    var clicks:Int {get}
    var pointer:P {get}
    var menuZones:[(rect:R,open:(NSEvent)->Void)] {get set}
    var meterSpots:[(rect:R,track:Int?)] {get set}
    func hot(_ r:R)->Bool
    func zone(_ r:R,_ help:String,resizeAt:((P)->Bool)?,_ action:@escaping(P,Bool)->Void)
}
enum Knob:Hashable,Codable {
    case track(UUID,Int),setting(UUID,String),master(Int),pan(UUID)
    // A dial on one level of a Clones rig: the chain, the level and the dial.
    case clone(UUID,Int,Int,Int)
}
let knobPaths:[WritableKeyPath<Track,Double>]=[\.height,\.width,\.drive,\.gap,\.volume]
let knobLimits=[2.0,2,1.5,1.5,1]
let masterPaths:[WritableKeyPath<Project,Double>]=[\.glow,\.spin,\.kit,\.backing]
let masterNames=["Glow","Spin","Kit","Audio"]
let masterHints=["Add soft light around bright shapes","Rotate and crop the whole stage in time","Mix the sequenced drums","Mix the backing audio"]

extension Track {
    func knobTitle(_ j:Int,_ row:Int)->String {
        if j<4 || instrument==riftID || instrument==masqueID {return parameterTitle(parameters[j])}
        if let kind {return kind.labels[4]}
        if instrument==8 {return ["Volume","Intensity","Input"][bassSource]}
        return row<3 || patch>=0 ? "Level":"Intensity"
    }
    func knobHint(_ j:Int,_ row:Int)->String {
        if let kind {return kind.hints[j]}
        switch instrument {
        case riftID:return ["How hard every hit bends the picture","How far colors come apart along a bend","How fast the picture springs back","How much of the stage a hit reaches","Blend with the untouched picture"][j]
        case solidsID:return ["Size of every object","How fine the parts of an object are","How fast objects turn and move inside","Room between the objects of a chord, and gaps between their parts","Brightness"][j]
        case popID:return ["Size of every shape","How many dots, rings or stripes","How fast the shapes step","Room between the shapes of a chord, and thinner ink","Ink density"][j]
        case murmurID:return ["Size of the swarm","Particle size","How fast the swarm turns, flows and changes shape","How far particles stray from the shape, and the length of their wakes","Brightness"][j]
        case passageID:return ["How wide the tunnel is","How heavy the walls and light tubes are","How fast you fly · At 1 a hoop of light passes on every beat","How far the tunnel winds and sways","Brightness"][j]
        case masqueID:return ["How hard patterns jump and overshoot on each step","How fine the patterns are","How much patterns move between steps","How far a pattern carries the picture along with it","Blend with the untouched picture"][j]
        case loomID:return ["Size of the figure","Thread thickness","Number of threads in each corner","How far the edges swing in and out","Thread opacity"][j]
        case rosetteID:return ["Size of every figure","Pen width","How fast finished figures turn","How far the pens fan apart","Ink density"][j]
        case latticeID:return ["Effect sensitivity","Line weight","Motion speed","Spacing of mirrored centers","Visual brightness"][j]
        case helixID:return ["Effect sensitivity","Stack thickness","Spiral speed","Space between arms","Visual brightness"][j]
        case 8:return j<4 ? bassHints[j]:["Bass synth volume","MIDI sensitivity","Audio analysis sensitivity"][bassSource]
        case 7 where j<4:return ["Impact strength","Light emitted on impact","Surface chop","Impact decay"][j]
        case 6 where j<4:return ["Explosion size","Particle size and brightness","Turbulence","Ember lifetime"][j]
        default:return ["Scale each arc’s height and the depth of the other shapes","Adjust tube thickness or stroke weight","Change the acceleration into each hit","Set the opening around the vanishing point",
                        row>=3 ? "Track level for MIDI sound and visuals":"Set this pad’s drum volume"][j]
        }
    }
    func knobDefault(_ j:Int)->Double {kind?.defaults[j] ?? [1,1,1,1,0.88][j]}
}
extension Editor {
    func lane(_ id:UUID)->Int? {p.tracks.firstIndex{$0.midi?.id==id}}
    // The instrument whose strip is on show. An effect belongs to its host's.
    var stripTrack:Int {p.hostIndex(selected) ?? selected}
    func range(_ k:Knob)->ClosedRange<Double> {
        switch k {
        case .track(_,let j):return 0...knobLimits[j]
        case .setting:return 0...8
        case .master:return 0...1
        case .pan:return -1...1
        case .clone(_,_,_,let j):return j==2 ? -1...1:j==1 ? 0.1...2:0...2
        }
    }
    func amount(_ k:Knob)->Double {
        switch k {
        case .track(let id,let j):return lane(id).map{p.tracks[$0][keyPath:knobPaths[j]]} ?? 0
        case .setting(let id,let name):return lane(id).map{p.tracks[$0].setting(name)} ?? 0
        case .master(let j):return p[keyPath:masterPaths[j]]
        case .pan(let id):return lane(id).flatMap{p.tracks[$0].pan} ?? 0
        case .clone(let id,let chain,let k,let j):return lane(id).flatMap{p.tracks[$0].clonePads.level(chain,k)?[keyPath:cloneDials[j]]} ?? (j==2 ? 0:1)
        }
    }
    func standard(_ k:Knob)->Double {
        switch k {
        case .track(let id,let j):return lane(id).map{p.tracks[$0].knobDefault(j)} ?? 1
        case .setting(let id,_):return lane(id).map{p.tracks[$0].usualTail} ?? 0.5
        case .master(let j):return [0,0,0.9,0.9][j]
        case .pan:return 0
        case .clone(_,_,_,let j):return j==2 ? 0:1
        }
    }
    func setAmount(_ k:Knob,_ value:Double) {
        let r=range(k),v=clamp(value,r.lowerBound,r.upperBound)
        switch k {
        case .track(let id,let j):if let i=lane(id) {p.tracks[i][keyPath:knobPaths[j]]=v}
        case .setting(let id,let name):if let i=lane(id) {p.tracks[i].set(name,v);p.version=max(p.version,5)}
        case .master(let j):p[keyPath:masterPaths[j]]=v
        case .pan(let id):if let i=lane(id) {p.tracks[i].pan=abs(v)<0.02 ? nil:v}
        case .clone(let id,let chain,let k,let j):if let i=lane(id) {p.tracks[i].reshape(chain,k){$0[keyPath:cloneDials[j]]=v}}
        }
    }
    // Where automation has moved the knob to right now.
    func moved(_ k:Knob)->Double? {
        guard case .track(let id,let j)=k,let i=lane(id) else{return nil}
        let tr=p.tracks[i]
        if tr.points(parameters[j]).isEmpty {return nil}
        return min(knobLimits[j],tr[keyPath:knobPaths[j]]*tr.value(pos,parameters[j]))
    }
    func knobText(_ k:Knob)->String {
        let v=amount(k)
        switch k {
        case .setting:return v<1 ? String(format:"%.2g",v)+" b":String(format:"%.1f b",v)
        case .pan:return abs(v)<0.02 ? "C":(v<0 ? "L":"R")+"\(Int((abs(v)*50).rounded()))"
        default:return "\(Int((v*100).rounded()))%"
        }
    }
    // Vertical drags, as in every rack: up is more, Shift is fine, Option or
    // the context menu resets, a double-click types a number.
    func turn(_ k:Knob,_ pt:P,_ first:Bool,_ board:Board,_ travel:Double=150) {
        if first {
            if board.option {checkpoint();setAmount(k,standard(k));syncKnob();return}
            if board.clicks==2 {typeAmount(k);return}
            checkpoint();knobStart=amount(k);knobOrigin=pt
            return
        }
        let r=range(k),fine=NSEvent.modifierFlags.contains(.shift) || board.shift
        let delta=Double(knobOrigin.y-pt.y)+Double(pt.x-knobOrigin.x)*0.5
        let v=knobStart+delta/(travel*(fine ? 5:1))*(r.upperBound-r.lowerBound)
        setAmount(k,(v*(fine ? 1000:100)).rounded()/(fine ? 1000:100))
        syncKnob()
    }
    func typeAmount(_ k:Knob) {
        let a=NSAlert(),field=NSTextField(frame:R(x:0,y:0,width:200,height:25))
        let beats:Bool={if case .setting=k {return true};return false}()
        a.messageText=beats ? "Length in beats":"Value in percent"
        field.stringValue=beats ? String(format:"%.2f",amount(k)):String(format:"%.0f",amount(k)*100)
        a.accessoryView=field;a.window.initialFirstResponder=field
        a.addButton(withTitle:"Set");a.addButton(withTitle:"Cancel")
        if a.runModal() == .alertFirstButtonReturn,let v=Double(field.stringValue) {
            checkpoint();setAmount(k,beats ? v:v/100);sync()
        }
    }
    // A menu made of closures. Used by every context menu on the boards.
    func popUp(_ entries:[(String,Bool,Action?)],_ event:NSEvent?,_ view:NSView,_ at:P) {
        let menu=NSMenu();menu.autoenablesItems=false
        stackActions=[]
        for (name,on,action) in entries {
            if name.isEmpty {menu.addItem(.separator());continue}
            let item=menu.addItem(withTitle:name,action:action==nil ? nil:#selector(stackCommand(_:)),keyEquivalent:"")
            item.state=on ? .on:.off;item.isEnabled=action != nil
            if let action {item.target=self;item.tag=stackActions.count;stackActions.append(action)}
        }
        if let event {NSMenu.popUpContextMenu(menu,with:event,for:view)}
        else {menu.popUp(positioning:nil,at:at,in:view)}
    }
    func knobMenu(_ k:Knob,_ event:NSEvent,_ view:NSView) {
        var list:[(String,Bool,Action?)]=[
            ("Reset to \(Int((standard(k)*100).rounded()))%",false,{self.checkpoint();self.setAmount(k,self.standard(k));self.sync()}),
            ("Type a Value…",false,{self.typeAmount(k)})]
        if case .track(let id,let j)=k,let r=lane(id) {
            list.append(("",false,nil))
            list.append(("Show \(p.tracks[r].knobTitle(j,r)) Automation",false,{self.showAutomation(r,parameters[j])}))
            if !p.tracks[r].points(parameters[j]).isEmpty {
                list.append(("Clear Automation",false,{self.edit{$0.tracks[r].clearPoints(parameters[j])}}))
            }
        }
        list.append(("",false,nil))
        let links=(p.links ?? []).filter{$0.knob==k}
        list.append((learning==k ? "Stop MIDI Learn":"MIDI Learn",learning==k,{self.learn(self.learning==k ? nil:k)}))
        for l in links {list.append(("Forget "+l.title,true,{self.edit{$0.links?.removeAll{$0==l}}}))}
        popUp(list,event,view,.zero)
    }
    func showAutomation(_ r:Int,_ key:String) {
        if !arranging {showTracks()}
        openControls.insert(r)
        if let h=p.hostIndex(r),let id=p.tracks[h].midi?.id {folded.remove(id)}
        if key != "Height" && p.tracks[r].curves?[key]==nil {
            edit{q in
                if q.tracks[r].curves==nil {q.tracks[r].curves=[:]}
                q.tracks[r].curves?[key]=[:]
            }
        }
        rebuildStrips()
        if let i=strips.firstIndex(where:{$0.track==r && $0.parameter==key}) {positionTracks(Double(max(trackTop,i-laneCount+1)))}
        redraw()
    }
}
extension Track {
    mutating func clearPoints(_ key:String) {
        if key=="Height" {envelope=[:]}else{curves?[key]=nil}
    }
}

func arc(_ c:P,_ radius:Double,_ from:Double,_ to:Double,_ color:Int,_ line:Double,_ alpha:Double=1) {
    guard abs(to-from)>0.001 else{return}
    let ctx=NSGraphicsContext.current!.cgContext
    ctx.saveGState()
    ctx.setLineCap(.round);ctx.setLineWidth(line);ctx.setStrokeColor(rgb(color,alpha))
    let a=(135+270*min(from,to)) * .pi/180,b=(135+270*max(from,to)) * .pi/180
    ctx.addArc(center:c,radius:radius,startAngle:a,endAngle:b,clockwise:false)
    ctx.strokePath();ctx.restoreGState()
}
extension Board {
    func press(_ r:R,_ help:String,_ action:@escaping Action) {
        zone(r,help,resizeAt:nil){_,first in if first {action()}}
    }
    func chip(_ r:R,_ label:String,_ help:String,_ on:Bool=false,_ tint:Int=violet,_ size:Double=11,_ action:@escaping Action) {
        box(r,on ? tint:button,5,on ? 0.20:1)
        if hot(r) {box(r,white,5,0.07)}
        if on {outline(r,tint,5,0.55)}
        text(label,r.midX,r.midY,size,on ? white:soft,.semibold,0.5,false,r.width-8)
        press(r,help,action)
    }
    func dial(_ k:Knob,_ c:P,_ radius:Double,_ label:String,_ help:String,_ tint:Int,_ size:Double=10.5) {
        let e=desk,range=e.range(k),v=e.amount(k)
        func at(_ v:Double)->Double {clamp((v-range.lowerBound)/(range.upperBound-range.lowerBound),0,1)}
        let area=R(x:c.x-radius-7,y:c.y-radius-5,width:radius*2+14,height:radius*2+10+size*2.3)
        let over=hot(area),line=max(2.2,radius*0.15),u=at(v)
        let bipolar=range.lowerBound<0
        arc(c,radius,0,1,0x3a3d49,line)
        arc(c,radius,bipolar ? 0.5:0,u,tint,line)
        if let m=e.moved(k) {
            let a=(135+270*at(m)) * .pi/180
            let q=P(x:c.x+radius*cos(a),y:c.y+radius*sin(a))
            box(R(x:q.x-3,y:q.y-3,width:6,height:6),white,3)
        }
        let face=radius-line*1.35
        let ctx=NSGraphicsContext.current!.cgContext
        let g=CGGradient(colorsSpace:rgbSpace,colors:[rgb(over ? 0x555a6c:0x464a59),rgb(0x23262f)] as CFArray,locations:[0,1])!
        ctx.saveGState()
        ctx.addEllipse(in:R(x:c.x-face,y:c.y-face,width:face*2,height:face*2));ctx.clip()
        ctx.drawLinearGradient(g,start:P(x:c.x,y:c.y-face),end:P(x:c.x,y:c.y+face),options:[])
        ctx.restoreGState()
        let a=(135+270*u) * .pi/180
        ctx.saveGState();ctx.setLineCap(.round);ctx.setLineWidth(max(1.6,radius*0.10));ctx.setStrokeColor(rgb(white))
        ctx.move(to:P(x:c.x+face*0.42*cos(a),y:c.y+face*0.42*sin(a)))
        ctx.addLine(to:P(x:c.x+face*0.86*cos(a),y:c.y+face*0.86*sin(a)));ctx.strokePath();ctx.restoreGState()
        if e.learning==k {outline(area,tones[5],6,0.9,1.5)}
        else if (e.p.links ?? []).contains(where:{$0.knob==k}) {box(R(x:c.x+radius,y:c.y-radius,width:4,height:4),tones[5],2)}
        let y=c.y+radius+size*0.55+3
        text(label,c.x,y,size,over ? white:soft,.semibold,0.5,false,max(area.width+4,radius*3))
        text(e.knobText(k),c.x,y+size*1.18,size-0.5,over ? tint:dim,.medium,0.5,true)
        zone(area,help,resizeAt:nil){pt,first in e.turn(k,pt,first,self)}
        menuZones.append((area,{e.knobMenu(k,$0,self)}))
    }
    // A vertical fader with a meter beside it.
    func fader(_ k:Knob,_ r:R,_ track:Int?,_ help:String,_ tint:Int,_ metered:Bool=true) {
        let e=desk,v=e.amount(k),range=e.range(k),u=clamp((v-range.lowerBound)/(range.upperBound-range.lowerBound),0,1)
        let slot=R(x:r.minX+11,y:r.minY+8,width:4,height:max(4,r.height-16))
        box(slot,ground,2)
        box(R(x:slot.minX,y:slot.maxY-slot.height*u,width:4,height:slot.height*u),tint,2,0.55)
        for j in 0...4 {
            let y=slot.minY+slot.height*Double(j)/4
            box(R(x:slot.maxX+4,y:y,width:j%4==0 ? 6:4,height:1),dim,0,0.55)
        }
        let y=slot.maxY-slot.height*u,cap=R(x:r.minX+1,y:y-8,width:24,height:16),over=hot(r)
        box(cap,over ? 0xe9ecf7:0xc3c8d8,4);box(R(x:cap.minX+4,y:y-0.8,width:16,height:1.6),ground,0.8)
        for j in 0..<(metered ? track==nil ? 2:1:0) {
            let x=r.maxX-(track==nil ? 12-6*Double(j):10)
            let m=R(x:x,y:slot.minY,width:track==nil ? 4:7,height:slot.height)
            box(m,ground,2)
            meterSpots.append((rect:m,track:track ?? -1-j))
        }
        zone(r,help,resizeAt:nil){pt,first in
            // Click the cap to grab it. Anywhere else moves it there first.
            if first && !cap.contains(pt) && !self.option && self.clicks==1 {
                e.checkpoint();e.setAmount(k,range.lowerBound+(range.upperBound-range.lowerBound)*clamp((slot.maxY-pt.y)/slot.height,0,1));e.syncKnob()
                e.knobStart=e.amount(k);e.knobOrigin=pt;return
            }
            e.turn(k,P(x:e.knobOrigin.x,y:pt.y),first,self,slot.height)
            if first {e.knobOrigin.x=pt.x}
        }
        menuZones.append((r,{e.knobMenu(k,$0,self)}))
    }
    // One device in the rack: power, name, and an arrow that opens its window.
    func slot(_ r:Int,_ rect:R,_ focus:Bool) {
        let e=desk,tr=e.p.tracks[r],on = !tr.mute,tint=tones[tr.color]
        box(rect,focus ? tint:0x262934,5,focus ? 0.20:1)
        if hot(rect) {box(rect,white,5,0.06)}
        outline(rect,focus ? tint:border,5,focus ? 0.75:1)
        let open=e.plugins[tr.midi?.id ?? UUID()]?.isVisible==true
        let small=rect.width<118
        symbol("power",rect.minX+12,rect.midY,small ? 9:10,on ? tint:dim)
        if !small {
            if let kind=tr.kind {symbol(kind.icon,rect.minX+31,rect.midY,11,on ? white:dim)}
            else {e.thumbnail(tr.instrument,R(x:rect.minX+23,y:rect.midY-8,width:16,height:16),3)}
        }
        let left=small ? 22.0:44
        text(tr.instrumentName,rect.minX+left,rect.midY,small ? 10.5:12,on ? (open ? tint:white):dim,.semibold,0,false,rect.width-left-(small ? 4:21))
        if !small {symbol(open ? "macwindow":"arrow.up.forward.square",rect.maxX-12,rect.midY,10,open ? tint:soft)}
        slotRects.append((r,rect))
        zone(rect,(tr.isFX ? "Open \(tr.instrumentName) · Drag to reorder · Right-click for more":"Open the \(tr.instrumentName) window · Right-click to change instrument"),resizeAt:nil){pt,first in
            if first {self.desk.slotDrag=nil;self.desk.knobOrigin=pt}
            else if tr.isFX,hypot(pt.x-e.knobOrigin.x,pt.y-e.knobOrigin.y)>5 {e.slotDrag=(r,pt);self.needsDisplay=true}
        }
        press(R(x:rect.minX,y:rect.minY,width:22,height:rect.height),(on ? "Bypass ":"Turn on ")+tr.instrumentName){
            e.slotDrag=nil;e.knobOrigin=P(x:-9e4,y:0)
            e.edit{$0.tracks[r].mute.toggle()}
        }
        menuZones.append((rect,{e.slotMenu(r,$0,self)}))
    }
    var slotRects:[(lane:Int,rect:R)] {
        get {desk.slotMap[ObjectIdentifier(self)] ?? []}
        set {desk.slotMap[ObjectIdentifier(self)]=newValue}
    }
    // Mouse up over a rack: a plain click opens the window, a drag reorders.
    func finishSlot(_ pt:P) {
        let e=desk
        if let (lane,_)=e.slotDrag {
            e.slotDrag=nil
            guard let home=e.p.hostIndex(lane) else{return}
            let over=slotRects.last{$0.rect.insetBy(dx:-6,dy:-3).contains(pt)}
            let target=over.map{e.p.hostIndex($0.lane) ?? $0.lane} ?? home
            let list=e.p.rack(target).filter{$0 != lane}
            let place=over.flatMap{o in list.firstIndex(of:o.lane).map{$0+(pt.y>o.rect.midY ? 1:0)}} ?? (over==nil && pt.y<(slotRects.first{$0.lane==home}?.rect.midY ?? 0) ? 0:over.map{e.p.tracks[$0.lane].isFX} == false ? 0:list.count)
            e.moveEffect(lane,to:target,at:place)
        }else if let hit=slotRects.last(where:{$0.rect.contains(pt)}),hit.rect.contains(e.knobOrigin),hypot(pt.x-e.knobOrigin.x,pt.y-e.knobOrigin.y)<5 {
            e.selectLane(hit.lane);e.openPlugin(hit.lane)
        }
        e.knobOrigin=P(x:-9e4,y:0)
        needsDisplay=true
    }
}

extension Editor:Board {
    var desk:Editor {self}
    // Rift draws nothing itself. It bends what the other tracks have drawn.
    func takesEffects(_ host:Int)->Bool {
        if p.tracks[host].instrument != riftID && p.tracks[host].instrument != masqueID {return true}
        message(instruments[p.tracks[host].instrument]+" changes the finished picture · Add effects to the instruments under it");redraw()
        return false
    }
    func moveEffect(_ lane:Int,to host:Int,at place:Int) {
        guard p.tracks[lane].isFX,!p.tracks[host].isFX,let id=p.tracks[host].midi?.id else{return}
        guard takesEffects(host) else{return}
        let before=p
        var q=p
        q.tracks[lane].host=id;q.arrangeRack(host,moving:lane,to:place)
        if q==before {redraw();return}
        edit{$0=q}
        message(p.tracks[lane].name+" · Insert \(place+1) on "+p.tracks[host].name)
    }
    func addEffect(_ kind:Int,on r:Int,open:Bool=true) {
        let host=p.hostIndex(r) ?? r
        guard p.tracks[host].midi != nil,takesEffects(host) else{return}
        let slot=p.tracks[r].isFX ? (p.rack(host).firstIndex(of:r) ?? 0)+1:Int.max
        var lane=0
        edit{q in lane=q.insertEffect(kind,on:host,at:slot);q.version=max(q.version,5)}
        if let id=p.tracks[host].midi?.id {folded.remove(id)}
        all=false
        openDock(lane)
        if open {openPlugin(lane)}
        message(fxKinds[kind].name+" on "+p.tracks[host].name+" · Play the pads or draw notes in its lane")
    }
    func effectAdder(_ r:Int,_ view:NSView,_ at:P) {
        popUp(fxKinds.indices.map{j in (fxKinds[j].name+"   ·   "+fxKinds[j].family,false,{self.addEffect(j,on:r)})},nil,view,at)
    }
    func slotMenu(_ r:Int,_ event:NSEvent,_ view:NSView) {
        let tr=p.tracks[r]
        var list:[(String,Bool,Action?)]=[("Open \(tr.instrumentName)",false,{self.openPlugin(r)}),
                                          (tr.mute ? "Turn On":"Bypass",false,{self.edit{$0.tracks[r].mute.toggle()}}),
                                          ("Edit Notes in Piano Roll",false,{self.openDock(r)}),("",false,nil)]
        if tr.isFX {
            for j in fxKinds.indices where j != tr.fx {list.append(("Replace with \(fxKinds[j].name)",false,{self.swapEffect(r,j)}))}
            list.append(("",false,nil))
            list.append(("Duplicate Effect",false,{self.duplicateTrack(r)}))
            list.append(("Remove Effect",false,{self.removeLane(r)}))
        }else{
            for j in instruments.indices {list.append((instruments[j],j==tr.instrument,{self.selectLane(r);let was=self.all;self.all=false;self.choose(j);self.all=was}))}
            list.append(("",false,nil))
            for j in fxKinds.indices {list.append(("Insert \(fxKinds[j].name)",false,{self.addEffect(j,on:r)}))}
        }
        popUp(list,event,view,.zero)
    }
    func swapEffect(_ r:Int,_ kind:Int) {
        edit{q in
            let old=q.tracks[r]
            guard let host=old.host else{return}
            var t=Track.effect(kind,on:host)
            t.midi=old.midi;t.laneOrder=old.laneOrder;t.mute=old.mute
            if old.name != old.instrumentName {t.name=old.name}
            q.tracks[r]=t
        }
    }
    func removeLane(_ r:Int) {
        guard r>=3,p.tracks.indices.contains(r) else{return}
        let name=p.tracks[r].name,host=p.hostIndex(r)
        for id in p.rack(r).compactMap({p.tracks[$0].midi?.id}) {plugins[id]?.close()}
        openControls=[];marked=[]
        edit{$0.removeTrack(r)}
        selectLane(host ?? min(r,p.tracks.count-1))
        message("Removed \(name) · ⌘Z to undo")
    }
    // A copy with new identities, including its inserts and their notes.
    func duplicateTrack(_ r:Int) {
        guard p.tracks[r].midi != nil else{return}
        let first=p.tracks.count
        edit{q in
            func copy(_ i:Int)->Track {
                var t=q.tracks[i]
                t.midi?.id=UUID();t.solo=false
                if let notes=t.midi?.notes {t.midi?.notes=notes.map{var n=$0;n.id=UUID();return n}}
                return t
            }
            if q.tracks[r].isFX {
                let h=q.hostIndex(r)!,at=(q.rack(h).firstIndex(of:r) ?? 0)+1
                q.tracks.append(copy(r));q.arrangeRack(h,moving:first,to:at);return
            }
            let inserts=q.rack(r),parent=q.tracks[r].parent
            var t=copy(r)
            t.name=q.freshName(t.name)
            t.midi?.drum=nil;t.hits=[:]
            if r<3 {t.midi?.sound = -1;t.midi?.pitchedInput=nil}
            let siblings=q.children(parent),at=(siblings.firstIndex(of:.lane(r)) ?? 0)+1
            q.tracks.append(t);q.place(.lane(first),in:parent,at:at)
            for (j,i) in inserts.enumerated() {
                var e=copy(i);e.host=t.midi?.id;e.laneOrder=Double(j);q.tracks.append(e)
            }
        }
        openDock(first)
        message("Duplicated as \(p.tracks[first].name) · ⌘Z to undo")
    }
    func trackMenu(_ r:Int,_ event:NSEvent?,_ view:NSView,_ at:P) {
        var list:[(String,Bool,Action?)]=[
            ("Rename…",false,{self.selectLane(r);self.renameInline(r)}),
            ("MIDI Input…",false,{self.selectLane(r);self.settings()}),
            ("Duplicate Track",false,{self.duplicateTrack(r)}),
            ("Reset Controls",false,{self.edit{$0.tracks[r].resetControls()}})]
        if r>=3 {list.append(("Delete Track",false,{self.removeLane(r)}))}
        list.append(("",false,nil))
        for (j,name) in ["Blue","Orange","Mint","Pink","Violet","Gold","White"].enumerated() {
            list.append((name,p.tracks[r].color==j,{self.edit{$0.tracks[r].color=j}}))
        }
        popUp(list,event,view,at)
    }
    // Animated levels. Audio meters read the mixer. A track's meter follows its
    // notes, because a visual instrument has no sound of its own to measure.
    func activity(_ r:Int)->Double {
        guard p.tracks.indices.contains(r),p.enabled(r),scene.project.tracks.indices.contains(r) else{return 0}
        let tr=p.tracks[r];var level=0.0
        func hear(_ start:Double,_ length:Double,_ v:Double,_ t:Double) {
            let age=t-start
            if age<0 || age>length+1.2 {return}
            level=max(level,v*(0.35+0.65*exp(-age*2.4))*exp(-max(0,age-length)*4.5))
        }
        if playing {for n in scene.project.tracks[r].midi?.notes ?? [] where n.start<=pos {hear(n.start,n.duration,n.velocity,pos)}}
        for h in held+tails where h.lane==tr.midi?.id {
            hear(0,((h.released ?? now)-h.started)*p.tempo/60,h.event.velocity,(now-h.started)*p.tempo/60)
        }
        for f in padFlashes where f.row==r {hear(0,0.25,f.velocity,(now-f.start)*p.tempo/60)}
        return clamp(level*tr.volume,0,1)
    }
    func level(_ track:Int?)->Double {
        guard let track else{return 0}
        return track>=0 ? activity(track):audioLevels[clamp(-1-track,0,1)]
    }

    // The channel strip: instrument, inserts, the device in focus, a fader, and
    // the master controls.
    func inspector(){
        let x=width-right,h=bottom-top,r=stripTrack,tr=p.tracks[r],tint=tones[tr.color]
        menuZones=[];meterSpots=[];slotRects=[]
        box(R(x:x,y:top,width:right,height:h),panelFill);box(R(x:x,y:top,width:1,height:h),border)
        let left=x+13,edge=width-12,columns=edge-52-left
        // Name, mute and solo.
        let name=R(x:left,y:top+9,width:edge-left-82,height:24)
        if hot(name) {box(name,white,5,0.05)}
        box(R(x:left+2,y:top+13,width:5,height:16),tint,2.5)
        text(tr.name,left+14,top+21,14,white,.semibold,0,false,name.width-18)
        zone(name,"Double-click to rename · Right-click for color, input and more"){_,first in
            if first {self.drag=nil;if self.clicks==2 {self.renameInline(r,name.insetBy(dx:0,dy:1))}else{self.selectLane(r)}}
        }
        menuZones.append((name,{self.trackMenu(r,$0,self,.zero)}))
        for j in 0...1 {
            let b=R(x:edge-76+Double(j)*26,y:top+11,width:23,height:20),on=j==0 ? tr.mute:tr.solo
            box(b,on ? (j==0 ? red:tones[5]):button,4)
            text(j==0 ? "M":"S",b.midX,b.midY,11,on ? ground:soft,.bold,0.5,true)
            tap(b,(j==0 ? "Mute ":"Solo ")+tr.name){self.edit{if j==0 {$0.tracks[r].mute.toggle()}else{$0.tracks[r].solo.toggle()}}}
        }
        icon("ellipsis",edge-12,top+21,"Rename, color, input, duplicate or delete",soft,button,22){self.trackMenu(r,nil,self,P(x:edge-22,y:self.top+34))}

        let master=bottom-64,roomy=h>=300
        let device=roomy ? master-70:master-6
        title("Instrument",left,top+46)
        slot(r,R(x:left,y:top+54,width:columns-(tr.visualFX ? 0:27),height:24),selected==r)
        if !tr.visualFX {
            let b=R(x:left+columns-24,y:top+54,width:24,height:24)
            box(b,tr.sounding ? tint:button,5,tr.sounding ? 0.17:1);if hot(b) {box(b,white,5,0.07)}
            symbol("music.note",b.midX,b.midY,11,tr.sounding ? tint:dim)
            tap(b,"MIDI note sound · "+tr.soundTitle){self.selectLane(r);self.soundMenu(P(x:b.minX,y:b.maxY))}
        }
        // Inserts, then an empty slot. Long racks scroll by the slot.
        let inserts=p.rack(r),first=top+100
        title("Inserts",left,top+90)
        let rows=max(1,Int((device-first)/23)),over=max(0,inserts.count+1-rows)
        rackTop=clamp(rackTop,0,over)
        if over>0 {
            icon("chevron.up",left+columns-32,top+90,"Earlier inserts",rackTop>0 ? soft:0x4a4e5c,nil,18){self.rackTop=max(0,self.rackTop-1);self.redraw()}
            icon("chevron.down",left+columns-12,top+90,"Later inserts",rackTop<over ? soft:0x4a4e5c,nil,18){self.rackTop+=1;self.redraw()}
        }
        for j in 0..<rows where j+rackTop<=inserts.count {
            let b=R(x:left,y:first+Double(j)*23,width:columns,height:21)
            if j+rackTop<inserts.count {
                slot(inserts[j+rackTop],b,inserts[j+rackTop]==selected)
            }else if tr.instrument==riftID || tr.instrument==masqueID {
                text(tr.instrument==riftID ? "Bends every other track":"Restyles every other track",b.minX+2,b.midY,11,dim,.medium)
            }else{
                box(b,ground,5,0.55);if hot(b) {box(b,violet,5,0.13)}
                outline(b,border,5)
                text("＋  Add effect",b.midX,b.midY,11.5,hot(b) ? white:soft,.semibold,0.5)
                tap(b,"Insert an effect after this instrument"){self.effectAdder(r,self,P(x:b.minX,y:b.maxY+2))}
            }
        }
        if let drag=slotDrag,p.tracks.indices.contains(drag.lane) {
            let b=R(x:drag.point.x-columns/2,y:drag.point.y-10,width:columns,height:21)
            box(b,tint,5,0.38);outline(b,white,5,0.8)
            text(p.tracks[drag.lane].instrumentName,b.midX,b.midY,12,white,.semibold,0.5)
        }
        if roomy,let id=p.tracks[selected].midi?.id {
            let d=p.tracks[selected],step=columns/5
            box(R(x:left,y:device-3,width:columns,height:1),border)
            for j in 0..<5 {
                dial(.track(id,j),P(x:left+step*(Double(j)+0.5),y:device+21),min(14.5,step/2-5),d.knobTitle(j,selected),d.knobHint(j,selected),tones[d.color],step<44 ? 9:9.5)
            }
        }
        if let id=tr.midi?.id {
            fader(.track(id,4),R(x:edge-42,y:top+42,width:42,height:master-top-64),r,tr.knobHint(4,r),tint)
            text(knobText(.track(id,4)),edge-21,master-12,10.5,soft,.medium,0.5,true)
        }
        box(R(x:x+1,y:master,width:right-1,height:64),0x14161c);box(R(x:x,y:master,width:right,height:1),border)
        let step=(right-52)/4
        for j in 0..<4 {dial(.master(j),P(x:x+8+step*(Double(j)+0.5),y:master+20),14,masterNames[j],masterHints[j],violet,9.5)}
        for j in 0...1 {
            let m=R(x:edge-20+Double(j)*9,y:master+9,width:6,height:46)
            box(m,ground,2);meterSpots.append((m,-1-j))
        }
        tap(R(x:edge-26,y:master+5,width:28,height:54),"Output level · Click for the mixer"){self.toggleMixer()}
        menuZones.removeAll{$0.rect.isEmpty}
        if printingFrame {for m in meterSpots {drawLevel(m.rect,level(m.track))}}
    }
}
extension Track {
    mutating func resetControls() {
        for j in 0..<5 {self[keyPath:knobPaths[j]]=knobDefault(j)}
        extra=nil;rig=nil;pan=nil;helixMode=nil;loomPlay=nil;loomInner=nil;loomTurn=nil;burstMode=nil;riftBuild=nil;murmurPath=nil
    }
}
func drawLevel(_ m:R,_ level:Double) {
    let v=clamp(level,0,1)
    for (from,to,c) in [(0.0,0.72,0x57e08c),(0.72,0.92,0xf6df48),(0.92,1.0,red)] where v>from {
        let b=min(v,to)
        box(R(x:m.minX,y:m.maxY-m.height*b,width:m.width,height:m.height*(b-from)),c,0)
    }
}
// Meters move twenty times a second. They are layers of their own, so nothing
// behind them is painted again.
final class MeterBank {
    private var bars=[(CALayer,CALayer)]()
    private var falls=[Double](),spots=[R]()
    func update(_ parent:CALayer?,_ list:[(rect:R,level:Double)],_ place:(R)->R) {
        CATransaction.begin();CATransaction.setDisableActions(true)
        defer{CATransaction.commit()}
        if spots != list.map(\.rect) {falls=Array(repeating:0,count:list.count);spots=list.map(\.rect)}
        while bars.count<list.count {
            let a=CALayer(),b=CALayer()
            a.backgroundColor=rgb(0x57e08c);b.backgroundColor=rgb(white,0.9)
            parent?.addSublayer(a);parent?.addSublayer(b);bars.append((a,b))
        }
        for (i,bar) in bars.enumerated() {
            guard i<list.count else{bar.0.isHidden=true;bar.1.isHidden=true;continue}
            let m=list[i].rect,v=clamp(list[i].level,0,1)
            falls[i]=max(v,falls[i]-0.055)
            let h=m.height*falls[i]
            bar.0.isHidden=falls[i]<0.004;bar.1.isHidden=falls[i]<0.02
            bar.0.backgroundColor=rgb(falls[i]>0.92 ? red:falls[i]>0.72 ? 0xf6df48:0x57e08c)
            bar.0.frame=place(R(x:m.minX,y:m.maxY-h,width:m.width,height:h))
            bar.1.frame=place(R(x:m.minX,y:max(m.minY,m.maxY-h-1),width:m.width,height:1.2))
        }
    }
}

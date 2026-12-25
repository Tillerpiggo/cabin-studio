import AppKit

// `--screens --menu-ui`: the studio's menus, the ways to add things and the
// library, worked by real events. The pictures show every menu in its window.
func menuUI(_ e:Editor,_ capture:@escaping (String)throws->Void)throws {
    setvbuf(stdout,nil,_IOLBF,0)
    let hand=MenuHand(e:e,capture:capture)
    e.saved=e.p;e.replace(.fxDemo());e.seek(6.6);hand.size(1400,880)
    try hand.lists();try hand.nebula()
    try hand.pointing();try hand.typing();try hand.placing();try hand.windows()
    try hand.adding();try hand.contexts();try hand.library()
    try hand.pictures();try hand.speed()
}

// A window with the open menu over it, as it would be on screen.
func menuPicture(_ name:String,_ base:CGImage,_ frame:R,_ menu:StudioMenu?)throws {
    let panels=menu?.panels ?? [],scale=Double(base.width)/frame.width
    let all=panels.reduce(frame){$0.union($1.frame.insetBy(dx:-14,dy:-14))}
    let ctx=CGContext(data:nil,width:Int(all.width*scale),height:Int(all.height*scale),bitsPerComponent:8,bytesPerRow:Int(all.width*scale)*4,space:rgbSpace,bitmapInfo:flags)!
    ctx.setFillColor(rgb(0x08090c));ctx.fill(R(x:0,y:0,width:all.width*scale,height:all.height*scale))
    func place(_ r:R)->R {R(x:(r.minX-all.minX)*scale,y:(r.minY-all.minY)*scale,width:r.width*scale,height:r.height*scale)}
    ctx.draw(base,in:place(frame))
    for panel in panels {
        let view=panel.view,rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds,to:rep)
        ctx.saveGState()
        ctx.setShadow(offset:CGSize(width:0,height:-7*scale),blur:26*scale,color:CGColor(gray:0,alpha:0.62))
        ctx.draw(rep.cgImage!,in:place(panel.frame));ctx.restoreGState()
    }
    try png(ctx.makeImage()!,"build/\(name).png")
}

private struct MenuHand {
    let e:Editor,capture:(String)throws->Void
    var menu:StudioMenu? {e.activeMenu}
    func check(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Menus: "+what)};print("ok  "+what)}
    func wait(_ s:Double) {RunLoop.main.run(until:Date(timeIntervalSinceNow:s))}
    // The Mac can be busy, so a delay is over when it has had its effect.
    func soon(_ done:()->Bool)->Bool {
        let limit=Date(timeIntervalSinceNow:3)
        while !done(),Date()<limit {wait(0.01)}
        return done()
    }
    func paint(_ v:NSView) {let rep=v.bitmapImageRepForCachingDisplay(in:v.bounds)!;v.cacheDisplay(in:v.bounds,to:rep)}
    func size(_ w:Double,_ h:Double) {
        e.window?.setContentSize(NSSize(width:w,height:h));e.redraw();paint(e)
        StudioMenu.room=e.window!.convertToScreen(e.convert(e.bounds,to:nil))
    }

    // Clicks on the views, in their own points.
    func event(_ type:NSEvent.EventType,_ pt:P,_ v:NSView)->NSEvent {
        NSEvent.mouseEvent(with:type,location:v.convert(pt,to:nil),modifierFlags:[],timestamp:0,windowNumber:v.window!.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
    }
    func click(_ pt:P,_ v:NSView) {v.mouseDown(with:event(.leftMouseDown,pt,v));v.mouseUp(with:event(.leftMouseUp,pt,v));paint(v)}
    func rightClick(_ pt:P,_ v:NSView) {v.rightMouseDown(with:event(.rightMouseDown,pt,v));paint(v)}
    func find(_ help:String,_ zones:[Zone])throws->P {
        guard let z=zones.last(where:{$0.help.contains(help)}) else{throw Problem("No control: "+help)}
        return P(x:z.rect.midX,y:z.rect.midY)
    }
    func scroll(_ by:Double,_ at:P) {
        let c=CGEvent(scrollWheelEvent2Source:nil,units:.pixel,wheelCount:1,wheel1:Int32(by),wheel2:0,wheel3:0)!
        _=e.scrollLibrary(NSEvent(cgEvent:c)!,at);paint(e)
    }

    // Events for an open menu, in screen points. True when the menu kept it.
    @discardableResult func send(_ type:NSEvent.EventType,_ at:P,_ m:StudioMenu)->Bool {
        m.handle(NSEvent.mouseEvent(with:type,location:at,modifierFlags:[],timestamp:0,windowNumber:0,context:nil,eventNumber:0,clickCount:1,pressure:1)!)==nil
    }
    @discardableResult func key(_ code:UInt16,_ m:StudioMenu,_ text:String="",_ mods:NSEvent.ModifierFlags=[])->Bool {
        m.handle(NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:mods,timestamp:0,windowNumber:0,context:nil,characters:text,charactersIgnoringModifiers:text,isARepeat:false,keyCode:code)!)==nil
    }
    func spot(_ m:StudioMenu,_ k:Int,_ title:String,_ across:Double=0.5)->P {
        let v=m.panels[k].view,f=m.panels[k].frame,r=v.place(v.items.firstIndex{$0.title==title}!)
        return P(x:r.minX+f.minX+r.width*across,y:f.maxY-r.midY)
    }
    func lit(_ m:StudioMenu,_ k:Int)->String? {m.panels[k].view.lit.map{m.panels[k].view.items[$0].title}}
    func top(_ items:[MenuItem])->[String] {items.tidy.filter(\.usable).map(\.title)}

    func snap(_ name:String)throws {
        try capture(name)
        guard let image=NSBitmapImageRep(data:try Data(contentsOf:URL(fileURLWithPath:"build/\(name).png")))?.cgImage,let w=e.window else{throw Problem("No picture")}
        try menuPicture(name,image,w.convertToScreen(e.convert(e.bounds,to:nil)),menu)
    }
    func shot(_ v:Desk,_ name:String)throws {
        v.printing=true;defer{v.printing=false}
        let rep=v.bitmapImageRepForCachingDisplay(in:v.bounds)!;v.cacheDisplay(in:v.bounds,to:rep)
        try menuPicture(name,rep.cgImage!,v.window!.convertToScreen(v.convert(v.bounds,to:nil)),menu)
    }
}

extension MenuHand {
    // MARK: What the menus are made of
    func lists()throws {
        let list=[.line,MenuItem("Head"),MenuItem("A"){},.line,.line,MenuItem("B",children:[MenuItem("C"){},MenuItem("D",enabled:false){}]),.line].tidy
        try check(list.map(\.title)==["Head","A","","B"] && [MenuItem("A",children:[MenuItem("B"){},.line])].tidy[0].children.count==1,"dividers at the ends and in pairs go away, at every level")
        try check(list.leaves().map(\.item.title)==["A","C"] && list.leaves()[1].path==["B"],"the rows that do something know where they are")
        try check(fits("ech","Echo",[])==0 && fits("ga","Glass Garden",[])==1 && fits("rror","Mirrors",[])==2 && fits("kal mir","Symmetry",["Kaleidoscope mirrors"])==3 && fits("x","Echo",["Repeats"])==nil,"a name counts for more than the text about it")
        try check(Catalog.visuals.flatMap{$0.ids}.sorted()==Array(instruments.indices) && Catalog.effects.flatMap{$0.ids}.sorted()==Array(fxKinds.indices),"every instrument and every effect is in one group")
        let more=Catalog.sort([Catalog.Group("One","cube",[0,1,7])],4)
        try check(more.map{$0.name}==["One","More"] && more.map{$0.ids}==[[0,1],[2,3]],"what no group names goes under More")
        let lines=instruments.indices.map{Catalog.about($0)}+fxKinds.indices.map{Catalog.about(effect:$0)}
        for s in lines {
            let long=(s as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:10.5,weight:.medium)]).width
            if s.isEmpty || long>141 {throw Problem("Menus: \(s) is \(Int(long)) wide")}
        }
        try check(Set(lines).count==lines.count,"each has a line of its own that fits the narrowest library")
        try check(!MenuItem("Soon",enabled:false).isHeading && !MenuItem("Soon",enabled:false).usable && MenuItem("Head").isHeading,"a dim row without an action is not a heading")
        // Something that is still being added must not break a menu.
        let odd=MenuView(e,[MenuItem(Catalog.title(99),Catalog.about(99),art:.instrument(99)){},MenuItem(Catalog.title(effect:99),Catalog.about(effect:99),art:.effect(99)){}],nil)
        odd.frame=R(origin:.zero,size:odd.ideal);paint(odd)
        try check(odd.items.allSatisfy(\.tall),"ids without art still draw")
    }
    // White words over every part of the sky, in the band where words are.
    func nebula()throws {
        func light(_ c:Int)->Double {
            var g=Galaxy.Cloud();g.r=Double(c>>16&255)/255;g.g=Double(c>>8&255)/255;g.b=Double(c&255)/255
            return g.light
        }
        func worst(_ weight:Galaxy.Weight,_ touch:Galaxy.Touch,_ tint:Int?)->Double {
            var top=0.0
            for y in stride(from:0,to:Galaxy.span,by:12) {
                let strip=Galaxy.paint(Double(Galaxy.span),25,P(x:0,y:Double(y)),0,weight,touch,tint,1)!
                let data=strip.dataProvider!.data! as Data
                for j in 7..<18 {for i in 2..<strip.width-2 {
                    let q=j*strip.bytesPerRow+i*4
                    var g=Galaxy.Cloud();g.b=Double(data[q])/255;g.g=Double(data[q+1])/255;g.r=Double(data[q+2])/255
                    top=max(top,g.light)
                }}
            }
            return top
        }
        for (weight,name) in [(Galaxy.Weight.lit,"a primary button"),(.on,"an active one")] {
            for touch in [Galaxy.Touch.still,.hover,.press] {
                let ratio=(light(white)+0.05)/(worst(weight,touch,nil)+0.05)
                try check(ratio>=4.5,"white on \(name), \(touch): \(String(format:"%.2f",ratio)) to 1")
            }
        }
        let tinted=tones.map{(light(white)+0.05)/(worst(.on,.hover,$0)+0.05)}.min()!
        try check(tinted>=4.5,"in any track color: \(String(format:"%.2f",tinted)) to 1")
        let quiet=(light(0xc6cbe0)+0.05)/(worst(.on,.still,nil)+0.05)
        try check(quiet>=4.5,"the quieter words of a lit row: \(String(format:"%.2f",quiet)) to 1")
        // A patch is made once. After that it is one copy.
        let ctx=bitmap(400),old=NSGraphicsContext.current
        NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx,flipped:true);defer{NSGraphicsContext.current=old}
        Galaxy.draw(R(x:4,y:4,width:120,height:28),6,.lit)
        let start=CACurrentMediaTime()
        for _ in 0..<200 {Galaxy.draw(R(x:4,y:4,width:120,height:28),6,.lit)}
        let each=(CACurrentMediaTime()-start)*5
        try check(each<0.1,"drawing a button again takes \(String(format:"%.3f",each)) ms")
    }

    // MARK: The mouse
    func pointing()throws {
        var chosen=[String]()
        func row(_ s:String)->MenuItem {MenuItem(s){chosen.append(s)}}
        let list=[MenuItem("First",children:["One","Two","Three","Four","Five","Six"].map(row)),MenuItem("Second",children:["Uno","Dos"].map(row)),row("Third"),MenuItem("Off",enabled:false){chosen.append("Off")},row("Last")]
        func open()->StudioMenu {e.showMenu(list,nil,e,P(x:300,y:200));return menu!}
        var m=open()
        send(.mouseMoved,spot(m,0,"First"),m)
        try check(m.panels.count==1 && lit(m,0)=="First","a row lights at once and its submenu takes a moment")
        try check(soon{m.panels.count==2} && m.panels[1].view.items[0].title=="One","resting on it opens the submenu")
        // From the first row down to the last one of the submenu.
        let a=spot(m,0,"First",0.7),b=spot(m,1,"Six",0.2)
        send(.mouseMoved,a,m)
        var crossed=Set<String>()
        for i in 1...12 {
            let t=Double(i)/12,at=P(x:a.x+(b.x-a.x)*t,y:a.y+(b.y-a.y)*t)
            let f=m.panels[0].frame
            if i<12,!m.panels[1].frame.contains(at),let r=m.panels[0].view.row(P(x:at.x-f.minX,y:f.maxY-at.y)) {crossed.insert(list[r].title)}
            send(.mouseMoved,at,m);wait(0.012)
            try check(m.panels.count==2 && m.panels[1].view.items[0].title=="One","the submenu waits, step \(i)")
        }
        try check(crossed.contains("Second") && lit(m,1)=="Six","a diagonal way crosses \(crossed.sorted().joined(separator:" and ")) and arrives")
        // The same way, but it stops on another row.
        send(.mouseMoved,a,m);wait(0.03)
        for t in [0.12,0.2,0.27] {send(.mouseMoved,P(x:a.x+(b.x-a.x)*t,y:a.y+(b.y-a.y)*t),m)}
        try check(m.panels[1].view.items[0].title=="One","on the way nothing changes")
        try check(soon{m.panels.count==2 && m.panels[1].view.items[0].title=="Uno"} && lit(m,0)=="Second","stopping there opens what is under the pointer")
        // Straight down is no way to the submenu.
        send(.mouseMoved,spot(m,0,"Second",0.3),m);send(.mouseMoved,spot(m,0,"Third",0.3),m)
        try check(m.panels.count==1 && lit(m,0)=="Third","moving straight down switches at once")
        let off=spot(m,0,"Off")
        send(.leftMouseDown,off,m);send(.leftMouseUp,off,m)
        try check(menu===m && chosen.isEmpty,"a dim row does nothing")
        send(.leftMouseDown,spot(m,0,"Second"),m);try check(m.panels.count==2,"a click opens a submenu without the wait")
        send(.leftMouseUp,spot(m,0,"Second"),m)
        let uno=spot(m,1,"Uno");send(.leftMouseDown,uno,m);send(.leftMouseUp,uno,m);wait(0.02)
        try check(menu==nil && chosen==["Uno"],"a click chooses and closes the menu")

        m=open();let far=P(x:m.panels[0].frame.minX-80,y:m.panels[0].frame.midY),before=e.p
        try check(send(.leftMouseDown,far,m) && menu==nil && send(.leftMouseUp,far,m) && e.p==before,"a click outside closes it and goes no further")
        // The press that opened the menu, held down.
        func press()->StudioMenu {
            let at=e.window!.convertPoint(toScreen:e.convert(P(x:300,y:200),to:nil)),m=StudioMenu(e,list,P(x:at.x,y:at.y-4),at,true,false)
            e.activeMenu=m;return m
        }
        m=press();let start=P(x:m.panels[0].frame.minX,y:m.panels[0].frame.maxY+4)
        try check(!send(.leftMouseUp,start,m) && menu===m,"letting go where it opened keeps it open")
        m.close();m=press();let last=spot(m,0,"Last")
        send(.leftMouseDragged,last,m);try check(lit(m,0)=="Last","the row under a held button lights")
        send(.leftMouseUp,last,m);wait(0.02);try check(menu==nil && chosen==["Uno","Last"],"letting go on a row chooses it")
        m=press();send(.leftMouseDragged,far,m);send(.leftMouseUp,far,m)
        try check(menu==nil && chosen.count==2,"letting go outside closes it")
    }

    // MARK: The keyboard
    func typing()throws {
        var chosen=[String]()
        func row(_ s:String)->MenuItem {MenuItem(s){chosen.append(s)}}
        let list=[MenuItem("First",children:["One","Two","Three"].map(row)),MenuItem("Second",children:["Uno","Dos"].map(row)),.line,MenuItem("Off",enabled:false){},row("Third")]
        func open()->StudioMenu {e.showMenu(list,nil,e,P(x:300,y:200));return menu!}
        var m=open()
        func names()->[String] {m.panels[0].view.items.map(\.title)}
        key(125,m);try check(lit(m,0)=="First","down starts at the top")
        key(126,m);try check(lit(m,0)=="Third","up goes round to the bottom")
        key(126,m);try check(lit(m,0)=="Second","and passes over dim rows and dividers")
        key(124,m);try check(m.panels.count==2 && lit(m,1)=="Uno","right goes into a submenu")
        key(125,m);key(123,m);try check(m.panels.count==1 && lit(m,0)=="Second","left comes back out")
        key(36,m);key(125,m);key(36,m);wait(0.02);try check(menu==nil && chosen==["Dos"],"Return opens, then chooses")
        m=open();key(17,m,"t")
        try check(names()==["Two","Three","Third"] && lit(m,0)=="Two" && m.panels[0].view.items[0].detail=="First","typing lists the matches of every level with their menu")
        key(13,m,"w");try check(names()==["Two"],"more letters narrow it");key(51,m);try check(m.query=="t","Backspace takes one back")
        key(6,m,"z");try check(names()==["No match"],"nothing to find is said");key(36,m);try check(menu===m,"and cannot be chosen")
        key(53,m);try check(m.query.isEmpty && names()==list.map(\.title),"Escape first clears the letters")
        key(53,m);try check(menu==nil,"and then closes the menu")
        m=open();key(4,m,"h");key(36,m);wait(0.02);try check(chosen==["Dos","Three"],"Return takes the best match")
        m=open();try check(!key(6,m,"z",.command) && menu==nil,"a ⌘ shortcut still reaches the studio")
        e.showMenu(list);e.replace(e.p);try check(menu==nil,"opening a project closes the menu")
        // VoiceOver
        m=open();let cells=m.panels[0].view.accessibilityChildren() as! [MenuView.Cell]
        try check(cells.count==4 && cells[2].isAccessibilityEnabled()==false && cells[3].accessibilityLabel()=="Third" && cells[3].accessibilityPerformPress(),"VoiceOver reads the rows and presses them")
        wait(0.02);try check(menu==nil && chosen.last=="Third","and that chooses")
    }

    // MARK: Where menus go
    func placing()throws {
        let whole=StudioMenu.room;defer{StudioMenu.room=whole}
        let at=e.window!.convertPoint(toScreen:e.convert(P(x:300,y:200),to:nil)),room=R(x:at.x-200,y:at.y-300,width:560,height:380)
        StudioMenu.room=room
        let deep=MenuItem("A",children:[MenuItem("B",children:[MenuItem("C",children:(0..<20).map{i in MenuItem("Row \(i)"){}})])])
        func open(_ items:[MenuItem],_ x:Double,_ y:Double)->StudioMenu {
            let p=e.convert(e.window!.convertPoint(fromScreen:P(x:x,y:y)),from:nil)
            e.showMenu(items,nil,e,p);return menu!
        }
        var m=open((0..<40).map{i in MenuItem("Row \(i)"){}},room.midX,room.midY)
        let v=m.panels[0].view,inside=room.insetBy(dx:7.5,dy:7.5)
        try check(inside.contains(m.panels[0].frame) && v.reach>500 && v.query != nil,"a long menu fits the screen and has a search field")
        let p=spot(m,0,"Row 3");m.scroll(p,-120)
        try check(v.offset==120 && lit(m,0)==v.row(P(x:p.x-m.panels[0].frame.minX,y:m.panels[0].frame.maxY-p.y)).map{v.items[$0].title},"it scrolls, and the light stays under the pointer")
        m.scroll(p,-9000);try check(v.offset==v.reach,"down to the end and no further")
        key(125,m);key(126,m);paint(v)
        m.scroll(p,9000);key(126,m);key(126,m)
        try check(v.place(v.lit!).maxY<=v.bounds.height,"the arrow keys bring their row into view")
        m.close()
        m=open([deep],room.maxX-20,room.minY+20);m.open(["A","B","C"])
        try check(m.panels.count==4 && m.panels.allSatisfy{inside.contains($0.frame)},"menus at the corner stay on the screen")
        try check(m.panels[1].frame.minX<m.panels[0].frame.minX && m.panels[2].frame.minX<m.panels[1].frame.minX,"and open to the other side")
        m.close()
    }

    // MARK: As real windows
    // The other tests hand events to the menu. Here they go through the app, so
    // this covers the panels and the monitor that catches them.
    func windows()throws {
        StudioMenu.hidden=false;defer{StudioMenu.hidden=true}
        var chosen=""
        func open()->StudioMenu {
            e.showMenu([MenuItem("First",children:[MenuItem("Inner"){chosen="Inner"}]),MenuItem("Second"){chosen="Second"}],nil,e,P(x:300,y:200));return menu!
        }
        func key(_ code:UInt16) {
            NSApp.sendEvent(NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:e.window!.windowNumber,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:code)!)
        }
        func mouse(_ type:NSEvent.EventType,_ at:P,_ w:NSWindow) {
            NSApp.sendEvent(NSEvent.mouseEvent(with:type,location:w.convertPoint(fromScreen:at),modifierFlags:[],timestamp:0,windowNumber:w.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!)
        }
        var m=open(),panel=m.panels[0]
        try check(panel.isVisible && !panel.isKeyWindow && !panel.isMainWindow,"the panel shows and leaves the keyboard with the studio")
        try check(!e.window!.areCursorRectsEnabled,"the pointer stays an arrow")
        key(125);key(124);try check(m.panels.count==2 && m.panels[1].isVisible && lit(m,1)=="Inner","keys reach the menu")
        let inner=m.panels[1];key(53);try check(menu==nil && !panel.isVisible && !inner.isVisible,"Escape takes every level away")
        m=open();panel=m.panels[0];let at=spot(m,0,"Second")
        mouse(.leftMouseDown,at,panel);mouse(.leftMouseUp,at,panel)
        try check(soon{chosen=="Second"} && menu==nil && !panel.isVisible,"so does a click")
        m=open();let away=P(x:m.panels[0].frame.minX-60,y:m.panels[0].frame.midY)
        mouse(.leftMouseDown,away,e.window!);mouse(.leftMouseUp,away,e.window!)
        try check(menu==nil && chosen=="Second" && e.window!.areCursorRectsEnabled,"and a click beside it")
    }
}
extension MenuHand {
    // MARK: Adding things
    func adding()throws {
        let before=e.p,count=before.tracks.count
        click(try find("Add a track",e.zones),e)
        try check(menu!.items.leaves().filter{if case .instrument=$0.item.art {return true};return false}.count==instruments.count,"+ Track lists every instrument")
        try check(top(menu!.items).count<=9,"in \(top(menu!.items).count) rows")
        try check(e.pick("Scenes",instruments[6]) && e.p.tracks.count==count+1 && e.selected==count && e.p.tracks[count].instrument==6 && e.p.children(nil).last==Node.lane(count),"it adds the track below the others and selects it")
        e.restore();try check(e.p==before,"in one undo step")
        click(try find("Add a track",e.zones),e);menu!.search("orb");try check(menu!.panels[0].view.items.contains{$0.title==instruments[helixID] || $0.title==instruments[murmurID] || $0.title==instruments[2]},"the search knows what they look like");menu!.close()
        click(try find("Add a track",e.zones),e)
        try check(e.pick("Plain MIDI Track") && e.p.tracks.count==count+1 && e.p.tracks[count].midi?.notes.isEmpty==true,"a plain MIDI track");e.restore()

        let host=e.p.tracks.firstIndex{$0.instrument==helixID}!
        e.selectLane(host);e.rackTop=9;e.redraw();paint(e)
        click(try find("Insert an effect after",e.zones),e)
        let effects=menu!.items.leaves(),presets=fxKinds.indices.map{Track.effect($0,on:UUID()).factory.count}
        try check(effects.count==fxKinds.count+presets.reduce(0,+),"Add effect lists every effect and every preset")
        let kind=reverbFX,preset=Track.effect(kind,on:UUID()).factory.last!,group=Catalog.effects.first{$0.ids.contains(kind)}!
        let rack=e.p.rack(host).count,start=e.p
        try check(e.pick(group.name,fxKinds[kind].name,preset.name) && e.p.rack(host).count==rack+1 && e.p.tracks[e.selected].fx==kind && e.p.tracks[e.selected].device==preset.state,"a preset inserts its effect with those settings")
        e.restore();try check(e.p==start,"in one undo step")
        e.redraw();paint(e);click(try find("Insert an effect after",e.zones),e)
        try check(e.pick(group.name,fxKinds[kind].name) && e.p.tracks[e.selected].device==Track.effect(kind,on:UUID()).device,"the effect itself comes with its standard settings")
        e.restore();for w in e.plugins.values {w.close()}
    }

    // MARK: Context menus
    func contexts()throws {
        let host=e.p.tracks.firstIndex{$0.instrument==helixID}!,echo=e.p.tracks.firstIndex{$0.fx==echoFX}!,start=e.p
        e.closeDock();e.openDock(host);paint(e)
        func row(_ r:Int,_ key:String?=nil)->Double {
            let i=e.strips.firstIndex{$0.track==r && $0.parameter==key}!
            return e.laneStart+(Double(i-e.trackTop)-e.trackFraction+0.5)*e.arrangementRow
        }
        rightClick(P(x:90,y:row(host)),e)
        try check(top(menu!.items)==["Instrument","Add Effect","Preset","Automation","Open Helix Window","Open in Piano Roll","Rename…","Color","More",duplicateTitle(host),"Delete Track"],"a track has \(top(menu!.items).count) rows: \(top(menu!.items))")
        try check(e.pick("Color","Gold") && e.p.tracks[host].color==5,"its color");e.restore()
        rightClick(P(x:90,y:row(host)),e)
        try check(e.pick("Instrument","3D","Lattice") && e.p.tracks[host].instrument==latticeID && e.p.tracks.count==start.tracks.count,"its instrument");e.restore()
        rightClick(P(x:90,y:row(echo)),e)
        try check(top(menu!.items).contains("Bypass") && top(menu!.items).last=="Delete Effect" && top(menu!.items).count<=11,"an effect has \(top(menu!.items).count) rows")
        let state=Track.effect(symmetryFX,on:UUID()).factory[1]
        try check(e.pick("Replace With","Duplicate","Symmetry",state.name) && e.p.tracks[echo].fx==symmetryFX && e.p.tracks[echo].device==state.state,"another effect takes its place with a preset");e.restore()
        try check(e.p==start,"each choice is one undo step")

        rightClick(P(x:e.timelineX+200,y:row(host)),e)
        try check(e.regionKeys.count==1 && top(menu!.items).contains("Quantize") && top(menu!.items).last=="Delete Region" && top(menu!.items).count<=10,"a region has \(top(menu!.items).count) rows: \(top(menu!.items))")
        try check(e.pick("Quantize","1/8") && e.regionRows[host][0].quantize?.division==8,"quantize from a menu")
        rightClick(P(x:e.timelineX+200,y:row(host)),e)
        try check(e.menuRow("Quantize","1/8")?.on==true && e.menuRow("Quantize")?.detail=="1/8","which then shows it");menu!.close();e.restore()

        let n=e.p.tracks[host].midi!.notes.first{$0.pitch==64}!
        let spot=P(x:e.keyArea.minX+(n.start+n.duration/2-e.rollStart)*e.rollScale,y:e.keyArea.maxY-(Double(n.pitch)+0.5-e.keyOffset)*e.pitchStep)
        rightClick(spot,e)
        try check(e.selection==[n.id] && menu!.items[0].title.hasPrefix("E4") && top(menu!.items).count<=10,"a note joins the selection and has \(top(menu!.items).count) rows")
        try check(e.pick("Velocity","Soft") && e.p.tracks[host].midi!.notes.first{$0.id==n.id}!.velocity==0.4,"its velocity");e.restore()
        rightClick(spot,e);try check(e.pick("Move","Octave Up") && e.p.tracks[host].midi!.notes.first{$0.id==n.id}!.pitch==76,"its place");e.restore()
        rightClick(spot,e);try check(e.pick("Delete Note") && !e.p.tracks[host].midi!.notes.contains{$0.id==n.id},"and it can go");e.restore()
        try check(e.p==start,"each of these is one undo step too")
        rightClick(P(x:e.timelineX+300,y:e.bottom+50),e)
        try check(e.pick("Add Marker Here") && e.p.markers?.count==1,"a marker from the ruler");paint(e)
        let mark=e.markerRect(e.p.markers![0]);rightClick(P(x:mark.minX+6,y:mark.midY),e)
        try check(top(menu!.items)==["Rename Marker…","Duplicate Marker","Delete Marker"] && e.pick("Delete Marker") && e.p.markers==nil,"and it goes again")
        e.restore();e.restore();try check(e.p==start,"both can be undone")
    }
    private func duplicateTitle(_ r:Int)->String {e.duplicateMenu(r).title}

    // MARK: The library
    func library()throws {
        let start=e.p
        func rows()->[Zone] {e.zones.filter{$0.rect.maxX<e.side && $0.rect.minY<e.bottom && $0.rect.minY>e.top && $0.help.contains("Drag")}}
        func fold(_ name:String)->Zone? {e.zones.last{$0.rect.maxX<=e.side && ($0.help.hasPrefix("Open "+name+" ") || $0.help.hasPrefix("Close "+name+" "))}}
        e.selectLane(e.p.tracks.firstIndex{$0.instrument==helixID}!);e.shelves=Shelves();e.showShelf(0);paint(e)
        try check(rows().contains{$0.help.contains("Helix")} && !rows().contains{$0.help.contains("Orrery")},"only the group of the selected track is open")
        let search=try find("Search by name",e.zones)
        try check(rows().allSatisfy{$0.rect.maxY<=e.bottom+0.01 && $0.rect.minY>search.y+13},"rows end where the list ends")
        click(P(x:60,y:fold("Shapes")!.rect.midY),e)
        try check(rows().contains{$0.help.contains("Confluence Rush")},"a click opens a group")
        click(P(x:60,y:fold("Shapes")!.rect.midY),e);try check(!rows().contains{$0.help.contains("Confluence Rush")},"and closes it")
        e.showInLibrary(4);paint(e)
        let offset=e.shelves.offset[0],view=e.viewStart,scale=e.beatScale
        scroll(-60,P(x:80,y:e.top+150));try check(e.shelves.offset[0]>offset && e.viewStart==view && e.beatScale==scale,"it scrolls on its own")
        scroll(9000,P(x:80,y:e.top+150));try check(e.shelves.offset[0]==0,"up to the first row")
        e.showInLibrary(3);paint(e)
        click(try find("Load Clover",e.zones),e);try check(e.p.tracks[e.stripTrack].instrument==3 && e.p.tracks.count==start.tracks.count,"a click loads the instrument");e.restore()
        e.showInLibrary(3);paint(e);let clover=try find("Load Clover",e.zones)
        e.pointer=clover;e.redraw();paint(e);click(try find("Add Clover as a new track",e.zones),e)
        try check(e.p.tracks.count==start.tracks.count+1 && e.p.tracks.last!.instrument==3 && e.p.tracks[e.stripTrack].instrument==3,"its + adds a track");e.restore()
        e.pointer=P(x:-1,y:-1);e.showInLibrary(3);paint(e);rightClick(try find("Load Clover",e.zones),e)
        try check(top(menu!.items).count==3 && e.pick("Add as New Track") && e.p.tracks.count==start.tracks.count+1,"so does its menu");e.restore()

        click(search,e);try check(e.shelves.field != nil,"a click on the field starts a search")
        func type(_ s:String) {e.shelves.field!.stringValue=s;e.shelves.keys!.controlTextDidChange(Notification(name:NSControl.textDidChangeNotification,object:e.shelves.field));paint(e)}
        func press(_ s:Selector) {_=e.shelves.keys!.control(e.shelves.field!,textView:NSTextView(),doCommandBy:s);paint(e)}
        type("glacier");try check(e.shelfMatches.contains(helixID),"it finds a pad by name")
        type("water");try check(e.shelfMatches.contains(8),"and a look");type("mirror");try check(e.shelfMatches.contains(latticeID) && e.shelfMatches.contains(heliographID) && !e.shelfMatches.contains(helixID),"wherever it is said")
        type("s");let found=e.shelfMatches;press(#selector(NSResponder.moveDown(_:)))
        try check(found.count>3 && e.shelves.lit==1 && instruments[found[0]].hasPrefix("S"),"names come first and the arrows step")
        press(#selector(NSResponder.insertNewline(_:)));try check(e.p.tracks[e.stripTrack].instrument==found[1] && e.shelves.field==nil,"Return loads the one that is lit");e.restore()
        try check(!e.shelves.query.isEmpty,"the list stays filtered");click(try find("Clear the search",e.zones),e);try check(e.shelves.query.isEmpty,"until it is cleared")
        e.startSearch();type("zzz");try check(rows().isEmpty,"no match shows no rows");press(#selector(NSResponder.cancelOperation(_:)));try check(e.shelves.field==nil && e.shelves.query.isEmpty,"Escape ends the search")
        e.showShelf(1);e.startSearch();type("room");try check(e.shelfMatches.contains(reverbFX),"effects are found by what they do")
        press(#selector(NSResponder.insertNewline(_:)));try check(e.p.tracks[e.selected].isFX && e.p.tracks.count==start.tracks.count+1,"and Return inserts one")
        e.restore();e.searchLibrary("");e.endSearch();e.showShelf(0);for w in e.plugins.values {w.close()}
        try check(e.p==start,"every step can be undone")
    }

    // MARK: Speed, on a very large project
    func speed()throws {
        func time(_ n:Int,_ action:()->Void)->Double {
            let start=CACurrentMediaTime();for _ in 0..<n {action()}
            return (CACurrentMediaTime()-start)*1000/Double(n)
        }
        func open(_ items:()->[MenuItem]) {e.showMenu(items(),nil,e,P(x:300,y:200));paint(menu!.panels[0].view);menu!.close()}
        // An error here must fail the test and not wait behind a dialog.
        var big=Project.giant()
        for i in big.tracks.indices {if let c=big.tracks[i].curves?["Width"] {big.tracks[i].curves=["Weight":c]}}
        try big.validate();try e.audio.load(big)
        e.replace(big);size(1400,880)
        let r=e.p.tracks.firstIndex{!$0.isFX && !e.p.rack(e.p.tracks.firstIndex(of:$0)!).isEmpty}!,lanes=e.p.tracks.count
        e.selectLane(r);paint(e)
        let first=time(1){open{e.laneItems(r)}},again=time(10){open{e.laneItems(r)}}
        try check(again<30,"with \(lanes) lanes a track menu opens in \(String(format:"%.1f, then %.1f",first,again)) ms")
        let ctx=bitmap(1400),old=NSGraphicsContext.current
        NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx,flipped:true);defer{NSGraphicsContext.current=old}
        let shelf=time(20){e.zones=[];e.library()}
        e.redraw();try check(shelf<8,"the library draws in \(String(format:"%.2f",shelf)) ms")
    }

    // MARK: Pictures
    func pictures()throws {
        let host=e.p.tracks.firstIndex{$0.instrument==helixID}!
        for (w,h,tail) in [(1400.0,880.0,""),(1024.0,704.0,"Small")] {
            size(w,h);e.shelves=Shelves();e.selectLane(host);e.openDock(host);e.trackTop=0;e.trackFraction=0;e.redraw();paint(e)
            func row(_ r:Int,_ key:String?=nil)->Double {
                let i=e.strips.firstIndex{$0.track==r && $0.parameter==key}!
                return e.laneStart+(Double(i-e.trackTop)-e.trackFraction+0.5)*e.arrangementRow
            }
            func show(_ name:String,_ path:String...)throws {
                guard let menu else{throw Problem("No menu for "+name)}
                menu.open(path);try snap(name+tail);menu.close()
            }
            try snap("Shelf"+tail)
            e.showInLibrary(4);paint(e);try snap("ShelfOpen"+tail)
            e.showShelf(1);paint(e);try snap("ShelfEffects"+tail)
            e.showShelf(0);e.startSearch();e.shelves.field!.stringValue="mirr";e.searchLibrary("mirr");paint(e);try snap("ShelfSearch"+tail)
            e.searchLibrary("");e.endSearch()
            e.showInLibrary(popID);paint(e);e.pointer=try find("Pop · Visual only",e.zones);e.redraw();try snap("ShelfHover"+tail)
            e.pointer=P(x:-1,y:-1);e.shelves=Shelves();e.selectLane(host);e.redraw();paint(e)
            click(try find("Add a track",e.zones),e);try show("MenuTrack","3D")
            click(try find("Add a track",e.zones),e);menu!.search("dr");try show("MenuTrackSearch")
            e.rackTop=9;e.redraw();paint(e)
            click(try find("Insert an effect after",e.zones),e);try show("MenuEffect","Duplicate","Echo")
            rightClick(P(x:90,y:row(host)),e);try show("MenuTrackRow","Instrument","Shapes")
            rightClick(P(x:90,y:row(host)),e);try show("MenuTrackMore","More")
            rightClick(P(x:90,y:row(host+0)),e);try show("MenuTrackCurves","Automation")
            rightClick(P(x:e.timelineX+200,y:row(host)),e);try show("MenuRegion","Quantize")
            rightClick(P(x:e.timelineX+300,y:e.bottom+50),e);try show("MenuRuler")
            click(try find("Assign visual effects",e.zones),e);try show("MenuMap","E4")
            click(try find("Set BPM",e.zones),e);try show("MenuTempo","Metronome")
            click(try find("Choose a pattern",e.zones),e);try show("MenuDemos","Instruments")
            click(try find("MIDI grid · Notes snap",e.zones),e);try show("MenuGrid","1/8 Triplet")
            rightClick(P(x:e.keyArea.maxX-40,y:e.keyArea.midY),e);try show("MenuBlank","Grid")
            e.lengthMenu(P(x:60,y:e.bottom+70));try show("MenuLength","Add 4 Bars")
            e.toggleControls(host);e.redraw();paint(e)
            if let i=e.strips.firstIndex(where:{$0.track==host && $0.parameter != nil}) {
                rightClick(P(x:90,y:e.laneStart+(Double(i-e.trackTop)-e.trackFraction+0.5)*e.arrangementRow),e);try show("MenuCurve")
            }
            e.toggleControls(host);e.redraw();paint(e)
            let n=e.p.tracks[host].midi!.notes.first{$0.pitch==64}!
            rightClick(P(x:e.keyArea.minX+(n.start+n.duration/2-e.rollStart)*e.rollScale,y:e.keyArea.maxY-(Double(n.pitch)+0.5-e.keyOffset)*e.pitchStep),e);try show("MenuNote","Move")
            e.edit{$0.markers=[Marker(beat:8,name:"Verse"),Marker(beat:16,name:"Chorus")]};paint(e)
            let mark=e.markerRect(e.p.markers![0]);rightClick(P(x:mark.minX+6,y:mark.midY),e);try show("MenuMarker");e.restore()
        }
        size(1400,880)
        e.openPlugin(host);let view=e.plugins[e.p.tracks[host].midi!.id]!.view;paint(view)
        func show(_ v:Desk,_ name:String,_ path:String...)throws {
            guard let menu else{throw Problem("No menu for "+name)}
            menu.open(path);try shot(v,name);menu.close()
        }
        click(try find("Choose what each MIDI note does",view.zones),view);try show(view,"MenuPluginMap","C4")
        let next=try find("Next preset",view.zones);click(P(x:next.x-100,y:next.y),view);try show(view,"MenuPluginPreset")
        let dial=view.menuZones[0].rect;rightClick(P(x:dial.midX,y:dial.midY),view);try show(view,"MenuPluginKnob","MIDI Learn")
        e.toggleMixer();let board=e.mixerPanel!.board
        board.window?.setContentSize(NSSize(width:760,height:430));paint(board)
        try shot(board,"MixerSlots")
        click(try find("Insert an effect on",board.zones),board);try show(board,"MenuMixer","Look","Light")
        e.toggleMixer();for w in e.plugins.values {w.close()}
        for (name,make) in [("Stack",{Project.stackedDemo()}),("Clones",{Project.cloneDemo()}),("Passage",{Project.passageDemo()}),("Loom",{Project.loomDemo()})] as [(String,()->Project)] {
            e.replace(make());e.redraw();paint(e)
            if name=="Stack" {
                let i=e.strips.firstIndex{$0.track==nil}!
                rightClick(P(x:90,y:e.laneStart+(Double(i-e.trackTop)-e.trackFraction+0.5)*e.arrangementRow),e)
                try snap("MenuStack");menu?.close();continue
            }
            let r=name=="Clones" ? e.p.tracks.firstIndex{$0.fx==clonesFX}!:e.p.tracks.firstIndex{$0.instrument==(name=="Loom" ? loomID:passageID)}!
            e.selectLane(r);e.openPlugin(r)
            let v=e.plugins[e.p.tracks[r].midi!.id]!.view;paint(v)
            click(try find(name=="Clones" ? "Keep one action running":name=="Loom" ? "How far the two layers":"How the walls are built",v.zones),v)
            try show(v,"Menu"+name)
            if name=="Clones" {click(try find("Take",v.zones),v);try show(v,"MenuClonesMix","All Pads")}
            for w in e.plugins.values {w.close()}
        }
    }
}

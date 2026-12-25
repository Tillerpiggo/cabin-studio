import AppKit
import Metal
import QuartzCore

// `--latency --photo`: the real window with its real run loop, photographed as the
// screen shows it, layers and all. The screenshots of `--screens` only hold what
// the panes draw. `later` moves the clock of every animation.
@discardableResult func photograph(_ view:NSView,_ name:String,later:Double=0)throws->CGImage {
    guard let root=view.layer,let parent=root.superlayer,let gpu=Gpu.shared else{throw Problem("No layers to photograph")}
    let scale=view.window?.backingScaleFactor ?? 2,w=Int(view.bounds.width*scale),h=Int(view.bounds.height*scale)
    let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:w,height:h,mipmapped:false)
    d.usage=[.renderTarget,.shaderRead];d.storageMode = .shared
    guard let film=gpu.device.makeTexture(descriptor:d) else{throw Problem("No texture for the photograph")}
    let camera=CARenderer(mtlTexture:film,options:[kCARendererColorSpace:rgbSpace,kCARendererMetalCommandQueue:gpu.queue])
    let index=parent.sublayers?.firstIndex{$0===root} ?? 0,place=(root.anchorPoint,root.position),holder=CALayer()
    CATransaction.begin();CATransaction.setDisableActions(true)
    holder.frame=R(x:0,y:0,width:w,height:h)
    root.removeFromSuperlayer();holder.addSublayer(root)
    root.anchorPoint = .zero;root.position = .zero;root.transform=CATransform3DMakeScale(scale,scale,1)
    camera.layer=holder;camera.bounds=holder.bounds
    CATransaction.commit();CATransaction.flush()
    camera.beginFrame(atTime:CACurrentMediaTime()+later,timeStamp:nil);camera.addUpdate(camera.bounds);camera.render();camera.endFrame()
    if let done=gpu.queue.makeCommandBuffer() {done.commit();done.waitUntilCompleted()}
    CATransaction.begin();CATransaction.setDisableActions(true)
    camera.layer=nil
    root.removeFromSuperlayer();root.transform=CATransform3DIdentity;(root.anchorPoint,root.position)=place
    parent.insertSublayer(root,at:UInt32(index))
    CATransaction.commit();CATransaction.flush()
    let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:rgbSpace,bitmapInfo:flags)!
    // Core Animation counts rows from the bottom.
    for y in 0..<h {film.getBytes(ctx.data!+(h-1-y)*w*4,bytesPerRow:w*4,from:MTLRegionMake2D(0,y,w,1),mipmapLevel:0)}
    let photo=ctx.makeImage()!
    try png(photo,"build/\(name).png")
    return photo
}
// Runs one step after the other in the real run loop, each some seconds after the
// one before and once `when` holds, and ends the program.
private struct Step {var wait=0.2,when:()->Bool={true};let body:()throws->Void}
private func steps(_ list:[Step],_ patience:Double=40) {
    guard let first=list.first else{exit(0)}
    DispatchQueue.main.asyncAfter(deadline:.now()+first.wait){
        if !first.when() {
            if patience<0 {print("Live window: step \(list.count) from the end never got ready");exit(1)}
            var again=first;again.wait=0.05
            steps([again]+list.dropFirst(),patience-0.05);return
        }
        do{try first.body()}catch{print(error);exit(1)}
        steps(Array(list.dropFirst()))
    }
}
func livePhotos(_ e:Editor)throws {
    func need(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Live window: "+what)}}
    func bytes(_ i:CGImage)->Data {i.dataProvider!.data! as Data}
    func open(_ p:Project,_ beat:Double,_ lane:Int?=nil) {
        e.saved=e.p;e.replace(p);e.until=0;if let lane {e.selectLane(lane)};e.seek(beat)
    }
    // The last clip takes a moment to fade in.
    var calm=0
    let drawn={()->Bool in
        calm=e.deck.store.settled && !e.deck.roll.places.isEmpty ? calm+1:0
        guard calm>8 else{return false}
        calm=0;return true
    }
    // The real mouse may move at any time.
    func rest(_ pitch:Double)->Bool {let k=e.keyArea;e.pointer=P(x:k.minX-40,y:k.maxY-e.pitchStep*pitch);return e.deck.store.settled && e.deck.card?.spot != nil}
    // Every still clip on the screen must be its own tile, the right way up.
    func compare(_ keys:KeyScreens,_ photo:CGImage,_ scale:Double,_ what:String)throws {
        var worst=0.0
        for p in keys.places {
            guard let s=keys.films[p.pitch]?.sheet,let all=s.image else{throw Problem("Live window: \(what), no clip on \(pitchName(p.pitch))")}
            func tile(_ i:Int)->[Double] {coarse(all.cropping(to:s.view(i,p.rect.width/p.rect.height))!)}
            let r=R(x:p.rect.minX*scale,y:p.rect.minY*scale,width:p.rect.width*scale,height:p.rect.height*scale)
            let seen=coarse(photo.cropping(to:r)!),own=apart(seen,tile(s.still)),mirrored=apart(seen,tile((KeySheet.down-1-s.still/KeySheet.across)*KeySheet.across+s.still%KeySheet.across))
            worst=max(worst,own)
            try need(own<12 && own<=mirrored+1,"\(what), \(pitchName(p.pitch)) shows another moment: \(own) from its own, \(mirrored) from the mirrored one")
        }
        print(what,keys.places.count,"clips, at most",String(format:"%.1f",worst),"of 255 from their tiles")
    }
    // `name=Glade at=9.4`: just the window with this demo, for the README.
    func option(_ key:String)->String? {CommandLine.arguments.first{$0.hasPrefix(key+"=")}.map{String($0.dropFirst(key.count+1))}}
    if let name=option("name") {
        guard let p=try benchProjects().first(where:{$0.name==name}) else{throw Problem("No demo is called "+name)}
        open(p,option("at").flatMap{Double($0)} ?? 4)
        steps([Step(wait:1.5,when:drawn){try photograph(e,"Photo"+name)}]);return
    }
    let scale=e.window?.backingScaleFactor ?? 2
    open(.glassGarden(),5.3,4)
    steps([Step(wait:1.2,when:{e.display.showMetal && e.duo.showMetal && !e.duo.busy && !e.duo.pending}){
        try need(e.display.showMetal && e.duo.showMetal,"both pictures must stay on the graphics processor")
        guard let left=e.duo.photo else{throw Problem("Live window: no left picture")}
        try need(bytes(left)==bytes(e.soloPicture(left.width)),"the left picture must be the track alone")
        open(.helixDemo(),8.7);e.play()
    },Step(wait:1.5){
        print("frames",e.display.frames,"direct",e.display.directFrames,"left",e.duo.frames)
        try need(e.duo.showMetal && e.solo.subject.same,"one instrument is drawn once and shown twice")
        try photograph(e,"PhotoHelix")
        e.stop();KeyDeck.still=true
    },Step(wait:0.8,when:drawn){
        try compare(e.deck.roll,photograph(e,"PhotoStill"),scale,"Helix")
        KeyDeck.still=false
    },Step(wait:0.8,when:{rest(3.5) && drawn()}){
        // It rests on a key, then on the one above it.
        let card=e.deck.card!
        try need(card.spot?.pitch==63 && card.isVisible && card.face.title=="Twin","the card must show the key under the pointer, not \(card.face.title)")
        try photograph(card.face,"PhotoCard")
        e.pointer.y-=e.pitchStep
    },Step(wait:0.15){
        try need(e.deck.card?.spot?.pitch==64,"the next card must follow at once")
        e.pointer=P(x:-1,y:-1)
    },Step(wait:0.15){
        try need(e.deck.card?.spot==nil && e.deck.card?.isVisible==false,"the card must go with the pointer")
        var r=0;e.edit{r=$0.insertEffect(tunnelFX,on:3)}
        e.selectLane(r);e.fitPitches();e.toggleTyping()
    },Step(wait:0.5,when:{drawn() && e.typing != nil}){
        try photograph(e,"PhotoEffect");try photograph(e.typing!,"PhotoTyping")
        e.toggleTyping();open(.rosetteDemo(),4.2);e.showDetail(3)
    },Step(wait:0.5,when:drawn){
        try photograph(e,"PhotoBar")
        KeyDeck.still=true
    },Step(wait:0.8){
        try compare(e.deck.roll,photograph(e,"PhotoBarStill"),scale,"One bar of Rosette")
        // Its keys are narrow. A wide clip shows its middle there.
        open(.helixDemo(),0);e.showDetail(3)
    },Step(wait:0.8,when:{drawn() && e.deck.roll.films.values.allSatisfy{$0.sheet != nil}}){
        try compare(e.deck.roll,photograph(e,"PhotoBarWide"),scale,"One bar of Helix")
        KeyDeck.still=false
        // Nothing is left running where nobody can see it.
        e.showPerformance(true)
    },Step(wait:0.3){
        try need(e.deck.roll.glass.isHidden && e.deck.roll.films.isEmpty,"performance mode must let go of the clips")
        e.showPerformance(false)
    },Step(wait:0.3){
        try need(!e.deck.roll.films.isEmpty,"the clips must come back")
    }])
}

// `--latency --live`: does the instrument view slow the finished picture? The
// same song plays with it on and off in turns, so that other programs on the
// graphics processor disturb both alike. With `--clips` the turns are with and
// without clips of keys to draw.
func liveTiming(_ e:Editor)throws {
    let args=CommandLine.arguments
    // Two heavy instruments at once, one of them made of models.
    var party=Project.helixDemo().forEditing(),garden=Project.gladeDemo().tracks.first{$0.instrument==gladeID}!
    garden.parent=nil;party.version=5;party.name="Helix in the garden";party.tracks.append(garden)
    var projects=[Project.helixDemo(),.glassGarden(),.cloneDemo(),.seismic(),.hyperspace(),try .song(),party]
    if let i=args.firstIndex(of:"--file") {projects=try args[(i+1)...].prefix{!$0.hasPrefix("-")}.map{try JSONDecoder().decode(Project.self,from:Data(contentsOf:URL(fileURLWithPath:$0)))}}
    if args.contains("--giant") {projects=[.giant()]}
    let slice=1.2,rounds=args.contains("--giant") ? 10:6,clips=args.contains("--clips")
    var turn=true,drawn=0
    // More clips than a turn has time for. The piano is closed, or it would ask
    // for its own.
    func switchOver() {
        if !clips {e.duo.on=turn;return}
        let store=e.deck.store,lane=e.p.tracks[e.selected],keys=(0..<12).compactMap{lane.action(lane.visualFX ? lane.padKey($0):52+$0)}
        drawn+=turn ? -store.drawn:store.drawn
        store.forget()
        guard turn else{return}
        store.want((0..<60).flatMap{ i in
            var look=e.p.keyLook(e.selected);look.lane.height=0.5+Double(i)*0.02
            let cast=KeyCast(look);return keys.map{cast.order($0)}
        })
    }
    struct Tally {var gaps=[Double](),frames=0,solo=0,cost=0.0,time=0.0}
    var project = -1,round=0,began=0.0,last=0.0,seen=0,solo=0,tallies=[Tally(),Tally()]
    func line(_ t:Tally,_ name:String) {
        let g=t.gaps.sorted(),n=max(1,g.count)
        print(String(format:"  %@  %5.1f fps  gap median %5.1f  p95 %5.1f  max %5.1f ms  render %5.2f ms   left %5.1f fps",name,Double(t.frames)/t.time,g.isEmpty ? 0:g[n/2],g.isEmpty ? 0:g[min(n-1,n*95/100)],g.last ?? 0,t.cost/Double(rounds/2),Double(t.solo)/t.time))
    }
    func next() {
        project+=1;round=0;tallies=[Tally(),Tally()]
        guard project<projects.count else{e.stop();exit(0)}
        e.stop();e.saved=e.p;e.replace(projects[project]);e.until=0
        // The busiest instrument that is not the only one.
        if let r=e.p.tracks.indices.filter({e.p.enabled($0) && !e.p.tracks[$0].isFX}).max(by:{(e.p.tracks[$0].midi?.notes.count ?? 0)<(e.p.tracks[$1].midi?.notes.count ?? 0)}) {e.selectLane(r)}
        if clips {e.closeDock()}
        drawn=0;e.seek(e.p.length*0.3);e.play()
        print(e.p.name,"·",e.solo.subject.name,e.solo.subject.same ? "(same picture)":"");fflush(stdout)
        began=e.now+0.8;turn=true;switchOver()
    }
    next()
    let timer=Timer(timeInterval:0.001,repeats:true){ _ in
        let t=e.now
        guard t>=began else{seen=e.display.frames;solo=e.duo.frames;last=0;return}
        let k=turn ? 1:0
        if e.display.frames != seen {
            if last>0 {tallies[k].gaps.append((t-last)*1000)}
            tallies[k].frames+=e.display.frames-seen;seen=e.display.frames;last=t
        }
        guard t-began>=slice else{return}
        tallies[k].solo+=e.duo.frames-solo;tallies[k].time+=t-began;tallies[k].cost+=e.display.average*1000
        round+=1
        if round==rounds {
            line(tallies[0],"off");line(tallies[1],"on ")
            if clips {print("  ",drawn+(turn ? e.deck.store.drawn:0),"clips drawn meanwhile")}
            fflush(stdout);next();return
        }
        let size=e.stageRect;turn.toggle();switchOver();e.invalidate()
        precondition(e.stageRect.size==size.size)
        began=t+(clips ? 0.05:0.3)
    }
    RunLoop.main.add(timer,forMode:.common)
}

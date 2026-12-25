import AppKit
extension Editor {
    func timeline(){
        beginHover(.tracks)
        let y=bottom, x=side+10, w=width-x-24, step=w/16
        let h=height-bottom-26, row=floor((h-103)/Double(laneCount))
        let pianoMode=isPart && roll && !automate
        positionTracks(Double(trackTop)+(arranging ? trackFraction:0))
        box(R(x:0,y:y,width:width,height:h),panelFill)
        box(R(x:0,y:y,width:width,height:1),border)
        let a=y+22
        let label=R(x:12,y:y+8,width:side-24,height:28)
        box(label,button,6)
        symbol("rectangle.stack",27,a,13,violet)
        text(p.name,43,a,12,white,.semibold,0,false,side-87)
        symbol("chevron.down",side-29,a,10,dim)
        tap(label,"Choose a pattern or open the full mapped song"){self.presets()}
        pill(R(x:x,y:y+9,width:64,height:26),"Tracks","Fit the entire arrangement",arranging){
            if !self.arranging {self.openDock(self.selected)}
            self.fitSong()
        }
        pill(R(x:x+68,y:y+9,width:57,height:26),"Piano","Show or hide the full piano roll · Tab",docked){
            self.toggleDock()
        }
        pill(R(x:x+129,y:y+9,width:50,height:26),"Auto","Toggle this track’s automation",arranging ? openControls.contains(selected):automate){
            if self.arranging {self.toggleControls(self.selected)}
            else {self.automate.toggle()}
        }
        if arranging {arrangementTools(x,a)} else {
        icon("chevron.left",x+201,a,"Previous bar  ·  ["){self.seek(Double(max(0,self.bar-1)*4))}
        text(String(format:"%03d / %03d",bar+1,p.bars),x+263,a,12,white,.medium,0.5,true)
        icon("chevron.right",x+325,a,"Next bar  ·  ]"){self.seek(Double(min(self.bar+1,self.p.bars-1)*4))}
        icon("plus",x+366,a,"Append a blank bar",p.score ? dim:soft,button,26){self.addBar(false)}
        icon("square.on.square",x+398,a,"Duplicate this bar at the end",p.score ? dim:soft,button,26){self.addBar(true)}
        icon("eraser",x+430,a,"Clear selected voice in this bar",soft,button,26){self.clearBar()}
        if w>855 {
            if isPart,let m=p.tracks[selected].midi {
                pill(R(x:width-396,y:y+9,width:118,height:26),m.input==0 ? "Input · Selected ⌄":"Input · Ch \(m.input) ⌄","Rename & route MIDI"){self.settings()}
            } else {
                pill(R(x:width-396,y:y+9,width:118,height:26),"Confluence Rush","Open the mapped song",p.score){self.demo()}
            }
        }
        }
        if !arranging {
            let add=R(x:width-270,y:y+9,width:126,height:26)
            box(add,violet,6,hot(add) ? 1:0.9)
            text("＋ MIDI Track",add.midX,add.midY,12,ground,.bold,0.5)
            tap(add,"Add an independent visual MIDI track · ⌘T"){self.addPart()}
        }
        pill(R(x:width-137,y:y+9,width:114,height:26),"＋  Audio / MIDI","Import audio or a MIDI file  ·  ⌘I"){self.open(true)}
        if arranging {drawArrangement();pianoZones=zones.count;return}
        let overview=R(x:x,y:y+46,width:w,height:30)
        box(overview,ground,4)
        let audioName=audio.url?.deletingPathExtension().lastPathComponent
        symbol(audioName==nil ? "rectangle.split.3x1":"waveform",27,overview.midY,13,dim)
        text(audioName ?? "Arrangement",44,overview.midY,11.5,soft,.medium,0,false,side-(audioName==nil ? 88:164))
        if audioName != nil {
            let label=p.detected.map{bpmText($0)+" BPM ⌄"} ?? "Detect ⌄"
            pill(R(x:side-119,y:overview.minY+3,width:80,height:24),label,"Tempo estimate · Click for options",true){
                if self.p.detected==nil {self.reanalyze()}else{self.tempoMenu()}
            }
        }
        if audioName != nil {
            icon("xmark",side-24,overview.midY,"Remove backing audio",dim,nil,22){self.detach()}
        }
        if overviewWidth != w {overviewCache=nil}
        if overviewCache==nil {
            overviewWidth=w
            overviewCache=plate(overview,ground){
            let x=0.0
            if let clip=audio.clip {
                let ratio=clip.duration*p.tempo/60/p.length
                for i in 0..<Int(w/2) {
                    let index=Int(Double(i*2)/w*Double(clip.peaks.count)/ratio)
                    if index>=clip.peaks.count {break}
                    let dy=clamp(Double(clip.peaks[index])*13,0.6,13)
                    box(R(x:x+Double(i*2),y:15-dy,width:1,height:dy*2),violet)
                }
            }else{
                for (r,tr) in p.shown.map({p.tracks[$0]}).enumerated() {
                    let dy=24/Double(p.shown.count)
                    let alpha=p.enabled(r) ? 0.7:0.2
                    func mark(_ t:Double,_ d:Double) {
                        box(R(x:x+t*w/p.length,y:0+3+Double(r)*dy,width:max(1,min(d,p.length-t)*w/p.length),height:max(1,dy*0.7)),tones[tr.color],1,alpha)
                    }
                    for k in tr.hits.keys {mark(Double(k)/4,0.2)}
                    if let m=tr.midi {for note in m.notes {mark(note.start,note.duration)}}
                }
            }
            }
        }
        overviewCache?.draw()
        let span=w*4/p.length
        outline(R(x:x+span*Double(bar),y:overview.minY,width:min(w,max(4,span)),height:30),violet,4,0.6)
        box(R(x:x+w*pos/p.length,y:overview.minY,width:2,height:30),white)
        zone(overview,"Drag to scrub through the entire arrangement"){point,_ in self.seek((point.x-x)/w*self.p.length)}
        let start=y+102
        laneHeader(start)
        let gutter=pianoMode ? 42.0:0.0
        if pianoMode {
            icon("minus",x+10,start-12,"Lower pitch range by an octave",soft,nil,18){self.low=max(0,self.low-12)}
            icon("plus",x+31,start-12,"Raise pitch range by an octave",soft,nil,18){self.low=min(128-self.pitchCount,self.low+12)}
        }
        for i in 0..<16 {
            let a=i%4==0
            text(a ? "\(i/4+1)":["","e","+","a"][i%4],x+gutter+(Double(i)+0.5)*(w-gutter)/16,start-13,11,a ? white:dim,a ? .bold:.medium,0.5,true)
        }
        let base=bar*16
        zone(R(x:x+gutter,y:start-23,width:w-gutter,height:23),"Scrub this bar"){pt,_ in self.seek(Double(base)/4+clamp((pt.x-x-gutter)/(w-gutter),0,0.9999)*4)}
        for (slot,r) in p.shown.dropFirst(trackTop).prefix(laneCount).enumerated() {
            let tr=p.tracks[r],c=tones[tr.color],top=start+Double(slot)*row
            lane(r,top,row)
            if automate || pianoMode {continue}
            let grid=R(x:x,y:top,width:w,height:row-4)
            if r>=3 {preview(r,grid);continue}
            var steps=[Int:Double](),chosen=Set<Int>()
            for n in scene.project.tracks[r].midi?.notes ?? [] {
                let k=Int(n.start*4)
                steps[k]=max(steps[k] ?? 0,n.velocity)
                if r==selected && selection.contains(n.id) {chosen.insert(k)}
            }
            for i in 0..<16 {
                let rect=R(x:x+Double(i)*step+(i%4==0 ? 2:0),y:top,width:step-(i%4==0 ? 6:4),height:row-4)
                let v=steps[base+i]
                let active=p.enabled(r), current=Int(pos*4)==base+i
                box(rect,i/4%2==0 ? 0x2c303b:0x242732,5)
                if let v {
                    box(rect,c,5,active ? 0.4+0.57*v:0.17)
                    box(R(x:rect.minX+6,y:rect.maxY-7,width:(rect.width-12)*v,height:2),ground,1,0.47)
                }
                let hover=hot(rect)
                if chosen.contains(base+i) {outline(rect,white,5,1,2)}
                else if hover || current && playing{outline(rect,white,5,0.82,1.5)}
            }
            zone(grid,"Click or drag to paint steps  ·  Drag a hit to move it, ⌥ drag to copy  ·  Delete removes it  ·  Shift-drag vertically to set velocity"){pt,first in
                let i=base+clamp(Int(((self.shift ? self.origin.x:pt.x)-x)/step),0,15)
                guard Double(i)<self.p.length*4 else{return}
                if first {
                    self.direct.steps=nil
                    if !self.shift && self.pressHit(r,i) {return}
                    self.selectLane(r);self.direct.stepped=false;self.lastCell = -1
                }else if self.direct.steps != nil {self.dragHit(r,i);return}
                self.stepOnce()
                if self.shift {
                    self.p.tracks[r].paintStep(r,i,clamp((grid.maxY-pt.y)/grid.height,0.08,1),adjust:true)
                } else {
                    if self.lastCell==i{return}
                    let k=self.lastCell<0 ? i:self.lastCell
                    for j in min(k,i)...max(k,i){self.p.tracks[r].paintStep(r,j,0.9)}
                    self.lastCell=i
                    if first && !self.playing && self.p.enabled(r) {
                        self.listen(tr.hitNote(r,Double(i)/4,Hit()))
                    }
                }
                self.sync()
                // What was just painted is what Delete takes away.
                if !self.shift {
                    self.noteFocus=true;self.regionKeys=[]
                    self.selection=(first ? []:self.selection).union(self.hits(r,i))
                }
            }
        }
        if automate {envelope(rollBounds(),base,step)}else if pianoMode{piano(rollBounds())}
        let u=pos/4-Double(bar)
        if u>=0 && u<1 {
            let head=x+gutter+(w-gutter)*u
            box(R(x:head-1,y:start-4,width:2,height:row*Double(laneCount)),white,1,0.88)
            box(R(x:head-4,y:start-6,width:8,height:5),white,2)
        }
    }
    func envelope(_ a:R,_ base:Int,_ step:Double){
        let r=selected, tr=p.tracks[r],c=accentColor
        box(a,ground,5)
        let path=NSBezierPath()
        for i in 0...16 {
            let x=a.minX+Double(i)*step
            box(R(x:x,y:a.minY,width:1,height:a.height),border)
            let y=a.maxY-tr.value(Double(i+base)/4)*a.height/2
            if i==0 {path.move(to:P(x:x,y:y))}else{path.line(to:P(x:x,y:y))}
            if tr.envelope[i+base] != nil {box(R(x:x-4,y:y-4,width:8,height:8),c,4)}
        }
        ink(c).setStroke();path.lineWidth=2;path.stroke()
        let plot=Plot(x:a.minX-Double(base)*step,step:step,top:a.minY,height:a.height)
        drawPoints(r,"Height",plot,a)
        text("2×",a.minX+6,a.minY+11,10,dim)
        text("0×",a.minX+6,a.maxY-11,10,dim)
        zone(a,"Click or drag to draw height keyframes  ·  Drag a point to move it, ⌥ drag to copy  ·  Shift to erase"){pt,first in
            self.bend(r,"Height",plot,base...(base+15),pt,first)
        }
    }
    func presets(){
        let menu=NSMenu()
        for i in 0...21 {
            if i==4 {menu.addItem(.separator())}
            let titles=["Confluence Rush · Full song","Empty project","Glass Garden · MIDI demo","Afterglow · Track stacks","Supernova · Particle demo","Eventide · Water scene","Seismic · Bass demo","Helix · Stacked shapes","Lattice · Mirror stage","Rosette · Drum-played ink","Loom · Drum-played thread","Rift · Drum-played damage","Murmur · A million particles","Masque · Dancing masks","Solids · Ray-traced objects","Pop · Flat color","Hyperspace · Light, motion, tunnel, texture","Passage · Endless tunnel"]
            let label=i<4 ? Project.beat(i).name:titles[i-4]
            let item=menu.addItem(withTitle:label,action:#selector(preset(_:)),keyEquivalent:"")
            item.tag=i;item.target=self
        }
        menu.popUp(positioning:nil,at:P(x:12,y:bottom+39),in:self)
    }
    @objc func preset(_ item:NSMenuItem){
        if item.tag==21 {replace(.passageDemo())}else if item.tag==20 {replace(.hyperspace())}else if item.tag==19 {replace(.popDemo())}else if item.tag==18 {replace(.solidsDemo())}else if item.tag==17 {replace(.masqueDemo())}else if item.tag==16 {replace(.murmurDemo())}else if item.tag==15 {replace(.riftDemo())}else if item.tag==14 {replace(.loomDemo())}else if item.tag==13 {replace(.rosetteDemo())}else if item.tag==12 {replace(.latticeDemo())}else if item.tag==11 {replace(.helixDemo())}else if item.tag==10 {replace(.seismic())}else if item.tag==9 {replace(.eventide())}else if item.tag==8 {replace(.supernova())}else if item.tag==7 {replace(.stackedDemo())}else if item.tag==6 {replace(.glassGarden())}else if item.tag==4 {demo()}else{replace(item.tag==5 ? Project(name:"Untitled"):Project.beat(item.tag))}
    }
}

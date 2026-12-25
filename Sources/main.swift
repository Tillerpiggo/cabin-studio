import AppKit

// Record shows its plain R in the menu, but the editor handles the key. A menu
// that acted on it would take the letter from Musical Typing and name fields.
final class MainMenu:NSMenu {
    override func performKeyEquivalent(with e:NSEvent)->Bool {
        e.modifierFlags.contains(.command) && super.performKeyEquivalent(with:e)
    }
}
final class Host:NSObject,NSApplicationDelegate,NSWindowDelegate,NSMenuItemValidation {
    var window:NSWindow!
    var editor:Editor!
    var initialFile:URL?
    func application(_ sender:NSApplication,openFile filename:String)->Bool {
        let url=URL(fileURLWithPath:filename)
        if let editor {editor.load(url)}else{initialFile=url}
        return true
    }
    var commands=[Action]()
    func menus(){
        let bar=MainMenu()
        func group(_ label:String)->NSMenu {
            let item=NSMenuItem();bar.addItem(item)
            let sub=NSMenu(title:label);item.submenu=sub;return sub
        }
        func add(_ menu:NSMenu,_ name:String,_ key:String="",_ action:@escaping Action){
            let item=menu.addItem(withTitle:name,action:#selector(execute(_:)),keyEquivalent:key)
            item.target=self;item.tag=commands.count;commands.append(action)
        }
        let app=group("Cabin Studio"), file=group("File"), edit=group("Edit"), view=group("Transport"), help=group("Help")
        let e=editor!
        add(app,"About Cabin Studio"){NSApp.orderFrontStandardAboutPanel(nil)}
        app.addItem(.separator())
        app.addItem(withTitle:"Hide Cabin Studio",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        app.addItem(withTitle:"Quit Cabin Studio",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        add(file,"New Project","n"){e.replace(Project(name:"Untitled"))}
        add(file,"Open…","o"){e.open()}
        let recent=NSMenuItem(title:"Open Recent",action:nil,keyEquivalent:"");file.addItem(recent)
        let list=NSMenu();recent.submenu=list
        e.recentChanged={ [weak self] in
            guard let self else{return}
            list.removeAllItems()
            for path in UserDefaults.standard.stringArray(forKey:"RecentProjects") ?? [] where FileManager.default.fileExists(atPath:path) {
                add(list,(path as NSString).lastPathComponent){e.load(URL(fileURLWithPath:path))}
            }
            if list.items.isEmpty {list.addItem(withTitle:"No Recent Projects",action:nil,keyEquivalent:"")}
            _=self
        }
        e.recentChanged?()
        add(file,"Save","s"){e.save()}
        add(file,"Save As…","S"){e.save(true)}
        file.addItem(.separator())
        for s in stagings {add(file,"Add \(s.name) Visual Track"){e.addHelix(s.id)}}
        add(file,"Add Solids Visual Track"){e.addHelix(solidsID)}
        add(file,"Add Pop Visual Track"){e.addHelix(popID)}
        add(file,"Add Murmur Drum Visual Track","I"){e.addHelix(murmurID)}
        add(file,"Add Passage Visual Track"){e.addHelix(passageID)}
        add(file,"Add Masque Visual Track"){e.addHelix(masqueID)}
        add(file,"Add Rift Drum Visual Track","W"){e.addHelix(riftID)}
        add(file,"Add Loom Drum Visual Track","L"){e.addHelix(loomID)}
        add(file,"Add Rosette Drum Visual Track","R"){e.addHelix(rosetteID)}
        add(file,"Add Lattice Visual Track","Y"){e.addHelix(latticeID)}
        add(file,"Add Helix Visual Track","U"){e.addHelix()}
        add(file,"Add Seismic Bass Track","b"){e.addSeismic()}
        file.addItem(.separator())
        add(file,"Detect Audio Tempo…"){e.reanalyze()}
        add(file,"Import Audio or MIDI…","i"){e.open(true)}
        add(file,"Import 3D Model…","i"){e.chooseModel()}
        file.items.last?.keyEquivalentModifierMask=[.command,.option]
        add(file,"Stop Importing 3D Model"){e.importing?.cancel()}
        add(file,"Map Attacks from Audio…"){e.analyze()}
        add(file,"Export MIDI Notes…","M"){e.exportNotes()}
        add(file,"Export Movie…","e"){e.export()}
        file.addItem(.separator())
        for i in 0..<4 {add(file,"Load "+Project.beat(i).name){e.replace(.beat(i))}}
        add(file,"Load Hyperspace · Light, Motion, Tunnel, Texture"){e.replace(.hyperspace())}
        for s in stagings {add(file,"Load \(s.name) · \(s.note)"){e.replace(s.demo())}}
        add(file,"Load Solids · Ray-Traced Objects"){e.replace(.solidsDemo())}
        add(file,"Load Pop · Flat Color"){e.replace(.popDemo())}
        add(file,"Load Murmur · A Million Particles"){e.replace(.murmurDemo())}
        add(file,"Load Passage · Endless Tunnel"){e.replace(.passageDemo())}
        add(file,"Load Masque · Dancing Masks"){e.replace(.masqueDemo())}
        add(file,"Load Rift · Drum-Played Damage"){e.replace(.riftDemo())}
        add(file,"Load Afterimage · Effects Rack"){e.replace(.fxDemo())}
        add(file,"Load Hall of Copies · Clones and Mute"){e.replace(.cloneDemo())}
        add(file,"Load Loom · Drum-Played Thread"){e.replace(.loomDemo())}
        add(file,"Load Rosette · Drum-Played Ink"){e.replace(.rosetteDemo())}
        add(file,"Load Lattice · Mirror Stage"){e.replace(.latticeDemo())}
        add(file,"Load Helix · Stacked Shapes"){e.replace(.helixDemo())}
        add(file,"Load Seismic · Bass Demo"){e.replace(.seismic())}
        add(file,"Load Eventide · Water Scene"){e.replace(.eventide())}
        add(file,"Load Supernova · Particle Demo"){e.replace(.supernova())}
        add(file,"Load Afterglow · Track Stacks"){e.replace(.stackedDemo())}
        add(file,"Load Glass Garden · MIDI Demo"){e.replace(.glassGarden())}
        add(file,"Load Confluence Rush"){e.demo()}
        add(edit,"Undo","z"){e.restore()}
        add(edit,"Redo","Z"){e.restore(true)}
        edit.addItem(.separator())
        // While a name is being typed, the usual text commands apply to it.
        func typed(_ s:Selector)->Bool {
            guard let t=NSApp.keyWindow?.firstResponder as? NSText else{return false}
            return NSApp.sendAction(s,to:t,from:nil)
        }
        add(edit,"Cut","x"){if !typed(#selector(NSText.cut(_:))) {e.cutItems()}}
        add(edit,"Copy","c"){if !typed(#selector(NSText.copy(_:))) {e.copyItems()}}
        add(edit,"Paste at Playhead","v"){if !typed(#selector(NSText.paste(_:))) {e.pasteItems()}}
        add(edit,"Duplicate","d"){e.duplicatePicked()}
        add(edit,"Select All MIDI Notes","a"){if !typed(#selector(NSText.selectAll(_:))) {e.selectAllNotes()}}
        add(edit,"Delete"){e.deletePicked()}
        add(edit,"Quantize to Grid On / Off","u"){e.quantize()}
        add(edit,"Quantize Settings…"){e.showQuantize()}
        add(edit,"Half Speed"){e.stretchPicked(true)}
        add(edit,"Double Speed"){e.stretchPicked(false)}
        add(edit,"Split Region at Playhead","K"){e.splitAtHead()}
        edit.addItem(.separator())
        add(edit,"Copy Bar"){e.copyBar()}
        add(edit,"Paste Bar"){e.pasteBar()}
        add(edit,"Rotate Voice Left","["){e.nudge(-1)}
        add(edit,"Rotate Voice Right","]"){e.nudge(1)}
        add(edit,"Delete Bar"){e.deleteBar()}
        add(edit,"Duplicate Bar"){e.addBar(true)}
        add(edit,"Set Project Length…"){e.setLength()}
        add(edit,"Append Bar"){e.addBar(false)}
        add(edit,"Clear Selected Lane in Bar"){e.clearBar()}
        let lanes=group("Track")
        add(lanes,"New MIDI Track","t"){e.addPart()}
        add(lanes,"Add Drum Tracks"){e.addDrums()}
        add(lanes,"Duplicate Track"){e.duplicateTrack(e.selected)}
        add(lanes,"Rename Track"){e.renameInline(e.selected)}
        add(lanes,"MIDI Input…"){e.settings()}
        add(lanes,"Delete Track"){e.removeLane(e.selected)}
        add(lanes,"Group Selected Tracks","g"){e.newStack()}
        lanes.addItem(.separator())
        for (i,k) in fxKinds.enumerated() {add(lanes,"Insert "+k.name){e.addEffect(i,on:e.selected)}}
        lanes.addItem(.separator())
        add(lanes,"Open Device Window","E"){e.openPlugin(e.selected)}
        let tracks=group("View")
        add(tracks,"Show / Hide Mixer","X"){e.toggleMixer()}
        add(tracks,"Show / Hide Velocity Lane"){e.velocityLane.toggle();e.invalidate()}
        add(tracks,"Show / Hide Musical Typing","k"){e.toggleTyping()}
        add(tracks,"Fit Entire Song"){e.fitSong()}
        add(tracks,"Fit MIDI or Song","0"){if e.docked {e.fitPart()}else{e.fitSong()}}
        add(tracks,"Stage in Separate Window","J"){e.togglePreview()}
        add(tracks,"Show / Hide Piano Roll","p"){e.toggleDock()}
        add(tracks,"Single Bar Editor"){e.showDetail(e.selected)}
        add(tracks,"Expand / Restore Tracks"){e.expandTracks()}
        add(tracks,"Finer MIDI Grid","1"){e.stepGrid(1)}
        add(tracks,"Coarser MIDI Grid","2"){e.stepGrid(-1)}
        add(tracks,"Triplet MIDI Grid On / Off","3"){e.toggleTriplets()}
        add(tracks,"Zoom In","="){e.zoomTimeline(2)}
        add(tracks,"Zoom Out","-"){e.zoomTimeline(0.5)}
        add(view,"Play / Pause"){e.play()}
        add(view,"Stop"){e.stop()}
        add(view,"Record Notes","r"){e.arm()}
        view.items.last?.keyEquivalentModifierMask=[]
        add(view,"Loop"){e.toggleLoop()}
        add(view,"Remove Loop Area"){e.clearLoopArea()}
        add(view,"Loop Selected Regions"){e.cycleSelection()}
        add(view,"Metronome"){e.toggleClick()}
        add(view,"Countdown Before Recording"){e.toggleCountIn()}
        add(view,"Tap Tempo"){e.tapTempo()}
        for (s,name) in zip(speeds,speedNames) {add(view,"Play at \(name) Speed"){e.setSpeed(s)}}
        add(view,"Add Marker at Playhead","'"){e.addMarker(e.pos)}
        add(view,"Next Marker"){e.jumpMarker(1)}
        add(view,"Previous Marker"){e.jumpMarker(-1)}
        add(view,"All Notes Off","."){e.panic()}
        add(view,"Performance Mode","f"){e.togglePerformance()}
        add(help,"Studio Guide","/"){
            if let url=Bundle.main.url(forResource:"Guide",withExtension:"txt") {NSWorkspace.shared.open(url)}
        }
        NSApp.mainMenu=bar
    }
    @objc func execute(_ item:NSMenuItem){commands[item.tag]()}
    // The projects screen covers the editor, so commands that edit wait for it to close.
    func validateMenuItem(_ item:NSMenuItem)->Bool {
        if let i=speedNames.firstIndex(where:{item.title=="Play at \($0) Speed"}) {item.state=editor.speed==speeds[i] ? .on:.off}
        if item.title=="Stop Importing 3D Model" {return editor.importing != nil}
        guard editor.home != nil else{return item.title != "Add Drum Tracks" || editor.p.drumsMissing}
        switch item.menu?.title {
        case "Cabin Studio","Help":return true
        case "File":return ["New Project","Open…"].contains(item.title) || item.title.hasPrefix("Load ")
        default:return false
        }
    }
    func applicationDidFinishLaunching(_ n:Notification){
        let args=CommandLine.arguments
        let test=args.contains("--screens") || tracing
        trace("didFinishLaunching")
        let area=NSScreen.main?.visibleFrame ?? R(x:0,y:0,width:1440,height:900)
        let rect=R(x:0,y:0,width:test ? 1400:min(1460,area.width-44),height:test ? 880:min(940,area.height-58))
        window=NSWindow(contentRect:rect,styleMask:[.titled,.resizable,.closable,.miniaturizable],backing:.buffered,defer:false)
        window.appearance=NSAppearance(named:.darkAqua)
        window.colorSpace = .sRGB
        window.backgroundColor=ink(panelFill)
        window.titlebarAppearsTransparent=true;window.titlebarSeparatorStyle = .none
        window.setFrameAutosaveName(test ? "CabinStudio.tests":"CabinStudio.editor")
        window.contentMinSize=NSSize(width:1024,height:704);window.center()
        window.isReleasedWhenClosed=false;window.delegate=self
        editor=Editor(frame:rect);window.contentView=editor;editor.wantsLayer=true
        menus();editor.setup()
        window.makeFirstResponder(editor)
        if args.contains("--latency") {
            editor.audio.wait()
            editor.audio.engine.mainMixerNode.outputVolume=0
            window.setContentSize(NSSize(width:1440,height:950))
            window.order(.below,relativeTo:0)
            do {if args.contains("--photo") {try livePhotos(editor)}else if args.contains("--live") {try liveTiming(editor)}else{try benchmarkNavigation(editor)}}catch{print(error);exit(1)}
            return
        }
        if test && !tracing {
            do {try screens(editor);exit(0)}catch{print(error);exit(1)}
        }
        if let initialFile {editor.load(initialFile)}else if args.contains("--rush") {editor.demo()}else if args.contains("--stacks") {editor.replace(.stackedDemo());editor.seek(10.42)}else if args.contains("--rosette"){editor.replace(.rosetteDemo())}else if args.contains("--rift"){editor.replace(.riftDemo())}else if args.contains("--masque"){editor.replace(.masqueDemo())}else if args.contains("--solids"){editor.replace(.solidsDemo())}else if args.contains("--pop"){editor.replace(.popDemo())}else if args.contains("--hyperspace"){editor.replace(.hyperspace())}else if args.contains("--passage"){editor.replace(.passageDemo())}else if args.contains("--murmur"){editor.replace(.murmurDemo())}else if args.contains("--loom"){editor.replace(.loomDemo())}else if args.contains("--helix"){editor.replace(.helixDemo())}else{editor.replace(.latticeDemo())}
        trace("project loaded")
        if tracing {window.order(.below,relativeTo:0)}else{window.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)}
        trace("window ordered in")
        if tracing && args.contains("--pauses") {tracePauses()}
        DispatchQueue.main.async{trace("event loop responsive")}
        if tracing && args.contains("--play") {
            // Press play before the output opens. The playhead must start by itself.
            let early=editor.audio.opening;editor.play()
            Timer.scheduledTimer(withTimeInterval:0.02,repeats:true){ [self] _ in
                if editor.pos>0.1 {trace("playhead moving, pressed early: \(early)",quit:true)}
            }
        }
    }
    func windowDidResignKey(_ sender:Notification){editor.typing?.reset();if !editor.held.isEmpty {editor.release()}}
    func windowWillClose(_ sender:Notification){editor.typingPanel?.close();editor.mixerPanel?.close();for panel in editor.plugins.values {panel.close()}}
    func windowDidExitFullScreen(_ notification:Notification){editor.perform=false;editor.invalidate()}
    func windowShouldClose(_ sender:NSWindow)->Bool{quitOK()}
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{!CommandLine.arguments.contains("--screens")}
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        window?.isVisible != true || quitOK() ? .terminateNow:.terminateCancel
    }
    func quitOK()->Bool {
        if editor.movie != nil {
            let a=NSAlert();a.messageText="A movie is still rendering."
            a.addButton(withTitle:"Keep Exporting");a.addButton(withTitle:"Cancel Export and Quit")
            if a.runModal() != .alertSecondButtonReturn{return false}
            editor.movie?.cancel()
        }
        return editor.dismissOK()
    }
}
if CommandLine.arguments.contains("--model-look"){
    do{try lookAtModels();exit(0)}catch{print(error.localizedDescription);exit(1)}
}
if CommandLine.arguments.contains("--shot"){
    do{try shoot();exit(0)}catch{print(error.localizedDescription);exit(1)}
}
if CommandLine.arguments.contains("--model-finish"){
    do{try finishModels();exit(0)}catch{print(error.localizedDescription);exit(1)}
}
if CommandLine.arguments.contains("--import-check"){
    do{try checkImport();exit(0)}catch{print(error.localizedDescription);exit(1)}
}
if CommandLine.arguments.contains("--staged-check"){
    do{try checkStaged();exit(0)}catch{print(error.localizedDescription);exit(1)}
}
if CommandLine.arguments.contains("--steady"){
    do{try checkSteady();exit(0)}catch{print(error.localizedDescription);exit(1)}
}
if CommandLine.arguments.contains("--fx-check"){
    do {try fxChecks();exit(0)}catch{print(error.localizedDescription);exit(1)}
}
if CommandLine.arguments.contains("--fx-sheets"){
    do {try fxSheets();exit(0)}catch{print(error);exit(1)}
}
if CommandLine.arguments.contains("--basics-check"){
    do {try basicsChecks();exit(0)}catch{print(error.localizedDescription);exit(1)}
}
if CommandLine.arguments.contains("--clone-check"){
    do {try cloneChecks();exit(0)}catch{print(error.localizedDescription);exit(1)}
}
if CommandLine.arguments.contains("--mute-check"){
    do {try muteChecks();exit(0)}catch{print(error.localizedDescription);exit(1)}
}
if CommandLine.arguments.contains("--clip-sheets"){
    do {try clipSheets();exit(0)}catch{print(error);exit(1)}
}
if CommandLine.arguments.contains("--edit-check"){
    do {try editChecks();exit(0)}catch{print(error.localizedDescription);exit(1)}
}
if CommandLine.arguments.contains("--paint-check"){
    do {try paintChecks();exit(0)}catch{print(error.localizedDescription);exit(1)}
}
if CommandLine.arguments.contains("--direct-check"){
    do {try directChecks();exit(0)}catch{print(error.localizedDescription);exit(1)}
}
if CommandLine.arguments.contains("--copy-sheets"){
    do {try copySheets();exit(0)}catch{print(error);exit(1)}
}
if CommandLine.arguments.contains("--clone-sheets"){
    do {try cloneSheets();exit(0)}catch{print(error);exit(1)}
}
if CommandLine.arguments.contains("--rosette-check"){
    do{try checkRosette();exit(0)}catch{print(error);exit(1)}
}
if CommandLine.arguments.contains("--passage-check"){
    do{try checkPassage();exit(0)}catch{print(error);exit(1)}
}
if CommandLine.arguments.contains("--masque-check"){
    do{try checkMasque();exit(0)}catch{print(error);exit(1)}
}
if CommandLine.arguments.contains("--masque-sheets"){
    do{try masqueSheets();exit(0)}catch{print(error);exit(1)}
}
if CommandLine.arguments.contains("--rift-check"){
    do{try checkRift();exit(0)}catch{print(error);exit(1)}
}
if CommandLine.arguments.contains("--solids-check"){
    do{try checkSolids();exit(0)}catch{print(error);exit(1)}
}
if CommandLine.arguments.contains("--solids-sheets"){
    do{try solidsSheets();exit(0)}catch{print(error);exit(1)}
}
if CommandLine.arguments.contains("--murmur-check"){
    do{try checkMurmur();exit(0)}catch{print(error);exit(1)}
}
if CommandLine.arguments.contains("--loom-check"){
    do{try checkLoom();exit(0)}catch{print(error);exit(1)}
}
if CommandLine.arguments.contains("--helix-check"){
    do{try checkHelix();exit(0)}catch{print(error);exit(1)}
}
if CommandLine.arguments.contains("--bass"){
    do{try testBass();exit(0)}catch{print(error);exit(1)}
}
if CommandLine.arguments.contains("--tide"){
    do{try testTide();exit(0)}catch{print(error);exit(1)}
}
if CommandLine.arguments.contains("--nova"){
    do{try testGPU();exit(0)}catch{print(error);exit(1)}
}
if CommandLine.arguments.contains("--bench"){
    do{try bench();exit(0)}catch{print(error);exit(1)}
}
if CommandLine.arguments.contains("--test"){
    do {try tests();exit(0)}catch{print(error);exit(1)}
}
// A misspelled check must not open the app's window.
if !CommandLine.arguments.contains(where:{["--screens","--latency","--trace"].contains($0)}) {
    let opens=["--rush","--stacks","--rosette","--rift","--masque","--solids","--pop","--hyperspace","--passage","--murmur","--loom","--helix","--lattice"]
    if let odd=CommandLine.arguments.dropFirst().first(where:{$0.hasPrefix("--") && !opens.contains($0)}) {print("There is no switch called",odd);exit(2)}
}
trace("main")
// Shader compilation dominates the first launch. Start it before AppKit.
if !CommandLine.arguments.contains("--screens") {
    DispatchQueue.global(qos:.userInitiated).async{_=Helix.engine}
    DispatchQueue.global(qos:.userInitiated).async{Audio.wake()}
    // The first paint needs this. At full priority it would take the cores from
    // AppKit, and the window would come later.
    DispatchQueue.global(qos:.utility).async{_=Galaxy.sky}
}
// After a crash macOS asks whether to open the windows again. A check has nobody
// to answer, so it does not ask then. This lasts only as long as the process.
if CommandLine.arguments.contains(where:{["--screens","--latency","--trace"].contains($0)}) {UserDefaults.standard.register(defaults:["ApplePersistenceIgnoreState":true])}
let app=NSApplication.shared
let host=Host()
app.setActivationPolicy(.regular)
app.delegate=host
app.run()

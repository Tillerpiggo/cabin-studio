import AppKit
import Metal
import QuartzCore

// `--latency --full`: how evenly the stage moves in fullscreen, as the screen
// tells it. Only a sliver of the window can be seen, at the edge of the screen, so
// that whoever runs this can go on working. The same few seconds play the old way
// and the new way in turns, because other programs disturb both alike.
func fullTiming(_ e:Editor)throws {
    let args=CommandLine.arguments
    var projects=[Project.latticeDemo(),.carapaceDemo(),.gladeDemo()]
    if let i=args.firstIndex(of:"--file") {projects=try args[(i+1)...].prefix{!$0.hasPrefix("-") && !$0.hasPrefix("at=")}.map{try JSONDecoder().decode(Project.self,from:Data(contentsOf:URL(fileURLWithPath:$0)))}}
    // With `--whole-screen` it takes the screen, and tells of every turn by itself,
    // so that a load can be started in between. `--now` leaves the old way out.
    let from=args.first{$0.hasPrefix("at=")}.flatMap{Double($0.dropFirst(3))},whole=args.contains("--whole-screen"),only=args.contains("--now")
    let rounds=args.firstIndex(of:"--rounds").flatMap{Int(args[$0+1])} ?? (whole ? 4:6),slice=3.0
    guard let window=e.window,let screen=NSScreen.main?.visibleFrame else{throw Problem("No screen")}
    if whole {
        NSApp.activate(ignoringOtherApps:true);window.makeKeyAndOrderFront(nil);window.toggleFullScreen(nil)
    }else{
        // Also over another program that fills the screen. As a square it is all
        // stage, up to its edge.
        NSApp.setActivationPolicy(.accessory);window.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.stationary]
        window.setContentSize(NSSize(width:1024,height:1024))
        window.setFrameOrigin(P(x:screen.maxX-12,y:screen.minY+40));window.level = .floating;window.orderFrontRegardless()
    }
    StageReel.log=[]
    struct Tally {
        var gaps=[Double](),jolts=[Double](),late=[Double](),time=0.0,sizes=[Int:Int](),costs=[Double](),leads=[Double](),drawn=0
        func tell(_ name:String) {
            let g=gaps.sorted(),j=jolts.sorted(),l=late.sorted(),n=g.count
            guard n>9 else{print("  \(name) the screen showed \(n) frames");return}
            func at(_ x:[Double],_ share:Double)->Double {x.isEmpty ? 0:x[min(x.count-1,Int(Double(x.count)*share))]}
            func mean(_ x:[Double])->Double {x.reduce(0,+)/Double(max(1,x.count))}
            let shares=sizes.sorted{$0.key>$1.key}.map{"\($0.key): \($0.value*100/sizes.values.reduce(0,+))%"}.joined(separator:" ")+(drawn>0 ? "  drawn \(drawn*100/sizes.values.reduce(0,+))%":"")
            print(String(format:"  %@  %5.1f fps  gap median %5.1f  p95 %5.1f  max %5.1f ms   motion off by median %4.1f  p95 %4.1f ms   after its refresh %5.1f  p95 %5.1f ms   frame %5.2f ms  lead %.1f  ",
                         name,Double(n)/time,at(g,0.5),at(g,0.95),g[n-1],at(j,0.5),at(j,0.95),at(l,0.5),at(l,0.95),mean(costs),mean(leads))+shares)
        }
    }
    var project = -1,round=0,began=0.0,tallies=[Tally(),Tally()]
    func way(_ old:Bool) {
        e.perform=false;e.layoutDisplay();StageReel.off=old;e.display.pace=Pace()
        e.perform=true;e.invalidate();e.layoutDisplay()
        e.seek(from ?? e.p.length*0.3);if !e.playing {e.play()}
        began=e.now+(whole && round==0 ? 3:1.2)
    }
    func next() {
        project+=1;round=0;tallies=[Tally(),Tally()]
        guard project<projects.count else{e.stop();exit(0)}
        e.stop();e.saved=e.p;e.replace(projects[project]);e.until=0
        print(e.p.name)
        way(!only)
    }
    next()
    let timer=Timer(timeInterval:0.01,repeats:true){ _ in
        let t=e.now,k=only ? 1:round%2,name=k==0 ? "before":"now   "
        guard t>=began else{_=StageReel.take();return}
        tallies[k].sizes[e.display.lastSize,default:0]+=1;tallies[k].drawn+=e.display.pace.draws ? 1:0
        guard t-began>=slice else{return}
        let seen=StageReel.take(),rate=e.beatRate
        for (a,b) in zip(seen,seen.dropFirst()) {
            let gap=b.at-a.at;tallies[k].gaps.append(gap*1000)
            // How far the picture moved, compared with the time it was looked at.
            if b.beat>a.beat {tallies[k].jolts.append(abs((b.beat-a.beat)/rate-gap)*1000)}
        }
        tallies[k].late+=seen.compactMap{s in s.due.map{(s.at-$0)*1000}}
        tallies[k].time+=t-began;tallies[k].costs.append(e.display.average*1000);tallies[k].leads.append(Double(e.display.reel.lead))
        round+=1
        if whole {tallies[k].tell(name);fflush(stdout);tallies[k]=Tally()}
        guard round==rounds else{way(!only && round%2==0);return}
        if !whole {for (t,name) in zip(tallies,["before","now   "]) where !t.gaps.isEmpty {t.tell(name)}}
        fflush(stdout);next()
    }
    RunLoop.main.add(timer,forMode:.common)
}

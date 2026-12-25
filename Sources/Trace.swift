import AppKit

// `--trace`: print when each stage of a launch is reached, then quit.
let tracing=CommandLine.arguments.contains("--trace")
private let launched:Double = {
    var info=kinfo_proc(),size=MemoryLayout<kinfo_proc>.stride
    var mib:[Int32]=[CTL_KERN,KERN_PROC,KERN_PROC_PID,getpid()]
    sysctl(&mib,4,&info,&size,nil,0)
    let t=info.kp_proc.p_starttime
    return Double(t.tv_sec)+Double(t.tv_usec)/1e6
}()
// `--trace --pauses`: also how long the main thread leaves an event waiting in
// the first two seconds, with the moment it happened.
private var pulse:DispatchSourceTimer?
func tracePauses() {
    let timer=DispatchSource.makeTimerSource(queue:.global(qos:.userInteractive))
    var pauses=[(at:Double,wait:Double)]()
    timer.schedule(deadline:.now(),repeating:0.002)
    timer.setEventHandler {
        let sent=Date().timeIntervalSince1970
        DispatchQueue.main.async{pauses.append((sent-launched,Date().timeIntervalSince1970-sent))}
    }
    timer.resume();pulse=timer
    DispatchQueue.main.asyncAfter(deadline:.now()+2) {
        // Events that waited for the same thing count once.
        var worst=[(at:Double,wait:Double)]()
        for p in pauses where p.wait>0.008 {if worst.isEmpty || p.at>worst.last!.at+worst.last!.wait {worst.append(p)}}
        for p in worst {print(String(format:"   pause of %4.0f ms at %.0f ms",1000*p.wait,1000*p.at))}
        print(String(format:"%7.0f ms  longest pause",1000*(worst.map(\.wait).max() ?? 0)));fflush(stdout);exit(0)
    }
}
func trace(_ stage:String,quit:Bool=false){
    guard tracing else{return}
    let quit=quit && pulse==nil
    print(String(format:"%7.0f ms  %@",1000*(Date().timeIntervalSince1970-launched),stage));fflush(stdout)
    if quit {DispatchQueue.main.async{exit(0)}}
}

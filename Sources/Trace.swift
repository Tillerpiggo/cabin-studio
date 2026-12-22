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
func trace(_ stage:String,quit:Bool=false){
    guard tracing else{return}
    print(String(format:"%7.0f ms  %@",1000*(Date().timeIntervalSince1970-launched),stage));fflush(stdout)
    if quit {DispatchQueue.main.async{exit(0)}}
}

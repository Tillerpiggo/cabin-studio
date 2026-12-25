import Foundation

// How large the stage is drawn while it moves. A song that is too much for this
// Mac gives up sharpness before it gives up smoothness, and gets it back as soon
// as there is time for it. A picture that stands still is always sharp.
struct Pace {
    private static let steps=[1080,960,720,600,480]
    // Seconds a frame may take: more than `late` is seen as a stutter, less than
    // `early` leaves some room.
    private static let late=0.0180,early=0.0140
    private var size=0,wish=0,since=0.0,frames=0
    // What a frame takes now. Quick to notice a heavy passage, slow to forget it.
    private var now=0.0
    // How the time depends on the size, compared with the full one. Part of the
    // work is always the same, and what waits for other programs is too.
    private var share=[Int:Double](),before:(size:Int,cost:Double)?
    // Seconds before a larger size is tried, longer each time it was too much.
    private var patience=1.5,climbed = -100.0
    private func part(_ n:Int)->Double {share[n] ?? 0.25+0.75*Double(n*n)/Double(max(1,wish*wish))}
    private func expected(_ n:Int)->Double {now*part(n)/part(size)}

    mutating func learn(_ n:Int,_ seconds:Double) {
        guard n==size else{return}
        frames+=1
        // The first frames of a new size also pay for its memory.
        if frames<3 {return}
        now=frames==3 ? seconds:now+(seconds-now)*(seconds>now ? 0.15:0.025)
        if frames==12,let b=before {
            let least=Double(n*n)/Double(b.size*b.size),ratio=now/b.cost
            share[n]=part(b.size)*(n<b.size ? clamp(ratio,least,1):clamp(ratio,1,least))
        }
        for k in share.keys {share[k]!+=(0.25+0.75*Double(k*k)/Double(wish*wish)-share[k]!)*0.0004}
    }
    mutating func fit(_ full:Int,_ clock:Double)->Int {
        func change(_ n:Int) {before=frames>=12 ? (size,now):nil;size=n;since=clock;frames=0}
        if full != wish {self=Pace();wish=full;size=full;since=clock;return full}
        guard frames>=12 else{return size}
        let steps=[full]+Pace.steps.filter{$0<full},here=steps.firstIndex(of:size) ?? 0
        if now>Pace.late {
            // Where the time goes to waiting for others, less would be no faster.
            if let next=steps[(here+1)...].first(where:{expected($0)<Pace.early}) ?? steps.last,next<size,expected(next)<0.8*now {
                if clock-climbed<4 {patience=min(24,patience*2)}
                change(next)
            }else if here>0,expected(full)<1.1*now,clock-since>patience {climbed=clock;change(full)}
        }else if here>0,clock-since>patience,let up=steps[..<here].first(where:{expected($0)<Pace.early}) {
            climbed=clock;change(up)
        }
        if patience>1.5,clock-climbed>30 {patience=1.5}
        return size
    }
}

func paceCheck() throws {
    // Plays a while at 60 frames a second and tells which sizes were used.
    func play(_ pace:inout Pace,_ from:Double,_ seconds:Double,_ cost:(Int)->Double)->[Int] {
        var clock=from,used=[Int]()
        while clock<from+seconds {
            let n=pace.fit(960,clock),c=cost(n)
            pace.learn(n,c);used.append(n);clock+=max(1/60.0,c)
        }
        return used
    }
    func share(_ list:[Int],_ n:(Int)->Bool)->Double {Double(list.filter(n).count)/Double(max(1,list.count))}
    func need(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Stage size: "+what)}}
    var light=Pace()
    try need(share(play(&light,0,10){_ in 0.006}){$0==960}==1,"a light song must stay sharp")
    // 960 takes 34 ms, 600 takes 13.
    var heavy=Pace()
    func weigh(_ n:Int)->Double {0.034*Double(n*n)/(960*960)}
    _=play(&heavy,0,3,weigh)
    let busy=play(&heavy,3,30,weigh)
    try need(share(busy){weigh($0)<0.0185}>0.97,"a heavy song must become smooth")
    try need(zip(busy,busy.dropFirst()).filter{$0 != $1}.count<8,"the size must not flicker")
    try need(play(&heavy,33,8){_ in 0.006}.suffix(60).allSatisfy{$0==960},"sharpness must come back")
    // Another program takes all the time, whatever the size.
    var crowded=Pace()
    try need(share(play(&crowded,0,30){_ in 0.030}){$0==960}>0.8,"a smaller picture that is no faster is no use")
    print("The stage gives up size only for smoothness")
}

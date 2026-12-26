import Foundation

// How the stage is drawn while it moves. A song that is too much for this Mac
// gives up sharpness before it gives up smoothness, and gets it back as soon as
// there is time for it. A picture that stands still is always sharp.
struct Pace {
    private static let steps=[1080,960,720,600,480]
    // Seconds a frame may take: more than `late` is seen as a stutter, less than
    // `early` leaves some room.
    private static let late=0.0165
    private var early:Double {ahead ? 0.0145:0.0135}
    private var size=0,wish=0,since=0.0,frames=0
    // Whether frames are made ahead of their time, as in fullscreen. There a quick
    // one makes up for a slow one, so a picture beside a busy program can stay as
    // sharp as the average allows. Elsewhere every late frame is seen.
    private var ahead=false
    // How many seconds the frames made ahead have fallen behind by now, and how
    // many of them nobody sees.
    private var behind=0.0
    private static let hidden=0.08
    // What the last frames took.
    private var recent=[Double]()
    private static let few=20,many=90
    // The average of the last `n` frames made ahead. Otherwise the cost that this
    // share of them stayed below: one that had to wait for something, say for
    // another program, says nothing about the size, so only the bulk of them counts.
    private func cost(_ n:Int,_ share:Double)->Double {
        let list=recent.suffix(n)
        if list.isEmpty {return 0}
        if ahead {return list.reduce(0){$0+min(0.15,$1)}/Double(list.count)}
        return list.sorted()[min(list.count-1,Int(Double(list.count)*share))]
    }
    // Part of the work is the same at every size, and so is waiting for other
    // programs. This share of a full picture's time is what no size can save.
    // Every change of size shows it.
    private var fixed=0.25,before:(size:Int,cost:Double)?
    // Seconds before a larger size is tried, longer each time it was too much.
    private var patience=1.5,climbed = -100.0
    // The same picture can be made in two ways, see Gpu.Kernel. While frames are
    // late, every third is made the other way, and if those are quicker the stage
    // changes over. That costs no sharpness, so it comes first.
    private(set) var draws=false,way=false      // as a rule, and the next frame
    private var trial:(usual:[Double],other:[Double])?,turn=0,again=0.0,rest=2.0
    // What frames took before the last change, until the new way has proved itself.
    private var was:Double?
    // Whether the other way is quicker, or nil while that is open. Any frame can be
    // lucky, so it takes a few. A single one that is held up for long is enough to
    // stop, since everybody saw it.
    private var better:Bool? {
        guard let (usual,other)=trial,usual.count>3,!other.isEmpty else{return nil}
        let old=Pace.weight(usual),n=other.count
        let gain=other.reduce(0){$0+clamp(log(old/max(1e-6,$1)),-1,0.3)}
        return gain>1.1 ? true:gain <= -1 || n>5 && gain<0.1*Double(n) || n>11 ? false:nil
    }
    // An average in which one long frame weighs more than several short ones.
    private static func weight(_ list:[Double])->Double {(list.reduce(0){$0+$1*$1}/Double(max(1,list.count))).squareRoot()}
    private func area(_ n:Int)->Double {Double(n*n)/Double(max(1,wish*wish))}
    private func part(_ n:Int)->Double {fixed+(1-fixed)*area(n)}

    mutating func learn(_ n:Int,_ way:Bool,_ seconds:Double) {
        guard n==size else{return}
        if way != draws {trial?.other.append(seconds);return}
        trial?.usual.append(seconds)
        frames+=1
        // The first frames of a new size also pay for its memory.
        if frames<4 {return}
        behind=max(0,behind+min(0.05,seconds)-Pace.late)
        recent.append(seconds);if recent.count>Pace.many {recent.removeFirst()}
        if recent.count==Pace.few,let b=before {
            let ratio=cost(Pace.few,0.5)/b.cost,down=ratio*(1-area(b.size))-(1-area(n))
            if abs(down)>0.01 {fixed=clamp((area(n)-ratio*area(b.size))/down,0.1,1)}
        }
        fixed+=(0.25-fixed)*0.0004
    }
    // The size of the next frame. `both` tells whether the other way can be had.
    mutating func fit(_ full:Int,_ clock:Double,ahead:Bool=false,_ both:()->Bool={false})->Int {
        func change(_ n:Int) {before=(size,cost(Pace.few,0.5));size=n;since=clock;frames=0;recent=[];behind=0}
        func turnOver() {draws.toggle();way=draws;change(size);before=nil;fixed=0.25}
        func wait(_ longer:Bool) {if longer {rest=min(60,rest*2)};again=clock+rest}
        if full != wish || ahead != self.ahead {
            var p=Pace();p.draws=draws;p.again=again;p.rest=rest;self=p
            wish=full;size=full;since=clock;self.ahead=ahead
        }
        way=draws
        if let (usual,other)=trial {
            guard let better else{turn+=1;if turn%3==0 {way.toggle()};return size}
            trial=nil
            // A frame that was held up for long is a jerk. Not again so soon.
            if !better,other.max()!>4*Pace.weight(usual) {rest=60}
            if better {turnOver();was=Pace.weight(usual)}
            wait(!better)
        }
        if let old=was,recent.count>5 {
            if Pace.weight(recent)>old {turnOver();was=nil;wait(true)}
            else if recent.count>=Pace.few {was=nil;rest=2}
        }
        guard recent.count>=Pace.few else{return size}
        let seen = !ahead || behind>Pace.hidden
        // A single hitch, say for a new shader, is no reason to look for another way.
        if clock>=again,seen,recent.suffix(Pace.few).reduce(0,{$0+min(0.15,$1)})>Pace.late*Double(Pace.few),both() {trial=([],[]);turn=0;return size}
        let steps=[full]+Pace.steps.filter{$0<full},here=steps.firstIndex(of:size) ?? 0
        // Quick to notice a heavy passage, slow to forget it.
        let now=cost(Pace.few,0.6)
        func expected(_ n:Int,_ cost:Double)->Double {cost*part(n)/part(size)}
        if seen,now>Pace.late {
            // Where the time goes to waiting for others, less would be no faster.
            if let next=steps[(here+1)...].first(where:{expected($0,now)<early}) ?? steps.last,next<size,expected(next,now)<0.75*now {
                if clock-climbed<4 {patience=min(24,patience*2)}
                change(next)
            }else if here>0,expected(full,now)<1.2*now,clock-since>patience {climbed=clock;change(full)}
        }else if here>0,clock-since>patience {
            let lately=cost(Pace.many,0.8)
            if let up=steps[..<here].first(where:{expected($0,lately)<early}) {climbed=clock;change(up)}
        }
        if patience>1.5,clock-climbed>30 {patience=1.5}
        return size
    }
}

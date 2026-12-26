import Foundation

func paceCheck() throws {
    // Plays a while at 60 frames a second and tells how each of them was drawn.
    typealias Frame=(size:Int,draws:Bool,cost:Double)
    func play(_ pace:inout Pace,_ from:Double,_ seconds:Double,both:Bool=true,ahead:Bool=false,_ cost:(Int,Int,Bool)->Double)->[Frame] {
        var clock=from,used=[Frame]()
        while clock<from+seconds {
            let n=pace.fit(960,clock,ahead:ahead){both},c=cost(n,used.count,pace.way)
            pace.learn(n,pace.way,c);used.append((n,pace.way,c));clock+=max(1/60.0,c)
        }
        return used
    }
    func share(_ list:[Frame],_ which:(Frame)->Bool)->Double {Double(list.filter(which).count)/Double(max(1,list.count))}
    func need(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Stage pace: "+what)}}
    for both in [true,false] {
        var light=Pace()
        try need(play(&light,0,10,both:both){_,_,_ in 0.006}.allSatisfy{$0.size==960 && !$0.draws},"a light song must stay sharp")
        // The first pictures of a song wait for their shaders, and later ones now and
        // then for another program.
        var rough=Pace()
        try need(play(&rough,0,20,both:both){_,i,_ in i<8 || i%9==0 ? 0.120:0.007}.allSatisfy{$0.size==960},"a hiccup now and then must not cost sharpness")
        // 960 takes 34 ms, 600 takes 13.
        var heavy=Pace()
        func weigh(_ n:Int)->Double {0.034*Double(n*n)/(960*960)}
        _=play(&heavy,0,3,both:both){n,_,_ in weigh(n)}
        let busy=play(&heavy,3,30,both:both){n,_,_ in weigh(n)}
        try need(share(busy){$0.cost<0.0185}>0.97,"a heavy song must become smooth")
        try need(zip(busy,busy.dropFirst()).filter{$0.size != $1.size}.count<8,"the size must not flicker")
        try need(play(&heavy,33,8,both:both){_,_,_ in 0.006}.suffix(60).allSatisfy{$0.size==960},"sharpness must come back")
        // Another program takes all the time, whatever the size.
        var crowded=Pace()
        try need(share(play(&crowded,0,30,both:both){_,_,_ in 0.030}){$0.size==960}>0.8,"a smaller picture that is no faster is no use")
        // It takes most of it, and what is left does not make up for a blurred picture.
        var shared=Pace()
        try need(play(&shared,0,30,both:both){n,_,_ in 0.013+0.006*Double(n*n)/(960*960)}.allSatisfy{$0.size>=600},"it must not blur the picture for little")
    }
    // Another program holds up one way more than the other. The better one is found
    // before the picture loses its sharpness, and found again when that changes.
    var held=Pace()
    let first=play(&held,0,20){_,i,draws in draws ? 0.010+0.002*Double(i%3):0.024+0.004*Double(i%4)}
    try need(first.allSatisfy{$0.size==960} && share(first){$0.draws}>0.9,"the quicker way must be found")
    let turned=play(&held,20,20){_,i,draws in draws ? (i%5<3 ? 0.170:0.015):0.012}
    try need(turned.suffix(300).allSatisfy{!$0.draws && $0.size==960},"it must turn back when that way gets slow")
    // The other way is mostly quicker but now and then held up for long.
    func luck(_ i:Int)->Double {let x=sin(Double(i)*12.9898)*43758.5453;return x-x.rounded(.down)}
    var trap=Pace()
    let wary=play(&trap,0,120){_,i,draws in draws ? (luck(i)<0.4 ? 0.170:0.008):0.024}
    try need(wary.filter{$0.cost>0.1}.count<30,"a way that holds frames up must be left alone")
    // In fullscreen a quick frame makes up for a slow one, but not for a heavy song.
    var eased=Pace(),loaded=Pace()
    let mixed=play(&eased,0,60,ahead:true){_,i,_ in luck(i)<0.4 ? 0.024:0.005}
    try need(share(mixed){$0.size==960}>0.98,"in fullscreen the average must decide about the size")
    let less=play(&loaded,0,30,ahead:true){n,_,_ in 0.034*Double(n*n)/(960*960)}.suffix(1200)
    try need(less.reduce(0){$0+$1.cost}/Double(less.count)<0.0165,"a heavy song must become smooth in fullscreen")
    print("The stage gives up size only for smoothness, and takes the quicker way")
}

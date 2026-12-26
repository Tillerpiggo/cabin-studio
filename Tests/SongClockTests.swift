import Foundation

func songClockCheck()throws {
    func need(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Song clock: "+what)}}
    // The mixer's word at a moment, in blocks of sound.
    for block in [0.0107,0.0213,0.0427] {
        for rate in [1.0,2.1,0.5] {
            let long=16.0
            func heard(_ t:Double)->Double {((t/block).rounded(.down)*block*rate).truncatingRemainder(dividingBy:long)}
            var c=SongClock(),last=0.0,most=0.0,rough=0.0,before=0.0,far=0.0
            for i in 0..<3000 {
                // Whoever asks is not quite regular either.
                let t=Double(i)/60+0.002*sin(Double(i)*1.7),b=c.read(heard(t),t,rate:rate,turn:0...long,end:long),h=heard(t)
                if i>240 {
                    var step=b-last,jump=h-before
                    if step < -long/2 {step+=long};if jump < -long/2 {jump+=long}
                    let gone=(1.0/60+0.002*(sin(Double(i)*1.7)-sin(Double(i-1)*1.7)))*rate
                    most=max(most,abs(step-gone)/rate);rough=max(rough,abs(jump-gone)/rate)
                    var off=abs(b-h);if off>long/2 {off=long-off}
                    far=max(far,off/rate)
                }
                last=b;before=h
            }
            try need(most<0.0016 && most<rough*0.2,"it still jumps by \(most*1000) ms, the mixer by \(rough*1000)")
            try need(far<block*1.2+0.002,"it is \(far*1000) ms from the mixer, whose blocks are \(block*1000)")
        }
    }
    var c=SongClock()
    for i in 0..<60 {try need(c.read(3,9+Double(i)/60,rate:2,turn:nil,end:32)==3,"it must wait for the first sound")}
    _=c.read(3,10,rate:2,turn:nil,end:32)
    try need(c.read(3.01,10.01,rate:2,turn:nil,end:32)==3.01,"it starts with the first sound")
    try need(abs(c.read(3.01,10.0267,rate:2,turn:nil,end:32)-3.0434)<0.003,"it must run at the tempo")
    try need(c.read(20,10.04,rate:2,turn:nil,end:32)==20,"a jump in the song is followed at once")
    c.reset();try need(!c.running && c.read(7,11,rate:2,turn:nil,end:32)==7,"after a reset it starts where the mixer is")
    try need(c.read(7,90,rate:2,turn:nil,end:32)==7,"after a long pause it asks the mixer")
    _=c.read(7.1,90.01,rate:2,turn:nil,end:32)
    for i in 1...30 {_=c.read(7.1,90.01+Double(i)/60,rate:2,turn:nil,end:32)}
    try need(c.read(7.1,90.6,rate:2,turn:nil,end:32)==7.1,"without sound it stands still")
    // At the end of a song that does not repeat it must arrive, or nobody stops.
    c.reset();var t=0.0
    for _ in 0..<60 {t+=1.0/60;_=c.read(min(8,7.5+t*2),t,rate:2,turn:nil,end:8)}
    try need(c.read(8,t+0.01,rate:2,turn:nil,end:8)>=8,"it must reach the end")
    try need(SongClock.ahead(7.9,0.3,4...8,16)>4.19 && SongClock.ahead(7.9,0.3,4...8,16)<4.21 && SongClock.ahead(9,0.3,4...8,16)==9.3,"only a song inside the repeated part comes round")
    print("Song clock: even steps, repeats, jumps and the end passed")
}

import Foundation

// Where the song is, moment by moment. The mixer only knows the end of the last
// block of sound it made, which jumps ahead 10 ms or more at a time. A picture
// drawn from that moves by a different distance in every frame, and looks as if
// it stutters even when no frame is late. This clock runs evenly and is only
// pulled gently towards the mixer.
struct SongClock {
    // Seconds that it may be off before it jumps, and takes to make up for less.
    static let leap=0.12,ease=0.5
    // Seconds without a new block of sound before the song counts as waiting, for
    // the output to open or for another one to take over.
    static let stall=0.2
    private var beat=0.0,at = -1.0,word=0.0,moved = -1.0
    var running:Bool {at>=0 && moved>=0}
    // The next reading comes straight from the mixer.
    mutating func reset() {at = -1;moved = -1}
    // `heard` is what the mixer says at `clock`. `rate` is in beats a second, and
    // `turn` the part of the song that repeats, if any.
    mutating func read(_ heard:Double,_ clock:Double,rate:Double,turn:ClosedRange<Double>?,end:Double)->Double {
        guard at>=0,clock>=at,rate>0 else{beat=heard;at=clock;word=heard;moved = -1;return heard}
        let dt=clock-at,waited=moved<0
        if heard != word {word=heard;moved=clock}else if clock-moved>SongClock.stall {moved = -1}
        // It starts with the first block after a wait.
        if waited || moved<0 {beat=heard;at=clock;return heard}
        beat=SongClock.ahead(beat,dt*rate,turn,end);at=clock
        var off=heard-beat
        // Either of the two may already have come round again.
        if let turn,turn.upperBound>turn.lowerBound {
            let long=turn.upperBound-turn.lowerBound
            if abs(off)>long/2 {off-=long*(off/long).rounded()}
        }
        if abs(off)>SongClock.leap*rate {beat=heard}
        else{beat=SongClock.ahead(beat,off*(1-exp(-dt/SongClock.ease)),turn,end)}
        return beat
    }
    // Where the song will be some beats from here.
    static func ahead(_ beat:Double,_ by:Double,_ turn:ClosedRange<Double>?,_ end:Double)->Double {
        let to=beat+by
        if let turn,turn.upperBound>turn.lowerBound,beat<turn.upperBound,to>=turn.upperBound {
            return turn.lowerBound+(to-turn.upperBound).truncatingRemainder(dividingBy:turn.upperBound-turn.lowerBound)
        }
        return max(0,min(end,to))
    }
}

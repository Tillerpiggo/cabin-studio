import AppKit

// Snap resolution of the piano roll. It belongs to the editor, not the song.
struct NoteGrid:Equatable {
    static let divisions=[4,8,16,32,64]
    static let choices=[false,true].flatMap{t in divisions.map{NoteGrid(division:$0,triplet:t)}}
    var division=16,triplet=false
    var perBeat:Double {Double(division)/4*(triplet ? 1.5:1)}
    var step:Double {1/perBeat}
    var title:String {"1/\(division)"+(triplet ? "T":"")}
    // Divide whole steps by the rate. Adding up thirds of a beat would drift.
    func below(_ beat:Double)->Double {floor(beat*perBeat)/perBeat}
    func above(_ beat:Double)->Double {(floor(beat*perBeat)+1)/perBeat}
    func shifted(_ amount:Int)->NoteGrid {
        var next=self
        let i=Self.divisions.firstIndex(of:division) ?? 2
        next.division=Self.divisions[clamp(i+amount,0,Self.divisions.count-1)]
        return next
    }
    func crowded(_ scale:Double)->Bool {scale*step<5}
    // Lines between the beats. A crowded view drops every other line for as
    // long as the rest still meet each beat.
    func lines(_ start:Double,_ length:Double,_ scale:Double)->[Double] {
        var rate=perBeat
        while scale/rate<5 && rate>1 {rate/=2}
        guard rate>1,scale/rate>=5,rate==perBeat || rate.rounded()==rate else{return []}
        let first=Int(ceil(start*rate)),last=Int(floor((start+length)*rate))
        guard first<=last else{return []}
        return (first...last).map{Double($0)/rate}.filter{$0.rounded() != $0}
    }
    static var saved:NoteGrid {
        // UI tests rely on sixteenths, whatever the user last picked.
        guard !CommandLine.arguments.contains("--screens"),
              let title=UserDefaults.standard.string(forKey:"NoteGrid") else{return NoteGrid()}
        return choices.first{$0.title==title} ?? NoteGrid()
    }
}
extension Pitch {
    // Clear rounding left by triplet arithmetic. A note that ends a hair past
    // the bar line would otherwise stretch its region by a bar. 48 steps per
    // beat covers every grid. Freely recorded notes keep their timing.
    mutating func settle(){
        func tidy(_ t:Double)->Double {
            let near=(t*48).rounded()/48
            return abs(near-t)<1e-7 ? near:t
        }
        start=tidy(start)
        let stop=tidy(end)
        if stop != end {duration=stop-start}
    }
}
extension Editor {
    func setGrid(_ next:NoteGrid){
        noteGrid=next
        if !CommandLine.arguments.contains("--screens") {UserDefaults.standard.set(next.title,forKey:"NoteGrid")}
        message("MIDI grid \(next.title)"+(docked && next.crowded(rollScale) ? " · Zoom in to see every line":""))
    }
    func stepGrid(_ amount:Int){setGrid(noteGrid.shifted(amount))}
    func toggleTriplets(){
        var next=noteGrid
        next.triplet.toggle();setGrid(next)
    }
    @objc func pickGrid(_ item:NSMenuItem){setGrid(NoteGrid.choices[item.tag])}
    func gridMenu()->NSMenu {
        let menu=NSMenu()
        for (i,choice) in NoteGrid.choices.enumerated() {
            if i==NoteGrid.divisions.count {menu.addItem(.separator())}
            let item=menu.addItem(withTitle:choice.title+(choice.triplet ? "  Triplet":""),action:#selector(pickGrid(_:)),keyEquivalent:"")
            item.target=self;item.tag=i
            if choice==noteGrid {item.state = .on}
        }
        return menu
    }
    static let gridControlWidth=93.0
    func gridControl(_ right:Double,_ y:Double){
        let left=right-Self.gridControlWidth
        icon("minus",left+9,y,"Coarser MIDI grid · ⌘2",noteGrid.division==NoteGrid.divisions.first ? dim:soft,button,18){self.stepGrid(-1)}
        let value=R(x:left+21,y:y-9,width:51,height:18)
        pill(value,noteGrid.title+" ⌄","MIDI grid · Notes snap to this length · ⌘3 for triplets"){
            self.gridMenu().popUp(positioning:nil,at:P(x:value.minX,y:value.maxY),in:self)
        }
        icon("plus",right-9,y,"Finer MIDI grid · ⌘1",noteGrid.division==NoteGrid.divisions.last ? dim:soft,button,18){self.stepGrid(1)}
    }
}

import AppKit

extension Clip {
    func estimate()->Double? {
        var confidence=0.0
        let bpm=detectTempo(samples,Int32(samples.count/2),rate,&confidence)
        if bpm==0{return nil}
        return abs(bpm.rounded()-bpm)<0.21 ? bpm.rounded():bpm
    }
}
func bpmText(_ v:Double)->String {String(format:v.rounded()==v ? "%.0f":"%.1f",v)}
extension Editor {
    var untouched:Bool {
        file==nil && p.manual != true && (p.music.isEmpty || p.music=="@tide" || p.music=="@bed") && !p.score && !dirty && ((p.tracks.count==3 && p.bars==1) || p.name=="Supernova" || p.name=="Eventide" || p.name=="Seismic")
    }
    func setTempo(_ value:Double){
        guard (40...240).contains(value) else{message("Choose a tempo between 40 and 240 BPM");return}
        let duration=audio.clip?.duration
        edit{q in
            q.tempo=value;q.manual=true
            if !q.score,let seconds=duration {q.bars=max(q.bars,min(512,Int(ceil(seconds*value/240))))}
        }
    }
    func askTempo(){
        let a=NSAlert();a.messageText="Project tempo · 40–240 BPM"
        let f=NSTextField(frame:R(x:0,y:0,width:220,height:25))
        f.stringValue=bpmText(p.tempo)
        a.accessoryView=f;a.window.initialFirstResponder=f
        a.addButton(withTitle:"Set BPM");a.addButton(withTitle:"Cancel")
        if a.runModal() == .alertFirstButtonReturn {setTempo(f.doubleValue)}
    }
    func reanalyze(){
        guard let clip=audio.clip else{message("Import audio first");return}
        let result=clip.estimate()
        edit{$0.detected=result}
        let a=NSAlert()
        a.messageText=result.map{"Detected "+bpmText($0)+" BPM"} ?? "No steady pulse detected"
        a.informativeText="Current grid · \(bpmText(p.tempo)) BPM. Playback speed stays unchanged."
        if result != nil {a.addButton(withTitle:"Apply")}
        a.addButton(withTitle:"Keep Current")
        if a.runModal() == .alertFirstButtonReturn,let result {setTempo(result)}
    }
}

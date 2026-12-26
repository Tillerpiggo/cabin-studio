import AppKit

// What the studio can add, sorted by what it is good for. The + Track and Add
// Effect menus and the library shelf all read this. Something new only needs a
// line here to be sorted. Until it has one it is listed under More.
enum Catalog {
    struct Group:Equatable {
        let name:String,icon:String,ids:[Int]
        init(_ name:String,_ icon:String,_ ids:[Int]) {self.name=name;self.icon=icon;self.ids=ids}
    }
    static let visuals=sort([
        Group("Shapes","seal",[0,1,2,3,4,5,popID]),
        Group("Words","textformat",[textID]),
        Group("3D","cube.transparent",[helixID,latticeID,solidsID,passageID]),
        Group("Drum-Played","metronome",[rosetteID,loomID,murmurID]),
        Group("Scenes","moon.stars",[6,7,8]),
        Group("Models","shippingbox",stagings.map(\.id)),
        Group("Whole Stage","rectangle.inset.filled",[riftID,masqueID,chromaID])],instruments.count)
    static let effects=sort([
        Group("Duplicate","square.on.square",[echoFX,symmetryFX,motionFX,clonesFX]),
        Group("Look","paintpalette",[lightFX,textureFX,invertFX,distortFX]),
        Group("Space","cube",[reverbFX,tunnelFX]),
        Group("Basics","slider.horizontal.3",[placeFX,colorFX,muteFX])],fxKinds.count)
    // Keeps what exists and puts everything without a place under More.
    static func sort(_ groups:[Group],_ count:Int)->[Group] {
        let placed=Set(groups.flatMap(\.ids)),rest=(0..<count).filter{!placed.contains($0)}
        return (groups+[Group("More","ellipsis",rest)]).map{Group($0.name,$0.icon,$0.ids.filter((0..<count).contains))}.filter{!$0.ids.isEmpty}
    }
    // One line each, short enough for the library.
    private static let visualNotes:[Int:String]=[
        0:"Four arms of shaded tubes",
        1:"Ribbons woven on one axis",
        2:"Orbits with moving moons",
        3:"Petals that open in rhythm",
        4:"Points that spiral at you",
        5:"Cubes inside of cubes",
        6:"Metal particles and gas",
        7:"A dark lake under flares",
        8:"Water moved by the bass",
        helixID:"Stacked ribbons and petals",
        latticeID:"Mirror vaults and portals",
        rosetteID:"Gear-and-pen ink drawings",
        loomID:"String art that turns",
        riftID:"Shatters the whole stage",
        murmurID:"A million flying specks",
        masqueID:"Masks that restyle it all",
        solidsID:"Ray-traced, one per note",
        popID:"Loud shapes on the beat",
        passageID:"A tunnel without end",
        chromaID:"Colors tracks or it all",
        textID:"Words, one for each note"]
    private static let effectNotes:[Int:String]=[
        echoFX:"Repeats that drift and turn",
        invertFX:"Flips the colors",
        reverbFX:"A glowing space around it",
        distortFX:"Drives and breaks it up",
        symmetryFX:"Kaleidoscope mirrors",
        lightFX:"Light with real depth",
        motionFX:"A crowd in formation",
        tunnelFX:"Bends it into itself",
        textureFX:"Patterns on its shapes",
        muteFX:"Takes it off the stage",
        clonesFX:"3D shapes out of copies",
        placeFX:"Position, size and moves",
        colorFX:"Twelve palettes to wear"]
    // Something without a line here falls back to its family.
    static func about(_ i:Int)->String {visualNotes[i] ?? Staging.of(i)?.note ?? (families.indices.contains(i) ? families[i]:"Visual instrument")}
    static func about(effect i:Int)->String {effectNotes[i] ?? (fxKinds.indices.contains(i) ? fxKinds[i].family:"Effect")}
    static func title(_ i:Int)->String {instruments.indices.contains(i) ? instruments[i]:"Instrument \(i+1)"}
    static func title(effect i:Int)->String {fxKinds.indices.contains(i) ? fxKinds[i].name:"Effect \(i+1)"}
}

extension Editor {
    // Every instrument by group. `current` has the check marks.
    func instrumentItems(_ current:Int?=nil,models:[MenuItem]=[],_ pick:@escaping (Int)->Void)->[MenuItem] {
        Catalog.visuals.map{g in
            MenuItem(g.name,art:.symbol(g.icon),on:current.map(g.ids.contains) ?? false,children:g.ids.map{i in
                MenuItem(Catalog.title(i),Catalog.about(i),art:.instrument(i),on:i==current,children:i==exhibitID ? models:[]){pick(i)}
            })
        }
    }
    // Every effect by purpose. A click takes the effect as it comes, and the
    // submenu has its presets.
    func effectItems(_ current:Int?=nil,_ pick:@escaping (Int,DeviceState?)->Void)->[MenuItem] {
        Catalog.effects.map{g in
            MenuItem(g.name,art:.symbol(g.icon),on:current.map(g.ids.contains) ?? false,children:g.ids.map{i in
                let presets=fxKinds.indices.contains(i) ? Track.effect(i,on:UUID()).factory:[]
                return MenuItem(Catalog.title(effect:i),Catalog.about(effect:i),art:.effect(i),on:i==current,
                    children:presets.isEmpty ? []:[MenuItem("\(Catalog.title(effect:i)) presets")]+presets.map{d in MenuItem(d.name){pick(i,d.state)}}){pick(i,nil)}
            })
        }
    }
    // A new track with this instrument, below the others.
    func addAtEnd(_ i:Int) {addTrack(i,in:nil,before:nil)}
    func trackAdder(_ at:P,_ event:NSEvent?=nil) {
        let gone=p.tracks.prefix(3).enumerated().filter{$1.gone==true}.map{drumNames[$0.offset]}
        var items=[MenuItem("Add a track")]
        items+=instrumentItems(models:modelItems{self.place($0,on:nil)}){self.addAtEnd($0)}
        items.append(.line)
        items.append(MenuItem("Plain MIDI Track",art:.symbol("pianokeys"),shortcut:"⌥⌘N"){self.addPart()})
        if !gone.isEmpty {items.append(MenuItem("Drum Tracks",gone.joined(separator:", "),art:.symbol("square.grid.4x3.fill")){self.addDrums()})}
        items.append(MenuItem("Audio or MIDI File…",art:.symbol("square.and.arrow.down"),shortcut:"⌘I"){self.open(true)})
        items.append(MenuItem("3D Model…",art:.symbol("shippingbox"),shortcut:"⌥⌘I"){self.chooseModel()})
        showMenu(items,event,self,at,search:true)
    }
    func effectAdder(_ r:Int,_ view:NSView,_ at:P) {
        showMenu([MenuItem("Add an effect")]+effectItems{self.addEffect($0,on:r,preset:$1)},nil,view,at,search:true)
    }
}

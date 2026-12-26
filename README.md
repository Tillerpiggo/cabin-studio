# Cabin Studio

A visual sequencer for the Mac. Play drums, pads and MIDI notes, and every hit
drives an animated picture. Arrange a whole song, add effects, bring your own
3D models from Blender, perform it fullscreen and export it as a 1080 × 1080
movie at 60 or 120 fps.

![Cabin Studio with the Contraption demo open](docs/screenshot.png)

You need a Mac with Apple silicon (M1 or later) and macOS 14 or later.

## Build and run

There is nothing to install besides Apple's free command line tools, version 26
or later (Swift 6.2). Get them with `xcode-select --install`, then run:

```sh
git clone https://github.com/Tillerpiggo/cabin-studio.git
cd cabin-studio
./build.sh
open "build/Cabin Studio 2.17.app"
```

The build takes a minute or two. To keep the app, drag it from `build` to your
Applications folder.

## First steps

1. Press Space to play the Lattice demo, and F for fullscreen.
2. Hold C, then add V, or tap W, to play the picture from your keyboard.
3. Open the File menu to load the other demos: Glade, Heliograph, Carapace,
   Contraption, Exhibit, Passage, Murmur, Rift and more.
4. Drop in an audio or MIDI file to start your own, and press ⌘E to export.
5. Drop in a Blender, glTF, FBX or OBJ file to play a 3D model of your own.
   This needs [Blender](https://www.blender.org), which is free.

Press ⌘/ in the app for the full guide, or [read it here](Resources/Guide.txt).

The Confluence Rush demo was made for a private recording that is not included,
so it plays its visuals in silence. If you have the file, put it at
`Resources/arealsong_mix.mp3` before building. Git ignores it.

## License

[MIT](LICENSE)

# How it works

The rest of this file is for people changing the code. Cabin Studio is a native
app in Swift 5 language mode, C++ and Metal. It uses no packages, web view,
external rendering tools or network services. `./release.sh` makes the signed
and notarized download.

The default session is Lattice. Pass `--helix`, `--rosette`, `--loom`, `--rift`, `--murmur`,
`--masque`, `--solids`, `--pop`, `--hyperspace` or `--passage` for the other visual demos.
All are procedurally generated from MIDI events. Each lane stores optional
per-pitch overrides. Concurrent lanes of one type feed the same field.
Helix.swift evaluates the live or scheduled envelopes and shares a Metal
renderer between the interactive stage and movie export. Helix.metal draws
instanced plates, their solid middles first, so that hidden ones cost nothing.
Lattice.metal folds coordinates and traces sphere grids. It draws a quarter of
the picture, because the other three mirror it.
HelixControls.swift implements the independent note assignments. Pads have no
buttons of their own: the piano keys, the computer keyboard and MIDI play them.

Rosette.swift turns General MIDI drum notes into hypotrochoid figures. The page
is rebuilt from the notes behind the playhead on every frame, so there is no
saved canvas and scrubbing matches export. Rosette.metal evaluates the curves
in a vertex shader as optical density, then a compute pass renders ink, paper
and foil. Live strikes carry a serial number in their note id so that repeated
hits choose different gears while the transport is stopped.

Loom.swift draws curve stitching whose threads keep to fixed lines and only
change length. Timeline hits are known ahead, so a half cosine between two hits
arrives on the second one. Live hits start at once on a quarter sine. A pose is
a blend of amounts toward each thread's outer end, inner end and tangent point,
which is why nothing can pass its limit. Two layers turn half a sector per hit
in opposite directions. Loom.metal keeps ink, accent and gold in separate
channels so the Negative wipe can recolor them.

Rift.swift bends the finished stage. Canvas.swift draws the other instruments
in compose(), hands the picture to Rift, then adds glow and spin. The stage is
a pure function of time, so Rift can ask for another beat of it: Stutter
replays the last quarter beat, and Shatter puts the frame from the moment of
the crash on the glass while the live stage runs behind. Rift.metal maps each
screen point back to the picture, four times per pixel with mipmaps, and draws
the panes as perspective triangles. When nothing is struck the pass is skipped
and the picture is byte for byte what it was. In Build up each hit moves a
damage level part of the way to its limit. That is an affine map, so the level
a loop settles at has a closed form and the loop point does not jump. Projects
store it as riftBuild. Rift stages always use the shared image, never the
direct Metal layer.

Murmur.swift flies up to 1,048,576 particles between eight formations. No
particle has a stored position or speed. The formations are computed once, and
each frame sends the GPU a small table with the hits, flights and camera at 12
moments of the wake behind the playhead. Murmur.metal works out every particle
from that table and the beat, so scrubbing, looping and export agree. Below
1080 pixels the count falls with the picture's area, and thumbnails use 65,536.

Masque.swift restyles the finished stage under masks that dance. Canvas.swift
draws the instruments in gather(), Masque dresses them in compose(), and Rift
bends the result. A note is a layer: its pitch class picks one of twelve
patterns and its octave one of five inks. The step number comes from the song's
grid, so repeated notes carry a pattern on and playback, scrubbing and export
agree. Masque.metal answers two questions for each of eight samples per pixel:
does the pattern cover this point, and where in the picture does it look?
Layers of one ink cancel by exclusive or. Uncovered pixels are copied exactly,
and an idle lane skips the pass. Settings live in the track's `extra` values.
Run --masque-check for the tests and --masque-sheets for contact sheets.

Solids.swift plays one object per note, for two instruments that share its note
gathering and engine. Everything that sounds shares a ring on stage, and the
room each shape gets follows its level, so shapes glide when a chord changes.
Solids.metal traces twelve distance fields. Each object lives in its own ball,
so a pixel only walks through the balls its ray enters. A second pass looks
again at edges only. Hilbert's curve is a table of which walls the pipe crosses
in each cell. Above 1080 pixels the picture is traced at 1080 and scaled up.
Pop.metal draws twelve flat shapes in six inks and steps them on the beat. Run
--solids-check for the tests and --solids-sheets for contact sheets.

Passage.swift plays an endless tunnel and Tunnel.swift draws it. The outline,
the walls and the light are three separate blends of four. Each outline is a
gauge that says how far out a point is, with a slope of one, so any blend of
outlines or walls is still a distance that Passage.metal can sphere trace. That
is why a morph is solid all the way through. follow() walks the notes of one
kind in order, and each morph leaves from wherever the last had got to. Written
notes land or start, and pads always start. The editor keeps pads that were
played as grips, because a choice outlives the press. A loop covers a whole,
even number of hoops, so its ends meet. Edges get two extra rays and the rest
keep one. The threads of a tile share those few pixels out, so none waits for
another. Run --passage-check with --logic, --looks, --smooth, --stills or
--speed for one part. --looks writes a sheet of all 64 to build/PassageLooks.png.

Models come from Blender. art/models holds the scripts that build them and the
finished .blend files. Resources/Blender/export.py runs inside Blender and turns
whatever a render would show into one .prop file: triangles, materials, vertex
colors, motion as a few poses, and lamps. Importer.swift runs the same script for
the user's own files, in the background and with scripts in the file switched
off. Model.swift reads .prop files. The first time, Lighten.cpp folds the edges
that matter least to make up to five lighter versions, and the graphics card
bakes how open every point is to the sky. Both are kept in the file. After
changing a model run --model-finish FILE.prop, and --model-look FILE.prop
OUT.png to see it from all sides. Shards.cpp finds where a model breaks and
which of its parts are hairs, stems or blades. The shader never lets those get
thinner than a pixel, so they do not flicker when they are far away.

Diorama.swift draws a set of models: props with a place, a pose and a surface, a
floor that reflects, lamps, soft boxes, light in the air, focus and glow. Props.metal
has the shaders. Each prop is drawn with as many triangles as its size in the
picture needs. Staging.swift describes one instrument made of models: its pads,
dials, looks and presets, and a function from a Cue to a Diorama. The Cue answers
what the notes are doing, such as hold(pad) for something that opens and hit(pad)
for a blow, always as a function of the beat, so playback, scrubbing and export
agree. Add a row to `stagings` and the menus, library, device window, demos and
checks have it. Run --staged-check NAME for what every one of them has to do,
--shot NAME at=1,2.5 to see moments, and --import-check to send one scene
through every kind of file.

Five instruments are made this way. Exhibit.swift shows any model and lets the
notes act on it. Glade.swift is a garden at night, where a note wakes a plant or
a creature. Heliograph.swift is a dark hall in which light runs from mirror to
mirror. Carapace.swift sends a chrome beetle down a road on which the notes
come towards it. Contraption.swift is a machine of brass whose balls arrive
exactly on the note, because a written note is known ahead of time.

Press ⌘K to open Musical Typing. MusicalTyping.swift contains the floating
panel, physical key mapping, sustain and pointer handling. It feeds the same
press and release functions as live MIDI in Parts.swift. The panel follows
the active track and remembers octave changes per track during the session.
Above the keys runs a strip with a small screen for each of them, as described
under "Clips above the keys". A panel too low for both leaves its room to the keys.
The Split Region at Playhead shortcut is now ⇧⌘K.

## Effects and mixing

FX.swift defines the first five effects and runs a track's inserts on its layer
before the layers are combined. Copies of a track that differ only in their
effects share one drawing of the instrument. An effect is a track with its own
MIDI lane that points at its host. Rack.swift draws the channel strip, Plugin.swift the
device windows and presets, and MixerView.swift the mixer. Daw.swift holds
markers, the clipboard, quantize, nudging, MIDI Learn and the ruler's loop
strip. Rift takes no inserts because it bends every other layer. Projects with
effects save as version 5. Vivid.swift and Vivid.metal add Light, Motion, Tunnel
and Texture. A layer has no depth, so they read its brightness as height: Light
builds a surface normal from it, and Texture lets its patterns climb over it.
Motion works out where every copy stands on the CPU and sends the shader the
inverse, up to 64 copies from five moments. Run --fx-check and --screens --rack-ui
for the tests. `--fx-check --only helix,pop,mixer` runs just those parts.

Mute.swift turns the held pads into an amount from 0 to 1 that both the picture
and the sound read. With the Sound switch on, muteGates() writes the amounts as
a gain curve per lane, which Mixer.cpp follows sample by sample. Pads held by
hand go through liveGate. Run --mute-check for the tests.

Basics.swift has Place and Color. Place is the one effect that works without
notes: stand() adds the moves that sound to the position on the dials, and the
shader looks back through it. Scrolls end on a whole number of pictures, so a
layer is back where it began. Color blends the palettes of the pads that sound
into five colors on the processor. Run --basics-check for both.

Clones.swift builds copies of an instrument in 3D. A pad holds a chain of
levels, each a shape with counts, depth, spacing, size and turn. Held pads are
joined in the order they were struck and every level is placed inside each copy
of the level before. The result is one list of cards, up to 12,000, which
FX.metal draws from a mipmapped copy of the layer, sorted far to near. The rig
is stored as Track.rig, and a track without one uses the All shapes preset.
Run --clone-check and --screens --clones-ui for the tests. --clone-sheets
writes contact sheets of every preset to build/.

## Select, delete, move and copy

Direct.swift holds the one rule for everything on screen: a click picks a thing,
Delete removes it, a drag moves it, Option copies it and ⌘D repeats it. Notes
and regions have selections of their own. `Editor.picked` holds the rest, and
picking one lets go of the others, so Delete always has one meaning. `aim` picks
what a menu opens on, and rows show ⌫ and ⌘D only where the keys would do the
same.

A gesture remembers the project and its undo steps from the mouse-down. Escape
restores them, and each mouse move starts from them again, so Option can change
its mind in the middle of a drag. Haul.swift moves tracks, stacks and effects.
The line on screen and the drop come from the same `landing`. Handles.swift
moves markers, the loop area, automation points and drum hits, and Levels.swift
the levels of a Clones chain. Something new on screen needs a case in `Pick`.

Copies.swift copies and removes tracks, effects and stacks as plain data and
gives every part and note a new id. `duplicateMenu(_:)` is the menu with the
other ways to duplicate. Warp.swift moves music in time: canons, half and double
speed, reversed, and a section played again. Curves are warped by asking which
beat of the original the copy has reached.

The first three tracks must exist, because their index is their drum. A deleted
one stays in the file as an empty lane with `Track.gone`, and `Project.shown`
leaves it out of the list, the sound and the picture. The flag is only written
when it is set, so other projects save the same bytes as before.

Speed.swift has the preview speed. `mixSpeed` makes Mixer.cpp advance the beat,
the voices and the count-in by less for each sample. At normal speed the output
is the same to the bit. Live notes are timed in seconds, so everything that
turns their age into beats uses `beatRate`, and `retime` keeps the ages when the
speed changes. Exports have a mixer of their own and never hear about it.

Run --direct-check for the data and the mixer, with --files and a folder to
check that your own projects read and save without a change. --screens
--direct-ui drives real mouse and key events for every kind of thing, and
--copy-sheets writes contact sheets of the effects a copy can come with.

## Recording, the library and quantize

Carry.swift holds dragging from the library and the recording countdown. The
mixer keeps the time (leadIn, leadOf) and LiveDisplay has a layer for the
number and one for the dragged item. Quantize.swift holds region quantize.
MIDIRegion.quantize is the setting and Part.quantize is the one for regions
that recording is about to make. Pitch.start is always the time that plays, and
Pitch.feel is the distance back to where it was played, so readers and moves
need no special case. All three are optional and older projects open unchanged.
Run --screens --record-ui and --screens --quantize-ui for the tests.

If a test build crashes, macOS asks about reopening windows at the next launch
and the tests wait behind that question. Add -ApplePersistenceIgnoreState YES to
skip it. Run --screens on its own, because its virtual MIDI kit reaches every
open copy of the app.

## Menus, the library and buttons

Menu.swift draws every menu except the macOS menu bar. A menu is a list of
MenuItem, nested through `children`, and `showMenu(items,event,view,at)` opens it
from the editor, a device window or the mixer. Each level is a borderless panel
that never takes the keyboard. Nothing blocks while a menu is open, so the song
plays on: one event monitor hands the menu every key and click until it closes.
Menus.swift has what the menus say. They are built when they open.

Catalog.swift sorts instruments and effects into groups, with one line about
each. The + Track and Add effect menus and the library (Shelf.swift) all read it.
Something new is listed under More until it has a place and a line there.

The accent is one flat pink, `violet` in Controls.swift. A primary button is solid
with dark words (`primary`). Something switched on has a faint tint of the accent
or of its track (`pill`, `chip`), or `plum` behind an icon. Red is only for
recording and trouble.

Run --screens --menu-ui for the tests. It opens the menus and the library with
real events, measures the contrast of text on every kind of button, and writes
build/Menu*.png and build/Shelf*.png in a large and a small window. A test can
choose a row by name: `e.pick("Duplicate","Echo")`.

## Speed

The whole picture is made on the graphics processor. Gpu.swift has the one queue and
the shelf of textures that everything shares. A `Take` is one picture in the making,
and nothing waits until it is finished. Stage.swift draws the first six instruments,
glow and spin, which used to be computed on the processor. Cast.swift works out once
what the frames of a scene need, and a frame then only looks at the notes near its
beat, so a long song costs no more to draw than the part of it that sounds.
Reel.swift keeps pictures of the past for echoes and reverbs, which would otherwise
draw the same moment many times over. When a song is too much for the Mac,
Pace.swift draws the moving stage a little smaller before it lets it stutter. In
fullscreen, where frames are made ahead of time, a quick frame makes up for a slow
one, so there it waits until they have fallen further behind than that can hide.
Beside a busy program most of a frame's time is waiting, which no smaller picture
saves. Exports always have the full size.

A picture takes some passes that draw and many steps that only compute, such as a
blur. While another program keeps the graphics processor busy, every step may have
to wait for its turn, and macOS holds up now the drawing and now the computing,
for up to a whole step of the other program. So a `Gpu.Kernel` runs both ways with
the same result: as a computation, or as a tile function inside a drawing pass.
The stage begins with computing. When its frames are late, Pace.swift makes a few
of them the other way, stays with what is quicker, and only then gives up
sharpness. Movies always compute. Common.metal has the kernels that all
instruments share: scaling, blur and smaller copies for filtering. Add new ones
the same way, and do not use Metal Performance Shaders or a blit in between,
because those have only one way.

Panes.swift caches each editor pane as a pixel-aligned plate, so a hover or knob
drag repaints only the pane it touches. Movie.swift renders a window of frames at
once. Session.swift decodes long audio in overlapping sections and opens the
audio device and MIDI away from the main thread, so the window never waits for
them.

The editor stays quick on large projects, because an edit costs what it
changes. EditIndex.swift follows the document and works out again only the
lanes whose notes are new: their regions, their rows, their part of the score
and the notes sent to the mixer. It knows an untouched lane by its array, which
is still the same one in memory, so do not map or sort lanes that stay as they
are. Paint.swift runs the drawing code of a pane once to make a list of steps,
and puts only the tiles that differ into pixels, on several cores. Brush.cpp
lays down the colors, because Core Graphics mixes them up as soon as two
threads fill at once. Drawing that is not a step still works but is slower.
ProjectFile.swift and NoteFile.cpp read and write the notes of a .cabin file
on all cores. Foundation does the rest of the file, and all of it when they
find anything unusual.

Movies are encoded on two hardware encoders where the Mac has them. Movie.swift
cuts the song into runs of about two seconds that each begin on a key frame, deals
them to the encoders in turn and writes the packets in order, without encoding
twice. If the encoders disagree on the stream format, the export starts over on
one. At the end it reads the file once more and only saves it with every frame in
its place. A movie at 120 fps is also marked for full speed, because QuickTime
Player and Photos take one with 85 frames a second or more for slow motion.
Seismic is limited by its water, whose ray march in Tide.metal skips steps that
the steepest possible wave could not reach and lands on the same step as before.

`--bench --parallel` checks that frames made side by side equal frames made alone.
`--bench --even` checks at 60 and 120 fps that no frame of a song repeats the one
before it, that a movie holds the right picture at every time, and that an export
slowed down on purpose gives the same movie. Add `--file` for your own songs.
`--bench --faults` and `--bench --cancel` check that a failed or cancelled export
leaves no file. `--bench --fidelity build` compares the movies left by `--bench
--only export` with their source frames, and `--bench --only frames` times drawing
without encoding.

`--bench [--only load,render,edit,export] [--project "Helix"]` prints timings,
`--bench --dump DIR` writes raw frames for comparing builds, with all kernels in
drawing passes when `--draws` is given too, and `--bench --only passes --file
SONG` lists what each pass of a picture takes. `--trace` prints the stages of a
launch. `--trace --pauses` lists every time the main thread stood still in the
first two seconds.

`--bench --only studio --giant` times what a person waits for in the editor,
from opening and dragging to undo and saving, with 67 tracks and 49,000 notes.
`--huge` has 147 tracks and 201,000 notes, and `--dense` puts 200,000 notes on
a few tracks. `--edit-check [files]` compares the kept lanes, scenes, sound and
files with ones made from scratch, over random edits. `--paint-check` compares
painted panes with Core Graphics, pixel by pixel, and with `--pictures` it
writes the painted windows to build/Painted-*.png instead.

## Two pictures on the stage

Duo.swift shows the selected track beside the finished picture. `Editor.subject`
says which lanes the left one keeps: a track with its inserts, an effect's host
up to that effect, or a stack. Rift and Masque show what they are given, without
themselves. SoloSource is the only place that draws it. It builds a scene once
for each change of the project or the selection, and empties all other lanes
first, so a large project costs no more there than its selected track.

The finished picture always goes first. The left one starts when that is done, on
a queue of its own, at the largest size that fits before the next frame, and
gives up size and then rate when time runs short. When the project has nothing
else to show, the frame is drawn once and copied to the second Metal layer.

## Clips above the keys

KeyClips.swift draws what a key does before it is pressed: 28 moments over two
beats, on one sheet. A clip is a tiny project with one key in it, played through
the same live input as a finger on the key. `Project.keyLook` keeps only what the
clip depends on, so names, mutes and notes do not make new ones. For an effect,
that includes the look of its host and the notes the host plays most. Keys that do
the same, by what `Track.effectLabel` calls them, share a clip.

A new instrument or effect needs nothing here. KeyHunt compares a few moments with
the key and without it, frames the place that changes and brightens clips that come
out dark. Clips of an effect keep the whole picture, and so do those of one object
that stands in front, which a Staging says with `front:true`. KeyFrame is the place
to frame an instrument by hand, and thin lines need more light. `--clip-sheets
[names]` writes a contact sheet of every pad, at the size of a key and larger, to
build/clips-*.png. Look at it after a change.

KeyStore.swift keeps finished sheets, up to 96 MB in memory and 64 MB in the
Caches folder, named by a hash of the look and the build. KeyScreens.swift puts
them in the strip above the keys of Musical Typing, and a large one over the key
under the pointer. The piano roll has none. A layer steps through its sheet by
itself, so clips cost the main thread nothing while they run. New ones are drawn
while Musical Typing is open and the finished picture leaves time for them, one
moment now and then if it never does.

## Loop area and excerpts

LoopArea.swift holds the loop area and its Control-drag, the Export area choice in the
save panel and their tests. Project.loopArea is optional, so older projects
open unchanged. It only affects the transport: Project.looping still decides
whether the ends of the song join on the stage and in movies. Mixer.cpp jumps
on the sample, releases notes that cross the end and restarts notes already
sounding at the start. Movie.write takes a range in beats and runs the mixer
for up to four silent seconds first, so an excerpt matches that part of the
full movie. Run --screens --loop-ui for the tests.

## Checks

From the source folder, after building, run these in a logged-in macOS session
with audio output and access to system media services.
These two need the private recording described above. The other checks run
without it.

```sh
"build/Cabin Studio 2.17.app/Contents/MacOS/CabinStudio" --test
"build/Cabin Studio 2.17.app/Contents/MacOS/CabinStudio" --screens
```

The first exercises project round trips, MIDI parsing, transient analysis,
offline rendering, and AVFoundation export of drums and backing music. The
second opens a hidden AppKit window, mutes its own mixer, tests the transport,
recording and edits, and captures the layouts. Generated files go into build/.
For just the keyboard tests and screenshots use --screens --typing-ui.
Use --screens --divider-ui for the Piano divider tests. They compare
key and note geometry, pointer targets and lane height across three zoom
settings, including fractional scroll positions and the MIDI limits.
Use --screens --stage-ui for the two pictures on the stage and --screens
--clips-ui for the clips above the keys of Musical Typing, their cards and the
marked rows of the piano roll. The second one goes through every instrument and
effect there is, checks that each pad shows something and that no two pads look
the same.

To render both eight-bar demos to build/ and check silence, MIDI mapping,
project round trips and mirror symmetry, run the following after building. The Rosette lines check that every drum changes
the page within one frame, and play a virtual CoreMIDI drum kit.

```sh
app="build/Cabin Studio 2.17.app/Contents/MacOS/CabinStudio"
"$app" --helix-check --movie
"$app" --helix-check --lattice --movie
"$app" --rosette-check --movie
"$app" --loom-check --movie
"$app" --rift-check --movie
"$app" --murmur-check --movie
"$app" --passage-check --movie
"$app" --masque-check --movie
"$app" --solids-check --movie
"$app" --screens --rosette-ui
"$app" --screens --loom-ui
"$app" --screens --rift-ui
"$app" --screens --murmur-ui
"$app" --screens --passage-ui
"$app" --screens --masque-ui
"$app" --screens --solids-ui
```

## Design

- Session.swift holds the Codable document, prepared score, PCM decoder, MIDI
  input and the CoreMIDI adapter. The mapped song uses the supplied
  depth.dat records. The last two entries beyond the render window preserve
  the original look-ahead.
- Mixer.cpp synthesizes the kit, mixes stereo audio and advances a 48 kHz
  transport. AVAudioSourceNode and offline export use the same callback.
- Stage.metal draws the arches of Confluence Rush and folds both axes into the
  original four-way mirror. Canvas.swift puts the instruments, inserts, masks,
  Rift and the master effects together. The live editor matches the stage at 480,
  600, 720 or 960 pixels. Performance and export use 1080. The document stores
  notes and parameters, never animation frames.
- Controls.swift and Timeline.swift draw the AppKit editor. Editor.swift and
  Arrange.swift contain actions, undo history and analysis. Movie.swift
  schedules H.264 video and AAC audio independently with AVAssetWriter.
- Library.swift is the projects screen behind the logo. It lists .cabin files
  directly in Documents and Downloads plus any opened or saved elsewhere, and
  draws each still from the project itself. Nothing is written beside the files.
  Check it with --screens --home-ui.
- The public [Cabin Visuals README](https://github.com/JulianMcOmie/cabin-visuals)
  informed the workflow. The existing web project is separate.

## Visual MIDI and tempo

Parts.swift imports individual MIDI track/channel groups, retains beat timing
and chords, and routes selected or channel-specific live recording. Roll.swift
draws the pitch editor and scrolling track list. MIDI parts can play Keys, Glass, Pad or Bass, or be visual only. Additional pitch events enter the same
Scene renderer as offline video. Version 1 projects decode with optional MIDI
metadata absent. The generated Glass Garden demo has two pitched parts.

Tempo.cpp measures positive multiband log-energy changes and tests autocorrelation
at several beat multiples. Tempo.swift handles the estimate, user override and
half/double choices. A weak or ambiguous onset train may require manual input.

The integration tests include generated multichannel MIDI, recorded chords,
a 19-track document, generated click and syncopated rhythms, quiet audio, a
90 BPM WAV import, the supplied mix and short layered MP4 encoding. Pass
`--legacy /path/to/original.cabin` after `--test` to compare a saved unedited
version 1 Confluence Rush project to the bundled score.

## Arrangement, stacks and GPU rendering

Arrangement.swift draws the full song on a cached shared beat axis and handles
navigation. Stacks.swift separates the display tree from stable drum and MIDI
indices. Group mute and solo resolve before scene and audio evaluation. Each
visible curve is a beat-indexed envelope shared by playback and movie export.

Nova.swift compiles Resources/Nova.metal at runtime with Metal. A deterministic
point pass projects 3D particles with drag, turbulence and depth blur. A compute
pass integrates dust in the expanding volume. Metal Performance Shaders scale
and blur floating-point radiance for bloom before compositing over the stage.
The 18 strongest overlapping bursts are rendered. Each has a budget of up to
86,000 point sprites. Metal is required for Supernova. No downloadable shader
toolchain is needed. Run the app executable with --nova for sample frames
and a standalone render benchmark. --test also writes the full demo MP4.


## Eventide

Tide.swift and Resources/Tide.metal share the Metal queue, noise volume and
HDR surfaces with Supernova. Relief and ridges cache the static terrain per
resolution. The sky pass lights it, optionally sampling Nova’s linear spark
and dust buffers behind the ridge. Several lakes in one picture share a sky
where theirs would look the same. When a bass plays, `rise` first works out
the height and slope of its waves for what the camera sees, and the rays of the
lake read that. Lake evaluates ripples, impacts and Fresnel reflection. A
separate additive spray pass precedes MPS bloom and filmic
tone mapping. Up to 12 concurrent surface strikes are shown. All Eventide
lanes share one environment. Other non-particle instruments draw in front.

Run the executable with `--tide` from this folder for a project round trip,
mute and reflection tests, render samples and a mixed scene benchmark. Add
`--film` to export build/Eventide.mp4. The scene requires a Metal GPU.
The original backing score is included as Resources/Eventide.wav. The
optional offline synthesizer in Sources/Score.cpp can recreate that file.


## Seismic

Seismic.swift derives three overlapping wave responses from MIDI pitches,
drum steps or a cached stereo short-time Fourier transform in Spectrum.cpp.
The analysis uses a 1200 Hz anti-aliased analysis stream and 120 frames per
second. Audio mode measures band centroids, so the readout is approximate
for complex signals. Mixer.cpp adds a 24-voice scheduled bass synthesizer
and 24 live voices, with deterministic oscillators for timeline seeking.
Tide.metal finds visible intersections on the displaced water, evaluates
normals, and launches spray over the peaks. Pitch scales wave number and
the rate of visible oscillation. The surface model is stylized.

Use the executable with --bass for oscillator, project, sweep and rendering
checks. Add --film for the 20-second demo and an 8-second 25–200 Hz sweep.


## MIDI audio and resizable editor

Dock.swift lays out the arrangement and full-range roll on the same beat axis.
NoteEdit.swift provides UUID selection, group edits, Delete and MIDI export
through AudioToolbox at 960 ticks per quarter note. The project is the source
of both the note schedule and the rendered visuals. Mixer.cpp schedules patches
on a 48 kHz transport. The Eventide preset plays its melody as notes over a
bed made with the optional Score.cpp generator invoked with --bed.

Tide.metal varies intersection density with viewing angle and excited frequency.
Four rotated samples per pixel and mip-filtered HDR reflection reduce stair
steps and sparkling. Run --bass --film to export the demo and sweep. The
--screens test also renders an edited 440 Hz note to Audio-edited.mp4 and
exercises resizing, selection, deletion, undo and project/MIDI round trips.

## Piano roll on every track

The editor upgrades legacy hit maps to per-lane MIDI parts in memory when
opening a project. Saving uses document version 3 until a region edit requires version 4. Percussion.swift keeps
the calibrated Rush metadata and look-ahead hits beyond the audible timeline.
Kit voices resample each drum around keys 36, 38 and 42. Note length changes
the decay. Stacked lanes and the full roll share the same live notes, playhead
and selection. The single-bar grid is only available via the View menu.
Run --screens to test both editors, pixel comparisons at seven Rush frames,
percussion edits and MIDI, project and movie exports.


## Continuous editing

Navigation.swift keeps two independently pannable, zoomable viewports separate
from the song length. The grid continues one quarter of the fitted span
beyond the end, with a marker in each ruler. Option-scroll uses both axes.
The arrangement renders MIDI blocks with miniature notes. The lower editor
uses velocity colors and per-note velocity lines.
Track and pitch offsets are fractional. Trackpad deltas include native
momentum. A timed decay smooths discrete mouse-wheel input. Playback renders
at most one preview asynchronously while the editor navigates independently.
--screens exercises panning and zoom during playback, song end gestures,
automatic extension while editing and recording, undo and the fixed score.


## MIDI editing

The green Regions strip in Piano shares region edits with Tracks. Drag the
lower-right grip in Tracks or the right edge in Piano to change length.
RegionLength.swift computes one constrained delta for the whole selection
and does not erase existing notes. The upper-right arrow in Tracks loops.
NoteEdit.swift uses note UUIDs to keep a selection stable through edits.
An Option-drag allocates one new ID per selected note on the first movement.
Undo snapshots store the document, active lane, note IDs, selected regions
and keyboard focus. The --screens tests use native mouse and key events.
`Editor.pickedPitches` holds the rows to mark for the selection. It is worked out
once for each change of the notes or the selection, however many there are.

## MIDI regions

Regions.swift stores nonoverlapping beat ranges with a source duration and
a playback length. Existing tracks infer phrases from occupied bars. Loop
expansion is shared by Scene, piano-roll hit testing and MIDI export. Editing
a repeated note updates the source by UUID. Option-drag creates new note IDs.
Marquee.swift anchors selection to time and visible track rows. Group moves
share one offset constrained by the free space in each destination. A group
edit creates one undo entry. Piano defaults to box selection with Command
as a temporary pencil on blank cells.
NoteGrid.swift holds the snap grid, an editor preference stored outside the
project. Positions are whole steps divided by steps per beat, and edits settle
onto 1/48 beat, so triplets end exactly on bar lines. Run --screens --grid-ui
to test every subdivision.
The --screens suite drives AppKit pointer events through box selection in
both panes, Command drawing, multi-lane move and copy, deletion, single moves,
transfer and loop handles, then checks note edits, undo, a saved project,
reimported MIDI and an exported movie.


## Live display

LiveDisplay.swift gives the stage, transport clock, two playheads and two
editing panes their own Core Animation layers. In the interactive app, the
editor draws the changing pane into a small pool of BGRA IOSurfaces. It
skips the current surface and surfaces the display server still uses.
During a scroll the preview runs at utility priority. Sustained pressure
allows the moving pane to draw at 1x until 130 ms after the last gesture.
A late frame can also reduce the stage budget to 30 fps while navigating.
The editor leaves the playheads, counter, bass meter and key highlights
on independent layers.

The stage worker takes immutable scene snapshots. One frame can be in
flight at a time and transport changes invalidate stale work. A pure Metal
scene with no master glow or rotation writes into a CAMetalLayer drawable.
Mixed scenes and a second stage window use one shared CGImage. GPU waits
and final readback in that path run on the worker. The separate movie
renderer retains its 1080 square output and four water samples per pixel.

In fullscreen StageReel.swift takes over, and the screen sets the pace. Every frame
starts with a refresh, is drawn for the beat of a later one and shown on exactly
that, and up to five are under way at once, or two while they take longer than a
refresh on average. So the frames stay evenly spaced when another program holds the
graphics processor for a moment. `lead` is how many refreshes a frame gets. It grows
when frames are late and shrinks after some calm seconds. macOS has only three
places for pictures on their way to the screen, so a frame is drawn into a texture
of our own first and asks for a place last. SongClock.swift tells the beat. The
mixer only knows where its last block of sound ends, which jumps by 10 ms and more,
so this clock runs evenly and is pulled gently towards the mixer.

From the source directory, run the built executable with --latency for a muted,
windowed playback test. It exercises Seismic, Supernova and the mapped Rush score.
The log includes the work to scroll and display a pane, the interval between input
callbacks, and completed preview counts. --latency --photo photographs the window
with its layers, which screenshots do not hold; with name=Contraption at=9.15 it
only opens that demo at that beat, which is how the picture at the top was made.
--latency --full plays a song in fullscreen, the old way and the new way in turns,
and prints what the screen reports: the gaps between frames, how far the motion in
them is off from an even one, their sizes, and how often kernels ran as drawing
passes. Only a sliver of the window shows, at the edge of the screen, so you can
go on working, but the screen has to be on and unlocked. Add --file for your own
projects, at=40 to start at that beat, --rounds for the number of turns, --now to
leave out the old way, and --whole-screen to use the real full screen. --latency
--live plays songs with the left picture on and off in turns and compares the
frame rates, with --clips also while clips are being drawn, and with --giant or
--file for large projects. Run --screens for the repeatable offscreen editor and
export suite. Its captured still frames are rendered synchronously for pixel
comparison.

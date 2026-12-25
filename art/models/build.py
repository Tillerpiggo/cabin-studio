"""Builds Cabin Studio's own models.

    blender -b --factory-startup --python art/models/build.py -- [names...]

Writes art/models/NAME.blend, which opens in Blender, and Resources/Models/NAME.prop,
which the studio draws. Without names it builds all of them.
"""
import importlib, os, subprocess, sys
here = os.path.dirname(os.path.abspath(__file__))
root = os.path.dirname(os.path.dirname(here))
sys.path.insert(0, here)
import bpy
import kit

names = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
modules = [importlib.import_module(f[:-3]) for f in sorted(os.listdir(here)) if f.endswith(".py") and f not in ("kit.py", "build.py")]
every = {n: f for m in modules for n, f in getattr(m, "models", {}).items()}
for name in names or every:
    kit.fresh()
    options = every[name]() or {}
    # The file browser in Blender's window layout remembers the last folder.
    # Written over in full, because a shorter name leaves the rest of it behind.
    for screen in bpy.data.screens:
        for space in (x for area in screen.areas for x in area.spaces if x.type == "FILE_BROWSER" and x.params):
            space.params.directory = b"/" + b"-" * 1000
            space.params.directory = b"/"
    blend = os.path.join(here, name + ".blend")
    bpy.ops.wm.save_as_mainfile(filepath=blend, compress=True)
    backup = blend + "1"
    if os.path.exists(backup):
        os.remove(backup)
    out = os.path.join(root, "Resources", "Models", name + ".prop")
    words = ["name=" + options.pop("title", name.capitalize())] + ["%s=%s" % x for x in options.items()]
    r = subprocess.run([bpy.app.binary_path, "-b", "-Y", "--factory-startup", blend, "--python", os.path.join(root, "Resources", "Blender", "export.py"), "--", out] + words, capture_output=True, text=True)
    print("\n".join(l for l in (r.stdout + r.stderr).splitlines() if "CABIN" in l or "Error" in l or "error" in l or "Traceback" in l or "  File" in l))

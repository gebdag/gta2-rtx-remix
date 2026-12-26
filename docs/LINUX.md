# Running GTA2 RTX Remix on Linux

GTA2 RTX Remix runs on Linux through **Proton** (via [umu-launcher](https://github.com/Open-Wine-Components/umu-launcher)), with a few workarounds described below.

**The easy way:** the install script [`tools/linux/install-gta2-rtx-linux.sh`](../tools/linux/install-gta2-rtx-linux.sh) does every step in this guide and picks the right window mode for your desktop. This guide explains what it does, for doing it by hand or for fixing things.

> **Tested on:** CachyOS with KDE Plasma 6 and with GNOME 51 (both Wayland), NVIDIA RTX 2060
> (driver 620.85), and on an Arch laptop with an RTX 3050 + AMD iGPU; Proton Experimental,
> GE-Proton 11-12 and 11-19, gamescope 3.17, GTA2 v9.6, gta2-rtx-remix v0.8.5, Remix Plus 1.5.1 (x86).
> gamescope mode was reported working on Ubuntu 24.04.5 (RTX 2070 Max-Q laptop) by enigmatixator.
> cedbouchet tested on Ubuntu 26.04 / GNOME with their own window-order helper ([#14](https://github.com/gebdag/gta2-rtx-remix/issues/14)).

## Why Proton, and the two window modes

Remix for 32-bit games is split in two: a bridge `d3d9.dll` inside the game process, and a
64-bit `NvRemixBridge.exe` that does the path tracing and presents from another process. The
bridge also opens an **empty, untitled window**, which causes most of the trouble on Linux.

Proton is recommended: DLSS and Reflex work out of the box with `PROTON_ENABLE_NVAPI=1`,
while plain Wine needs dxvk-nvapi and the NGX libraries set up by hand.

There are two ways to get the picture on screen. Pick one in step 4:

| | **kwin** (KDE Plasma) | **gamescope** (any desktop) |
|---|---|---|
| `own_window` in `gta2dx9.ini` | `1`: the picture is a child of GTA2's window | gamescope 3.17+: `2` (the mod's default), the picture is its own window. gamescope 3.16: `1` |
| Helper | KWin script: fullscreens the game window, hides the bridge window | gamescope 3.17+: `hide-bridge-window.py` inside gamescope hides the bridge window. gamescope 3.16: none needed |
| Alt+Tab | Alt stays "held" until you tap it once | Clean |
| Mouse in the Remix (Alt+X) menu | Works everywhere | Stays in a 640×480 box in the middle; use arrow keys + Space |
| Needs | KDE Plasma 6 (`qdbus6`) | `gamescope`, `python3` |

Without a helper, `own_window=2` gives a **solid white screen** on a normal desktop, and
`own_window=1` shows only the top-left 640×480 of the picture (idea for `own_window=1` from
[Bennch/gta2-rtx-remix-linux](https://github.com/Bennch/gta2-rtx-remix-linux); gamescope route
from enigmatixator on [#14](https://github.com/gebdag/gta2-rtx-remix/issues/14)).

## Requirements

- NVIDIA RTX GPU with the proprietary driver
- **Proton Experimental** (Steam → Library → Tools) **or GE-Proton**. Both behave the same here.
  umu downloads the latest GE-Proton by itself if you set `PROTONPATH=GE-Proton`.
- `umu-launcher` (`umu-run`). If your distro has no package, Lutris ships a copy in
  `~/.local/share/lutris/runtime/umu/`.
- gamescope mode only: `gamescope` and `python3`
- GTA2 v9.6 (the freeware release)
- [Remix Plus 1.5.1](https://github.com/RemixProjGroup/dxvk-remix/releases/tag/remix-plus-1.5.1): `Remix_Plus_v1.5.1_x86_games_release.zip`
- The latest gta2-rtx-remix release zip

## 1. Set up variables

Used by every step below. Adjust the paths to taste.

```sh
export WINEPREFIX="$HOME/Games/gta2-rtx"
export PROTONPATH=GE-Proton        # latest GE-Proton, auto-downloaded by umu; or Proton Experimental:
# export PROTONPATH="$HOME/.local/share/Steam/steamapps/common/Proton - Experimental"
export GAMEID=umu-gta2rtx          # gives the game window the X11 class "steam_app_gta2rtx" (used in step 6a)
export PROTON_ENABLE_NVAPI=1       # NVAPI/NGX for DLSS and Reflex
```

## 2. Install GTA2

```sh
umu-run /path/to/GTA2.exe
```

Click through the InstallShield wizard with the defaults. The installer only copies files.
The game doesn't need anything it writes to the registry, so you can also copy an
existing GTA2 v9.6 folder into the prefix instead. The game ends up in:

```sh
GTA2="$WINEPREFIX/drive_c/Program Files (x86)/Rockstar Games/GTA2"
```

## 3. Install Remix and the mod

```sh
cd "$GTA2"
mkdir -p _original_backup && cp d3ddll.dll Dmavideo.dll DMAGlide.dll _original_backup/
unzip -o /path/to/Remix_Plus_v1.5.1_x86_games_release.zip
chmod u+w *.dll                    # the installer leaves some DLLs read-only
unzip -o /path/to/gta2-rtx-remix-vX.Y.Z.zip
```

## 4. Fix `gta2dx9.ini`

Three changes are needed:

- **Merge the two `[renderer]` sections.** The file has a second `[renderer]` section
  further down (`spawn_offscreen`, `blood`, `gibs`, `own_car_lamps`, `gibs_car`, `intro`).
  Wine only reads the first, so everything in the second is silently ignored. Move those
  keys up into the first `[renderer]` section and delete the second header.
- **Set `intro=0`.** The intro movie is drawn as a blank white rectangle under Wine/Proton,
  which looks like the game hung on a white screen.
- **Set `own_window`** for your mode: `1` for kwin, `2` (the default) for gamescope 3.17+, `1` for
  gamescope 3.16.

## 5. Registry

The mod's `install.reg`, plus a DLL override so the game loads Remix's `d3d9.dll`:

```sh
cd "$GTA2"
cat > overrides.reg <<'EOF'
Windows Registry Editor Version 5.00

[HKEY_CURRENT_USER\Software\Wine\AppDefaults\gta2.exe\DllOverrides]
"d3d9"="native,builtin"
EOF
umu-run regedit /S install.reg
umu-run regedit /S overrides.reg
```

## 6a. kwin mode: fullscreen and bridge-window fix (KDE Plasma)

With `own_window=1`, two things still need the window manager's help:

1. **The game window must be fullscreen.** The picture is a child window at the render
   resolution (your desktop size), but GTA2's window stays 640×480 under Wine, so only the
   top-left corner would show. GTA2 also resizes its window at startup and resets its screen
   when you Alt+Tab back, so fullscreen has to be re-applied at the right moments (restoring
   it *while* fullscreen froze the game).
2. **The Remix bridge's empty, untitled window must never get focus.** It follows the game
   window's size, so it ends up covering the screen; if it is focused GTA2 loses focus and
   freezes. It must not be minimized either: the bridge restores it at once, and fighting
   over that also froze the game. Making it invisible and keeping it below works.

This KWin script does both. Save it as `gta2-kwin-stacking.js` next to the launcher:

```js
// KWin helper for GTA2 RTX Remix under Proton (loaded by launch-gta2-rtx.sh while the game runs).
//
// With own_window=1 in gta2dx9.ini the mod draws the path-traced picture into a child
// window of GTA2's own window, sized to the render resolution (the desktop size). GTA2's
// window itself stays 640x480 under Wine (the mod's video shim never changes the display
// mode), so only the top-left corner of the picture would show. Fullscreening the game
// window makes it exactly the size of the child, so the whole picture fills the screen.
//
// The Remix bridge also opens an empty, untitled window of the same class; make it
// invisible and keep it below everything, off the taskbar and Alt+Tab (never minimize it).
// Every re-assert is capped (MAX_REAPPLY) so the script can never fight the game forever.
const CLS = "steam_app_gta2rtx";
const MAX_REAPPLY = 50;   // safety net: never fight the game forever
let reapplied = 0;
let bridgeFixes = 0;
let focusBounces = 0;
const timers = [];        // keep references so pending timers aren't garbage-collected

function isGame(w) { return !!w && String(w.resourceClass) === CLS && w.caption === "GTA2"; }

// GTA2 sizes its window to 640x480 (+ frame) while starting up, which drops fullscreen
// again; re-apply shortly after it does. Left alone while minimized (Alt+Tab away).
function ensureFullscreen(w, delayMs) {
  if (!isGame(w) || w.fullScreen || w.minimized || reapplied >= MAX_REAPPLY) return;
  const t = new QTimer();
  t.singleShot = true;
  t.interval = delayMs || 300;
  timers.push(t);
  t.timeout.connect(function () {
    timers.splice(timers.indexOf(t), 1);
    if (isGame(w) && !w.fullScreen && !w.minimized && reapplied < MAX_REAPPLY) {
      reapplied++;
      w.fullScreen = true;
      console.info("gta2-kwin: fullscreened game window (" + reapplied + ")");
    }
  });
  t.start();
}

function fix(w) {
  if (!w || String(w.resourceClass) !== CLS) return;
  if (w.caption === "GTA2") {
    ensureFullscreen(w);
  } else if (w.caption === "") {
    // The Remix bridge's empty window. It follows the game window's position, so once
    // the game is fullscreen it covers the screen too; if it ever gets focus, GTA2
    // loses focus and freezes. Make it invisible and keep it below and out of the
    // taskbar / Alt+Tab. Do NOT minimize it: the bridge restores it straight away and
    // fighting over that froze the game.
    if (bridgeFixes >= MAX_REAPPLY) return;
    let changed = false;
    if (!w.keepBelow)    { w.keepBelow = true;    changed = true; }
    if (!w.skipTaskbar)  { w.skipTaskbar = true;  changed = true; }
    if (!w.skipSwitcher) { w.skipSwitcher = true; changed = true; }
    if (!w.skipPager)    { w.skipPager = true;    changed = true; }
    if (w.opacity > 0)   { w.opacity = 0;         changed = true; }
    if (changed) {
      bridgeFixes++;
      console.info("gta2-kwin: hid Remix bridge window (" + bridgeFixes + ")");
    }
  }
}

function watch(w) {
  if (!w || String(w.resourceClass) !== CLS) return;
  w.captionChanged.connect(function () { fix(w); });       // Wine may set the title after mapping
  w.fullScreenChanged.connect(function () { fix(w); });
  w.minimizedChanged.connect(function () {
    if (isGame(w)) {
      // GTA2 minimizes itself when it loses focus (Alt+Tab) and resets its 640x480 screen
      // when restored. Doing that reset while fullscreen freezes the game, so leave
      // fullscreen while minimized and re-enter it once the reset is done.
      if (w.minimized) {
        if (w.fullScreen) w.fullScreen = false;
      } else {
        ensureFullscreen(w, 1500);
      }
      return;
    }
  });
}

// Insurance: if the bridge window gets focus anyway, give it back to the game at once.
workspace.windowActivated.connect(function (w) {
  if (!w || String(w.resourceClass) !== CLS || w.caption !== "") return;
  if (focusBounces >= MAX_REAPPLY) return;
  focusBounces++;
  for (const g of workspace.windowList()) {
    if (isGame(g)) {
      if (g.minimized) g.minimized = false;
      workspace.activeWindow = g;
      console.info("gta2-kwin: bridge window took focus -> returned to game");
      break;
    }
  }
  fix(w);
});

workspace.windowAdded.connect(function (w) { watch(w); fix(w); });
for (const w of workspace.windowList()) { watch(w); fix(w); }
```

## 6b. gamescope mode: hide the bridge window

> **Which gamescope do you have?** `gamescope --version`. This step is for **3.17 and newer**
> (current Arch, Fedora, CachyOS). On **3.16** (e.g. Ubuntu 24.04's PPA) skip the helper: use
> `own_window=1` and gamescope's default backend, see the end of this step.

gamescope runs the game in its own display, and Wine's virtual desktop (`explorer /desktop=…`)
holds all of the game's windows, so your desktop's window manager never sees them. Inside the
Wine desktop, though, the bridge's empty window sits **on top of the picture**: the screen is
white, and it comes back on top whenever the mouse moves. No window manager runs inside
gamescope to fix that, so this small helper does: it gives every window owned by
`NvRemixBridge.exe` an empty X shape, which makes it invisible and click-through. Save it as
`hide-bridge-window.py`; the launcher in step 7 runs it inside gamescope.

```python
#!/usr/bin/env python3
"""Hide the RTX Remix bridge's empty window inside gamescope.

The bridge (NvRemixBridge.exe) opens an empty white window that covers the game. Lowering it is
not enough (it comes back on mouse input), so give it an empty X shape: invisible, not clickable.
Run it inside gamescope next to the game; it ends when gamescope's X server goes away.
"""
import ctypes as C, time

X = C.CDLL("libX11.so.6"); E = C.CDLL("libXext.so.6")
W = C.c_ulong; P = C.c_void_p
X.XOpenDisplay.restype = P
X.XDefaultRootWindow.argtypes = [P]; X.XDefaultRootWindow.restype = W
X.XInternAtom.argtypes = [P, C.c_char_p, C.c_int]; X.XInternAtom.restype = W
X.XQueryTree.argtypes = [P, W, C.POINTER(W), C.POINTER(W), C.POINTER(C.POINTER(W)), C.POINTER(C.c_uint)]
X.XGetWindowProperty.argtypes = [P, W, W, C.c_long, C.c_long, C.c_int, W, C.POINTER(W), C.POINTER(C.c_int),
                                 C.POINTER(W), C.POINTER(W), C.POINTER(C.POINTER(C.c_ulong))]
X.XFree.argtypes = [P]; X.XSync.argtypes = [P, C.c_int]
E.XShapeCombineRectangles.argtypes = [P, W, C.c_int, C.c_int, C.c_int, P, C.c_int, C.c_int, C.c_int]

handler = C.CFUNCTYPE(C.c_int, P, P)(lambda d, e: 0)   # windows may vanish while we look at them
X.XSetErrorHandler(handler)
d = X.XOpenDisplay(None)
if not d:
    raise SystemExit("hide-bridge-window: no X display")
PID = X.XInternAtom(d, b"_NET_WM_PID", 0)

def children(w):
    r, p, k, n = W(), W(), C.POINTER(W)(), C.c_uint()
    if not X.XQueryTree(d, w, C.byref(r), C.byref(p), C.byref(k), C.byref(n)) or not k:
        return []
    out = k[:n.value]; X.XFree(k)
    return out

def is_bridge(w):
    t, f, n, left, data = W(), C.c_int(), W(), W(), C.POINTER(C.c_ulong)()
    X.XGetWindowProperty(d, w, PID, 0, 1, 0, 0, C.byref(t), C.byref(f), C.byref(n), C.byref(left), C.byref(data))
    if not data:
        return False
    pid = data[0] if n.value else 0; X.XFree(data)
    try:
        with open(f"/proc/{pid}/comm") as c:
            return c.read().startswith("NvRemixBridge")
    except OSError:
        return False

seen = set()
while True:
    root = X.XDefaultRootWindow(d)
    for top in children(root):
        for w in [top] + children(top):
            if is_bridge(w):
                for kind in (0, 2):                    # bounding shape and input shape := empty
                    E.XShapeCombineRectangles(d, w, kind, 0, 0, None, 0, 0, 0)
                if w not in seen:
                    seen.add(w); print(f"hide-bridge-window: hid {w:#x}", flush=True)
    X.XSync(d, 0)
    time.sleep(0.25)
```

Also note for gamescope mode:

- **Use the full Windows path to `gta2.exe`** after `explorer /desktop=…`. A bare `gta2.exe` isn't
  found from the folder Proton starts explorer in on some setups, and the game never starts.
  umu's warning `Executable not found: explorer` is harmless.
- **Give gamescope and the Wine desktop the same size**, your screen's resolution, or the
  picture is cropped or scaled oddly.
- **Use `--backend sdl`.** With gamescope's own Wayland backend, the picture glitched at the
  bottom and half the screen flickered after Alt+Tab on GNOME, and the window stayed invisible
  on a laptop when gamescope ran on the NVIDIA GPU. With `--backend sdl` it worked on GNOME, KDE
  and the laptop.
- **The mouse in the Remix menu is limited to the middle 640×480.** GTA2 confines the mouse to
  its own window, which stays 640×480 inside the Wine desktop. Resizing that window from outside
  (X or Win32) didn't change it. GTA2 itself doesn't use the mouse; in the Remix menu use the
  arrow keys and Space. gamescope captures the mouse once you click into the game; Alt+Tab
  releases it.

**gamescope 3.16:** the bridge's window doesn't cover the picture there, and `own_window=1`
works, but `own_window=2` flashes or goes black (with or without the helper), and `--backend sdl`
showed a second cursor and once crashed at startup. So on 3.16: `own_window=1`, no helper, no
`--backend sdl`. Tested with gamescope 3.16.19 from the Arch archive on KDE, and reported working
on Ubuntu 24.04 by enigmatixator. Known cosmetic issues there: a second, offset cursor, and the
start looks a bit odd.

## 7. Launcher

**kwin mode**, `launch-gta2-rtx.sh` next to `gta2-kwin-stacking.js`:

```sh
#!/usr/bin/env bash
export WINEPREFIX="$HOME/Games/gta2-rtx"
export PROTONPATH=GE-Proton        # or the Proton Experimental path from step 1
export GAMEID=umu-gta2rtx
export PROTON_ENABLE_NVAPI=1
export WINEDEBUG=-all
GAMEDIR="$WINEPREFIX/drive_c/Program Files (x86)/Rockstar Games/GTA2"
KWIN_JS="$(dirname "$(readlink -f "$0")")/gta2-kwin-stacking.js"

# KDE: load the window fix for the duration of the game.
if command -v qdbus6 >/dev/null && [ -f "$KWIN_JS" ]; then
  qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript gta2rtx >/dev/null 2>&1
  id=$(qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript "$KWIN_JS" gta2rtx)
  [ -n "$id" ] && qdbus6 org.kde.KWin "/Scripting/Script$id" org.kde.kwin.Script.run >/dev/null 2>&1
  trap 'qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript gta2rtx >/dev/null 2>&1' EXIT
fi

cd "$GAMEDIR" || exit 1
umu-run gta2.exe "$@"
```

**gamescope mode**, `launch-gta2-rtx.sh` next to `hide-bridge-window.py` (set `RES` to your
screen's resolution):

```sh
#!/usr/bin/env bash
export WINEPREFIX="$HOME/Games/gta2-rtx"
export PROTONPATH=GE-Proton
export GAMEID=umu-gta2rtx
export PROTON_ENABLE_NVAPI=1
export WINEDEBUG=-all
RES=1920x1080; W=${RES%x*} H=${RES#*x}
HELPER="$(dirname "$(readlink -f "$0")")/hide-bridge-window.py"
cd "$WINEPREFIX/drive_c/Program Files (x86)/Rockstar Games/GTA2" || exit 1
gamescope -W "$W" -H "$H" -w "$W" -h "$H" -f --backend sdl -- \
  sh -c 'python3 -I "$0" & exec "$@"' "$HELPER" \
  umu-run explorer "/desktop=GTA2,${W}x${H}" 'C:\Program Files (x86)\Rockstar Games\GTA2\gta2.exe' "$@"
```

This is the version for gamescope 3.17+. For 3.16, set `own_window=1`, drop `--backend sdl` and
the `sh -c … "$HELPER"` part, and call `umu-run explorer …` directly.

The script's launcher does the same, checks `gamescope --version` to pick the 3.16 or 3.17+
setup, and adds `--mode kwin|gamescope` to switch (it rewrites `own_window` to match),
`GTA2_RES=WxH` and `GAMESCOPE_ARGS`.

```sh
chmod +x launch-gta2-rtx.sh
./launch-gta2-rtx.sh
```

If you start the game from an app-menu entry, use the full path to `umu-run` in the launcher
when it isn't installed system-wide: the menu doesn't read `.bashrc`/`.bash_aliases`.

The first launch compiles shaders (a "Compiling shaders" toast shows) and stutters for a bit.
F4 opens the mod's settings and Alt+X opens Remix.

## Known issues

- **kwin mode: Alt sticks after Alt+Tab.** Coming back to the game, the camera keeps moving until you
  tap Alt once. The Alt release happens while the window switcher has the keyboard, so the
  game never sees it. Easy fix: tap Alt once when you're back in the game. (A synthetic Alt
  tap via XTest on refocus could work, but on Plasma 6 it triggers a "python3 is asking for
  remote control" permission prompt, and giving a script input-injection rights could be
  seen as a security issue.)
- **gamescope mode: the Remix menu's mouse is limited to the middle 640×480** (see step 6b).
  Use the arrow keys and Space.
- **gamescope 3.17+: glitches, flicker or an invisible window** come from gamescope's own Wayland
  backend (seen on GNOME, and on a hybrid-GPU laptop). The launcher uses `--backend sdl` by
  default, which fixes them; `GAMESCOPE_ARGS=""` switches back to gamescope's default.
- **gamescope 3.16: a second cursor** in a different place from the real one. Cosmetic; in the
  Remix menu use the keyboard anyway.
- **CPU use:** the Remix bridge (`NvRemixBridge.exe`) uses about 4 CPU cores the whole time, even in
  the menu. On a 30-minute run on a desktop (i5-10400F, RTX 2060) the frame rate stayed at 30 with no
  slowdown, but on a laptop this load can heat it up and throttle it after a while.
- **kwin mode: mouse cursor stays visible after Alt+Tab** until you move the mouse. The game hides it
  only in response to mouse movement (`WM_SETCURSOR`). Cosmetic.
- **Ghosting on fast cars/the player.** Temporal upscaling/denoising at the 30 fps cap.
  Raising `rtx.uniqueObjectDistance` didn't change it. It later went away on the test PC with
  DLSS + Ray Reconstruction enabled in Alt+X; that is the setting to try first, though the cause
  wasn't pinned down for certain.
- **Keep the game at 30 fps.** GTA2's logic advances one fixed step per frame, so raising
  the frame cap (`fps_cap` in `gta2dx9.ini` / the F4 menu) makes the whole game run faster.
  For smoother output use frame generation instead (Alt+X, or `rtx.frameGenerationType` in
  `user.conf`: `1` = DLSS FG, RTX 40 series and newer; `2` = AMD FSR 3 FG, any GPU). It
  interpolates extra frames without changing game speed. FSR FG under Proton is untested.
- **No Neural Radiance Cache (NRC).** NRC needs CUDA (`NRC_Vulkan.dll` loads `nvcuda64.dll`),
  which Wine/Proton don't provide, so Remix falls back to importance-sampled indirect
  lighting (somewhat noisier). DLSS and Reflex do work.
- **Don't use "gta2 manager.exe".** It resets the mod's registry keys (re-run
  `umu-run regedit /S install.reg` in the game folder if that happens), and it rewrites the
  game's `Language` setting on every start, so on a non-English system the game switches to
  Spanish (found by cedbouchet on [#14](https://github.com/gebdag/gta2-rtx-remix/issues/14)).

## Troubleshooting

- `gta2dx9.log` (game folder): if it reaches `overlay trace: ... draw(s)`, the game is running
  and any blank screen is a presentation/window problem, not a crash.
- `rtx-remix/logs/remix-dxvk.log`: Remix's own log. **Proton turns it off by default**
  (`DXVK_LOG_LEVEL=none`), so launch with `DXVK_LOG_LEVEL=info ./launch-gta2-rtx.sh` to get it.
  It is only complete when the game exits normally.
- **Whole screen white:** kwin mode with `own_window` still `2`, gamescope mode without the helper
  running (step 6b), or the intro is still enabled (step 4).
- **Picture only in the top-left 640×480 corner:** kwin mode with the KWin script not loaded
  (step 6a/7), or gamescope mode with `own_window=1`.
- **gamescope opens and closes again after a few seconds:** `gta2.exe` didn't start; use the
  full Windows path after `explorer /desktop=…` (step 6b). `gta2dx9.log` isn't written in that case.
- **kwin mode, game freezes:** the bridge's untitled window got focus. Check that the KWin script is
  loaded; `journalctl --user -f | grep gta2-kwin` shows what it does.

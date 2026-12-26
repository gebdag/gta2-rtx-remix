#!/usr/bin/env bash
# install-gta2-rtx-linux.sh: set up GTA2 RTX Remix (gebdag/gta2-rtx-remix) on Linux via Proton.
#
# What it does (nothing outside the prefix and, optionally, one .desktop file; no sudo):
#   1. Creates a Proton prefix (via umu-run) and installs GTA2 into it, either by running the
#      GTA2 v9.6 installer (interactive, click through it) or by copying an existing GTA2 folder.
#   2. Unpacks Remix Plus (x86) and the mod into the game folder (backing up the 3 DLLs it replaces).
#      Both are downloaded from their GitHub releases unless you pass local zips.
#   3. Fixes gta2dx9.ini for Wine: merges its two [renderer] sections (Wine only reads the first)
#      sets intro=0 (the intro movie draws as a white screen) and own_window=1 (the mod's default
#      own_window=2 topmost window never shows its picture under Wine: white screen).
#   4. Imports the mod's install.reg and a d3d9 DLL override so the game loads Remix's d3d9.dll.
#   5. Writes a launcher for one of two window modes (chosen automatically, see --mode):
#        kwin       KDE Plasma: own_window=1 + a KWin script that fullscreens the game window and
#                   hides the Remix bridge's empty window. Mouse works everywhere; after Alt+Tab
#                   you have to tap Alt once.
#        gamescope  any desktop: own_window=2, the game runs fullscreen inside gamescope with a Wine
#                   virtual desktop, and a small helper hides the bridge's empty window. Alt+Tab is
#                   clean, but in the Remix (Alt+X) menu the mouse stays in the middle of the
#                   screen; use the arrow keys and Space there.
#   6. Adds an app-menu entry (skip with --no-desktop).
#
# Usage:
#   ./install-gta2-rtx-linux.sh --gta2 /path/to/GTA2.exe          # run the GTA2 installer
#   ./install-gta2-rtx-linux.sh --gta2 /path/to/existing/GTA2      # or copy an installed folder
# Options:
#   --prefix DIR       Proton prefix to create/use       (default: ~/Games/gta2-rtx)
#   --proton P         umu PROTONPATH: GE-Proton (default, auto-downloaded), GE-Latest,
#                      or a path such as ".../steamapps/common/Proton - Experimental"
#   --remix ZIP        local Remix_Plus_v1.5.1_x86_games_release.zip (default: download)
#   --mod ZIP          local gta2-rtx-remix release zip              (default: latest release)
#   --mode M           auto (default: kwin on KDE Plasma, gamescope elsewhere), kwin or gamescope.
#                      The launcher takes --mode too, so you can switch later without reinstalling.
#   --no-desktop       don't create ~/.local/share/applications/gta2-rtx-remix.desktop
#
# Requires: umu-launcher (umu-run), curl, unzip, an NVIDIA RTX GPU with the proprietary driver.
#   gamescope mode also needs gamescope and python3 (with libX11/libXext, present on any desktop).
# Tested: CachyOS, KDE Plasma 6 (Wayland), RTX 2060, GE-Proton 11-12 / 11-19 / Proton Experimental,
#         gamescope 3.17, GTA2 v9.6, gta2-rtx-remix v0.8.5, Remix Plus 1.5.1.
set -euo pipefail

REMIX_URL="https://github.com/RemixProjGroup/dxvk-remix/releases/download/remix-plus-1.5.1/Remix_Plus_v1.5.1_x86_games_release.zip"
MOD_API="https://api.github.com/repos/gebdag/gta2-rtx-remix/releases/latest"
GAMEID="umu-gta2rtx"        # -> the game's X11 window class becomes steam_app_gta2rtx (used by the KWin script)

PREFIX="$HOME/Games/gta2-rtx"
PROTON="GE-Proton"
GTA2_SRC="" REMIX_ZIP="" MOD_ZIP="" DESKTOP=1 MODE=auto

die()  { echo "error: $*" >&2; exit 1; }
step() { echo; echo "==> $*"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --gta2)       GTA2_SRC="$2"; shift 2 ;;
    --prefix)     PREFIX="$2"; shift 2 ;;
    --proton)     PROTON="$2"; shift 2 ;;
    --remix)      REMIX_ZIP="$2"; shift 2 ;;
    --mod)        MOD_ZIP="$2"; shift 2 ;;
    --mode)       MODE="$2"; shift 2 ;;
    --no-desktop) DESKTOP=0; shift ;;
    -h|--help)    sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
    *)            die "unknown option: $1 (see --help)" ;;
  esac
done

[ -n "$GTA2_SRC" ] || die "pass --gta2 /path/to/GTA2.exe (installer) or --gta2 /path/to/GTA2 (installed folder)"
[ -e "$GTA2_SRC" ] || die "not found: $GTA2_SRC"
for c in umu-run curl unzip; do command -v "$c" >/dev/null || die "missing dependency: $c"; done
UMU="$(command -v umu-run)"   # stored in the launcher, so the app menu finds it even if it isn't on the menu's PATH

case "$MODE" in
  auto) if [[ "${XDG_CURRENT_DESKTOP:-}" == *KDE* ]] && command -v qdbus6 >/dev/null; then MODE=kwin; else MODE=gamescope; fi ;;
  kwin|gamescope) ;;
  *) die "--mode must be auto, kwin or gamescope" ;;
esac
if [ "$MODE" = gamescope ]; then
  command -v gamescope >/dev/null || die "gamescope mode needs gamescope (Arch: pacman -S gamescope, Fedora: dnf install gamescope,
       Ubuntu 24.04: add-apt-repository ppa:3v1n0/gamescope && apt install gamescope). On KDE Plasma you can use --mode kwin instead."
  python3 -I -c 'import ctypes; ctypes.CDLL("libX11.so.6"); ctypes.CDLL("libXext.so.6")' 2>/dev/null \
    || die "gamescope mode needs python3 with libX11 and libXext"
fi
[ "$MODE" = kwin ] && OWN_WINDOW=1 || OWN_WINDOW=2
echo "window mode: $MODE"

PREFIX="$(realpath -m "$PREFIX")"
export WINEPREFIX="$PREFIX" PROTONPATH="$PROTON" GAMEID PROTON_ENABLE_NVAPI=1 WINEDEBUG=-all
GAME="$PREFIX/drive_c/Program Files (x86)/Rockstar Games/GTA2"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# ---------------------------------------------------------------------------------------------
step "1/6  GTA2 -> $GAME"
mkdir -p "$PREFIX"
if [ ! -f "$PREFIX/system.reg" ]; then
  echo "creating the Proton prefix (the first run may download $PROTON and the Steam runtime)"
  umu-run wineboot -u 2>&1 | grep --line-buffered -E '^INFO' || true
fi
if [ -f "$GAME/gta2.exe" ]; then
  echo "already installed, skipping"
elif [ -d "$GTA2_SRC" ]; then
  [ -f "$GTA2_SRC/gta2.exe" ] || die "$GTA2_SRC has no gta2.exe"
  mkdir -p "$GAME"
  cp -r "$GTA2_SRC"/. "$GAME"/
  echo "copied"
else
  echo "Starting the GTA2 installer: click through it with the defaults (it can take ~30 s to appear)."
  umu-run "$(realpath "$GTA2_SRC")" >/dev/null 2>&1 || true
  [ -f "$GAME/gta2.exe" ] || die "gta2.exe not found after the installer; was it installed to the default folder?"
fi
size=$(stat -c %s "$GAME/gta2.exe")
[ "$size" = 1667072 ] || echo "warning: gta2.exe is not the v9.6 build the mod is tested against ($size bytes)"

# ---------------------------------------------------------------------------------------------
step "2/6  Remix Plus + mod"
if [ -z "$REMIX_ZIP" ]; then
  echo "downloading Remix Plus 1.5.1 (x86, ~330 MB)"
  REMIX_ZIP="$TMP/remix.zip"; curl -fL --progress-bar -o "$REMIX_ZIP" "$REMIX_URL"
fi
if [ -z "$MOD_ZIP" ]; then
  url=$(curl -fsSL "$MOD_API" | grep -o '"browser_download_url": *"[^"]*\.zip"' | head -1 | sed 's/.*"\(https[^"]*\)"/\1/')
  [ -n "$url" ] || die "could not find the latest gta2-rtx-remix release"
  echo "downloading ${url##*/}"
  MOD_ZIP="$TMP/mod.zip"; curl -fL --progress-bar -o "$MOD_ZIP" "$url"
fi
cd "$GAME"
mkdir -p _original_backup
for f in d3ddll.dll Dmavideo.dll DMAGlide.dll; do
  [ -e "_original_backup/$f" ] || cp "$f" "_original_backup/$f"     # never overwrite an earlier backup
done
unzip -qo "$REMIX_ZIP"
chmod u+w ./*.dll                                    # the installer leaves some DLLs read-only
unzip -qo "$MOD_ZIP"
[ -f .trex/NvRemixBridge.exe ] && [ -f gta2dx9.dll ] || die "unpacking failed (Remix or mod files missing)"
echo "originals backed up to $GAME/_original_backup"

# ---------------------------------------------------------------------------------------------
step "3/6  gta2dx9.ini: merge duplicate [renderer] sections, intro=0, own_window=$OWN_WINDOW"
awk '
  { line[NR] = $0; t = $0; sub(/\r$/, "", t)
    if (t == "[renderer]") hdr[++n] = NR }
  END {
    if (n < 2) { for (i = 1; i <= NR; i++) print line[i]; exit }      # already merged
    for (i = 1;          i <= hdr[1]; i++) print line[i]              # up to first [renderer]
    for (i = hdr[2] + 1; i <= NR;     i++) print line[i]              # body of the second one
    for (i = hdr[1] + 1; i <  hdr[2]; i++) print line[i]              # rest of the first, other sections
  }' gta2dx9.ini > "$TMP/ini"
sed -E -e 's/^intro=1(\r?)$/intro=0\1/' -e "s/^own_window=[0-9](\r?)\$/own_window=$OWN_WINDOW\1/" "$TMP/ini" > gta2dx9.ini
grep -q '^intro=0' gta2dx9.ini && grep -q "^own_window=$OWN_WINDOW" gta2dx9.ini && [ "$(grep -c '^\[renderer\]' gta2dx9.ini)" = 1 ] || die "ini fix failed"
echo "ok"

# ---------------------------------------------------------------------------------------------
step "4/6  registry"
printf 'Windows Registry Editor Version 5.00\r\n\r\n[HKEY_CURRENT_USER\\Software\\Wine\\AppDefaults\\gta2.exe\\DllOverrides]\r\n"d3d9"="native,builtin"\r\n' > "$TMP/overrides.reg"
cp "$TMP/overrides.reg" "$GAME/gta2rtx_overrides.reg"
umu-run regedit /S install.reg >/dev/null 2>&1
umu-run regedit /S gta2rtx_overrides.reg >/dev/null 2>&1
grep -q 'gta2dx9.dll' "$PREFIX/user.reg" || die "registry import failed"
echo "ok"

# ---------------------------------------------------------------------------------------------
step "5/6  launcher, KWin script and gamescope helper -> $PREFIX"
cat > "$PREFIX/gta2-kwin-stacking.js" <<'JS'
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
JS

cat > "$PREFIX/hide-bridge-window.py" <<'PY'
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
PY

q() { printf '%q' "$1"; }
cat > "$PREFIX/launch-gta2-rtx.sh" <<EOF
#!/usr/bin/env bash
# GTA2 RTX Remix launcher (generated by install-gta2-rtx-linux.sh)
# Usage: launch-gta2-rtx.sh [--mode kwin|gamescope] [game arguments]
#   kwin       KDE Plasma: KWin script fullscreens the game; tap Alt once after Alt+Tab.
#   gamescope  any desktop: fullscreen in gamescope; in the Remix menu use arrow keys + Space.
# gamescope mode uses your screen resolution; set GTA2_RES=WxH to override, and pass extra
# gamescope options in GAMESCOPE_ARGS. On gamescope 3.17+ the default is "--backend sdl"
# (its own Wayland backend flickered on GNOME and stayed invisible on a hybrid-GPU laptop;
# GAMESCOPE_ARGS="" switches back). Older gamescope (3.16, e.g. Ubuntu 24.04) is detected and
# run with own_window=1, no helper and its default backend.
export WINEPREFIX=$(q "$PREFIX")
export PROTONPATH=$(q "$PROTON")
export GAMEID=$GAMEID
export PROTON_ENABLE_NVAPI=1     # DLSS / Reflex
export WINEDEBUG=-all
# Remix's log (rtx-remix/logs/remix-dxvk.log) is off under Proton; run with DXVK_LOG_LEVEL=info to get it.
UMU=$(q "$UMU")
MODE=$MODE
if [ "\${1:-}" = --mode ]; then MODE="\${2:-}"; shift 2; fi
case "\$MODE" in kwin) OWN=1 ;; gamescope) OWN=2 ;; *) echo "unknown mode: \$MODE (kwin or gamescope)" >&2; exit 1 ;; esac
OLDGS=
if [ "\$MODE" = gamescope ]; then
  # gamescope before 3.17 (e.g. Ubuntu 24.04's PPA) needs a different setup, see below.
  GSVER=\$(gamescope --version 2>&1 | grep -o 'version [0-9][0-9.]*' | head -1 | cut -d' ' -f2)
  if [ -n "\$GSVER" ] && [ "\$(printf '%s\\n' 3.17 "\$GSVER" | sort -V | head -1)" != 3.17 ]; then OLDGS=1; OWN=1; fi
fi
cd "\$WINEPREFIX/drive_c/Program Files (x86)/Rockstar Games/GTA2" || exit 1
sed -i -E "s/^own_window=[0-9](\r?)\\\$/own_window=\$OWN\1/" gta2dx9.ini    # each mode needs its own setting

if [ "\$MODE" = kwin ]; then
  KWIN_JS="\$WINEPREFIX/gta2-kwin-stacking.js"
  if command -v qdbus6 >/dev/null && [ -f "\$KWIN_JS" ]; then
    qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript gta2rtx >/dev/null 2>&1
    id=\$(qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript "\$KWIN_JS" gta2rtx 2>/dev/null)
    [ -n "\$id" ] && qdbus6 org.kde.KWin "/Scripting/Script\$id" org.kde.kwin.Script.run >/dev/null 2>&1
    trap 'qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript gta2rtx >/dev/null 2>&1' EXIT
  fi
  "\$UMU" gta2.exe "\$@"
else
  RES="\${GTA2_RES:-\$(xrandr --current 2>/dev/null | awk '/\*/ { print \$1; exit }')}"
  case "\$RES" in [0-9]*x[0-9]*) ;; *) RES=1920x1080 ;; esac
  W=\${RES%x*} H=\${RES#*x}
  # The game runs in a Wine virtual desktop inside gamescope.
  if [ -n "\$OLDGS" ]; then
    # gamescope \$GSVER (before 3.17): with own_window=1 the picture shows and the bridge's empty
    # window stays out of the way, so no helper. Its SDL backend showed a second cursor and crashed.
    # shellcheck disable=SC2086
    gamescope -W "\$W" -H "\$H" -w "\$W" -h "\$H" -f \${GAMESCOPE_ARGS:-} -- \\
      "\$UMU" explorer "/desktop=GTA2,\${W}x\${H}" 'C:\Program Files (x86)\Rockstar Games\GTA2\gta2.exe' "\$@"
  else
    # gamescope 3.17+: the Remix bridge's empty window covers the picture in white; the helper
    # hides it. own_window=2, because own_window=1 stays white here.
    # shellcheck disable=SC2086
    gamescope -W "\$W" -H "\$H" -w "\$W" -h "\$H" -f \${GAMESCOPE_ARGS---backend sdl} -- \\
      sh -c 'python3 -I "\$0" & exec "\$@"' "\$WINEPREFIX/hide-bridge-window.py" \\
      "\$UMU" explorer "/desktop=GTA2,\${W}x\${H}" 'C:\Program Files (x86)\Rockstar Games\GTA2\gta2.exe' "\$@"
  fi
fi
EOF
chmod +x "$PREFIX/launch-gta2-rtx.sh"
echo "ok (mode: $MODE)"

# ---------------------------------------------------------------------------------------------
step "6/6  app menu entry"
if [ "$DESKTOP" = 1 ]; then
  mkdir -p "$HOME/.local/share/applications"
  cat > "$HOME/.local/share/applications/gta2-rtx-remix.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=GTA2 RTX Remix
Comment=GTA2 path traced with RTX Remix (Proton)
Exec="$PREFIX/launch-gta2-rtx.sh"
Icon=$GAME/rockstar.ico
Categories=Game;
Terminal=false
EOF
  echo "added 'GTA2 RTX Remix' to the app menu"
else
  echo "skipped (--no-desktop)"
fi

cat <<EOF

Done. Start the game with:
  $PREFIX/launch-gta2-rtx.sh

In game: F4 = mod settings, Alt+X = Remix menu. The first start compiles shaders and stutters.
Keep the frame cap at 30 (raising it speeds the game up); for smoother output use frame
generation in Alt+X (FSR works on any GPU, DLSS FG needs RTX 40 series).
Don't use "gta2 manager.exe": it resets the mod's registry keys (fix: umu-run regedit /S install.reg
in the game folder) and rewrites the game's language setting.
To remove everything: delete $PREFIX (and the .desktop file).
EOF
if [ "$MODE" = kwin ]; then
  echo "Window mode: kwin (KDE Plasma). After Alt+Tab back into the game, tap Alt once (it otherwise stays \"held\")."
else
  echo "Window mode: gamescope. In the Remix (Alt+X) menu the mouse stays in the middle of the screen: use the arrow"
  echo "keys and Space there. Click into the game to capture the mouse; Alt+Tab releases it."
fi
echo "Switch modes any time with: $PREFIX/launch-gta2-rtx.sh --mode kwin|gamescope"

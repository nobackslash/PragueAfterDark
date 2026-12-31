"""Installs, runs and removes PragueAfterDark.

Usage:
    python pad.py status       show what was found; changes nothing
    python pad.py install      add UE4SS, the mod and the local addresses
    python pad.py play         start the server and the game, without anti-cheat
    python pad.py uninstall    undo everything install did

Options: --game <Bloodhunt folder>   --config <WindowsNoEditor config folder>

Original files are never deleted: anything replaced is kept in backup/ and restored
by uninstall. Settings are changed key by key, so later changes by the game survive.
"""
import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent
BACKUP = ROOT / "backup"
DOWNLOADS = ROOT / "downloads"
APP_ID = "760160"
EXE = "Tiger-Win64-Shipping.exe"
# steam_appid.txt puts the game in a developer mode that leaves Steam off; this turns it on.
# Without Sharkmob accounts the game signs in through Steam. That account service is gone, and
# its library needs HTTPS certificates the game does not let us add.
# The game's settings silence most of its log; the last option brings back the messages on bots.
GAME_ARGS = ('-SetPlatformOSS=steam -DisableSharkmobAccounts -LogCmds="LogServerBots verbose, '
             'LogPlayerManagement verbose, LogGameMode verbose, LogGameSession verbose, LogSpawn warning"')
SERVER = "http://127.0.0.1:8080"

UE4SS_URL = "https://github.com/UE4SS-RE/RE-UE4SS/releases/download/v4.0.0/UE4SS_v4.0.0.zip"
UE4SS_SHA256 = "251ad0d1381a241750e036f5918cbf2b5d7ec58ebc608cb2dd09d459d0c81e45"
# The maps open as the tutorial, which calls everybody "Tutorial". The mod reads the name here.
NAME_FILE = Path(tempfile.gettempdir()) / "PragueAfterDark-name.txt"
MODS_TXT = "PragueAfterDark : 1\n"  # the example mods that ship with UE4SS stay off

SETTINGS = {
    "Engine.ini": {
        "OnlineSubsystemSharkmob.OnlineIdentity": {
            "INTLSandboxUrl": SERVER, "INTLProductionUrl": SERVER},
        "Core.Log": {"LogTigerAchievementWrite": "Verbose"},
    },
    "Online.ini": {
        "/Script/OnlineServicesSettingsProvider.ShOnlineServicesSettings": {
            "BaseUrlLive": SERVER, "PushBaseUrlLive": SERVER, "CdnBaseUrlProd": SERVER},
        "/Script/Shark.ShAccountSettings": {"SandboxUrl": SERVER, "ProductionUrl": SERVER},
    },
}


class Problem(Exception):
    """Something the user can fix; shown without a traceback."""


# ---- Finding things ----

def find_game():
    import winreg
    try:
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Software\Valve\Steam") as key:
            steam = Path(winreg.QueryValueEx(key, "SteamPath")[0])
    except OSError:
        raise Problem("Steam not found. Use --game to point to the Bloodhunt folder.")
    libraries = [steam]
    listing = steam / "steamapps" / "libraryfolders.vdf"
    if listing.exists():
        found = re.findall(r'"path"\s+"([^"]+)"', listing.read_text(encoding="utf-8"))
        libraries += [Path(p.replace("\\\\", "\\")) for p in found]
    for library in libraries:
        manifest = library / "steamapps" / f"appmanifest_{APP_ID}.acf"
        if manifest.exists():
            name = re.search(r'"installdir"\s+"([^"]+)"', manifest.read_text(encoding="utf-8"))
            return library / "steamapps" / "common" / name.group(1)
    raise Problem("Bloodhunt is not installed in Steam. Use --game to point to its folder.")


def steam_name():
    """The name the player uses in Steam, or nothing if Steam does not tell."""
    import winreg
    try:
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Software\Valve\Steam") as key:
            return str(winreg.QueryValueEx(key, "LastGameNameUsed")[0]).strip()
    except OSError:
        return ""


def binaries(game):
    folder = Path(game) / "Tiger" / "Binaries" / "Win64"
    if not (folder / EXE).exists():
        raise Problem(f"{EXE} not found in {folder}")
    return folder


def default_config():
    return Path(os.environ["LOCALAPPDATA"]) / "Tiger" / "Saved" / "Config" / "WindowsNoEditor"


def game_running():
    listing = subprocess.run(["tasklist", "/FI", f"IMAGENAME eq {EXE}", "/NH"],
                             capture_output=True, text=True, errors="replace").stdout
    return EXE.lower() in listing.lower()


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def ue4ss_zip():
    path = DOWNLOADS / "UE4SS_v4.0.0.zip"
    if not path.exists():
        print("Downloading UE4SS 4.0.0 from its official repository...")
        with urllib.request.urlopen(UE4SS_URL, timeout=60) as r:
            data = r.read()
        if sha256(data) != UE4SS_SHA256:
            raise Problem("The UE4SS download does not match the expected checksum.")
        DOWNLOADS.mkdir(exist_ok=True)
        path.write_bytes(data)
    elif sha256(path.read_bytes()) != UE4SS_SHA256:
        raise Problem(f"{path} is damaged or was changed. Delete it and try again.")
    return path


# ---- Settings files ----

def read_ini(path):
    """Return (text, encoding). Unreal writes UTF-8 or UTF-16."""
    if not path.exists():
        return "", "utf-8"
    data = path.read_bytes()
    encoding = ("utf-16" if data[:2] in (b"\xff\xfe", b"\xfe\xff")
                else "utf-8-sig" if data[:3] == b"\xef\xbb\xbf" else "utf-8")
    return data.decode(encoding).replace("\r\n", "\n"), encoding


def write_ini(path, text, encoding):
    path.write_bytes(text.replace("\n", "\r\n").encode(encoding))


def set_key(text, section, key, lines):
    """Replace every `key` line of a section by `lines`. Return (text, previous lines)."""
    rows = text.split("\n")
    header = f"[{section}]".lower()
    start = next((i for i, r in enumerate(rows) if r.strip().lower() == header), None)
    if start is None:
        if not lines:
            return text, []
        body = text.rstrip("\n")
        return (body + "\n\n" if body else "") + f"[{section}]\n" + "\n".join(lines) + "\n", []
    end = next((i for i in range(start + 1, len(rows)) if rows[i].lstrip().startswith("[")), len(rows))
    match = re.compile(r"\s*[+\-.!]?" + re.escape(key) + r"\s*=", re.I).match
    old = [r for r in rows[start + 1:end] if match(r)]
    kept = [r for r in rows[start + 1:end] if not match(r)]
    return "\n".join(rows[:start + 1] + lines + kept + rows[end:]), old


def drop_empty_section(text, section):
    pattern = r"(?im)^\[" + re.escape(section) + r"\][ \t]*\n(?:[ \t]*\n)*(?=\[|\Z)"
    return re.sub(pattern, "", text)


# ---- Commands ----

def load_state():
    path = BACKUP / "state.json"
    return json.loads(path.read_text(encoding="utf-8")) if path.exists() else None


def save_state(state):
    BACKUP.mkdir(exist_ok=True)
    temporary = BACKUP / "state.tmp"
    temporary.write_text(json.dumps(state, indent=1, ensure_ascii=False), encoding="utf-8")
    temporary.replace(BACKUP / "state.json")


def mod_files():
    mod = ROOT / "mod" / "PragueAfterDark"
    return {"ue4ss/Mods/PragueAfterDark/" + p.relative_to(mod).as_posix(): p.read_bytes()
            for p in mod.rglob("*.lua")}


def update_mod(folder):
    """Copy the current mod over the installed one; uninstall removes the whole ue4ss folder."""
    for name, data in mod_files().items():
        target = folder / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)


def files_to_install():
    files = {"steam_appid.txt": APP_ID.encode()}
    with zipfile.ZipFile(ue4ss_zip()) as z:
        for item in z.infolist():
            if not item.is_dir():
                files[item.filename.replace("\\", "/")] = z.read(item)
    files["ue4ss/Mods/mods.txt"] = MODS_TXT.encode()
    files.update(mod_files())
    return files


def install(game, config):
    folder = binaries(game)
    if game_running():
        raise Problem("Close the game first.")
    if load_state():
        raise Problem("Already installed. Run uninstall first to update.")
    if (folder / "ue4ss").exists() or (folder / "dwmapi.dll").exists():
        raise Problem(f"Another UE4SS or mod loader is already in {folder}. Remove it first.")
    files = files_to_install()
    state = {"binaries": str(folder), "config": str(config), "files": {}, "settings": []}
    # Each step is saved before it happens, so an interrupted install can be undone.
    try:
        for name, data in files.items():
            target = folder / name
            replaced = target.exists()
            if replaced:
                copy = BACKUP / "files" / name
                copy.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(target, copy)
            state["files"][name] = {"sha256": sha256(data), "replaced": replaced}
        save_state(state)
        for name, data in files.items():
            target = folder / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(data)
        config.mkdir(parents=True, exist_ok=True)
        if "\\LocalCache\\" in str(config.resolve()) and "\\LocalCache\\" not in str(config):
            # Store apps get a private copy of AppData that the game cannot see.
            shutil.rmtree(config.resolve())
            raise OSError("Windows redirected the settings folder. Run this from a normal terminal")
        for file, sections in SETTINGS.items():
            path = config / file
            existed = path.exists()
            text, encoding = read_ini(path)
            if existed:
                BACKUP.mkdir(exist_ok=True)
                shutil.copy2(path, BACKUP / file)
            for section, keys in sections.items():
                for key, value in keys.items():
                    line = f'{key}="{value}"' if value == SERVER else f"{key}={value}"
                    text, old = set_key(text, section, key, [line])
                    state["settings"].append({"file": file, "existed": existed, "section": section,
                                              "key": key, "old": old})
            save_state(state)
            write_ini(path, text, encoding)
    except OSError as e:
        uninstall(quiet=True)
        raise Problem(f"Could not write the files, so everything was undone: {e}")
    print(f"Installed in {folder}\nSettings in {config}\nStart with: python pad.py play")


def uninstall(quiet=False):
    state = load_state()
    if not state:
        if quiet:
            return
        raise Problem("Nothing to undo: PragueAfterDark is not installed.")
    if game_running():
        raise Problem("Close the game first.")
    folder, config = Path(state["binaries"]), Path(state["config"])
    for name, info in state["files"].items():
        target, copy = folder / name, BACKUP / "files" / name
        if info["replaced"]:
            shutil.copy2(copy, target)
        elif target.exists():
            target.unlink()
    # install refuses to run if ue4ss/ exists, so what is left there is only logs and cache.
    if (folder / "ue4ss").exists():
        shutil.rmtree(folder / "ue4ss")
    for file in {s["file"] for s in state["settings"]}:
        path = config / file
        if not path.exists():
            continue
        text, encoding = read_ini(path)
        entries = [s for s in state["settings"] if s["file"] == file]
        for s in entries:
            text, _ = set_key(text, s["section"], s["key"], s["old"])
            if not s["old"]:
                text = drop_empty_section(text, s["section"])
        if text.strip() or entries[0]["existed"]:
            write_ini(path, text, encoding)
        else:
            path.unlink()
    shutil.rmtree(BACKUP)
    if not quiet:
        print("Removed. The game is as it was before; your progress in server/data was kept.")


def play(game):
    folder = binaries(game)
    if not load_state():
        raise Problem("Run install first.")
    if game_running():
        raise Problem("The game is already open.")
    update_mod(folder)
    NAME_FILE.write_text(steam_name(), encoding="utf-8")
    server = subprocess.Popen([sys.executable, str(ROOT / "server" / "server.py")])
    try:
        for _ in range(50):
            if server.poll() is not None:
                raise Problem("The server did not start. Is port 8080 in use?")
            try:
                with urllib.request.urlopen(SERVER + "/health", timeout=1) as r:
                    if json.load(r).get("Service") == "PragueAfterDark":
                        break
            except (OSError, ValueError):
                pass
        else:
            raise Problem("The server did not answer.")
        print("Opening the game. Close it to stop the server.")
        subprocess.run(f'"{folder / EXE}" {GAME_ARGS}', cwd=folder)
    except KeyboardInterrupt:
        pass
    finally:
        server.terminate()


def status(game, config):
    print("Game:     ", binaries(game))
    print("Settings: ", config, "" if config.exists() else "(not created yet)")
    print("Installed:", "yes" if load_state() else "no")
    print("Running:  ", "yes" if game_running() else "no")


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("command", choices=("status", "install", "play", "uninstall"))
    parser.add_argument("--game", type=Path)
    parser.add_argument("--config", type=Path)
    options = parser.parse_args()
    config = (options.config or default_config()).resolve()
    try:
        if options.command == "uninstall":
            return uninstall()
        game = (options.game or find_game()).resolve()
        if options.command == "install":
            install(game, config)
        elif options.command == "play":
            play(game)
        else:
            status(game, config)
    except Problem as e:
        sys.exit(f"Error: {e}")


if __name__ == "__main__":
    main()

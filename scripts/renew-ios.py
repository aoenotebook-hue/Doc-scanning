#!/usr/bin/env python3
"""Refresh the Personal Team profile and reinstall Scan & Open from this checkout."""

import argparse
from contextlib import contextmanager
from datetime import datetime, timezone
import fcntl
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile
import time

REPO = Path(__file__).resolve().parents[1]
HOME_DIR = Path.home()
STATE = HOME_DIR / "Library/Application Support/ScanAndOpen"
APP = REPO / "build/ios/iphoneos/Runner.app"
PROFILE_DIRS = (
    HOME_DIR / "Library/Developer/Xcode/UserData/Provisioning Profiles",
    HOME_DIR / "Library/MobileDevice/Provisioning Profiles",
)
DAY = 86400
RENEW_WITHIN = 4 * DAY
AGENT = "com.scanandopen.renew"

os.environ["PATH"] = os.pathsep.join([
    str(HOME_DIR / "flutter/bin"), str(HOME_DIR / "development/flutter/bin"),
    "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", os.environ.get("PATH", ""),
])


class RenewalError(Exception):
    def __init__(self, message, kind="renewal"):
        super().__init__(message)
        self.kind = kind


def run(*args, **options):
    return subprocess.run(args, text=True, **options)


def device_command(*args):
    # A file keeps the JSON separate from CoreDevice's human-readable output on
    # Xcode releases that write both streams to stdout.
    with tempfile.TemporaryDirectory() as directory:
        output = Path(directory) / "result.json"
        result = run("xcrun", "devicectl", *args, "--timeout", "30",
                     "--json-output", str(output), capture_output=True)
        if result.returncode:
            print((result.stderr or result.stdout).strip(), flush=True)
            raise RenewalError("Connect and unlock the paired iPhone, then try again.",
                               "connection")
        try:
            response = json.loads(output.read_text())
            if response["info"]["outcome"] != "success":
                raise ValueError("CoreDevice did not confirm success")
            return response["result"]
        except (OSError, ValueError, KeyError) as error:
            raise RenewalError("Could not verify the response from Xcode’s device tools.",
                               "connection") from error


def paired_iphone(selector):
    matches = []
    for device in device_command("list", "devices").get("devices", []):
        properties = device.get("properties", {})
        hardware = properties.get("hardware", device.get("hardwareProperties", {}))
        connection = properties.get("connection", device.get("connectionProperties", {}))
        state = properties.get("state", device.get("deviceProperties", {}))
        if (hardware.get("osPlatform", hardware.get("platform")) != "iOS"
                or hardware.get("productFamily", hardware.get("deviceType")) != "iPhone"
                or hardware.get("fidelity", hardware.get("reality")) != "physical"
                or connection.get("pairingState") != "paired"):
            continue
        udid = hardware.get("udid")
        if udid and (not selector or selector.casefold() in {
            udid.casefold(), device.get("identifier", "").casefold(),
            state.get("name", "").casefold(),
        }):
            matches.append(udid)
    if len(matches) != 1:
        raise RenewalError("Connect and pair the iPhone in Xcode, or use DEVICE to select "
                           "one paired iPhone by name or UDID.", "connection")
    return matches[0]


def write_state(path, contents):
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as stream:
        temporary = Path(stream.name)
        try:
            json.dump(contents, stream)
            stream.flush()
            os.fsync(stream.fileno())
            temporary.replace(path)
        finally:
            temporary.unlink(missing_ok=True)


def read_state(path):
    try:
        return json.loads(path.read_text())
    except (FileNotFoundError, ValueError):
        return {}


def signing_settings():
    config = REPO / "ios/Flutter/Local.xcconfig"
    try:
        contents = config.read_text()
    except FileNotFoundError:
        contents = ""
    team = re.search(r"^DEVELOPMENT_TEAM\s*=\s*([A-Z0-9]{10})\s*$", contents, re.M)
    bundle = re.search(r"^APP_BUNDLE_ID\s*=\s*([A-Za-z0-9.-]+)\s*$", contents, re.M)
    if not team:
        raise RenewalError("Run scripts/setup-local-signing.sh with your existing signing "
                           "team and bundle ID.", "signing")
    return team[1], bundle[1] if bundle else "app.scanandopen"


def read_profile(path):
    if not path.is_file():
        return {}
    decoded = subprocess.run(("/usr/bin/security", "cms", "-D", "-i", str(path)),
                             capture_output=True)
    if decoded.returncode:
        return {}
    try:
        return plistlib.loads(decoded.stdout)
    except (plistlib.InvalidFileException, ValueError):
        return {}


def matches_app(profile, team, bundle):
    identifier = profile.get("Entitlements", {}).get("application-identifier", "")
    return (team in profile.get("TeamIdentifier", [])
            and identifier.partition(".")[2] == bundle
            and bool(profile.get("ProvisionedDevices")))


def expiry(profile):
    date = profile.get("ExpirationDate")
    return int(date.replace(tzinfo=timezone.utc).timestamp()) if date else 0


def verify_expiry(profile, team, bundle, device, previous, now):
    if not matches_app(profile, team, bundle) or device not in profile["ProvisionedDevices"]:
        raise RenewalError("The signed profile does not match this app, team, and iPhone.",
                           "signing")
    expires = expiry(profile)
    if expires <= now + RENEW_WITHIN or expires <= previous:
        raise RenewalError("Xcode did not issue a profile that extends the current expiration.",
                           "signing")
    return expires


@contextmanager
def refreshed_profiles(team, bundle, device, previous, now):
    # Leave profiles for other apps, teams, or phones in place. Keep any usable
    # profile from a previous build whose installation is still pending.
    backup = Path(tempfile.mkdtemp(prefix="profile-backup-", dir=STATE))
    moved = []
    try:
        for folder in PROFILE_DIRS:
            for path in folder.glob("*.mobileprovision"):
                profile = read_profile(path)
                if not matches_app(profile, team, bundle):
                    continue
                if device not in profile["ProvisionedDevices"]:
                    continue
                try:
                    verify_expiry(profile, team, bundle, device, previous, now)
                except RenewalError:
                    target = backup / f"{len(moved)}-{path.name}"
                    shutil.move(path, target)
                    moved.append((path, target))
        yield
    finally:
        for original, target in reversed(moved):
            if not original.exists():
                shutil.move(target, original)
        if any(backup.iterdir()):
            print(f"Kept prior copies of profiles replaced by Xcode in {backup}.", flush=True)
        else:
            backup.rmdir()


def build_signed_app(team, bundle, device, previous):
    with refreshed_profiles(team, bundle, device, previous, time.time()):
        result = run("flutter", "build", "ios", "--release", "--no-pub", cwd=REPO)
        if result.returncode:
            raise RenewalError("The signed build failed. Check the build log and confirm "
                               "your Apple ID in Xcode Settings → Accounts.", "signing")
        try:
            with (APP / "Info.plist").open("rb") as stream:
                actual_bundle = plistlib.load(stream)["CFBundleIdentifier"]
        except (OSError, ValueError, KeyError) as error:
            raise RenewalError("Could not read the bundle identifier of the signed build.",
                               "signing") from error
        if actual_bundle != bundle or run("codesign", "--verify", str(APP)).returncode:
            raise RenewalError("The signed build does not match the configured app.", "signing")
        return verify_expiry(read_profile(APP / "embedded.mobileprovision"),
                             team, bundle, device, previous, time.time())


def install_app(device):
    for attempt in range(3):
        try:
            device_command("device", "install", "app", "--device", device, str(APP))
            return
        except RenewalError:
            if attempt == 2:
                raise
            time.sleep(10)


def notify(message, kind, scheduled):
    print(message, flush=True)
    if scheduled:
        marker = STATE / f"notice-{kind}"
        if kind != "success" and marker.exists() and time.time() - marker.stat().st_mtime < DAY:
            return
        marker.touch()
    run("osascript", "-e", 'on run argv\n display notification (item 1 of argv) '
        'with title "Scan & Open"\nend run', message, capture_output=True)


def display_date(epoch):
    return datetime.fromtimestamp(epoch).astimezone().strftime("%Y-%m-%d %H:%M %Z")


def renew(args):
    state_path = STATE / "renewal.json"
    request = STATE / "renewal-request"
    requested = request.exists()
    check_expiry = args.if_due and not requested
    state = read_state(state_path)
    team, bundle = signing_settings()
    if (state.get("team"), state.get("bundle")) != (team, bundle):
        state = {}
    selector = os.environ.get("DEVICE") or state.get("device")
    previous = state.get("expires", 0)
    if check_expiry and selector == state.get("device") and previous > time.time() + RENEW_WITHIN:
        return

    device = paired_iphone(selector)
    if device != state.get("device"):
        previous = 0
    if check_expiry and previous > time.time() + RENEW_WITHIN:
        return
    if not args.prepare:
        device_command("device", "info", "lockState", "--device", device)
    if args.check:
        print("Xcode reached the paired iPhone.")
        return

    print(f"\n=== Scan & Open renewal at {display_date(time.time())} ===", flush=True)
    if not previous:
        # Adopt an older artifact as a baseline when migrating from the
        # installation timestamp. The profile itself is the source of expiry.
        old = read_profile(APP / "embedded.mobileprovision")
        if matches_app(old, team, bundle) and device in old["ProvisionedDevices"]:
            old_expiry = expiry(old)
            if old_expiry <= time.time() + RENEW_WITHIN:
                previous = old_expiry
    expires = build_signed_app(team, bundle, device, previous)
    print(f"Verified signed build expires {display_date(expires)}.", flush=True)
    if args.prepare:
        return
    install_app(device)
    write_state(state_path, {"team": team, "bundle": bundle, "device": device, "expires": expires})
    if requested:
        request.unlink(missing_ok=True)
    notify(f"Scan & Open installed. It expires {display_date(expires)}.", "success", args.if_due)


def request_renewal():
    target = f"gui/{os.getuid()}/{AGENT}"
    if run("launchctl", "print", target, capture_output=True).returncode:
        raise RenewalError("Enable hourly renewal on the Mac and keep its user logged in.")
    (STATE / "renewal-request").touch()
    result = run("launchctl", "kickstart", target, capture_output=True)
    if result.returncode:
        print("Renewal queued for the Mac’s next hourly check.")
    else:
        print("Renewal requested. The Mac will report the result after signing and installation.")


def configure_agent(uninstall=False):
    agents = HOME_DIR / "Library/LaunchAgents"
    plist = agents / f"{AGENT}.plist"
    domain = f"gui/{os.getuid()}"
    if uninstall:
        run("launchctl", "bootout", f"{domain}/{AGENT}", capture_output=True)
        plist.unlink(missing_ok=True)
        print("Hourly renewal removed. The manual shortcut remains available.")
        return

    device = paired_iphone(os.environ.get("DEVICE") or read_state(STATE / "renewal.json").get("device"))
    applications = HOME_DIR / "Applications"
    applications.mkdir(parents=True, exist_ok=True)
    shortcut = applications / "Renew Scan & Open.app"
    launcher = str(REPO / "scripts/renew-ios.sh")
    with tempfile.TemporaryDirectory(dir=applications) as directory:
        compiled = Path(directory) / shortcut.name
        script = (
            'do shell script "DEVICE=" & quoted form of ' + json.dumps(device, ensure_ascii=False)
            + ' & " /bin/bash " & quoted form of ' + json.dumps(launcher, ensure_ascii=False)
        )
        run("osacompile", "-o", str(compiled), "-e", script, check=True)
        backup = Path(directory) / "previous.app"
        if shortcut.exists():
            shortcut.rename(backup)
        try:
            compiled.rename(shortcut)
        except OSError:
            if backup.exists():
                backup.rename(shortcut)
            raise

    agents.mkdir(parents=True, exist_ok=True)
    previous = plist.read_bytes() if plist.exists() else None
    configuration = {
        "Label": AGENT,
        "ProgramArguments": ["/bin/bash", launcher, "--if-due"],
        "EnvironmentVariables": {"DEVICE": device},
        "StartInterval": 3600,
        "RunAtLoad": True,
    }
    with tempfile.NamedTemporaryFile(dir=agents) as stream:
        plistlib.dump(configuration, stream)
        stream.flush()
        run("launchctl", "bootout", f"{domain}/{AGENT}", capture_output=True)
        shutil.copyfile(stream.name, plist)
    if run("launchctl", "bootstrap", domain, str(plist)).returncode:
        if previous is None:
            plist.unlink()
        else:
            plist.write_bytes(previous)
            run("launchctl", "bootstrap", domain, str(plist))
        raise RenewalError("macOS could not load the hourly renewal schedule.")
    print(f"Hourly renewal enabled. Manual shortcut: {shortcut}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--if-due", action="store_true", help="renew when fewer than four days remain")
    mode.add_argument("--check", action="store_true", help="check the paired iPhone connection")
    mode.add_argument("--prepare", action="store_true", help="build and verify signing without installing")
    mode.add_argument("--install-agent", action="store_true", help="enable hourly renewal and the Mac shortcut")
    mode.add_argument("--uninstall-agent", action="store_true", help="remove the hourly renewal schedule")
    mode.add_argument("--request", action="store_true", help="ask the Mac’s GUI launch agent to renew")
    args = parser.parse_args()
    STATE.mkdir(parents=True, exist_ok=True)
    if args.request:
        try:
            request_renewal()
        except (RenewalError, OSError) as error:
            print(error)
            return 1
        return 0

    with (STATE / "renewal.lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            print("A Scan & Open renewal is already running.")
            return 0
        try:
            if args.install_agent or args.uninstall_agent:
                configure_agent(uninstall=args.uninstall_agent)
            else:
                renew(args)
        except (RenewalError, OSError, subprocess.CalledProcessError) as error:
            kind = getattr(error, "kind", "renewal")
            previous = read_state(STATE / "renewal.json").get("expires")
            status = f" Last verified expiry: {display_date(previous)}." if previous else ""
            if args.if_due and previous and previous <= time.time() + DAY:
                kind += "-urgent"
            notify(f"Renewal needs attention. {error}{status}", kind, args.if_due)
            return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

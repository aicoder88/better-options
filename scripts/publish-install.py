"""Publish a verified first installation without replacing an existing one."""
import ctypes
import os
from pathlib import Path
import signal
import subprocess
import sys


INTERRUPTS = (signal.SIGHUP, signal.SIGINT, signal.SIGTERM)


def move_new(source, destination):
    # macOS RENAME_EXCL also refuses a directory created by a concurrent install.
    rename = ctypes.CDLL(None, use_errno=True).renamex_np
    if rename(os.fsencode(source), os.fsencode(destination), 4):
        error = ctypes.get_errno()
        raise OSError(error, os.strerror(error), str(destination))


def publish(stage, app, plist, register):
    pairs = [(stage / "BetterOptions.app", app), (stage / "agent.plist", plist)]
    identities = [source.lstat() for source, _ in pairs]
    previous = {}
    try:
        for source, destination in pairs:
            move_new(source, destination)
        # After launchd accepts the service, removing its files would strand it.
        # Let bootstrap finish and decide rollback from its exit status.
        for sig in INTERRUPTS:
            previous[sig] = signal.signal(sig, signal.SIG_IGN)
        register(plist)
    except BaseException:
        for sig in INTERRUPTS:
            if sig not in previous:
                previous[sig] = signal.signal(sig, signal.SIG_IGN)
        # A signal can arrive between a successful rename and its return.
        for (source, destination), original in reversed(list(zip(pairs, identities))):
            try:
                current = destination.lstat()
            except FileNotFoundError:
                continue
            if os.path.samestat(original, current):
                move_new(destination, source)
        raise
    finally:
        for sig, handler in previous.items():
            signal.signal(sig, handler)


def interrupted(signum, frame):
    raise SystemExit(128 + signum)


if __name__ == "__main__":
    for sig in INTERRUPTS:
        signal.signal(sig, interrupted)
    publish(Path(sys.argv[1]), Path("/Applications/BetterOptions.app"),
            Path("/Library/LaunchAgents/com.dgcode88.betteroptions.plist"),
            lambda path: subprocess.run(["/bin/launchctl", "bootstrap", "gui/" + sys.argv[2], path], check=True))

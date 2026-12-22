#!/usr/bin/env python3
"""
What an app on TUI is like to USE in real Ghostty: how far behind the app's
frames the terminal is, how long a key takes to come back as a frame the
terminal has read, and what Ghostty spends on it.

    Tools/Profiling/ghostty_e2e.py BIN --setup '{wait 3}' --key '{right}' --secs 10
    Tools/Profiling/ghostty_e2e.py ../fun/.build/release/fun --cells 193x66 \\
        --setup '{wait 3}lightfoot{wait 1}{enter}{wait 2}v{wait .5}v{wait .5} {wait 1}' --key ' ' --secs 10
    Tools/Profiling/ghostty_e2e.py BIN ... --sample ghostty.sample.txt --shot screen.png --dump stream.bin
    Tools/Profiling/ghostty_e2e.py --replay stream.bin --cells 193x66        # the same bytes, no app
    Tools/Profiling/ghostty_e2e.py --replay stream.bin --cells 193x66 --fps 30

Every other tool here reads an app's output through a PTY that swallows it at
once, so none of them sees the terminal. Here Ghostty runs a proxy (this file
again, `--proxy`), which runs the app in a PTY of its own, passes each side's
bytes to the other, types the keys, and asks the terminal for its status
(DSR, `CSI 5 n`) after every frame (the end of a synchronized update). A
terminal answers in order, so the answer says when it had read that frame.

- **behind**: from a frame's last byte written to the terminal's answer.
- **key to frame / key to read**: from a key to the end of the next frame, and
  to the terminal's answer to it. An animating app's next frame may be one it
  was already drawing, so read these as "within a frame of".
- **blocked**: the share of the time spent in `write`, waiting for Ghostty to
  take bytes. An app writes its own frames, so it would be stopped as long.
- **GLASS** (`--glass`): what reached the screen. The proxy writes each frame's
  number as black and white cells in the window's first row, inside the frame,
  and a watcher (ScreenCaptureKit, on that strip of that window alone) reads
  them back: the frames shown a second, how long after its last byte each was
  shown (`late`), and from a key to the first frame finished after it (`key`).
  The rest of this list says when Ghostty has READ a frame; drawing it is
  another thread's work, and a frame it had no time for is never seen.
- **CPU**: of the app and of the Ghostty this started, as a share of a core.

It starts a Ghostty of its own, with the default settings and not the user's,
and finds it from the proxy's parents; no other Ghostty is touched. The binary,
its bundles and this file are copied to a temporary directory first, since
macOS asks before it lets a terminal read ~/Documents. The window must be on
the screen: Ghostty draws nothing while it is covered.

Only the standard library, and macOS's own `open`, `sample` and
`screencapture`; `--shot` and `--glass` need Screen Recording for the program
running this, and Xcode, to build the watcher.
"""
import argparse
import fcntl
import glob
import json
import os
import pty
import re
import select
import shutil
import signal
import statistics
import struct
import subprocess
import sys
import tempfile
import termios
import threading
import time
import tty

GHOSTTY = "/Applications/Ghostty.app"
FRAME_END = b"\x1b[?2026l"
STATUS_REQUEST = b"\x1b[5n"
STATUS_REPLY = b"\x1b[0n"
NAMED = {"enter": "\r", "esc": "\x1b", "tab": "\t", "up": "\x1b[A", "down": "\x1b[B",
         "right": "\x1b[C", "left": "\x1b[D", "space": " ", "f10": "\x1b[21~"}
# The same keys as a terminal that reports presses and releases spells them (Kitty's keyboard protocol): `{+right}`
# goes down and stays down, as a held key does for a game, and `{-right}` lets it go.
HELD = {"up": "1;1:%dA", "down": "1;1:%dB", "right": "1;1:%dC", "left": "1;1:%dD", "space": "32;1:%du",
        "enter": "13;1:%du", "z": "122;1:%du"}


def CLOCK():
    """Seconds of mach_absolute_time, which a captured frame's display time is in too; `time.monotonic` starts from
    0 in each process."""
    return time.clock_gettime(time.CLOCK_UPTIME_RAW)


# The frame's number, drawn in the window's first cells for `--glass`: one cell a bit, white or black.
MARK_BITS = 12


def mark(number):
    bits = "".join(f"\x1b[48;2;{'255;255;255' if number >> bit & 1 else '0;0;0'}m " for bit in range(MARK_BITS))
    return f"\x1b7\x1b[1;1H{bits}\x1b8".encode()


def script(text):
    """`text` as steps: strings to type and seconds to wait."""
    steps = []
    for part in re.split(r"(\{[^}]*\})", text):
        if part.startswith("{wait "):
            steps.append(float(part[6:-1]))
        elif part.startswith(("{+", "{-")):
            steps.append("\x1b[" + HELD[part[2:-1]] % (1 if part[1] == "+" else 3))
        elif part.startswith("{"):
            steps.append(NAMED[part[1:-1]])
        else:
            steps.extend(part)
    return steps


def percentile(values, fraction):
    ordered = sorted(values)
    return ordered[min(len(ordered) - 1, round(fraction * (len(ordered) - 1)))] if ordered else float("nan")


def cpu_seconds(pid):
    out = subprocess.run(["ps", "-o", "cputime=", "-p", str(pid)], capture_output=True, text=True).stdout.strip()
    total = 0.0
    for part in out.split(":") if out else []:
        total = total * 60 + float(part)
    return total


def ghostty_above(pid):
    """The Ghostty among `pid`'s parents: the one this tool started, and no other."""
    while pid > 1:
        out = subprocess.run(["ps", "-o", "ppid=,comm=", "-p", str(pid)], capture_output=True, text=True).stdout.split(None, 1)
        if len(out) < 2:
            return None
        if out[1].strip().endswith("/ghostty"):
            return pid
        pid = int(out[0])
    return None


def started_ghostties(room, listing=None):
    """The pids of the Ghostty this tool started for `room`: a process named ghostty whose first argument is the
    room's command. No other Ghostty has that, so the user's own is never among them."""
    if listing is None:
        listing = subprocess.run(["ps", "-axo", "pid=,command="], capture_output=True, text=True).stdout
    mark = f" --initial-command=direct:{room}/run.sh"
    pids = []
    for line in listing.splitlines():
        pid, _, command = line.strip().partition(" ")
        program, found, rest = command.partition(mark)
        if found and rest[:1] in ("", " ") and pid.isdigit() and program.rstrip().endswith("/ghostty"):
            pids.append(int(pid))
    return pids


def alive(pid):
    """Whether the process `pid` still runs."""
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except OSError:
        pass  # not ours to signal, but there
    return True


def close_ghostty(room):
    """Quits the Ghostty started for `room`, if it is still running: asked first, then made to.

    It quits by itself once its window closes, which a measurement that ends well sees to. One that doesn't (the
    command failed at once, so Ghostty holds the window open to say so; the proxy hung; this tool was stopped) left
    it running, a window and a process for each failure, until someone quit them by hand."""
    for sign, patience in ((signal.SIGTERM, 3.0), (signal.SIGKILL, 1.0)):
        pids = started_ghostties(room)
        if not pids:
            return
        for pid in pids:
            try:
                os.kill(pid, sign)
            except OSError:
                pass
        until = CLOCK() + patience
        while CLOCK() < until and started_ghostties(room):
            time.sleep(0.1)


# MARK: - Inside Ghostty

class Proxy:
    def __init__(self, job):
        self.job = job
        self.asked = []        # what each unanswered status request was for: a frame's index, or None for the app's
        self.frames = []       # (time its last byte was written, bytes so far)
        self.answered = {}     # frame index -> time of the terminal's answer
        self.keys = []         # time of each key typed while measuring
        self.blocked = []      # (time, seconds) of each write
        self.sent = 0
        self.master = None
        self.child = None
        self.dump = open(job["dump"], "wb") if job.get("dump") else None
        self.lock = threading.Lock()

    def write(self, data):
        view = memoryview(data)
        at = CLOCK()
        while view:
            view = view[os.write(1, view):]
        self.blocked.append((at, CLOCK() - at))
        self.sent += len(data)

    def forward(self, data, tail):
        """Passes `data` to the terminal, asking for its status after each frame. `tail` is the end of what went
        before, for a marker split across two reads; returns the next one."""
        seen = tail + data
        written = 0
        for match in re.finditer(rb"\x1b\[\?2026l|\x1b\[5n", seen):
            end = match.end() - len(tail)
            if end <= 0:
                continue
            if self.job.get("glass") and match.group() == FRAME_END:
                # The number goes inside the frame, ahead of its end; an end split across two reads goes unnumbered.
                start = match.start() - len(tail)
                if start >= written:
                    self.write(data[written:start] + mark(len(self.frames) % (1 << MARK_BITS)))
                    written = start
            self.write(data[written:end])
            written = end
            if match.group() == STATUS_REQUEST:
                self.asked.append(None)
            else:
                self.asked.append(len(self.frames))
                self.frames.append((CLOCK(), self.sent))
                self.write(STATUS_REQUEST)
        if written < len(data):
            self.write(data[written:])
        return seen[-(len(FRAME_END) - 1):]

    def read_terminal(self):
        carry = b""
        while True:
            try:
                data = os.read(0, 65536)
            except OSError:
                return
            if not data:
                return
            now = CLOCK()
            data, carry = carry + data, b""
            # An answer split across two reads: held back, but a lone Escape is a key, so only past its bracket.
            for size in (3, 2):
                if data.endswith(STATUS_REPLY[:size]):
                    data, carry = data[:-size], data[-size:]
                    break
            out = bytearray()
            for index, part in enumerate(data.split(STATUS_REPLY)):
                if index:
                    what = self.asked.pop(0) if self.asked else None
                    if what is None:
                        out += STATUS_REPLY
                    else:
                        self.answered[what] = now
                out += part
            if out and self.master is not None:
                os.write(self.master, bytes(out))

    def play_keys(self, done):
        job = self.job
        for step in script(job["setup"]):
            if isinstance(step, float):
                time.sleep(step)
            else:
                os.write(self.master, step.encode())
                time.sleep(0.08)
        self.began, self.cpu_began = CLOCK(), self.cpu()
        self.note("measuring")
        keys = [step for step in script(job["key"]) if isinstance(step, str)] if job["key"] else []
        turn = 0
        while CLOCK() - self.began < job["secs"]:
            if keys:
                key = keys[turn % len(keys)]
                if ":3" not in key:  # a release is not what a player waits on
                    self.keys.append(CLOCK())
                os.write(self.master, key.encode())
                turn += 1
            time.sleep(job["every"])
        self.ended, self.cpu_ended = CLOCK(), self.cpu()
        if job.get("shot"):
            self.note("ready")
            time.sleep(2.5)
        done.set()

    def note(self, name):
        """Tells the tool outside that `name` has come: a file of that name, holding Ghostty's pid and the app's."""
        path = f"{self.job['room']}/{name}"
        with open(path + ".part", "w") as out:
            out.write(f"{self.ghostty} {self.child or ''}")
        os.rename(path + ".part", path)

    def cpu(self):
        return [cpu_seconds(pid) if pid else 0.0 for pid in (self.ghostty, self.child)]

    def give_up_with_the_tool(self):
        """Ends this proxy, and so the window and the Ghostty around it, once the tool outside is gone or its time
        is up. The tool closes its Ghostty itself, however it ends, unless it is killed outright: this is for then."""
        tool, until = self.job.get("tool"), self.job.get("until")
        while alive(tool) and not (until and time.time() > until):
            time.sleep(1.0)
        if self.child:
            try:
                os.killpg(self.child, signal.SIGKILL)
            except OSError:
                pass
        if not self.job.get("keep"):
            shutil.rmtree(self.job["room"], ignore_errors=True)  # the tool would have; it holds a copy of the app
        os._exit(1)

    def run(self):
        job = self.job
        if job.get("tool"):
            threading.Thread(target=self.give_up_with_the_tool, daemon=True).start()
        self.ghostty = ghostty_above(os.getpid())
        self.note("ghostty")
        saved = termios.tcgetattr(0)
        tty.setraw(0)
        # Ghostty lays its window out after the command starts: the size it starts with is not the one it ends with.
        time.sleep(1.0)
        size = fcntl.ioctl(0, termios.TIOCGWINSZ, b"\0" * 8)
        self.size = struct.unpack("HHHH", size)
        threading.Thread(target=self.read_terminal, daemon=True).start()
        try:
            if job.get("replay"):
                self.replay()
            else:
                self.run_app(size)
        finally:
            sys.stdout.write("\x1b[?2026l\x1b_Ga=d,d=A,q=2\x1b\\\x1b[0m\x1b[?1049l\x1b[?25h")
            sys.stdout.flush()
            termios.tcsetattr(0, termios.TCSANOW, saved)
        self.report()

    def run_app(self, size):
        job = self.job
        # In the room, so it goes with the room however the run ends.
        config = tempfile.mkdtemp(prefix="config-", dir=job["room"])
        self.master, slave = pty.openpty()
        fcntl.ioctl(slave, termios.TIOCSWINSZ, size)
        env = dict(os.environ, TUI_CONFIG_DIR=config, FUN_SCORES_DIR=config + "/scores", **job["env"])
        env.pop("NO_COLOR", None)
        pid = os.fork()
        if pid == 0:
            os.close(self.master)
            os.setsid()
            fcntl.ioctl(slave, termios.TIOCSCTTY, 0)
            for descriptor in (0, 1, 2):
                os.dup2(slave, descriptor)
            os.execve(job["binary"], [job["binary"], *job["args"]], env)
        os.close(slave)
        self.child = pid
        done = threading.Event()
        threading.Thread(target=self.play_keys, args=(done,), daemon=True).start()
        tail = b""
        while not done.is_set():
            if not select.select([self.master], [], [], 0.1)[0]:
                continue
            try:
                data = os.read(self.master, 65536)
            except OSError:
                break
            if not data:
                break
            if self.dump:
                self.dump.write(struct.pack("<dI", CLOCK(), len(data)) + data)
            tail = self.forward(data, tail)
        try:
            os.killpg(pid, signal.SIGKILL)
        except OSError:
            pass
        os.waitpid(pid, 0)
        shutil.rmtree(config, ignore_errors=True)

    def replay(self):
        """Writes a `--dump` again: at the pace it was recorded, or `--fps` frames a second, or (`--fps 0`) as fast
        as Ghostty reads it. The measured part starts at the dump's last `--secs`."""
        job = self.job
        chunks, raw, at = [], open(job["replay"], "rb").read(), 0
        while at < len(raw):
            when, count = struct.unpack_from("<dI", raw, at)
            chunks.append((when, raw[at + 12:at + 12 + count]))
            at += 12 + count
        measured_from = chunks[-1][0] - job["secs"]
        fps = job.get("fps")
        tail, self.began, self.keys = b"", None, []
        start, first = CLOCK(), chunks[0][0]
        for when, data in chunks:
            if when < measured_from:
                # The way in: quickly, so the terminal has the pictures the measured part names.
                tail = self.forward(data, tail)
                continue
            if self.began is None:
                time.sleep(0.5)
                self.began, self.cpu_began, start, first = CLOCK(), self.cpu(), CLOCK(), when
                self.first_frame = len(self.frames)
                self.note("measuring")
            due = start + (when - first) if fps is None else start + (len(self.frames) - self.first_frame) / fps if fps else 0
            if due > CLOCK():
                time.sleep(due - CLOCK())
            tail = self.forward(data, tail)
        deadline = CLOCK() + 5
        while self.asked and CLOCK() < deadline:
            time.sleep(0.005)
        self.ended, self.cpu_ended = CLOCK(), self.cpu()
        if job.get("shot"):
            self.note("ready")
            time.sleep(2.5)

    def report(self):
        span = self.ended - self.began
        mine = [(index, at) for index, (at, _) in enumerate(self.frames) if self.began <= at <= self.ended]
        behind = [(self.answered[index] - at) * 1000 for index, at in mine if index in self.answered]
        to_frame, to_read = [], []
        for key in self.keys:
            following = next(((index, at) for index, at in mine if at >= key), None)
            if following:
                to_frame.append((following[1] - key) * 1000)
                if following[0] in self.answered:
                    to_read.append((self.answered[following[0]] - key) * 1000)
        gaps = [(b[1] - a[1]) * 1000 for a, b in zip(mine, mine[1:])]
        sizes = [self.frames[index][1] - self.frames[index - 1][1] for index, _ in mine if index]
        result = {
            "cells": f"{self.size[1]}x{self.size[0]}", "pixels": f"{self.size[2]}x{self.size[3]}",
            "fps": len(mine) / span, "kb": statistics.mean(sizes) / 1024 if sizes else 0,
            "gap": [percentile(gaps, 0.5), percentile(gaps, 0.95)],
            "behind": [percentile(behind, 0.5), percentile(behind, 0.95), max(behind, default=float("nan"))],
            "key_frame": [percentile(to_frame, 0.5), percentile(to_frame, 0.95)],
            "key_read": [percentile(to_read, 0.5), percentile(to_read, 0.95)],
            "blocked": 100 * sum(took for at, took in self.blocked if self.began <= at <= self.ended) / span,
            "ghostty_cpu": 100 * (self.cpu_ended[0] - self.cpu_began[0]) / span,
            "app_cpu": 100 * (self.cpu_ended[1] - self.cpu_began[1]) / span,
            "began": self.began, "ended": self.ended, "keys": self.keys,
            "written": [(index, at) for index, at in mine],
        }
        with open(self.job["result"] + ".part", "w") as out:
            json.dump(result, out)
        os.rename(self.job["result"] + ".part", self.job["result"])


# MARK: - Outside

# Watches the first cells of `pid`'s window and prints, for each number they show (`mark`), when it reached the glass.
WATCHER = """
import AppKit
import ScreenCaptureKit

guard CGPreflightScreenCaptureAccess() else {
    CGRequestScreenCaptureAccess()  // lists the program in System Settings, for the user to allow
    print("no permission")
    exit(3)
}
if CommandLine.arguments.count == 1 { exit(0) }  // only asked whether it may
let pid = Int32(CommandLine.arguments[1])!
let bits = Int(CommandLine.arguments[2])!
let cell = Double(CommandLine.arguments[3])!
var timebase = mach_timebase_info_data_t()
mach_timebase_info(&timebase)

final class Watcher: NSObject, SCStreamOutput {
    var last = -1
    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let image = sample.imageBuffer,
            let info = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]])?.first,
            let shown = info[.displayTime] as? UInt64
        else { return }
        CVPixelBufferLockBaseAddress(image, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
        let row = CVPixelBufferGetBytesPerRow(image), base = CVPixelBufferGetBaseAddress(image)!
        let middle = CVPixelBufferGetHeight(image) / 2
        var number = 0
        for bit in 0..<bits {
            let x = Int((Double(bit) + 0.5) * cell)
            let green = Int(base.load(fromByteOffset: middle * row + x * 4 + 1, as: UInt8.self))
            if green > 128 { number |= 1 << bit }
        }
        guard number != last else { return }
        last = number
        let seconds = Double(shown) * Double(timebase.numer) / Double(timebase.denom) / 1e9
        print(seconds, number)
        fflush(stdout)
    }
}

_ = NSApplication.shared  // the window server's connection, which the capture needs first
let watcher = Watcher()
var window: SCWindow?
while window == nil {
    let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
    window = content.windows.first { $0.owningApplication?.processID == pid && $0.windowLayer == 0 && $0.frame.height > 100 }
    if window == nil { try await Task.sleep(nanoseconds: 200_000_000) }
}
let configuration = SCStreamConfiguration()
// Under a 28-point title bar and Ghostty's 2-point padding: the first cells of the first row, a pixel a point.
configuration.sourceRect = CGRect(x: 2, y: 32, width: Double(bits) * cell, height: 12)
configuration.width = Int(Double(bits) * cell)
configuration.height = 12
configuration.minimumFrameInterval = CMTime(value: 1, timescale: 120)
configuration.queueDepth = 8
configuration.pixelFormat = kCVPixelFormatType_32BGRA
configuration.showsCursor = false
let stream = SCStream(filter: SCContentFilter(desktopIndependentWindow: window!), configuration: configuration, delegate: nil)
try stream.addStreamOutput(watcher, type: .screen, sampleHandlerQueue: DispatchQueue(label: "watch"))
try await stream.startCapture()
try await Task.sleep(nanoseconds: 600_000_000_000)
"""

WINDOW_OF = """
import CoreGraphics
let pid = Int(CommandLine.arguments[1])!
for window in (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []
where window["kCGWindowOwnerPID"] as? Int == pid && window["kCGWindowLayer"] as? Int == 0 {
    print(window["kCGWindowNumber"]!)
    break
}
"""


def tool(name, source):
    """`source` built once, kept beside the user's other caches."""
    folder = os.path.expanduser("~/Library/Caches/tui-ghostty-e2e")
    os.makedirs(folder, exist_ok=True)
    path = f"{folder}/{name}"
    if not os.path.exists(path) or not os.path.exists(path + ".swift") or open(path + ".swift").read() != source:
        with open(path + ".swift", "w") as out:
            out.write(source)
        subprocess.run(["xcrun", "swiftc", "-O", path + ".swift",
                        "-o", path], check=True)
    return path


def on_glass(log, result):
    """From the watcher's lines: the numbered frames shown a second, and how long after its last byte each was."""
    shown = [(float(at), int(number)) for at, number in (line.split() for line in open(log) if line.count(" ") == 1)]
    written = {index % (1 << MARK_BITS): at for index, at in result["written"]}
    seen = [(at, number) for at, number in shown if result["began"] <= at <= result["ended"] + 0.5 and number in written]
    late = [(at - written[number]) * 1000 for at, number in seen if at >= written[number] - 0.02]
    # A key's own frame: the first one finished after it, or a later one that took its place.
    to_glass = []
    for key in result["keys"]:
        first = next((at for at, number in seen if written[number] >= key and at >= key), None)
        if first is not None:
            to_glass.append((first - key) * 1000)
    gaps = [(b[0] - a[0]) * 1000 for a, b in zip(seen, seen[1:])]
    return {"fps": len(seen) / (result["ended"] - result["began"]), "late": [percentile(late, 0.5), percentile(late, 0.95)],
            "key": [percentile(to_glass, 0.5), percentile(to_glass, 0.95)], "gap": [percentile(gaps, 0.5), percentile(gaps, 0.95)]}


def measure(args):
    room = tempfile.mkdtemp(prefix="ghostty-e2e-", dir=args.room)
    job = {"setup": args.setup, "key": args.key, "every": args.every, "secs": args.secs, "args": args.args,
           "env": dict(pair.split("=", 1) for pair in args.env), "result": room + "/result.json",
           "room": room, "fps": args.fps, "shot": bool(args.shot), "glass": args.glass,
           "tool": os.getpid(), "until": time.time() + time_allowed(args) + 20, "keep": args.keep}
    watcher = tool("watcher", WATCHER) if args.glass else None
    if watcher and subprocess.run([watcher], stdout=subprocess.DEVNULL).returncode == 3:
        raise SystemExit("--glass needs Screen Recording: allow it for the program you run this from (System Settings, "
                         "Privacy & Security, Screen & System Audio Recording), quit that program, and run this again.")
    finder = tool("window-of", WINDOW_OF) if args.shot else None
    if args.replay:
        shutil.copy(args.replay, room + "/replay.bin")
        job["replay"] = room + "/replay.bin"
    else:
        shutil.copy(args.binary, room + "/app")
        for bundle in glob.glob(os.path.join(os.path.dirname(os.path.abspath(args.binary)), "*.bundle")):
            shutil.copytree(bundle, os.path.join(room, os.path.basename(bundle)))
        job["binary"] = room + "/app"
    if args.dump:
        job["dump"] = room + "/dump"
    shutil.copy(__file__, room + "/proxy.py")
    with open(room + "/job.json", "w") as out:
        json.dump(job, out)
    with open(room + "/run.sh", "w") as out:
        out.write(f"#!/bin/sh\nexec /usr/bin/python3 {room}/proxy.py --proxy {room}/job.json 2>{room}/proxy.err\n")
    os.chmod(room + "/run.sh", 0o755)
    columns, rows = args.cells.split("x")
    command = ["open", "-n", "--stderr", room + "/ghostty.log", "--stdout", room + "/ghostty.log"]
    command += [args.ghostty, "--args", f"--initial-command=direct:{room}/run.sh", "--config-default-files=false",
                "--quit-after-last-window-closed=true", "--window-save-state=never", f"--window-width={columns}",
                f"--window-height={rows}", "--window-position-x=0", "--window-position-y=0",
                "--confirm-close-surface=false", *args.ghostty_arg]
    # Stopped (a time limit's SIGTERM, a closed terminal), this tool still ends by its `finally`.
    stops = {sign: signal.signal(sign, stopped) for sign in (signal.SIGTERM, signal.SIGHUP)}
    try:
        subprocess.run(command, check=True)
        return measured(args, job, room, watcher, finder)
    finally:
        for sign, was in stops.items():
            signal.signal(sign, was)
        # However it ended: no Ghostty of this tool's is left running, and no room unless asked for.
        close_ghostty(room)
        if not args.keep:
            shutil.rmtree(room, ignore_errors=True)


def time_allowed(args):
    """The seconds a measurement may take before it is given up."""
    return sum(step for step in script(args.setup) if isinstance(step, float)) + args.secs * 3 + 40


def stopped(sign, _frame):
    raise SystemExit(f"stopped by signal {sign}")


def measured(args, job, room, watcher, finder):
    """Waits for the proxy's result, watching the glass and sampling as asked, and returns it."""
    helpers = []  # the watcher and the samplers: none outlives this, however it ends
    try:
        return measured_with(helpers, args, job, room, watcher, finder)
    finally:
        for helper in helpers:
            if helper.poll() is None:
                helper.kill()
                helper.wait()


def measured_with(helpers, args, job, room, watcher, finder):
    watching = None
    deadline = CLOCK() + time_allowed(args)
    shot, samplers = False, []

    def noted(name):
        return open(f"{room}/{name}").read().split() if os.path.exists(f"{room}/{name}") else None

    while not os.path.exists(job["result"]):
        if watcher and not watching and noted("ghostty"):
            watching = subprocess.Popen([watcher, noted("ghostty")[0], str(MARK_BITS), str(args.cell_points)],
                                        stdout=open(room + "/glass", "w"), stderr=open(room + "/glass.err", "w"))
            helpers.append(watching)
        if not samplers and noted("measuring"):
            for pid, path in zip(noted("measuring"), (args.sample, args.app_sample)):
                if path:
                    samplers.append(subprocess.Popen(
                        ["sample", pid, str(max(1, int(args.secs - 1))), "1", "-mayDie", "-file", path],
                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL))
                    helpers.append(samplers[-1])
        if args.shot and not shot and noted("ready"):
            shot = True
            window = subprocess.run([finder, noted("ready")[0]], capture_output=True, text=True).stdout.strip()
            if window:
                subprocess.run(["screencapture", "-x", "-o", "-l", window, args.shot])
        if CLOCK() > deadline:
            err = open(room + "/proxy.err").read() if os.path.exists(room + "/proxy.err") else ""
            raise SystemExit(f"no result from the proxy in {room}: {err[-800:]}")
        time.sleep(0.05)
    result = json.load(open(job["result"]))
    if watching:
        time.sleep(0.5)
        watching.kill()
        watching.wait()
        result["glass"] = on_glass(room + "/glass", result)
        if not result["glass"]["fps"]:
            lines = open(room + "/glass").read().splitlines()
            result["glass"]["why"] = f"{len(lines)} marks read, {lines[:4]}; " + open(room + "/glass.err").read()[-300:].strip()
    for sampler in samplers:
        sampler.wait()  # it writes its report after its last sample
    helpers.clear()
    if args.dump and os.path.exists(job["dump"]):
        shutil.copy(job["dump"], args.dump)
    return result


def show(name, result):
    behind, key_frame, key_read, gap = (result[key] for key in ("behind", "key_frame", "key_read", "gap"))
    line = (f"{name:18} {result['cells']:>7} {result['fps']:5.1f} fps {result['kb']:7.1f} KB"
            f"  gap {gap[0]:4.0f}/{gap[1]:4.0f}  behind {behind[0]:5.1f}/{behind[1]:5.1f}/{behind[2]:5.1f}"
            f"  key-frame {key_frame[0]:4.0f}/{key_frame[1]:4.0f}  key-read {key_read[0]:4.0f}/{key_read[1]:4.0f} ms"
            f"  blocked {result['blocked']:3.0f}%  CPU Ghostty {result['ghostty_cpu']:4.0f}% app {result['app_cpu']:4.0f}%")
    if result.get("glass"):
        glass = result["glass"]
        line += (f"  GLASS {glass['fps']:4.1f} fps gap {glass['gap'][0]:3.0f}/{glass['gap'][1]:3.0f}"
                 f" late {glass['late'][0]:4.0f}/{glass['late'][1]:4.0f} key {glass['key'][0]:4.0f}/{glass['key'][1]:4.0f} ms")
        if "why" in glass:
            line += f"  NOTHING SEEN: {glass['why']}"
    print(line, flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0].strip())
    parser.add_argument("binary", nargs="?", help="the app to run")
    parser.add_argument("--args", nargs="*", default=[], help="its arguments")
    parser.add_argument("--env", nargs="*", default=[], metavar="NAME=VALUE", help="more environment for the app")
    parser.add_argument("--setup", default="{wait 3}", help="keys to type first: text, {enter}, {right}, {wait 0.5}…")
    parser.add_argument("--key", default="", help="the keys to type in turn while measuring; none by default")
    parser.add_argument("--every", type=float, default=0.3, help="seconds between them (default %(default)s)")
    parser.add_argument("--secs", type=float, default=10, help="seconds to measure (default %(default)s)")
    parser.add_argument("--cells", default="160x48", help="the window's size (default %(default)s)")
    parser.add_argument("--reps", type=int, default=1)
    parser.add_argument("--name", default=None, help="what to call it in the report")
    parser.add_argument("--replay", help="write this --dump instead of running an app")
    parser.add_argument("--fps", type=float, default=None, help="with --replay: frames a second; 0: as fast as it reads")
    parser.add_argument("--dump", help="keep the app's bytes, timed, in this file")
    parser.add_argument("--sample", help="`sample` Ghostty while measuring, into this file")
    parser.add_argument("--app-sample", help="`sample` the app while measuring, into this file")
    parser.add_argument("--shot", help="a picture of the window at the end, in this file")
    parser.add_argument("--glass", action="store_true",
                        help="number the frames in the window's first cells and watch them reach the screen")
    parser.add_argument("--cell-points", type=float, default=8, help="a cell's width in points (default %(default)s)")
    parser.add_argument("--ghostty", default=GHOSTTY, help="the app to open (default %(default)s)")
    parser.add_argument("--ghostty-arg", action="append", default=[], help="one more setting for it, --name=value")
    parser.add_argument("--room", help="where the temporary directory goes")
    parser.add_argument("--keep", action="store_true", help="leave the temporary directory")
    args = parser.parse_args()
    if not args.binary and not args.replay:
        parser.error("name an app, or a --replay")
    print("median/95th percentile, in ms; `behind` adds the worst", file=sys.stderr)
    for _ in range(args.reps):
        show(args.name or os.path.basename(args.binary or args.replay), measure(args))


if __name__ == "__main__":
    if sys.argv[1:2] == ["--proxy"]:
        Proxy(json.load(open(sys.argv[2]))).run()
    else:
        main()

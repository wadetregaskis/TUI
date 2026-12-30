#!/usr/bin/env python3
"""Build and run Swift tests for TUI apps with a stall watchdog and optional sharding.

Consolidated runner shared by TUI's sibling apps (am, bonsai, fun, overdu,
remora, tablo, wym). Apps invoke this via a thin shim in `Scripts/run_tests.py`.

Step 1: `swift build --build-tests -j <jobs>` (default 2, fail fast on compile errors).
Step 2: `swift test --skip-build` attached to a PTY in its own session so Swift
        Testing / XCTest stay line-buffered. If no output arrives for
        `--stall-timeout` seconds (default `$TEST_STALL_SECONDS` or 45s), prints
        the most recently started test, captures a brief macOS `sample` snippet,
        kills the entire descendant process tree (including PGID-detached helpers
        such as `swiftpm-testing-helper`) leaves-first with SIGKILL, and exits 124.

Optional flags:
  --package PATH      Package root directory (default: current working directory).
  --no-parallel       Pass `--no-parallel` to `swift test` (opt-in; default is parallel).
  --shards N          When N > 1 and no --filter/--skip is given, split suites across
                      N concurrent `--no-parallel` worker processes (default: 1).
"""

from __future__ import annotations

import argparse
import collections
from concurrent.futures import ThreadPoolExecutor, as_completed
import errno
import os
import pty
import re
import selectors
import signal
import subprocess
import sys
import time

DEFAULT_STALL_SECONDS = float(os.environ.get("TEST_STALL_SECONDS", "45"))
DEFAULT_BUILD_JOBS = 2

_STARTED_PATTERNS = (
    re.compile(r'Test\s+"(.+?)"\s+started\.'),
    re.compile(r'◇\s+Test\s+(.+?)\s+started\.'),
    re.compile(r"Test Case\s+'(.+?)'\s+started\."),
)


def parse_args(argv: list[str]) -> tuple[argparse.Namespace, list[str]]:
    parser = argparse.ArgumentParser(
        description="Build tests and run `swift test --skip-build` with a stall watchdog.",
        add_help=True,
    )
    parser.add_argument(
        "--package",
        default=".",
        help="Swift package root directory (default: current directory).",
    )
    parser.add_argument(
        "--stall-timeout",
        type=float,
        default=DEFAULT_STALL_SECONDS,
        help="Seconds of silence before killing the test process tree (default: %(default)s).",
    )
    parser.add_argument(
        "-j",
        "--jobs",
        type=int,
        default=DEFAULT_BUILD_JOBS,
        help="Parallel build jobs for `swift build --build-tests` (default: %(default)s).",
    )
    parser.add_argument(
        "--skip-build",
        action="store_true",
        help="Skip the `swift build --build-tests` step.",
    )
    parser.add_argument(
        "--no-parallel",
        action="store_true",
        help="Pass `--no-parallel` to `swift test` (opt-in; default is parallel).",
    )
    parser.add_argument(
        "--shards",
        type=int,
        default=1,
        help="Concurrent `--no-parallel` worker processes for unfiltered runs (default: 1).",
    )
    args, forwarded = parser.parse_known_args(argv)
    if args.stall_timeout <= 0:
        parser.error("--stall-timeout must be positive")
    if args.jobs <= 0:
        parser.error("--jobs must be positive")
    if args.shards <= 0:
        parser.error("--shards must be positive")
    return args, forwarded


def parse_started_test(line: str) -> str | None:
    """Extract the test name from a Swift Testing or XCTest 'started' output line."""
    for pattern in _STARTED_PATTERNS:
        match = pattern.search(line)
        if match:
            return match.group(1)
    return None


def parse_ps_tree(ps_output: str, root_pid: int) -> tuple[list[int], set[int]]:
    """Parse `ps -axo pid=,ppid=,pgid=` output into BFS descendant PIDs and PGIDs."""
    children: dict[int, list[int]] = collections.defaultdict(list)
    pgid_of: dict[int, int] = {}
    for line in ps_output.splitlines():
        parts = line.strip().split()
        if len(parts) != 3:
            continue
        try:
            pid, ppid, pgid = int(parts[0]), int(parts[1]), int(parts[2])
        except ValueError:
            continue
        children[ppid].append(pid)
        pgid_of[pid] = pgid

    order: list[int] = []
    pgids: set[int] = set()
    queue: collections.deque[int] = collections.deque([root_pid])
    seen: set[int] = {root_pid}
    while queue:
        cur = queue.popleft()
        order.append(cur)
        if cur in pgid_of:
            pgids.add(pgid_of[cur])
        for child in children.get(cur, ()):
            if child not in seen:
                seen.add(child)
                queue.append(child)
    pgids.add(root_pid)
    return order, pgids


def collect_descendants(root_pid: int) -> tuple[list[int], set[int]]:
    """Snapshot `ps` to find all descendant PIDs and PGIDs, including PGID-detached children."""
    try:
        out = subprocess.check_output(
            ["ps", "-axo", "pid=,ppid=,pgid="],
            text=True,
            stderr=subprocess.DEVNULL,
            timeout=3,
        )
    except Exception:
        return [root_pid], {root_pid}
    return parse_ps_tree(out, root_pid)


def kill_process_tree(root_pid: int) -> None:
    """Kill root_pid and every descendant process/group leaves-first so no PGID-detached child survives."""
    pids, pgids = collect_descendants(root_pid)
    for pid in reversed(pids):
        try:
            os.kill(pid, signal.SIGKILL)
        except (ProcessLookupError, PermissionError):
            pass
    for pgid in pgids:
        if pgid <= 1:
            continue
        try:
            os.killpg(pgid, signal.SIGKILL)
        except (ProcessLookupError, PermissionError):
            pass


def find_sample_target(root_pid: int) -> int:
    """Return the hung test helper PID (or deepest descendant) for sampling."""
    pids, _ = collect_descendants(root_pid)
    pid_set = set(pids)
    try:
        out = subprocess.check_output(
            ["ps", "-axo", "pid=,command="],
            text=True,
            stderr=subprocess.DEVNULL,
            timeout=2,
        )
        for line in out.splitlines():
            parts = line.strip().split(None, 1)
            if len(parts) < 2 or not parts[0].isdigit():
                continue
            pid = int(parts[0])
            if pid in pid_set and any(tok in parts[1] for tok in ("swiftpm-testing-helper", "xctest", "PackageTests")):
                return pid
    except Exception:
        pass
    return pids[-1] if pids else root_pid


def capture_sample_snippet(root_pid: int) -> str:
    if sys.platform != "darwin":
        return ""
    target = find_sample_target(root_pid)
    try:
        res = subprocess.run(
            ["sample", str(target), "1", "-mayDie"],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=5,
        )
        lines = res.stdout.splitlines()
        excerpt: list[str] = []
        in_graph = False
        for line in lines:
            if line.startswith("Call graph:"):
                in_graph = True
            if in_graph:
                excerpt.append(line)
                if len(excerpt) >= 40:
                    break
        if excerpt:
            return "\n".join(excerpt)
        return "\n".join(lines[:30])
    except Exception as exc:
        return f"(failed to sample pid {target}: {exc})"


def build_test_command(
    jobs: int,
    no_parallel: bool,
    forwarded: list[str],
    extra_filter: str | None = None,
) -> list[str]:
    """Assemble the `swift test --skip-build` command line."""
    cmd = ["swift", "test", "--skip-build", "-j", str(jobs)]
    if no_parallel and "--no-parallel" not in forwarded:
        cmd.append("--no-parallel")
    if extra_filter is not None:
        cmd.extend(["--filter", extra_filter])
    cmd.extend(forwarded)
    return cmd


def partition_suites(suites: list[str], shards: int) -> list[list[str]]:
    """Distribute `suites` round-robin across up to `shards` non-empty buckets."""
    if shards <= 1 or len(suites) <= 1:
        return [list(suites)] if suites else []
    bucket_count = min(shards, len(suites))
    buckets: list[list[str]] = [[] for _ in range(bucket_count)]
    for idx, suite in enumerate(suites):
        buckets[idx % bucket_count].append(suite)
    return buckets


def discover_suites(package_dir: str) -> list[str]:
    """List distinct `Target.Suite` names via `swift test --skip-build list`."""
    try:
        out = subprocess.check_output(
            ["swift", "test", "--skip-build", "list"],
            cwd=package_dir,
            text=True,
            stderr=subprocess.DEVNULL,
            timeout=30,
        )
    except Exception:
        return []
    suites: list[str] = []
    seen: set[str] = set()
    for raw in out.splitlines():
        line = raw.strip()
        if not line or "/" not in line:
            continue
        suite = line.split("/", 1)[0]
        if suite and suite not in seen:
            seen.add(suite)
            suites.append(suite)
    return suites


def run_with_watchdog(
    cmd: list[str],
    cwd: str,
    stall_timeout: float,
    active_pids: set[int] | None = None,
    prefix: str = "",
) -> int:
    """Run `cmd` attached to a PTY with a per-output stall watchdog."""
    master_fd, slave_fd = pty.openpty()
    try:
        proc = subprocess.Popen(
            cmd,
            cwd=cwd,
            stdin=subprocess.DEVNULL,
            stdout=slave_fd,
            stderr=slave_fd,
            start_new_session=True,
            close_fds=True,
        )
    finally:
        os.close(slave_fd)

    if active_pids is not None:
        active_pids.add(proc.pid)

    selector = selectors.DefaultSelector()
    selector.register(master_fd, selectors.EVENT_READ)

    last_output = time.monotonic()
    last_started = "<none yet>"
    buffer = b""

    try:
        while True:
            remaining = stall_timeout - (time.monotonic() - last_output)
            if remaining <= 0:
                sys.stderr.write(
                    f"\n{prefix}ERROR: Test run stalled with no output for {stall_timeout:g}s.\n"
                    f"{prefix}Most recently started test: {last_started}\n"
                    f"{prefix}Root PID: {proc.pid}\n"
                )
                snippet = capture_sample_snippet(proc.pid)
                if snippet:
                    sys.stderr.write(f"--- macOS sample (1s) ---\n{snippet}\n--- end sample ---\n")
                sys.stderr.flush()
                kill_process_tree(proc.pid)
                try:
                    proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    pass
                return 124

            events = selector.select(timeout=min(remaining, 0.5))
            if not events:
                if proc.poll() is not None:
                    break
                continue

            try:
                chunk = os.read(master_fd, 65536)
            except OSError as exc:
                if exc.errno == errno.EIO:
                    break
                raise
            if not chunk:
                break

            last_output = time.monotonic()
            sys.stdout.buffer.write(chunk)
            sys.stdout.buffer.flush()

            buffer += chunk
            while b"\n" in buffer:
                raw_line, buffer = buffer.split(b"\n", 1)
                started = parse_started_test(raw_line.decode("utf-8", errors="replace").strip())
                if started is not None:
                    last_started = started

        if buffer:
            started = parse_started_test(buffer.decode("utf-8", errors="replace").strip())
            if started is not None:
                last_started = started

        return proc.wait()
    finally:
        if active_pids is not None:
            active_pids.discard(proc.pid)
        selector.close()
        os.close(master_fd)


def main(argv: list[str] | None = None) -> int:
    args, forwarded = parse_args(sys.argv[1:] if argv is None else argv)
    package_dir = os.path.abspath(args.package)
    active_pids: set[int] = set()

    def handle_signal(signum: int, _frame: object) -> None:
        for pid in list(active_pids):
            kill_process_tree(pid)
        sys.exit(128 + signum)

    signal.signal(signal.SIGINT, handle_signal)
    signal.signal(signal.SIGTERM, handle_signal)
    if hasattr(signal, "SIGHUP"):
        signal.signal(signal.SIGHUP, handle_signal)

    if not args.skip_build:
        build_cmd = ["swift", "build", "--build-tests", "-j", str(args.jobs)]
        build_proc = subprocess.Popen(build_cmd, cwd=package_dir, start_new_session=True)
        active_pids.add(build_proc.pid)
        try:
            rc = build_proc.wait()
        finally:
            active_pids.discard(build_proc.pid)
        if rc != 0:
            return rc

    has_filter = any(
        tok in ("--filter", "--skip") or tok.startswith("--filter=") or tok.startswith("--skip=")
        for tok in forwarded
    )
    if args.shards > 1 and not has_filter:
        suites = discover_suites(package_dir)
        buckets = partition_suites(suites, args.shards)
        if len(buckets) > 1:
            worst_rc = 0
            with ThreadPoolExecutor(max_workers=len(buckets)) as pool:
                futures = {}
                for idx, bucket in enumerate(buckets):
                    pattern = "^(" + "|".join(re.escape(s) for s in bucket) + ")/"
                    cmd = build_test_command(args.jobs, no_parallel=True, forwarded=forwarded, extra_filter=pattern)
                    fut = pool.submit(
                        run_with_watchdog,
                        cmd,
                        package_dir,
                        args.stall_timeout,
                        active_pids,
                        f"[shard {idx + 1}/{len(buckets)}] ",
                    )
                    futures[fut] = idx
                for fut in as_completed(futures):
                    rc = fut.result()
                    if rc != 0 and worst_rc == 0:
                        worst_rc = rc
            return worst_rc

    test_cmd = build_test_command(args.jobs, no_parallel=args.no_parallel, forwarded=forwarded)
    return run_with_watchdog(test_cmd, package_dir, args.stall_timeout, active_pids)


if __name__ == "__main__":
    sys.exit(main())

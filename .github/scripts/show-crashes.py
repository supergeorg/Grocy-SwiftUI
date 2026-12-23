#!/usr/bin/env python3
"""Prints why the app crashed during a test run: the crash reports the Mac wrote for the simulator's app.

xcodebuild only says that the app crashed and which test was running. The reason and the backtrace are in the
.ips files, which are a line of JSON with the header followed by the report itself.
"""

import json
import pathlib
import re
import sys

FRAMES = 60


def show(frames, images):
    for index, frame in enumerate(frames[:FRAMES]):
        image = images[frame["imageIndex"]].get("name", "?") if frame.get("imageIndex", -1) < len(images) else "?"
        place = f" ({frame['sourceFile']}:{frame.get('sourceLine', '?')})" if "sourceFile" in frame else ""
        print(f"  {index:3} {image:32} {frame.get('symbol', hex(frame.get('imageOffset', 0)))}{place}")


def main():
    folder = pathlib.Path.home() / "Library/Logs/DiagnosticReports"
    for path in sorted(folder.glob("Grocy*.ips")):
        _, _, body = path.read_text(errors="replace").partition("\n")
        report = json.loads(body)
        images = report.get("usedImages", [])
        print(f"\n== {path.name}")
        print("exception:", json.dumps(report.get("exception")))
        print("termination:", json.dumps(report.get("termination")))
        print("messages:", json.dumps(report.get("asi")))
        if report.get("lastExceptionBacktrace"):
            print("last exception:", json.dumps(report.get("exceptionReason")))
            show(report["lastExceptionBacktrace"], images)
        for thread in report.get("threads", []):
            if thread.get("triggered"):
                print("crashed thread:", thread.get("queue") or thread.get("name"))
                show(thread.get("frames", []), images)

    # The app's own last words, and the tests that were running
    for log in sys.argv[1:]:
        lines = pathlib.Path(log).read_text(errors="replace").splitlines()
        pattern = re.compile(r"Fatal error|Terminating app|Restarting after|crashed|Opening the tab navigation|NSInternalInconsistency")
        for number, line in enumerate(lines):
            if pattern.search(line):
                print(f"\n== {log}:{number + 1}")
                print("\n".join(text[:500] for text in lines[max(0, number - 8) : number + 4]))


main()

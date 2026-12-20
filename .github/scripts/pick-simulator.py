#!/usr/bin/env python3
"""Prints the UDID of a simulator whose runtime meets the app's deployment target.

Usage: pick-simulator.py [iOS|watchOS]  (default iOS: an iPhone; watchOS: an Apple Watch)

The CI runner image can lag behind the deployment target (IPHONEOS_/WATCHOS_DEPLOYMENT_TARGET in the project).
In that case the newest runtime is downloaded with `xcodebuild -downloadPlatform <platform>`, and a
simulator is created on it if there is none yet.
"""

import json
import re
import subprocess
import sys

# The project in Xcode's JSON format (Xcode 27 and later), with settings like "IPHONEOS_DEPLOYMENT_TARGET": "26.5".
PROJECT = "Grocy Mobile.xcodeproj/project.xcproj"

# Per platform: the deployment target setting and the name prefix of its devices.
PLATFORMS = {
    "iOS": ("IPHONEOS_DEPLOYMENT_TARGET", "iPhone"),
    "watchOS": ("WATCHOS_DEPLOYMENT_TARGET", "Apple Watch"),
}


def version(text):
    return tuple(int(n) for n in re.findall(r"\d+", text))


def simctl_json(*args):
    return json.loads(subprocess.run(["xcrun", "simctl", "list", *args, "--json"], check=True, capture_output=True, text=True).stdout)


def platform_runtimes(platform, required):
    runtimes = [r for r in simctl_json("runtimes", "available")["runtimes"] if r.get("platform") == platform and r.get("isAvailable", True)]
    return sorted((r for r in runtimes if version(r["version"]) >= required), key=lambda r: version(r["version"]), reverse=True)


def find_device(runtimes, prefix):
    devices = simctl_json("devices", "available")["devices"]
    for runtime in runtimes:
        for device in devices.get(runtime["identifier"], []):
            if device["name"].startswith(prefix):
                return runtime, device["udid"]
    return None


def main():
    platform = sys.argv[1] if len(sys.argv) > 1 else "iOS"
    if platform not in PLATFORMS:
        sys.exit(f"error: unknown platform {platform}; use one of {', '.join(PLATFORMS)}.")
    setting, prefix = PLATFORMS[platform]

    with open(PROJECT, encoding="utf-8") as project:
        # The highest target: the project's own default can be lower than the targets' setting.
        targets = re.findall(rf'"{setting}"\s*:\s*"([\d.]+)"', project.read())
    if not targets:
        sys.exit(f"error: no {setting} in {PROJECT}.")
    required = max(version(target) for target in targets)
    print(f"Deployment target: {platform} {'.'.join(map(str, required))}", file=sys.stderr)

    runtimes = platform_runtimes(platform, required)
    if not runtimes:
        print(f"No installed {platform} runtime meets the deployment target. Downloading the newest one.", file=sys.stderr)
        subprocess.run(["xcodebuild", "-downloadPlatform", platform], check=True, stdout=sys.stderr)
        runtimes = platform_runtimes(platform, required)
    if not runtimes:
        # The default download can be an older runtime that is already installed. Ask for the target's version.
        target = ".".join(map(str, required))
        print(f"Downloading {platform} {target} explicitly.", file=sys.stderr)
        subprocess.run(["xcodebuild", "-downloadPlatform", platform, "-buildVersion", target], check=False, stdout=sys.stderr)
        runtimes = platform_runtimes(platform, required)
    if not runtimes:
        sys.exit(f"error: no {platform} runtime meets the deployment target, even after downloading.")

    found = find_device(runtimes, prefix)
    if found is None:
        runtime = runtimes[0]
        device_type = next(
            (t for t in reversed(runtime.get("supportedDeviceTypes", [])) if t["name"].startswith(prefix)),
            None,
        )
        if device_type is None:
            sys.exit(f"error: {runtime['name']} supports no {prefix}.")
        print(f"Creating a {device_type['name']} on {runtime['name']}.", file=sys.stderr)
        udid = subprocess.run(
            ["xcrun", "simctl", "create", f"CI {device_type['name']}", device_type["identifier"], runtime["identifier"]],
            check=True,
            capture_output=True,
            text=True,
        ).stdout.strip()
        found = (runtime, udid)

    runtime, udid = found
    print(f"Using {udid} on {runtime['name']}.", file=sys.stderr)
    print(udid)


if __name__ == "__main__":
    main()

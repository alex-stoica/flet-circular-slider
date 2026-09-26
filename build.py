"""Build and install the demo, preserving app data.

Use --skip-flet to reinstall, or --skip-install to build only.
"""

import argparse
import os
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent
PACKAGE_ID = "com.flet.flet_circular_slider_demo"


def main():
    parser = argparse.ArgumentParser(description="Build and deploy the slider demo")
    parser.add_argument("--skip-flet", action="store_true", help="reuse the existing APK")
    parser.add_argument("--skip-install", action="store_true", help="build without installing")
    args = parser.parse_args()
    env = {**os.environ, "PYTHONIOENCODING": "utf-8"}

    if not args.skip_flet:
        subprocess.run(["flet", "build", "apk", "-v"], cwd=ROOT, env=env, check=True)

    if not args.skip_install:
        apk = ROOT / "build" / "apk" / "flet-circular-slider-demo.apk"
        if not apk.is_file():
            parser.error(f"APK missing: {apk}; run without --skip-flet first")
        subprocess.run(["adb", "install", "-r", str(apk)], check=True)
        subprocess.run(["adb", "shell", "am", "force-stop", PACKAGE_ID], check=True)
        subprocess.run([
            "adb", "shell", "monkey", "-p", PACKAGE_ID,
            "-c", "android.intent.category.LAUNCHER", "1",
        ], check=True)


if __name__ == "__main__":
    main()

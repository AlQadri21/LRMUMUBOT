"""
LINE Rangers Auto-Capture Tool (Python)
Monitors MuMu Player via ADB and automatically saves non-duplicate screenshots
whenever the screen changes significantly.

Requirements (when Python is installed):
    pip install pillow

Usage:
    python auto_capture.py
    python auto_capture.py --interval 1.5 --threshold 8.0 --out screenshots/session1
"""

import argparse
import os
import subprocess
import time
from datetime import datetime
from io import BytesIO

try:
    from PIL import Image, ImageChops, ImageStat
except ImportError:
    raise SystemExit("Pillow belum terinstall. Jalankan: pip install pillow")

ADB_PATH = r"C:\Program Files\Netease\MuMuPlayer\nx_device\12.0\shell\adb.exe"
DEFAULT_DEVICE = "127.0.0.1:16416"
REMOTE_TMP = "/sdcard/lr_autocap.png"


def capture_png_bytes(adb_path: str, device: str, tmp_local: str) -> bytes:
    subprocess.run(
        [adb_path, "-s", device, "shell", "screencap", "-p", REMOTE_TMP],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    subprocess.run(
        [adb_path, "-s", device, "pull", REMOTE_TMP, tmp_local],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    with open(tmp_local, "rb") as f:
        return f.read()


def image_diff_score(img_a: Image.Image, img_b: Image.Image) -> float:
    """Return mean absolute grayscale difference (0..255) on 160x90 thumbnails."""
    a = img_a.convert("L").resize((160, 90))
    b = img_b.convert("L").resize((160, 90))
    diff = ImageChops.difference(a, b)
    stat = ImageStat.Stat(diff)
    return stat.mean[0]


def main():
    parser = argparse.ArgumentParser(description="Auto-capture MuMu Player screenshots on screen change.")
    parser.add_argument("--adb", default=ADB_PATH, help="Path to adb.exe")
    parser.add_argument("--device", default=DEFAULT_DEVICE, help="ADB device serial (default 127.0.0.1:16416)")
    parser.add_argument("--out", default="screenshots/auto", help="Output folder")
    parser.add_argument("--interval", type=float, default=1.5, help="Polling interval in seconds")
    parser.add_argument("--threshold", type=float, default=6.0, help="Diff threshold (0-255) to consider screen changed")
    args = parser.parse_args()

    os.makedirs(args.out, exist_ok=True)
    tmp_local = os.path.join(args.out, "_tmp.png")
    last_img = None
    count = 0

    print(f"[Auto-Capture] Memantau {args.device} setiap {args.interval}s (threshold={args.threshold})")
    print(f"[Auto-Capture] Folder simpan: {os.path.abspath(args.out)}")
    print("[Auto-Capture] Tekan Ctrl+C untuk berhenti.\n")

    try:
        while True:
            try:
                raw = capture_png_bytes(args.adb, args.device, tmp_local)
                cur_img = Image.open(BytesIO(raw))
                cur_img.load()
            except Exception as e:
                print(f"[Warn] Gagal capture: {e}")
                time.sleep(args.interval)
                continue

            save = False
            score = 0.0
            if last_img is None:
                save = True
            else:
                score = image_diff_score(last_img, cur_img)
                if score >= args.threshold:
                    save = True

            if save:
                count += 1
                ts = datetime.now().strftime("%Y%m%d_%H%M%S")
                fname = f"cap_{count:04d}_{ts}.png"
                fpath = os.path.join(args.out, fname)
                with open(fpath, "wb") as f:
                    f.write(raw)
                print(f"[SAVED #{count:04d}] {fname} (diff={score:.2f})")
                last_img = cur_img

            time.sleep(args.interval)
    except KeyboardInterrupt:
        print(f"\n[Auto-Capture] Selesai. Total {count} screenshot tersimpan di {os.path.abspath(args.out)}")
    finally:
        if os.path.exists(tmp_local):
            try:
                os.remove(tmp_local)
            except OSError:
                pass


if __name__ == "__main__":
    main()

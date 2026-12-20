"""Guest smoke checks on a fresh Vietnamese Passy install, Android API 34."""
import re
import subprocess
import time
import xml.etree.ElementTree as ET
from pathlib import Path

OUT = Path("screens")
OUT.mkdir(exist_ok=True)


def shell(cmd):
    return subprocess.check_output(["adb", "shell", cmd], timeout=30, text=True)


def launch():
    shell("input keyevent KEYCODE_WAKEUP")
    shell("wm dismiss-keyguard")
    shell("am force-stop com.passy.app")
    shell("am start -n com.passy.app/.MainActivity")
    time.sleep(10)


def locate(term, timeout=45):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        time.sleep(2)
        try:
            root = ET.fromstring(shell(
                "uiautomator dump /sdcard/view.xml >/dev/null && cat /sdcard/view.xml; rm -f /sdcard/view.xml"
            ))
        except (ET.ParseError, subprocess.CalledProcessError):
            continue
        for node in root.iter("node"):
            label = node.get("text", "") + " " + node.get("content-desc", "")
            if term.casefold() not in label.casefold():
                continue
            x, y, right, bottom = map(int, re.findall(r"\d+", node.get("bounds")))
            if right > x and bottom > y:
                return (x + right) // 2, (y + bottom) // 2
    raise RuntimeError(f"Không tìm thấy {term}")


def dump_logs():
    """Prints why Passy stopped, so a failed check can be diagnosed from the log."""
    for cmd in ("dumpsys window | grep mCurrentFocus",
                "logcat -d -t 200 -s AndroidRuntime:E flutter:I ActivityManager:W"):
        try:
            print(f"--- {cmd}\n" + shell(cmd), flush=True)
        except subprocess.SubprocessError as error:
            print(f"--- {cmd} failed: {error}", flush=True)


def tap(term):
    x, y = locate(term)
    shell(f"input tap {x} {y}")


def capture(name, term):
    if term:
        locate(term)
    if "com.passy.app" not in shell("dumpsys window | grep mCurrentFocus"):
        raise RuntimeError("Passy không còn ở trước màn hình")
    data = subprocess.check_output(["adb", "exec-out", "screencap", "-p"], timeout=20)
    if not data.startswith(b"\x89PNG"):
        raise RuntimeError("Không chụp được ảnh")
    (OUT / f"{name}.png").write_bytes(data)
    print("OK", name, flush=True)


def intake():
    launch()
    locate("Khám phá Passy")
    shell("input swipe 530 1540 530 840 900")
    # The rotating banner also says Ký gửi tại Passy. Only the service card has this subtitle.
    tap("Passy bán giúp bạn")
    time.sleep(8)
    capture("03-intake", "Đơn của tôi")
    shell("input swipe 500 1750 500 540 750")
    capture("04-form", "Chọn ảnh")
    try:
        locate("Tiếp tục", timeout=6)
    except RuntimeError:
        shell("input swipe 500 1590 500 1030 750")
    capture("04-next", "Tiếp tục")


def market():
    launch()
    locate("Khám phá Passy")
    shell("logcat -c")
    tap("Bản đồ")
    time.sleep(26)
    events = re.findall(r'PassyMapResult: (goong|google|page|auth|graphics|sdk|tiles|network|init|bridge|timeout)\b', shell('logcat -d -s flutter:I'))
    print("Map renderer events", events[-6:])
    capture("05-map", "Toàn quốc")
    if events and events[-1] not in ("goong", "google"):
        print("::warning::Bản đồ chính chưa sẵn sàng", events[-1])
    try:
        locate("OpenStreetMap", timeout=6)
    except RuntimeError:
        print("Chưa xác định nhà cung cấp bản đồ")
    else:
        print("::warning::Đang dùng OpenStreetMap. Đối chiếu bản đồ với web.")
    shell("input swipe 770 880 315 1370 900")
    capture("06-pan", "Tìm trong khu vực này")
    # Keep both taps below the floating search control and away from GPS.
    shell("input tap 515 1170; sleep 0.08; input tap 515 1170")
    time.sleep(4)
    # Staging builds use the isolated passy-staging backend, which may have no
    # old listings with estimated positions. The label depends on data, not on
    # the app, so its absence is a warning instead of a failure.
    try:
        capture("07-zoom", "Tin cũ dùng vị trí ước tính")
    except RuntimeError:
        print("::warning::Không thấy nhãn vị trí ước tính (máy chủ thử có thể chưa có tin cũ)")
        capture("07-zoom", None)


if __name__ == "__main__":
    launch()
    shell("settings put system screen_off_timeout 1200000")
    for attempt in range(2):
        try:
            try:
                locate("Bỏ qua", timeout=10)
            except RuntimeError:
                # The onboarding dialog is optional on a returning session.
                print("Checking direct entry into the feed")
            else:
                capture("01-welcome", None)
                tap("Bỏ qua")
            capture("02-home", "Khám phá Passy")
            break
        except RuntimeError:
            focus = shell("dumpsys window | grep mCurrentFocus")
            if "com.passy.app" in focus:
                capture("startup-diagnostic", None)
            if attempt:
                dump_logs()
                raise
            if "Application Not Responding" in focus:
                # A slow emulator sometimes shows the launcher as not
                # responding on top of Passy. Close it and start again.
                print("::warning::Máy ảo báo launcher không phản hồi; đóng và mở lại Passy")
                shell("input keyevent KEYCODE_ENTER")
                shell("am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS")
                time.sleep(5)
            launch()
            launch()
    failures = []
    for check in (intake, market):
        try:
            check()
        except (RuntimeError, subprocess.SubprocessError) as error:
            print(f"::error::{check.__name__} {error}")
            failures.append(check.__name__)
            if "com.passy.app" in shell("dumpsys window | grep mCurrentFocus"):
                capture(check.__name__ + "-diagnostic", None)
    if failures:
        dump_logs()
        raise SystemExit(", ".join(failures))

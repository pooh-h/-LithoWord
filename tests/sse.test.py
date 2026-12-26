# -*- coding: utf-8 -*-
"""
取词事件流测试（不依赖浏览器）：
  1. 没有页面连事件流时，取词仍进轮询收件箱（兼容旧页面）
  2. 页面连上 /api/events 后，取词立刻从事件流推过去（不再需要 new window / 轮询）
  3. 一个页面确认处理了（ack），所有页面都能收到 done 事件
"""
import importlib.util
import json
import threading
import time
import urllib.request
from http.server import ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("litho_agent", ROOT / "tools" / "desktop_agent.py")
da = importlib.util.module_from_spec(spec)
spec.loader.exec_module(da)

da.log = lambda *a, **k: None
da.read_clipboard = lambda: "mylonite"
da.split_clip = lambda raw: (raw, "")
woke = []
da.focus_app = lambda: (woke.append(1), True)[1]

PORT = 8799
httpd = ThreadingHTTPServer(("127.0.0.1", PORT), da.Handler)
httpd.daemon_threads = True
threading.Thread(target=httpd.serve_forever, daemon=True).start()
BASE = "http://127.0.0.1:%d" % PORT

passed = []
failed = []


def check(name, cond, detail=""):
    (passed if cond else failed).append(name)
    print(("[PASS] " if cond else "[FAIL] ") + name + (("  " + str(detail)) if detail else ""))


# 1) no SSE page connected → item goes to INBOX fallback
with da.INBOX_LOCK:
    da.INBOX.clear()
da.trigger_capture("测试-无页面")
deadline = time.time() + 3
while time.time() < deadline and len(da.INBOX) == 0:
    time.sleep(0.02)
with da.INBOX_LOCK:
    items = list(da.INBOX)
check("无页面时退回轮询收件箱", len(items) == 1 and items[0]["text"] == "mylonite", items)
with da.INBOX_LOCK:
    da.INBOX.clear()

# 2) page connects SSE
events = []
got = threading.Event()


def reader():
    try:
        with urllib.request.urlopen(BASE + "/api/events", timeout=30) as resp:
            for raw in resp:
                line = raw.decode("utf-8", "replace").strip()
                if line.startswith("data:"):
                    try:
                        events.append(json.loads(line[5:].strip()))
                    except Exception:
                        pass
                    got.set()
    except Exception as exc:
        print("sse reader ended:", exc)


threading.Thread(target=reader, daemon=True).start()
deadline = time.time() + 3
while time.time() < deadline and len(da.SSE_CLIENTS) == 0:
    time.sleep(0.02)
check("页面已登记为事件流客户端", len(da.SSE_CLIENTS) == 1, len(da.SSE_CLIENTS))

woke.clear()
got.clear()
da.trigger_capture("测试-双击Tab")
deadline = time.time() + 3
while time.time() < deadline and not events:
    time.sleep(0.02)
cap = next((e for e in events if e.get("type") == "capture"), None)
check("取词事件立刻推送到页面", cap is not None and cap["item"]["text"] == "mylonite", events)
check("有页面时只激活已有窗口（不想开新窗口）", bool(woke) and len(woke) == 1, woke)
with da.INBOX_LOCK:
    check("有事件流页面时不再重复写轮询收件箱", len(da.INBOX) == 0, list(da.INBOX))

# 3) ack → done broadcast to all pages
if cap:
    cid = cap["item"]["id"]
    try:
        with urllib.request.urlopen(BASE + "/api/capture/ack?id=" + cid, timeout=5) as r:
            body = json.loads(r.read().decode("utf-8"))
    except Exception as exc:
        body = {"error": str(exc)}
    deadline = time.time() + 3
    done = None
    while time.time() < deadline and done is None:
        done = next((e for e in events if e.get("type") == "done" and e.get("id") == cid), None)
        time.sleep(0.02)
    check("ack 后广播 done 给页面", body.get("ok") is True and done is not None, (body, done))

httpd.shutdown()
print("")
print("通过 %d 项，失败 %d 项" % (len(passed), len(failed)))
raise SystemExit(0 if not failed else 1)

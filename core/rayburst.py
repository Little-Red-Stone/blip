"""Rayburst(内置 aria2) 本地 RPC 推送。

Rayburst 把 aria2.conf 放在:
  ~/Library/Application Support/dev.aninsomniacy.rayburst/engine/aria2.conf
其中包含 rpc-listen-port / rpc-secret / 下载目录。每次都重新读取，端口或
secret 变了也能跟上。
"""
from __future__ import annotations

import json
import re
import subprocess
import time
from pathlib import Path
from urllib.parse import urlparse

import requests

CONF_PATH = Path.home() / "Library" / "Application Support" / \
    "dev.aninsomniacy.rayburst" / "engine" / "aria2.conf"


def read_conf() -> dict | None:
    """解析 aria2.conf, 并应用 Blip 设置里的用户覆盖项。

    覆盖项 (设置 → aria2): aria2_port / aria2_secret / aria2_dir,
    留空则使用 Rayburst conf 里的自动探测值。
    """
    if not CONF_PATH.exists():
        return None
    kv = {}
    try:
        for line in CONF_PATH.read_text(errors="ignore").splitlines():
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            k, v = line.split("=", 1)
            kv[k.strip()] = v.strip()
    except Exception:
        return None
    if "rpc-listen-port" not in kv:
        return None
    conf = {
        "port": int(kv["rpc-listen-port"]),
        "secret": kv.get("rpc-secret", ""),
        "dir": kv.get("dir") or str(Path.home() / "Downloads"),
    }
    # 用户手动覆盖
    try:
        from . import db
        if db.get_setting("aria2_port", "").strip():
            try:
                conf["port"] = int(db.get_setting("aria2_port").strip())
            except ValueError:
                pass
        if db.get_setting("aria2_secret", "").strip():
            conf["secret"] = db.get_setting("aria2_secret").strip()
        if db.get_setting("aria2_dir", "").strip():
            conf["dir"] = db.get_setting("aria2_dir").strip()
    except Exception:
        pass
    return conf


def _rpc(conf: dict, method: str, params: list) -> dict:
    url = f"http://127.0.0.1:{conf['port']}/jsonrpc"
    payload = {
        "jsonrpc": "2.0",
        "id": "blip",
        "method": method,
        "params": ["token:" + conf["secret"]] + params,
    }
    r = requests.post(url, json=payload, timeout=4)
    r.raise_for_status()
    data = r.json()
    if "error" in data:
        raise RuntimeError(data["error"].get("message", "rpc error"))
    return data.get("result", {})


def is_running() -> bool:
    conf = read_conf()
    if not conf:
        return False
    try:
        _rpc(conf, "aria2.getVersion", [])
        return True
    except Exception:
        return False


def add_uri(urls: list[str], dir_: str | None = None) -> bool:
    """把下载任务推给 Rayburst。返回是否成功。

    Rayburst 没在运行时先尝试 `open -a Rayburst` 拉起，再重试一次。
    """
    conf = read_conf()
    if not conf:
        return False
    options = {"dir": dir_ or conf["dir"]}
    try:
        _rpc(conf, "aria2.addUri", [urls, options])
        return True
    except Exception:
        pass
    # 拉起 Rayburst 再试一次
    try:
        subprocess.run(["open", "-a", "Rayburst"], check=False)
        time.sleep(4)
        conf = read_conf() or conf
        _rpc(conf, "aria2.addUri", [urls, options])
        return True
    except Exception:
        return False


def task_status(limit: int = 30) -> list[dict]:
    """当前活动 + 最近完成任务，用于界面下载列表。"""
    conf = read_conf()
    if not conf:
        return []
    out = []

    def norm(t: dict, state: str) -> dict:
        total = int(t.get("totalLength", 0) or 0)
        done = int(t.get("completedLength", 0) or 0)
        speed = int(t.get("downloadSpeed", 0) or 0)
        files = t.get("files") or []
        name = ""
        if files:
            p = files[0].get("path") or ""
            name = Path(p).name if p else ""
        if not name:
            name = (t.get("bittorrent") or {}).get("info", {}).get("name", "") or ""
        return {
            "gid": t.get("gid"),
            "name": name or "(未知)",
            "state": state,
            "progress": round(done / total * 100, 1) if total else 0,
            "speed": speed,
            "total": total,
            "done": done,
        }

    try:
        for t in _rpc(conf, "aria2.tellActive", [["gid", "totalLength", "completedLength", "downloadSpeed", "files", "bittorrent"]]):
            out.append(norm(t, "active"))
        stopped = _rpc(conf, "aria2.tellStopped", [0, limit, ["gid", "status", "totalLength", "completedLength", "files", "bittorrent", "errorMessage"]])
        for t in stopped:
            st = t.get("status", "unknown")
            state = {"complete": "done", "error": "error", "removed": "removed"}.get(st, st)
            out.append(norm(t, state))
    except Exception:
        pass
    return out


# ---------- 直链/网页链接分类 ----------

_PAGE_HOSTS = (
    "mediafire.com", "nitroflare.com", "rapidgator.net", "ouo.io", "ouo.press",
    "macked.app", "mega.nz", "drive.google.com", "docs.google.com",
    "pan.baidu.com", "appstorrent.ru", "digit77.com", "macbed.com",
    "yadi.sk", "disk.yandex.", "catcut.net", "shrinkme.", "exe.io",
)


def classify_link(link: str) -> str:
    """'rayburst' 可直接推 aria2；'browser' 需要浏览器打开。

    网盘/广告短链优先判定(有些 URL 带 .zip 路径其实是网页):
    """
    l = (link or "").strip().lower()
    if l.startswith("magnet:") or l.startswith("torrent:"):
        return "rayburst"
    host = urlparse("https://" + l if "://" not in l else l).netloc.lower()
    if any(h in host for h in _PAGE_HOSTS):
        return "browser"
    if re.search(r"\.(dmg|zip|pkg|rar|7z|torrent|iso)([?#]|$)", l):
        return "rayburst"
    # 其余 http(s) 链接当直链交给 aria2
    return "rayburst"

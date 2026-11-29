"""从 .app 包提取图标并缓存为 PNG。

优先 qlmanage(系统缩略图服务, 支持资产目录图标), 失败则用
Info.plist 里的 CFBundleIconFile + sips 转换。
"""
from __future__ import annotations

import hashlib
import plistlib
import subprocess
from pathlib import Path

from .db import DATA_DIR

ICON_DIR = DATA_DIR / "icons"


def _cache_path(app_path: str) -> Path:
    h = hashlib.sha1(app_path.encode()).hexdigest()[:16]
    return ICON_DIR / f"{h}.png"


def icon_url_for(app_path: str) -> str | None:
    """确保图标已缓存, 返回可访问的 URL 路径; 失败返回 None。"""
    if not app_path or not Path(app_path).is_dir():
        return None
    out = _cache_path(app_path)
    if out.exists():
        return f"/icons/{out.name}"
    try:
        ICON_DIR.mkdir(parents=True, exist_ok=True)
        ok = _extract_icns(app_path, out) or _extract_any_icns(app_path, out)
        if ok:
            return f"/icons/{out.name}"
    except Exception:
        pass
    return None


def _extract_icns(app_path: str, out: Path) -> bool:
    try:
        with open(Path(app_path) / "Contents" / "Info.plist", "rb") as f:
            info = plistlib.load(f)
    except Exception:
        return False
    name = info.get("CFBundleIconFile") or info.get("CFBundleIconName") or ""
    if not name:
        return False
    res = Path(app_path) / "Contents" / "Resources"
    icns = res / str(name)
    if not icns.suffix:
        icns = res / f"{name}.icns"
    if not icns.exists():
        return False
    r = subprocess.run(["sips", "-s", "format", "png", "-Z", "128", str(icns), "--out", str(out)],
                       capture_output=True, timeout=10)
    return r.returncode == 0 and out.exists()


def _extract_any_icns(app_path: str, out: Path) -> bool:
    """Info.plist 没给出图标名(纯资产目录)时, 找 Resources 里最大的 icns。"""
    res = Path(app_path) / "Contents" / "Resources"
    if not res.is_dir():
        return False
    best, best_size = None, 0
    for c in res.glob("*.icns"):
        sz = c.stat().st_size
        if sz > best_size:
            best, best_size = c, sz
    if not best:
        return False
    r = subprocess.run(["sips", "-s", "format", "png", "-Z", "128", str(best), "--out", str(out)],
                       capture_output=True, timeout=10)
    return r.returncode == 0 and out.exists()

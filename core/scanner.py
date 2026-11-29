"""扫描本机安装的应用 (/Applications 与 ~/Applications)。"""
from __future__ import annotations

import os
import plistlib
from pathlib import Path

APP_DIRS = [
    Path("/Applications"),
    Path.home() / "Applications",
]


def _read_bundle(app: Path) -> dict | None:
    info_path = app / "Contents" / "Info.plist"
    if not info_path.exists():
        return None
    try:
        with open(info_path, "rb") as f:
            info = plistlib.load(f)
    except Exception:
        return None
    if str(info.get("CFBundleIdentifier", "")).startswith("com.apple."):
        return None  # 系统自带应用不追踪
    name = info.get("CFBundleDisplayName") or info.get("CFBundleName") or app.stem
    version = info.get("CFBundleShortVersionString") or info.get("CFBundleVersion") or ""
    if isinstance(version, (int, float)):
        version = str(version)
    return {
        "name": str(name).strip() or app.stem,
        "bundle_id": str(info.get("CFBundleIdentifier", "")),
        "version": str(version).strip(),
        "path": str(app),
    }


def scan_apps(include_subdirs: bool = True) -> list[dict]:
    """返回已安装的非 Apple 应用列表，按名称排序。"""
    seen, out = set(), []
    for base in APP_DIRS:
        if not base.is_dir():
            continue
        try:
            entries = sorted(base.iterdir())
        except PermissionError:
            continue
        for e in entries:
            candidates = []
            if e.is_dir() and e.suffix == ".app":
                candidates = [e]
            elif include_subdirs and e.is_dir() and not e.name.startswith("."):
                candidates = sorted(e.glob("*.app"))
            for app in candidates:
                if app.name.startswith(".") or app.name in seen:
                    continue
                info = _read_bundle(app)
                if info:
                    seen.add(app.name)
                    out.append(info)
    out.sort(key=lambda a: a["name"].lower())
    return out


def get_app_version(path: str) -> str:
    """读取单个 .app 当前版本（检查更新前刷新用）。"""
    info = _read_bundle(Path(path))
    return info["version"] if info else ""

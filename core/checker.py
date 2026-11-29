"""更新检查编排: 逐条追踪项 -> 站点搜索 -> 模糊匹配 -> 破解组优先 -> 版本比对。

策略: 在名称匹配的候选里优先找"同一个破解组"的更新;
      只有同组没有新版时才考虑其他组, 并标记 group_match='diff' 提醒用户。
"""
from __future__ import annotations

import sys
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import datetime
from pathlib import Path

from . import db, matcher
from .groups import norm_group, same_group
from .scanner import get_app_version, scan_apps
from .sites import SITES
from .versioncmp import is_newer, strip_build_meta

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

# 每次检查最多深入查看的候选条数
MAX_CANDIDATES = 4


def _candidate_cracker(site, cand: dict) -> tuple[str, bool]:
    """候选条目的破解组; 返回 (原文, 站点是否提供该信息)。"""
    cr = (cand.get("cracker") or "").strip()
    if cr:
        return cr, True
    if site.id == "appstorrent":
        try:
            d = site.detail(cand["url"])
            return (d.get("cracker") or "").strip(), True
        except Exception:
            return "", False
    return "", False  # digit77/macbed 不提供


def check_one(entry: dict) -> dict:
    """检查单个追踪项，返回 {id, status, last_version, error, ...}"""
    wid = entry["id"]
    site = SITES.get(entry["site_id"])
    out = {"id": wid, "app_name": entry["app_name"]}
    if not entry["site_id"] or not site:
        db.update_watch(wid, status="unbound", error="")
        out["status"] = "unbound"
        return out
    # 刷新本机实际版本
    if entry["app_path"]:
        cur = get_app_version(entry["app_path"])
        if not cur:
            db.update_watch(wid, status="missing", error="应用不存在或已移动")
            out["status"] = "missing"
            return out
        if cur != entry["installed_version"]:
            db.update_watch(wid, installed_version=cur)
            entry = {**entry, "installed_version": cur}
    try:
        results = site.search(entry["site_name"] or entry["app_name"])
    except Exception as e:
        now = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
        db.update_watch(wid, status="error", error=str(e)[:200], last_checked=now)
        db.log(f"[watch {wid}] {entry['app_name']} 搜索失败: {e}")
        out["status"] = "error"
        out["error"] = str(e)[:200]
        return out

    ranked = matcher.ranked(entry["site_name"] or entry["app_name"], results)
    cands = [c for c in ranked if c["_score"] >= 0.45][:MAX_CANDIDATES]
    now = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    if not cands:
        db.update_watch(wid, status="error", error="站点上未找到匹配条目", last_checked=now)
        out["status"] = "error"
        out["error"] = "站点上未找到匹配条目"
        return out

    # 逐个候选查明破解组 (appstorrent 需要抓详情页)
    for c in cands:
        cr, known = _candidate_cracker(site, c)
        c["_cracker"], c["_known"] = cr, known

    cur_group = norm_group(entry.get("cracker"))
    # 破解组优先: 在候选里找同组的
    pick = None
    if cur_group:
        for c in cands:
            if c["_known"] and same_group(entry.get("cracker"), c["_cracker"]):
                pick = c
                break
    if pick is None:
        pick = cands[0]

    latest = (pick.get("version") or "").strip()
    cracker = (pick.get("_cracker") or entry.get("cracker") or "").strip()
    gm = same_group(entry.get("cracker"), pick.get("_cracker"))
    fields = {
        "last_version": latest,
        "last_checked": now,
        "site_url": pick.get("url") or entry["site_url"],
        "cracker": cracker or entry.get("cracker", ""),
        "last_cracker": pick.get("_cracker", ""),
        "group_match": {True: "same", False: "diff", None: ""}[gm],
        "group_note": "",
        "error": "",
    }
    # 提醒: 推荐的不是全站最新 / 或推荐的同组不是最新且存在更新
    top = cands[0]
    inst_cmp = strip_build_meta(entry["installed_version"])
    if pick is not top:
        tv = (top.get("version") or "").strip()
        tv_cmp = strip_build_meta(tv)
        if tv_cmp and is_newer(tv_cmp, inst_cmp) and \
           (not latest or not is_newer(strip_build_meta(latest), tv_cmp)):
            fields["group_note"] = (
                f"其他破解组 {top['_cracker'] or top['name']} 已有 v{tv}")
    elif gm is False:
        fields["group_note"] = f"新版来自不同破解组 ({entry.get('cracker') or '未知'} → {pick.get('_cracker') or '?'})"

    # 版本比对前剥离架构标记 (x86_64/ARM/FEX 等), 否则
    # "20261015-x86_64-FEX" 会被误判为比 "20261015" 新
    latest_cmp = strip_build_meta(latest)
    if latest_cmp and is_newer(latest_cmp, inst_cmp):
        fields["status"] = "update"
    else:
        fields["status"] = "ok"
    db.update_watch(wid, **fields)
    db.record_version_seen(wid, latest, cracker)
    out.update(status=fields["status"], last_version=latest,
               cracker=cracker, group_match=fields["group_match"],
               group_note=fields["group_note"], date=pick.get("date", ""))
    return out


def check_all(ids: list[int] | None = None) -> list[dict]:
    entries = db.list_watch()
    if ids:
        entries = [e for e in entries if e["id"] in set(ids)]
    if not entries:
        return []
    results = []
    with ThreadPoolExecutor(max_workers=6) as ex:
        futs = {ex.submit(check_one, e): e["id"] for e in entries}
        for fut in as_completed(futs):
            try:
                results.append(fut.result(timeout=90))
            except Exception as e:
                wid = futs[fut]
                db.update_watch(wid, status="error", error=str(e)[:200])
                results.append({"id": wid, "status": "error", "error": str(e)[:200]})
    return results


def collect_updates() -> list[dict]:
    return [e for e in db.list_watch() if e["status"] == "update"]


def notify(updates: list[dict]):
    """macOS 通知。"""
    if not updates:
        return
    lines = []
    for u in updates[:5]:
        tag = " (不同破解组)" if u.get("group_match") == "diff" else ""
        lines.append(f"{u['app_name']}: {u['installed_version']} → {u['last_version']}{tag}")
    text = "\n".join(lines)
    if len(updates) > 5:
        text += f"\n…共 {len(updates)} 个应用有更新"
    script = (f'display notification "{text}" with title "Blip 更新检测" '
              f'subtitle "{len(updates)} 个应用有新版本" sound name "Glass"')
    import subprocess
    subprocess.run(["osascript", "-e", script], check=False)


def scan_and_sync() -> list[dict]:
    """扫描本机应用，把版本同步进追踪表。"""
    apps = scan_apps()
    by_path = {a["path"]: a for a in apps}
    for e in db.list_watch():
        a = by_path.get(e["app_path"])
        if not a and e["app_path"]:
            db.update_watch(e["id"], status="missing")
        elif a and a["version"] != e["installed_version"]:
            db.update_watch(e["id"], installed_version=a["version"])
    return apps

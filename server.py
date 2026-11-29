"""本地 HTTP 服务: 托管 UI + JSON API。纯标准库 ThreadingHTTPServer。"""
from __future__ import annotations

import json
import yaml
import re
import subprocess
import threading
import traceback
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

from core import db, checker, matcher, rayburst
from core.sites import SITES, get_detail, search_all
from core.adapters.loader import SOURCES_DIR, SourceError

UI_DIR = Path(__file__).resolve().parent / "ui"

MIME = {".html": "text/html", ".js": "text/javascript", ".css": "text/css",
        ".svg": "image/svg+xml", ".png": "image/png", ".ico": "image/x-icon"}


def _open_in_browser(url: str):
    subprocess.run(["open", url], check=False)




WIZARD_SPEC = """输出格式 (严格遵守, 一个 ```yaml 代码块):
id: 小写字母-数字-连字符 (站点唯一标识)
name: 站点显示名
color: "#RRGGBB"
type: html   # 或 json (JSON API)
search:
  url: 搜索接口 URL, 用 {query} 作为关键词占位符
  item_selector: CSS 选择器, 匹配每个结果条目的重复容器
  fields:
    name:    { selector: "…", attr: text }
    url:     { selector: "…", attr: href, absolute: true }
    version: { selector: "…", attr: text }
    icon:    { selector: "…", attr: src, absolute: true }
    date:    { selector: "time", attr: datetime }
detail:
  kv:                                # 键值对型详情页 (版本/破解人等)
    block_selector: "…"
    key_selector: "…"
    value_selector: "…"
    key_map: {"站点原文键": "version|cracker|date"}
  title_regex: "v(\\d[\\w.\\-]*)"   # 可选: 从页面标题提取版本
  downloads:                         # 下载链接
    selector: "a[href]"
    url_regex: "\\.(dmg|zip|pkg|torrent)([?#]|$)"
    exclude_regex: "可选排除"
    name_from_url: true
    limit: 30

字段支持的选项: selector (CSS), attr (text/href/src/datetime/data-*),
absolute (相对转绝对), entity_decode (HTML 实体解码),
regex_extract, regex_replace {pattern, replacement}, template "…{value}…"
CSS 支持 :has()。attr-value/attr-key 类配对用 kv 块表达。
"""


def _api_source_wizard(body: dict) -> tuple[int, dict]:
    import subprocess
    import requests as rq
    url = (body.get("url") or "").strip()
    query = (body.get("query") or "test").strip()
    if not url:
        return 400, {"error": "缺少站点 URL"}

    settings = db.get_settings()
    provider = settings.get("ai_provider", "api")

    try:
        r = rq.get(url, headers={"User-Agent": "Mozilla/5.0 (Macintosh) Chrome/124.0"},
                   timeout=20)
        r.encoding = r.apparent_encoding or "utf-8"
        sample = re.sub(r"<(script|style)[^>]*>.*?</\1>", "", r.text, flags=re.S | re.I)
        sample = re.sub(r"\s+", " ", sample)[:60000]
    except Exception as e:
        return 400, {"error": f"抓取页面失败: {e}"}

    prompt = (
        "你是 Blip 更新源适配器生成器。分析给定网站的 HTML, 产出更新源适配器 YAML。\n"
        f"网站搜索页 URL: {url}\n"
        f"验证关键词: {query}\n"
        f"页面 HTML (截断):\n{sample}\n\n"
        f"{WIZARD_SPEC}\n"
        "注意: 1) 若给定 URL 已是搜索结果页, search.url 直接用该 URL; "
        "2) fields 用页面上真实存在的 class/结构; 3) 只输出一个 yaml 代码块。"
    )

    ai_error = ""
    if provider == "opencode":
        try:
            proc = subprocess.run(["opencode", "run", prompt], capture_output=True,
                                  text=True, timeout=600)
            ai_out = proc.stdout or ""
            ai_error = (proc.stderr or "")[:200]
        except Exception as e:
            return 500, {"error": f"opencode 调用失败: {e}"}
    else:
        base = settings.get("ai_base_url", "").rstrip("/")
        model = settings.get("ai_model", "")
        key = settings.get("ai_key", "")
        if not base or not key:
            return 400, {"error": "请先在设置 → AI 向导 里填写 API 地址和密钥"}
        try:
            resp = rq.post(f"{base}/chat/completions", timeout=300, headers={
                "Authorization": f"Bearer {key}", "Content-Type": "application/json"},
                json={"model": model, "temperature": 0.2,
                      "messages": [{"role": "user", "content": prompt}]})
            resp.raise_for_status()
            ai_out = resp.json()["choices"][0]["message"]["content"] or ""
        except Exception as e:
            detail = ""
            if hasattr(e, "response") and e.response is not None:
                try:
                    detail = e.response.json().get("error", {}).get("message", "")
                except Exception:
                    detail = e.response.text[:200]
            return 500, {"error": f"AI 调用失败: {e}{(' — ' + detail) if detail else ''}"}

    m = re.search(r"```(?:yaml)?\s*(.*?)```", ai_out, re.S)
    yaml_text = (m.group(1) if m else ai_out).strip()
    if "id:" not in yaml_text:
        hint = f" AI 输出: {ai_out[:150]}" if ai_out else (f" {ai_error}" if ai_error else "")
        return 500, {"error": "AI 未返回有效 YAML." + hint}

    # 试搜验证
    test = {"ok": False, "count": 0, "error": ""}
    try:
        defn = yaml.safe_load(yaml_text)
        fname = re.sub(r"[^a-z0-9\-_]", "-", str(defn.get("id", "draft")).lower()) + ".yaml"
        tmp = SOURCES_DIR / ("_draft_" + fname)
        tmp.write_text(yaml_text, encoding="utf-8")
        from core.adapters.loader import load_yaml_source
        site = load_yaml_source(tmp)
        results = site.search(query)
        test = {"ok": True, "count": len(results),
                "sample": [{"name": x["name"], "version": x.get("version", "")}
                           for x in results[:5]]}
        tmp.unlink(missing_ok=True)
    except Exception as e:
        test = {"ok": False, "count": 0, "error": str(e)[:200]}
    return 200, {"ok": True, "yaml": yaml_text, "test": test}


# MARK: 源扫描缓存 + AI 向导

_scan_cache = {"data": {}, "at": 0.0}


def scan_sources_cached(force: bool = False) -> dict:
    import time as _time
    from core.adapters.loader import scan_sources as _scan
    now = _time.time()
    if force or now - _scan_cache["at"] > 3:
        try:
            _scan_cache["data"] = _scan()
            _scan_cache["at"] = now
        except Exception:
            pass
    return _scan_cache["data"]


def handle_api(path: str, qs: dict, body: dict) -> tuple[int, dict]:
    """路由表。返回 (status, payload)。"""
    # ----- 基础数据 -----
    if path == "/api/sites":
        settings_enabled = json.loads(db.get_setting("enabled_sites", "[]"))
        sites = [{"id": sid, "name": s.name, "color": s.color,
                  "type": s.defn.get("type", "html"),
                  "enabled": (sid in settings_enabled) if settings_enabled else True}
                 for sid, s in scan_sources_cached().items()]
        return 200, {"sites": sites}

    if path == "/api/sources":
        items = []
        for sid, s in scan_sources_cached().items():
            items.append({"id": sid, "name": s.name, "color": s.color,
                          "type": s.defn.get("type", "html"),
                          "search_url": (s.defn.get("search") or {}).get("url", "")})
        return 200, {"sources": items}

    if path == "/api/sources/delete":
        sid = body.get("id", "")
        if not sid:
            return 400, {"error": "缺少 id"}
        removed = False
        err = ""
        db.log(f"[delete] sid={sid!r} SOURCES_DIR={SOURCES_DIR}")
        for f in SOURCES_DIR.glob("*"):
            try:
                d = yaml.safe_load(f.read_text(encoding="utf-8")) or {}
                if not isinstance(d, dict):
                    continue
                if d.get("id") == sid:
                    f.unlink()
                    removed = True
                    db.log(f"[delete] 已删除 {f.name}")
            except Exception as e:
                err = f"{f.name}: {e}"
                db.log(f"[delete] 异常 {f.name}: {e}")
        if not removed and err:
            return 500, {"error": f"删除失败 ({err})"}
        return 200, {"ok": removed}

    if path == "/api/sources/add":
        yaml_text = body.get("yaml", "")
        if not yaml_text.strip():
            return 400, {"error": "YAML 内容为空"}
        try:
            defn = yaml.safe_load(yaml_text)
            if not isinstance(defn, dict) or not defn.get("id"):
                raise ValueError("缺少 id 字段")
            fname = re.sub(r"[^a-z0-9\-_]", "-", str(defn["id"]).lower()).strip("-") + ".yaml"
            (SOURCES_DIR / fname).write_text(yaml_text, encoding="utf-8")
            scan_sources_cached()
            return 200, {"ok": True, "id": defn["id"]}
        except Exception as e:
            return 400, {"error": f"YAML 无效: {e}"}

    if path == "/api/sources/test":
        sid = body.get("id", "")
        query = body.get("query", "test") or "test"
        site = scan_sources_cached().get(sid)
        if not site:
            return 404, {"error": "源不存在"}
        try:
            results = site.search(query)
            sample = [{"name": r["name"], "version": r.get("version", "")} for r in results[:5]]
            return 200, {"ok": True, "count": len(results), "sample": sample}
        except Exception as e:
            return 200, {"ok": False, "error": str(e)[:200]}

    if path == "/api/sources/wizard":
        return _api_source_wizard(body)

    if path == "/api/apps":
        apps = checker.scan_and_sync()
        watch = db.list_watch()
        watched_paths = {w["app_path"]: w for w in watch if w["app_path"]}
        from core.icons import icon_url_for
        for a in apps:
            w = watched_paths.get(a["path"])
            a["watch"] = w  # None 或追踪记录
            a["icon"] = icon_url_for(a["path"])
        return 200, {"apps": apps}

    if path == "/api/watchlist":
        from core.icons import icon_url_for
        items = db.list_watch()
        cache = {}
        for w in items:
            p = w["app_path"]
            if p not in cache:
                cache[p] = icon_url_for(p)
            w["icon"] = cache[p]
        return 200, {"items": items}

    if path == "/api/watchlist/add":
        app = {k: body.get(k, "") for k in ("name", "path", "bundle_id", "version")}
        wid = db.add_watch(app, body.get("site_id", ""), body.get("site_name", ""),
                           body.get("site_url", ""), body.get("cracker", ""))
        entry = db.get_watch(wid)
        result = checker.check_one(entry) if entry else {}

        # 异步抓详情页回填破解人等出处信息
        def _enrich():
            try:
                d = get_detail(body.get("site_id", ""), body.get("site_url", ""))
                fields = {}
                if d.get("cracker") and not body.get("cracker"):
                    fields["cracker"] = d["cracker"]
                if d.get("version"):
                    fields["last_version"] = d["version"]
                if fields:
                    db.update_watch(wid, **fields)
            except Exception:
                pass
        threading.Thread(target=_enrich, daemon=True).start()
        return 200, {"id": wid, "check": result}

    if path == "/api/watchlist/remove":
        db.remove_watch(int(body.get("id", 0)))
        return 200, {"ok": True}

    if path == "/api/check":
        ids = body.get("ids") or None
        results = checker.check_all(ids)
        return 200, {"results": results, "updates": checker.collect_updates()}

    if path == "/api/search":
        query = (qs.get("q") or [""])[0].strip()
        if not query:
            return 400, {"error": "缺少 q"}
        enabled = json.loads(db.get_setting("enabled_sites", "[]"))
        res = search_all(query, enabled=enabled or None)
        out = []
        for sid, r in res.items():
            site = SITES[sid]
            for item in r["results"]:
                item["site_name"] = site.name
                item["site_color"] = site.color
            out.append({"site": sid, "site_name": site.name, "site_color": site.color,
                        "ok": r["ok"], "error": r["error"],
                        "results": matcher.ranked(query, r["results"])})
        # 站点排序: appstorrent 恒为第一, 其余按注册顺序
        order = {"appstorrent": 0}
        out.sort(key=lambda g: order.get(g["site"], 1))
        return 200, {"sites": out}

    if path == "/api/detail":
        site_id = (qs.get("site") or [""])[0]
        url = (qs.get("url") or [""])[0]
        if not site_id or not url:
            return 400, {"error": "缺少参数"}
        d = get_detail(site_id, url)
        return 200, {"detail": d}

    if path == "/api/open_page":
        url = body.get("site_url") or body.get("url") or ""
        if not url:
            return 400, {"error": "缺少 url"}
        watch_id = int(body.get("watch_id") or 0)
        entry = db.get_watch(watch_id) if watch_id else None
        _open_in_browser(url)
        db.add_download(
            watch_id=watch_id,
            app_name=body.get("app_name") or (entry or {}).get("app_name", ""),
            version=body.get("version") or (entry or {}).get("last_version", ""),
            site_id=body.get("site_id") or (entry or {}).get("site_id", ""),
            site_url=url,
            cracker=(entry or {}).get("cracker", ""),
            link=url, kind="browser", status="opened", detail="查看出处页")
        return 200, {"mode": "browser", "link": url, "message": "已在浏览器打开出处页"}

    if path == "/api/download":
        return _api_download(body)

    if path == "/api/history":
        return 200, {"items": db.list_downloads()}

    if path == "/api/vhistory":
        wid = int((qs.get("id") or [0])[0] or 0)
        return 200, {"version_history": db.version_history(wid)}

    if path == "/api/reveal":
        target = (qs.get("url") or [""])[0]
        if target:
            subprocess.run(["open", "-R", target], check=False)
        return 200, {"ok": True}

    if path == "/api/export":
        payload = {"exported_at": db.log.__defaults__, "items": db.list_downloads(5000)}
        import json as _json
        from datetime import datetime as _dt
        out = {"exported_at": _dt.now().strftime("%Y-%m-%d %H:%M:%S"),
               "items": db.list_downloads(5000)}
        exp = db.DATA_DIR / "export.json"
        exp.write_text(_json.dumps(out, ensure_ascii=False, indent=2), encoding="utf-8")
        return 200, {"exported": True, "path": str(exp)}

    if path == "/api/rayburst":
        conf = rayburst.read_conf()
        overrides = {k: db.get_setting(k, "") for k in ("aria2_port", "aria2_secret", "aria2_dir")}
        return 200, {"conf": conf, "overrides": overrides,
                     "running": rayburst.is_running() if conf else False}

    if path == "/api/rayburst/tasks":
        return 200, {"tasks": rayburst.task_status()}

    if path == "/api/settings":
        if body:
            for k, v in body.items():
                db.set_setting(k, str(v))
        return 200, {"settings": db.get_settings()}

    if path == "/api/launchd/install":
        return _api_launchd_install(body)

    if path == "/api/launchd/remove":
        r = _launchd("remove")
        db.set_setting("launchd_installed", "0")
        return 200, {"ok": r}

    if path == "/api/launchd/status":
        return 200, {"installed": _launchd_installed()}

    if path == "/api/launchd/menubar/install":
        ok = _launchd_menubar("install")
        db.set_setting("menubar_installed", "1" if ok else "0")
        return 200, {"ok": ok}

    if path == "/api/launchd/menubar/remove":
        ok = _launchd_menubar("remove")
        db.set_setting("menubar_installed", "0")
        return 200, {"ok": ok}

    if path == "/api/launchd/menubar/status":
        return 200, {"installed": _launchd_menubar_installed()}

    return 404, {"error": f"未知接口 {path}"}


_ARCH_TOKENS_RE = re.compile(
    r"(x86[_\-]?x64|x86[_\-]?64|x64|arm64|aarch64|\bFEX\b|\bMAS\b)", re.I)


def pick_download_link(downloads: list[dict], target_version: str) -> dict | None:
    """从详情页的下载列表里挑最匹配目标版本的链接。

    评分: 与目标同版本 (含日期型构建号前缀) > 比目标新 > 其他; 直链优先。
    """
    import re as _re
    from core.versioncmp import compare, is_newer, strip_build_meta

    def ver_of(x: dict) -> str:
        t = _ARCH_TOKENS_RE.sub(" ", x.get("name") or x.get("url") or "")
        m = _re.search(r"(\d+(?:[._]\d+)+)", t)      # 点/下划线分段版本
        if m:
            return m.group(1).replace("_", ".")
        m = _re.search(r"(?<!\d)(\d{5,})(?!\d)", t)  # 日期型构建号 (20261015)
        return m.group(1) if m else ""

    target_cmp = strip_build_meta(target_version)

    def score(x: dict) -> tuple:
        v = ver_of(x)
        direct = rayburst.classify_link(x["url"]) == "rayburst"
        s = 5
        if target_cmp and v:
            if compare(v, target_cmp) == 0:
                s = 100
            # 日期型构建号是目标版本的前缀 (如 20261015 ⊂ 20261015-x86_64-FEX)
            elif len(v) >= 8 and strip_build_meta(target_version).startswith(v):
                s = 95
            elif is_newer(v, target_cmp):
                s = 60
            else:
                s = 10
        if direct:
            s += 3
        return (s, v)

    best, best_key = None, None
    for x in downloads:
        k = score(x)
        if best is None or k > best_key:
            best, best_key = x, k
    return best


def _api_download(body: dict) -> tuple[int, dict]:
    """下载分流: 直链 -> Rayburst RPC; 其他 -> 打开浏览器。"""
    link = (body.get("link") or "").strip()
    site_id = body.get("site_id", "")
    url = body.get("site_url", "")
    watch_id = int(body.get("watch_id") or 0)
    entry = db.get_watch(watch_id) if watch_id else None
    # 没给直链时抓详情页, 按"追踪的目标版本"挑链接
    if not link and site_id and url:
        d = get_detail(site_id, url)
        dls = d.get("downloads") or []
        target = (body.get("version") or (entry or {}).get("last_version") or "").strip()
        pick = pick_download_link(dls, target) if dls else None
        link = pick["url"] if pick else ""
    if not link:
        link = url  # 最终兜底: 打开详情页
    kind = rayburst.classify_link(link) if link else "browser"
    meta = {
        "watch_id": watch_id,
        "app_name": body.get("app_name") or (entry or {}).get("app_name", ""),
        "version": body.get("version") or (entry or {}).get("last_version", ""),
        "site_id": site_id or (entry or {}).get("site_id", ""),
        "site_url": url or (entry or {}).get("site_url", ""),
        "cracker": body.get("cracker") or (entry or {}).get("cracker", ""),
        "link": link,
    }
    if kind == "rayburst" and link:
        ok = rayburst.add_uri([link])
        meta.update(kind="rayburst", status="pushed" if ok else "failed",
                    detail="" if ok else "Rayburst RPC 不可达")
        db.add_download(**meta)
        if not ok:
            return 200, {"mode": "failed", "link": link,
                         "message": "推送 Rayburst 失败, 请确认 Rayburst 正在运行"}
        return 200, {"mode": "rayburst", "link": link, "message": "已推送到 Rayburst"}
    # 浏览器
    _open_in_browser(link)
    meta.update(kind="browser", status="opened", detail="在默认浏览器打开")
    db.add_download(**meta)
    return 200, {"mode": "browser", "link": link, "message": "已在浏览器打开"}


# ---------- launchd ----------

PLIST_PATH = Path.home() / "Library" / "LaunchAgents" / "dev.xzh.blip.plist"
MAIN_PY = Path(__file__).resolve().parent / "main.py"
PYTHON = str(Path(__file__).resolve().parent / ".venv" / "bin" / "python")

PLIST_TMPL = """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>dev.xzh.blip</string>
    <key>ProgramArguments</key>
    <array>
        <string>{python}</string>
        <string>{main}</string>
        <string>--check</string>
        <string>--notify</string>
    </array>
    <key>StartCalendarInterval</key>
    <dict>
        <key>Hour</key><integer>{hour}</integer>
        <key>Minute</key><integer>0</integer>
    </dict>
    <key>StandardOutPath</key><string>{log}</string>
    <key>StandardErrorPath</key><string>{log}</string>
</dict>
</plist>
"""


def _launchd_installed() -> bool:
    r = subprocess.run(["launchctl", "print", f"gui/{_uid()}/dev.xzh.blip"],
                       capture_output=True, text=True)
    return r.returncode == 0


def _uid() -> int:
    import os
    return os.getuid()


def _launchd(action: str, hour: int | None = None) -> bool:
    label = "dev.xzh.blip"
    try:
        subprocess.run(["launchctl", "bootout", f"gui/{_uid()}/{label}"],
                       capture_output=True, text=True)
    except Exception:
        pass
    if action == "remove":
        try:
            PLIST_PATH.unlink(missing_ok=True)
        except Exception:
            pass
        return True
    if action == "install":
        PLIST_PATH.parent.mkdir(parents=True, exist_ok=True)
        log_path = db.LOG_PATH
        PLIST_PATH.write_text(PLIST_TMPL.format(
            python=PYTHON, main=MAIN_PY, hour=hour or 10, log=log_path))
        r = subprocess.run(["launchctl", "bootstrap", f"gui/{_uid()}", str(PLIST_PATH)],
                           capture_output=True, text=True)
        return r.returncode == 0
    return False


def _api_launchd_install(body: dict) -> tuple[int, dict]:
    try:
        hour = int(body.get("hour", 10))
    except (TypeError, ValueError):
        hour = 10
    hour = max(0, min(23, hour))
    ok = _launchd("install", hour)
    db.set_setting("launchd_installed", "1" if ok else "0")
    db.set_setting("check_hour", str(hour))
    return 200, {"ok": ok, "hour": hour, "plist": str(PLIST_PATH)}


# ---------- launchd: 常驻 (SwiftUI app 代理进程) ----------

MENUBAR_PLIST = Path.home() / "Library" / "LaunchAgents" / "dev.xzh.blip.app.plist"
APP_BIN = MAIN_PY.parent / "Blip.app" / "Contents" / "MacOS" / "Blip"

MENUBAR_TMPL = """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>dev.xzh.blip.app</string>
    <key>ProgramArguments</key>
    <array>
        <string>{appbin}</string>
        <string>--agent</string>
    </array>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key>
    <dict>
        <key>SuccessfulExit</key><false/>
    </dict>
    <key>StandardOutPath</key><string>{log}</string>
    <key>StandardErrorPath</key><string>{log}</string>
</dict>
</plist>
"""


def _launchd_menubar_installed() -> bool:
    r = subprocess.run(["launchctl", "print", f"gui/{_uid()}/dev.xzh.blip.app"],
                       capture_output=True, text=True)
    return r.returncode == 0


def _launchd_menubar(action: str) -> bool:
    label = "dev.xzh.blip.app"
    try:
        subprocess.run(["launchctl", "bootout", f"gui/{_uid()}/{label}"],
                       capture_output=True, text=True)
    except Exception:
        pass
    if action == "remove":
        try:
            MENUBAR_PLIST.unlink(missing_ok=True)
        except Exception:
            pass
        return True
    if not APP_BIN.exists():
        return False
    MENUBAR_PLIST.parent.mkdir(parents=True, exist_ok=True)
    MENUBAR_PLIST.write_text(MENUBAR_TMPL.format(appbin=APP_BIN, log=db.LOG_PATH))
    r = subprocess.run(["launchctl", "bootstrap", f"gui/{_uid()}", str(MENUBAR_PLIST)],
                       capture_output=True, text=True)
    return r.returncode == 0


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):  # 静默访问日志
        pass

    # ----- responses -----
    def _json(self, code: int, payload: dict):
        data = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def _file(self, rel: str):
        rel = rel.lstrip("/")
        if rel.startswith("ui/"):
            rel = rel[3:]
        f = (UI_DIR / rel).resolve()
        if not str(f).startswith(str(UI_DIR)) or not f.is_file():
            return self._json(404, {"error": "not found"})
        data = f.read_bytes()
        self.send_response(200)
        self.send_header("Content-Type",
                         MIME.get(f.suffix, "application/octet-stream") + "; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def _icon(self, name: str):
        from core.db import DATA_DIR as DD
        f = (DD / "icons" / Path(name).name).resolve()
        if not str(f).startswith(str(DD / "icons")) or not f.is_file():
            self.send_response(404)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        data = f.read_bytes()
        self.send_response(200)
        self.send_header("Content-Type", "image/png")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "max-age=86400")
        self.end_headers()
        self.wfile.write(data)

    # ----- routes -----
    def do_GET(self):
        u = urlparse(self.path)
        qs = parse_qs(u.query)
        try:
            if u.path.startswith("/api/"):
                code, payload = handle_api(u.path, qs, {})
                self._json(code, payload)
            elif u.path.startswith("/icons/"):
                self._icon(u.path[len("/icons/"):])
            elif u.path in ("/", "/index.html"):
                self._file("index.html")
            else:
                self._file(u.path)
        except Exception as e:
            traceback.print_exc()
            self._json(500, {"error": str(e)})

    def do_POST(self):
        u = urlparse(self.path)
        try:
            length = int(self.headers.get("Content-Length") or 0)
            raw = self.rfile.read(length) if length else b"{}"
            body = json.loads(raw or b"{}")
        except Exception:
            return self._json(400, {"error": "请求体不是合法 JSON"})
        try:
            if u.path.startswith("/api/"):
                code, payload = handle_api(u.path, {}, body)
                self._json(code, payload)
            else:
                self._json(404, {"error": "not found"})
        except Exception as e:
            traceback.print_exc()
            self._json(500, {"error": str(e)})


def serve(port: int = 0) -> tuple[ThreadingHTTPServer, int]:
    db.init_db()
    srv = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    return srv, srv.server_address[1]

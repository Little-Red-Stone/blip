"""声明式站点定义 (YAML) 与 Python 插件的加载、执行。"""
from __future__ import annotations

import html as html_mod
import json
import re
import threading
from pathlib import Path
from typing import Any

import requests
import yaml

from .resolver import Page, resolve_field, _clean_text

SOURCES_DIR = Path(__file__).resolve().parent.parent.parent / "sources"

UA = ("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 "
      "(KHTML, like Gecko) Chrome/124.0 Safari/537.36")

DEFAULT_HEADERS = {
    "User-Agent": UA,
    "Accept-Language": "zh-CN,zh;q=0.9,en;q=0.8,ru;q=0.7",
}


class SourceError(Exception):
    pass


class SourceSite:
    """一个更新源实例 (由 YAML 定义或 Python 插件创建)。

    对外暴露与旧 Site 类相同的接口: id / name / color / search / detail。
    """

    def __init__(self, defn: dict, plugin_obj: Any = None):
        self.defn = defn
        self.id: str = defn.get("id", "")
        self.name: str = defn.get("name", self.id)
        self.color: str = defn.get("color", "#4f8cff")
        self._plugin = plugin_obj
        self._lock = threading.Lock()

    # ---- 搜索 ----

    def search(self, query: str) -> list[dict]:
        if self._plugin is not None:
            return self._normalize(self._plugin.search(query), query)
        return self._normalize(self._search_by_def(query), query)

    def _search_by_def(self, query: str) -> list[dict]:
        sd = self.defn.get("search", {})
        stype = self.defn.get("type", "html")
        url = sd.get("url", "").replace("{query}", requests.utils.quote(query))
        r = requests.get(url, headers={**DEFAULT_HEADERS, **sd.get("headers", {})},
                         timeout=(6, 15))
        r.raise_for_status()
        if "charset=" not in (r.headers.get("Content-Type") or "").lower():
            r.encoding = "utf-8"
        if stype == "json":
            return self._search_json(r, sd)
        return self._search_html(r.text, sd, r.url)

    def _search_html(self, html: str, sd: dict, final_url: str) -> list[dict]:
        page = Page(html, final_url)
        out = []
        for block in page.select(sd.get("item_selector", "")):
            item = {"site": self.id}
            for field, spec in (sd.get("fields") or {}).items():
                item[field] = resolve_field(page, spec, root=block)
            tip_attr = sd.get("tooltip_attr")
            if tip_attr:
                holder = block
                if sd.get("tooltip_host_selector"):
                    holder = block.select_one(sd["tooltip_host_selector"]) or block
                tip_html = holder.get(tip_attr) if hasattr(holder, "get") else ""
                tip_html = tip_html or ""
                if tip_html:
                    # tooltip 内 kv: attr-key / attr-value 配对
                    pairs = self._pairs_from(tip_html)
                    for k, v in pairs.items():
                        if k == "软件名称" and v:
                            item["name"] = v
                        elif k == "软件版本" and v and not item.get("version"):
                            item["version"] = v
                        elif k == "激活方式" and v:
                            item["cracker"] = v
                        elif k == "最近更新" and v:
                            item["date"] = v
                        elif k == "文件大小" and v:
                            item["size"] = v
            out.append(item)
        return out

    @staticmethod
    def _pairs_from(html: str) -> dict[str, str]:
        """从 HTML 片段提取 attr-key/attr-value (或任意 kv span) 配对。"""
        from bs4 import BeautifulSoup
        soup = BeautifulSoup(html, "html.parser")
        pairs: dict[str, str] = {}
        for key_span in soup.find_all(class_=re.compile("attr-key")):
            key = re.sub(r"\s+", " ", key_span.get_text(" ")).strip()
            val_span = key_span.find_next_sibling(class_=re.compile("attr-value"))
            if val_span is None:
                sib = key_span.find_next_sibling()
                val_span = sib if sib else None
            if val_span:
                val = re.sub(r"\s+", " ", val_span.get_text(" ")).strip()
                if key and val:
                    pairs.setdefault(key, val)
        return pairs

    def _search_json(self, resp: requests.Response, sd: dict) -> list[dict]:
        data = resp.json()
        items = data
        for key in (sd.get("list_path") or "").split("."):
            if key:
                items = items[key]
        out = []
        for raw in items[: sd.get("limit", 50)]:
            item = {"site": self.id}
            for field, spec in (sd.get("fields") or {}).items():
                if isinstance(spec, str):
                    item[field] = str(raw.get(spec, "") or "")
                elif isinstance(spec, dict) and "template" in spec:
                    item[field] = spec["template"]
                    for k, v in raw.items():
                        item[field] = item[field].replace("{" + k + "}", str(v))
                    item[field] = item[field].replace("{query}", "")
            out.append(item)
        return out

    # ---- 详情 ----

    def detail(self, url: str) -> dict:
        if self._plugin is not None and hasattr(self._plugin, "detail"):
            return self._normalize_detail(self._plugin.detail(url), url)
        return self._normalize_detail(self._detail_by_def(url), url)

    def _detail_by_def(self, url: str) -> dict:
        dd = self.defn.get("detail", {})
        stype = self.defn.get("type", "html")
        out = {"site": self.id, "url": url, "version": "", "cracker": "",
               "date": "", "downloads": [], "extra": {}}
        r = requests.get(url, headers={**DEFAULT_HEADERS, **dd.get("headers", {})},
                         timeout=(6, 15), allow_redirects=True)
        r.raise_for_status()
        if "charset=" not in (r.headers.get("Content-Type") or "").lower():
            r.encoding = "utf-8"
        html = r.text
        final_url = r.url
        if stype == "json":
            return self._detail_json_strings(html, dd, out)
        page = Page(html, final_url)
        # kv 键值块 (key_map: 源键 -> 字段)
        kv = dd.get("kv") or {}
        if kv.get("block_selector"):
            for block in page.select(kv["block_selector"]):
                keys = block.select(kv.get("key_selector", "span"))
                values = block.select(kv.get("value_selector", "span"))
                if not keys or not values:
                    continue
                key = _clean_text(keys[0].get_text(" "))
                val = _clean_text(values[0].get_text(" "))
                if kv.get("entity_decode"):
                    val = html_mod.unescape(html_mod.unescape(val))
                    key = html_mod.unescape(key)
                target = kv.get("key_map", {}).get(key)
                if not target:
                    continue
                if target == "version" and not out["version"]:
                    out["version"] = val
                elif target == "cracker" and not out["cracker"]:
                    out["cracker"] = val
                elif target == "date" and not out["date"]:
                    out["date"] = val
                elif target == "site_name":
                    out["extra"]["site_name"] = val
                elif target.startswith("extra."):
                    out["extra"][target.split(".", 1)[1]] = val
        # 普通字段
        for field, spec in (dd.get("fields") or {}).items():
            val = resolve_field(page, spec)
            if field == "version" and not out["version"]:
                out["version"] = val
            elif field == "cracker" and not out["cracker"]:
                out["cracker"] = val
            elif field == "date" and not out["date"]:
                out["date"] = val
            elif field.startswith("extra."):
                out["extra"][field.split(".", 1)[1]] = val
        # 页面标题正则提取版本 (macbed: "... v27.6.0 for Mac - ...")
        tr = dd.get("title_regex")
        if tr and not out["version"]:
            tm = re.search(r"<title>([^<]*)</title>", html)
            if tm:
                m = re.search(tr, tm.group(1))
                if m:
                    out["version"] = m.group(1) if m.groups() else m.group(0)
        # 下载链接
        out["downloads"] = self._extract_downloads(html, final_url, dd.get("downloads") or {})
        return out

    def _detail_json_strings(self, html: str, dd: dict, out: dict):
        """从页面内嵌 JSON (如 Nuxt payload) 提取字符串集合。"""
        marker = dd.get("strings_from_script_json", "__NUXT_DATA__")
        m = re.search(r'id="' + marker + r'"[^>]*>(.*?)</script>', html, re.S)
        if not m:
            raise SourceError("页面结构变化 (未找到内嵌 JSON)")
        data = json.loads(m.group(1))
        strs = [x for x in data if isinstance(x, str)]
        downloads, dates = [], []
        exclude = dd.get("downloads", {}).get("exclude_regex", "")
        for s in strs:
            if re.match(r"^20\d\d-\d\d-\d\d", s):
                dates.append(s)
            elif s.startswith("http") and not re.search(
                    r"\.(png|jpe?g|webp|gif|svg|ico|css|js)([?#]|$)", s, re.I):
                host = s.split("/")[2].lower() if "://" in s else ""
                if exclude and re.search(exclude, host + s):
                    continue
                downloads.append({"host": host, "url": s, "name": "", "direct": False})
        dates.sort(reverse=True)
        if dates:
            out["date"] = dates[0]
        out["downloads"] = downloads[: dd.get("downloads", {}).get("limit", 20)]
        for k, v in (dd.get("extra") or {}).items():
            out["extra"][k] = v
        return out

    def _extract_downloads(self, html: str, base_url: str, spec: dict) -> list[dict]:
        page = Page(html, base_url)
        out, seen = [], set()
        selector = spec.get("selector", "a[href]")
        for el in page.select(selector):
            u = el.get("href") or ""
            if not u or u.startswith(("#", "javascript:")):
                continue
            u = page.resolve_url(u)
            if u in seen:
                continue
            name = ""
            if spec.get("name_from_url"):
                from urllib.parse import unquote, urlparse
                parts = [p for p in urlparse(u).path.split("/") if p]
                cand = parts[-2] if (parts and parts[-1].lower() == "file") else (parts[-1] if parts else "")
                cand = unquote(cand).replace("+", " ")
                if cand.lower().endswith(".html"):
                    cand = cand[:-5]
                name = cand
            if spec.get("url_regex") and not re.search(spec["url_regex"], u.lower()):
                continue
            if spec.get("exclude_regex") and re.search(spec["exclude_regex"], u.lower()):
                continue
            # host 覆盖: 从元素内指定 selector 取 host 文案
            host = ""
            if spec.get("host_selector"):
                he = el.select_one(spec["host_selector"])
                if he:
                    host = re.sub(r"\s+", " ", he.get_text(" ")).strip()
            if not host:
                from urllib.parse import urlparse
                host = urlparse(u).netloc
            direct = bool(re.search(r"\.(dmg|zip|pkg|rar|7z|torrent|iso)([?#]|$)", u.lower())) \
                and "mediafire" not in u.lower()
            seen.add(u)
            out.append({"host": host, "url": u, "name": name, "direct": direct})
            if len(out) >= spec.get("limit", 50):
                break
        return out

    # ---- 归一化 ----

    def _normalize(self, results: list[dict], query: str) -> list[dict]:
        out = []
        for r in results:
            r.setdefault("site", self.id)
            r.setdefault("site_name", self.name)
            r.setdefault("site_color", self.color)
            r.setdefault("name", "")
            r.setdefault("version", "")
            r.setdefault("url", "")
            r.setdefault("date", "")
            r.setdefault("cracker", "")
            r.setdefault("icon", "")
            out.append(r)
        return out

    def _normalize_detail(self, d: dict, url: str) -> dict:
        d.setdefault("site", self.id)
        d.setdefault("url", url)
        d.setdefault("version", "")
        d.setdefault("cracker", "")
        d.setdefault("date", "")
        d.setdefault("downloads", [])
        d.setdefault("extra", {})
        return d


# MARK: 加载器

def load_yaml_source(path: Path) -> SourceSite:
    defn = yaml.safe_load(path.read_text(encoding="utf-8"))
    if not isinstance(defn, dict) or not defn.get("id"):
        raise SourceError(f"{path.name}: 缺少 id")
    return SourceSite(defn)


def load_plugin_source(path: Path) -> SourceSite:
    import importlib.util
    spec = importlib.util.spec_from_file_location(path.stem, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    obj = getattr(mod, "Source")()
    defn = {"id": getattr(obj, "id", path.stem), "name": getattr(obj, "name", path.stem),
            "color": getattr(obj, "color", "#4f8cff")}
    return SourceSite(defn, plugin_obj=obj)


def scan_sources(enabled_ids: set[str] | None = None) -> dict[str, SourceSite]:
    """扫描 sources/ 目录, 返回 {id: SourceSite}。"""
    out: dict[str, SourceSite] = {}
    if not SOURCES_DIR.exists():
        SOURCES_DIR.mkdir(parents=True, exist_ok=True)
    for path in sorted(SOURCES_DIR.glob("*.yaml")) + sorted(SOURCES_DIR.glob("*.yml")):
        try:
            site = load_yaml_source(path)
            if enabled_ids is None or site.id in enabled_ids:
                out[site.id] = site
        except Exception as e:
            print(f"[sources] 加载失败 {path.name}: {e}")
    for path in sorted(SOURCES_DIR.glob("*.py")):
        if path.name.startswith("_"):
            continue
        try:
            site = load_plugin_source(path)
            if enabled_ids is None or site.id in enabled_ids:
                out[site.id] = site
        except Exception as e:
            print(f"[sources] 插件加载失败 {path.name}: {e}")
    return out

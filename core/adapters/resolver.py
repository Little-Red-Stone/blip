"""字段值解析管线: 选择器 + 属性 + 变换。

所有站点定义里的字段解析都走这一条管线, 支持:
  selector        CSS 选择器 (BeautifulSoup + soupsieve, 支持 :has)
  attr            text | html | href | src | data-xxx | 任意属性
  absolute        相对 URL 补全为绝对地址
  regex_extract   正则提取第一组 (无组取整匹配)
  regex_replace   {pattern, replacement}
  template        "https://x.com/macapps/{value}" 用提取值填充
  entity_decode   HTML 实体解码 (循环解到稳定, 应对双重转义)
  strip_tags      去标签
  date_max        从文本中提取所有日期取最大
"""
from __future__ import annotations

import html as html_mod
import re
from typing import Any

from bs4 import BeautifulSoup


class Page:
    """已解析的 HTML 页面, 提供选择器查询。"""

    def __init__(self, html: str, base_url: str = ""):
        self.soup = BeautifulSoup(html, "html.parser")
        self.base_url = base_url

    def select(self, selector: str):
        try:
            return self.soup.select(selector)
        except Exception:
            return []

    def resolve_url(self, url: str) -> str:
        from urllib.parse import urljoin
        return urljoin(self.base_url, url) if self.base_url else url


def _clean_text(s: str) -> str:
    return re.sub(r"\s+", " ", s or "").strip()


def _apply_transforms(value: str, spec: dict) -> str:
    """按声明顺序应用文本变换。"""
    if spec.get("entity_decode"):
        for _ in range(3):
            prev = value
            value = html_mod.unescape(value)
            if value == prev:
                break
    if spec.get("strip_tags"):
        value = re.sub(r"<[^>]+>", " ", value)
        value = _clean_text(value)
    if spec.get("regex_extract"):
        m = re.search(spec["regex_extract"], value)
        value = m.group(1) if m and m.groups() else (m.group(0) if m else value)
    rr = spec.get("regex_replace")
    if rr:
        value = re.sub(rr["pattern"], rr.get("replacement", ""), value, flags=re.I)
    if spec.get("date_max"):
        dates = re.findall(r"20\d{2}[-/.]\d{1,2}[-/.]\d{1,2}", value)
        if dates:
            value = max(dates).replace("/", "-")
    if spec.get("template"):
        value = spec["template"].replace("{value}", value)
    if "trim" in spec or True:
        value = value.strip()
    return value


def resolve_field(page: Page, spec: Any, root=None) -> str:
    """从页面 (或指定根元素) 解析一个字段值。"""
    if isinstance(spec, str):
        spec = {"selector": spec, "attr": "text"}
    root = root if root is not None else page.soup
    els = root.select(spec["selector"]) if spec.get("selector") else [root]
    if not els:
        return ""
    el = els[0] if spec.get("first", True) else els[-1]
    attr = spec.get("attr", "text")
    if attr in ("text", None):
        value = el.get_text(" ")
    elif attr == "html":
        value = str(el)
    else:
        value = el.get(attr) or ""
    value = _apply_transforms(value, spec)
    if spec.get("absolute") and value:
        value = page.resolve_url(value)
    return _clean_text(value) if attr in ("text", None) else value.strip()


def resolve_kv_map(page: Page, spec: dict) -> dict:
    """解析 key-value 块 (如 appstorrent 的 info-block)。

    spec: {block_selector, key_selector, value_selector, key_map: {源键: 字段}}
    """
    out: dict[str, str] = {}
    for block in page.select(spec.get("block_selector", "[class*=info-block]")):
        keys = block.select(spec.get("key_selector", "span"))
        values = block.select(spec.get("value_selector", "span"))
        if not keys or not values:
            continue
        key = _clean_text(keys[0].get_text(" "))
        val = _clean_text(values[0].get_text(" "))
        target = spec.get("key_map", {}).get(key)
        if target and target not in out:
            out[target] = val
    return out

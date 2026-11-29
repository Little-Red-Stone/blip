"""站点门面: 所有站点来自 sources/ 目录的适配器 (YAML / Python 插件)。

保留旧接口: SITES / SITE_LIST / get_site / search_all / get_detail / SourceError
"""
from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor, as_completed

from ..adapters.loader import SourceError, scan_sources

__all__ = ["SITES", "SITE_LIST", "get_site", "search_all", "get_detail", "SourceError"]


def _sources(enabled=None):
    return scan_sources(enabled)


def get_site(site_id: str):
    return _sources().get(site_id)


def site_list() -> list[dict]:
    return [{"id": s.id, "name": s.name, "color": s.color} for s in _sources().values()]


class _SiteMap:
    """动态站点映射 (兼容旧 SITES[...] 用法)。"""

    def keys(self):
        return _sources().keys()

    def get(self, site_id):
        return _sources().get(site_id)

    def items(self):
        return _sources().items()

    def values(self):
        return _sources().values()

    def __contains__(self, site_id):
        return site_id in _sources()

    def __getitem__(self, site_id):
        s = _sources().get(site_id)
        if s is None:
            raise SourceError(f"未知站点: {site_id}")
        return s

    def __iter__(self):
        return iter(_sources())


SITES = _SiteMap()


def search_all(query: str, enabled: list[str] | None = None,
               timeout: float = 25.0) -> dict[str, dict]:
    """并发搜索所有(或指定)源。返回 {site_id: {ok, results, error}}。"""
    sources = _sources(enabled)
    out: dict[str, dict] = {}
    if not sources:
        return out
    with ThreadPoolExecutor(max_workers=max(1, len(sources))) as ex:
        futs = {ex.submit(s.search, query): sid for sid, s in sources.items()}
        for fut in as_completed(futs, timeout=timeout):
            sid = futs[fut]
            try:
                out[sid] = {"ok": True, "results": fut.result(timeout=0.2), "error": None}
            except Exception as e:
                out[sid] = {"ok": False, "results": [], "error": str(e)[:200]}
    for sid in sources:
        out.setdefault(sid, {"ok": False, "results": [], "error": "超时"})
    return out


def get_detail(site_id: str, url: str) -> dict:
    s = get_site(site_id)
    if not s:
        raise SourceError(f"未知站点: {site_id}")
    return s.detail(url)

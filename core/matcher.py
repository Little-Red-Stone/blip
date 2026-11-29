"""安装应用名与站点条目名的模糊匹配。"""
from __future__ import annotations

import difflib
import re
from typing import Iterable

_NOISE_WORDS = {
    "for", "mac", "os", "x", "app", "the", "pro", "lite", "hd",
    "破解版", "破解", "中文版", "版", "Mac版",
}
_YEAR_RE = re.compile(r"\b(19|20)\d{2}\b")
_VER_RE = re.compile(r"\b[vV]?\d+(\.\d+)+\b")
_SYMBOL_RE = re.compile(r"[™®©\[\]()【】·.:：!！?？,'\"\-_+/]")


def normalize(name: str) -> str:
    """归一化名字，去掉年份/版本/修饰词，便于匹配。"""
    s = name or ""
    s = _VER_RE.sub(" ", s)
    s = _YEAR_RE.sub(" ", s)
    s = _SYMBOL_RE.sub(" ", s)
    tokens = [t for t in s.lower().split() if t and t not in {w.lower() for w in _NOISE_WORDS}]
    return " ".join(tokens).strip()


def _tokens(s: str) -> set[str]:
    return set(s.split())


def score(query: str, candidate: str) -> float:
    """0~1 相似度。归一化序列相似 + 分词 Jaccard + 包含关系加权。"""
    nq, nc = normalize(query), normalize(candidate)
    if not nq or not nc:
        return 0.0
    ratio = difflib.SequenceMatcher(None, nq, nc).ratio()
    tq, tc = _tokens(nq), _tokens(nc)
    jac = len(tq & tc) / len(tq | tc) if tq | tc else 0.0
    contains = 0.0
    if nq in nc or nc in nq:
        contains = 0.15
    # 完全相等直接满分
    exact = 1.0 if nq == nc else 0.0
    return min(1.0, exact or (0.55 * ratio + 0.30 * jac + contains))


def best_match(query: str, candidates: Iterable[dict], key: str = "name",
               threshold: float = 0.45) -> dict | None:
    """返回得分最高的候选（带 _score 字段），低于阈值返回 None。"""
    best, best_s = None, 0.0
    for c in candidates:
        s = score(query, str(c.get(key, "")))
        if s > best_s:
            best, best_s = c, s
    if best is None or best_s < threshold:
        return None
    out = dict(best)
    out["_score"] = round(best_s, 3)
    return out


def ranked(query: str, candidates: list[dict], key: str = "name") -> list[dict]:
    """全部候选按相似度降序，带 _score。"""
    out = []
    for c in candidates:
        c = dict(c)
        c["_score"] = round(score(query, str(c.get(key, ""))), 3)
        out.append(c)
    out.sort(key=lambda x: -x["_score"])
    return out

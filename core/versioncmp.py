"""版本号解析与比较。"""
from __future__ import annotations

import re

_SPLIT_RE = re.compile(r"[._\-+/:：\s]+")
_NUM_RE = re.compile(r"^\d+$")

# 版本串里的架构/平台标记, 只标识构建平台, 不代表更新程度
_ARCH_SUFFIX_RE = re.compile(
    r"[-_+\s]?"
    r"(x86[_\-]?x64|x86[_\-]?64|x64|arm64|aarch64|arm(?![a-z])|intel|universal"
    r"|fex|mas|applesilicon|silicon)\b",
    re.I,
)


def strip_build_meta(version: str | None) -> str:
    """去掉版本串中的架构/平台标记。

    "20261015-x86_64-FEX" -> "20261015"
    "27.6.0-ARM"          -> "27.6.0"
    "7.0.0b43"            -> "7.0.0b43"  (beta 后缀保留, 它代表更新)
    """
    if not version:
        return ""
    v = _ARCH_SUFFIX_RE.sub("", version)
    return re.sub(r"[-_+\s]+$", "", v).strip()


def parse(version: str | None):
    """把版本字符串解析成可比较的元组。

    "v27.6.0" -> (27, 6, 0)
    "7.0.0b43" -> (7, 0, 0, "b43")
    "2025.3"   -> (2025, 3)
    解析失败返回 ()。
    """
    if not version:
        return ()
    v = version.strip().lower()
    v = re.sub(r"^[vr]\s*", "", v)  # 去掉 v / r 前缀
    parts: list = []
    for seg in _SPLIT_RE.split(v):
        if not seg:
            continue
        # 段内可能带字母尾巴: 0b43 / 0rc1 / 27beta
        m = re.match(r"^(\d+)([a-z].*)?$", seg)
        if m:
            parts.append(int(m.group(1)))
            if m.group(2):
                parts.append(m.group(2))
        elif _NUM_RE.match(seg):
            parts.append(int(seg))
        elif re.match(r"^[a-z]", seg):
            parts.append(seg)
        # 忽略 "beta"/"final" 这类纯词? 保留首字母段即可
    return tuple(parts)


def _cmp_item(a, b) -> int:
    # None = 段不存在:
    #   对数字段 → 相等 (27.6 == 27.6.0)
    #   对字母段 → 不存在算旧 (7.0.0 < 7.0.0b43)
    if a is None and b is None:
        return 0
    if a is None:
        return 0 if isinstance(b, int) else -1
    if b is None:
        return 0 if isinstance(a, int) else 1
    a_num, b_num = isinstance(a, int), isinstance(b, int)
    if a_num and b_num:
        return (a > b) - (a < b)
    if a_num:
        return 1   # 数字 > 字母段
    if b_num:
        return -1
    return (a > b) - (a < b)


def compare(v1: str | None, v2: str | None) -> int:
    """返回 -1 / 0 / 1。短版本号缺的段按 0 补。"""
    t1, t2 = parse(v1), parse(v2)
    if not t1 and not t2:
        return 0
    if not t1:
        return -1
    if not t2:
        return 1
    n = max(len(t1), len(t2))

    def pad(t):
        return list(t) + [None] * (n - len(t))

    t1p, t2p = pad(t1), pad(t2)
    for a, b in zip(t1p, t2p):
        c = _cmp_item(a, b)
        if c:
            return c
    return 0


def is_newer(candidate: str | None, current: str | None) -> bool:
    """candidate 比 current 新则 True。无法解析时 False。"""
    if not candidate:
        return False
    return compare(candidate, current) > 0

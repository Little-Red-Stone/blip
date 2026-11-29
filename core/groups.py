"""破解组(RG)名称归一化与比较。

appstorrent: "K'ed by boringman" / "Monter Group"
macked:      "破解"(无组信息) / 具体工具名
digit77/macbed: 无字段
"""
from __future__ import annotations

import re

_STRIP_RES = [
    r"k'?ed\s+by",
    r"k-ed\s+by",
    r"crack(ed)?\s+by",
    r"крякнуто\s+|кряк\s+|взломано\s+",
    r"репак(ed)?\s+by|repack(ed)?\s+by",
    r"activation\s+tool",
    r"破解|激活|补丁|注册机",
]


def norm_group(s: str | None) -> str:
    """归一化出组名标识; 提取不出(如笼统的"破解")返回 ''。"""
    s = (s or "").strip().lower()
    if not s:
        return ""
    for pat in _STRIP_RES:
        s = re.sub(pat, " ", s, flags=re.I)
    s = re.sub(r"\b(group|teams?|rus|mac)\b", " ", s)
    s = re.sub(r"[^\w\s]+", " ", s)
    s = re.sub(r"\s+", " ", s).strip()
    # 单纯"cracked"/"patcher"之类视为无信息
    if s in ("", "cracked", "crack", "patch", "patcher", "tnt village"):
        return "" if s in ("", "cracked", "crack") else s
    return s


def same_group(a: str | None, b: str | None) -> bool | None:
    """True 同组 / False 不同组 / None 信息不足。"""
    na, nb = norm_group(a), norm_group(b)
    if not na or not nb:
        return None
    return na == nb or na in nb or nb in na

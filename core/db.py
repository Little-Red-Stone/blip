"""SQLite 持久层: 追踪列表 / 下载记录 / 设置 / 版本历史。

注意: `with sqlite3.connect()` 只管理事务, 不关闭连接 —— 必须显式 close(),
否则每个请求泄漏 2 个文件描述符 (db + wal), 耗尽 FD 限额后整个服务瘫痪。
"""
from __future__ import annotations

import json
import sqlite3
import time
from contextlib import closing
from pathlib import Path

DATA_DIR = Path.home() / "Library" / "Application Support" / "Blip"
DB_PATH = DATA_DIR / "blip.sqlite3"

_SCHEMA = """
CREATE TABLE IF NOT EXISTS watchlist (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  app_name TEXT NOT NULL,
  app_path TEXT DEFAULT '',
  bundle_id TEXT DEFAULT '',
  installed_version TEXT DEFAULT '',
  site_id TEXT DEFAULT '',
  site_name TEXT DEFAULT '',
  site_url TEXT DEFAULT '',
  cracker TEXT DEFAULT '',
  last_version TEXT DEFAULT '',
  last_checked TEXT DEFAULT '',
  status TEXT DEFAULT 'unbound',   -- unbound | ok | update | error | missing
  error TEXT DEFAULT '',
  notes TEXT DEFAULT '',
  last_cracker TEXT DEFAULT '',
  group_match TEXT DEFAULT '',     -- same | diff | ''(未知)
  group_note TEXT DEFAULT '',
  created_at TEXT DEFAULT (datetime('now','localtime'))
);
CREATE TABLE IF NOT EXISTS downloads (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  watch_id INTEGER DEFAULT 0,
  app_name TEXT DEFAULT '',
  version TEXT DEFAULT '',
  site_id TEXT DEFAULT '',
  site_url TEXT DEFAULT '',
  cracker TEXT DEFAULT '',
  link TEXT DEFAULT '',
  kind TEXT DEFAULT '',            -- rayburst | browser
  status TEXT DEFAULT '',          -- pushed | opened | failed
  detail TEXT DEFAULT '',
  created_at TEXT DEFAULT (datetime('now','localtime'))
);
CREATE TABLE IF NOT EXISTS vhistory (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  watch_id INTEGER NOT NULL,
  version TEXT NOT NULL,
  cracker TEXT DEFAULT '',
  seen_at TEXT DEFAULT (datetime('now','localtime'))
);
CREATE TABLE IF NOT EXISTS settings (
  key TEXT PRIMARY KEY,
  value TEXT
);
"""


def _conn() -> sqlite3.Connection:
    DATA_DIR.mkdir(parents=True, exist_ok=True)
    c = sqlite3.connect(DB_PATH, timeout=10)
    c.row_factory = sqlite3.Row
    c.execute("PRAGMA journal_mode=WAL")
    return c


def init_db():
    with closing(_conn()) as c:
        c.executescript(_SCHEMA)
        _migrate(c)


def _migrate(c: sqlite3.Connection):
    """给老库补新列。"""
    cols = {r["name"] for r in c.execute("PRAGMA table_info(watchlist)")}
    for col, typ in (("last_cracker", "TEXT DEFAULT ''"),
                     ("group_match", "TEXT DEFAULT ''"),   # same | diff | ''(未知)
                     ("group_note", "TEXT DEFAULT ''")):
        if col not in cols:
            c.execute(f"ALTER TABLE watchlist ADD COLUMN {col} {typ}")


# ---------- watchlist ----------

def add_watch(app: dict, site_id: str, site_name: str, site_url: str, cracker: str) -> int:
    with closing(_conn()) as c, c:
        cur = c.execute(
            "INSERT INTO watchlist (app_name, app_path, bundle_id, installed_version,"
            " site_id, site_name, site_url, cracker, status)"
            " VALUES (?,?,?,?,?,?,?,?, 'ok')",
            (app.get("name", ""), app.get("path", ""), app.get("bundle_id", ""),
             app.get("version", ""), site_id, site_name, site_url, cracker))
        wid = cur.lastrowid
        first_ver = app.get("version", "")
        if first_ver:
            c.execute("INSERT INTO vhistory (watch_id, version, cracker) VALUES (?,?,?)",
                      (wid, first_ver, cracker))
        return wid


def remove_watch(wid: int):
    with closing(_conn()) as c, c:
        c.execute("DELETE FROM watchlist WHERE id=?", (wid,))
        c.execute("DELETE FROM vhistory WHERE watch_id=?", (wid,))


def get_watch(wid: int) -> dict | None:
    with closing(_conn()) as c:
        r = c.execute("SELECT * FROM watchlist WHERE id=?", (wid,)).fetchone()
        return dict(r) if r else None


def list_watch() -> list[dict]:
    with closing(_conn()) as c:
        return [dict(r) for r in c.execute(
            "SELECT * FROM watchlist ORDER BY"
            " CASE status WHEN 'update' THEN 0 WHEN 'error' THEN 1 ELSE 2 END,"
            " app_name COLLATE NOCASE")]


def update_watch(wid: int, **fields):
    if not fields:
        return
    keys = ",".join(f"{k}=?" for k in fields)
    with closing(_conn()) as c, c:
        c.execute(f"UPDATE watchlist SET {keys} WHERE id=?", (*fields.values(), wid))


def record_version_seen(wid: int, version: str, cracker: str = ""):
    """新版本出现时写入历史(去重)。"""
    if not version:
        return
    with closing(_conn()) as c, c:
        dup = c.execute("SELECT 1 FROM vhistory WHERE watch_id=? AND version=?",
                        (wid, version)).fetchone()
        if not dup:
            c.execute("INSERT INTO vhistory (watch_id, version, cracker) VALUES (?,?,?)",
                      (wid, version, cracker))


def version_history(wid: int) -> list[dict]:
    with closing(_conn()) as c:
        return [dict(r) for r in c.execute(
            "SELECT * FROM vhistory WHERE watch_id=? ORDER BY id DESC", (wid,))]


# ---------- downloads ----------

def add_download(**kw) -> int:
    cols = ("watch_id", "app_name", "version", "site_id", "site_url",
            "cracker", "link", "kind", "status", "detail")
    vals = [kw.get(k, "") for k in cols]
    with closing(_conn()) as c, c:
        cur = c.execute(
            f"INSERT INTO downloads ({','.join(cols)}) VALUES ({','.join('?'*len(cols))})",
            vals)
        return cur.lastrowid


def list_downloads(limit: int = 200) -> list[dict]:
    with closing(_conn()) as c:
        return [dict(r) for r in c.execute(
            "SELECT * FROM downloads ORDER BY id DESC LIMIT ?", (limit,))]


# ---------- settings ----------

DEFAULTS = {
    "check_hour": "10",
    "notify": "1",
    "enabled_sites": json.dumps([]),
    "launchd_installed": "0",
    "ai_provider": "api",            # api | opencode
    "ai_base_url": "https://api.openai.com/v1",
    "ai_model": "gpt-4o-mini",
    "ai_key": "",
    "aria2_port": "",
    "aria2_secret": "",
    "aria2_dir": "",
}


def get_setting(key: str, default: str = "") -> str:
    with closing(_conn()) as c:
        r = c.execute("SELECT value FROM settings WHERE key=?", (key,)).fetchone()
    if r is not None:
        return r["value"]
    return DEFAULTS.get(key, default)


def set_setting(key: str, value: str):
    with closing(_conn()) as c, c:
        c.execute("INSERT INTO settings (key,value) VALUES (?,?)"
                  " ON CONFLICT(key) DO UPDATE SET value=excluded.value", (key, value))


def get_settings() -> dict:
    out = dict(DEFAULTS)
    with closing(_conn()) as c:
        for r in c.execute("SELECT key,value FROM settings"):
            out[r["key"]] = r["value"]
    return out


# ---------- log ----------

LOG_PATH = DATA_DIR / "check.log"


def log(msg: str):
    line = f"[{time.strftime('%Y-%m-%d %H:%M:%S')}] {msg}\n"
    try:
        DATA_DIR.mkdir(parents=True, exist_ok=True)
        with open(LOG_PATH, "a", encoding="utf-8") as f:
            f.write(line)
    except Exception:
        pass

#!/usr/bin/env python3
"""Blip 后台守护进程 (供 SwiftUI 前端调用)。

用法:
  python main.py              启动守护进程 (HTTP 服务, 前台)
  python main.py --check      只跑一次更新检查 (供 launchd/命令行)
  python main.py --check --notify   检查完弹 macOS 通知
  python main.py --serve 8765       指定端口 (调试)

前端是 Blip.app (SwiftUI), 通过 127.0.0.1:<port> 的 HTTP API 通信。
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from core import checker, db  # noqa: E402

PREFERRED_PORT = 51775


def run_daemon():
    db.init_db()
    import server as srv_mod
    port_file = Path.home() / "Library" / "Application Support" / "Blip" / "server.port"
    try:
        srv, port = srv_mod.serve(PREFERRED_PORT)
    except OSError:
        # 端口被占: 若已有健康实例则退出, 否则换随机端口
        import requests
        try:
            requests.get(f"http://127.0.0.1:{PREFERRED_PORT}/api/sites", timeout=1.5)
            print("已有 Blip 实例在运行, 退出")
            return
        except Exception:
            srv, port = srv_mod.serve(0)
    port_file.parent.mkdir(parents=True, exist_ok=True)
    port_file.write_text(str(port))
    db.log(f"守护进程启动, 端口 {port}")
    print(f"Blip 守护进程: http://127.0.0.1:{port}")
    srv.serve_forever()


def run_check(notify: bool = False) -> int:
    db.init_db()
    db.log("---- 手动/定时更新检查开始 ----")
    results = checker.check_all()
    updates = checker.collect_updates()
    for r in sorted(results, key=lambda x: str(x.get("app_name", ""))):
        status = {"update": "有更新", "ok": "最新", "error": "出错",
                  "missing": "应用缺失", "unbound": "未绑定"}.get(r.get("status"), r.get("status"))
        line = f"{r.get('app_name','?'):30s} {status}"
        if r.get("status") == "update":
            line += f"  -> {r.get('last_version','')}"
        if r.get("error"):
            line += f"  ({r['error'][:60]})"
        print(line)
        db.log(line)
    db.log(f"检查完成, {len(updates)} 个应用有更新")
    if notify:
        checker.notify(updates)
    print(f"共 {len(updates)} 个应用有更新")
    return len(updates)


def main():
    ap = argparse.ArgumentParser(description="Blip 后台守护进程")
    ap.add_argument("--check", action="store_true", help="只跑一次更新检查")
    ap.add_argument("--notify", action="store_true", help="检查后弹 macOS 通知")
    ap.add_argument("--daemon", action="store_true", help="启动守护进程 (默认行为, 同无参数)")
    ap.add_argument("--serve", metavar="PORT", type=int, help="指定端口启动服务")
    args = ap.parse_args()

    if args.check:
        run_check(args.notify)
        return
    if args.serve is not None:
        from server import serve
        srv, real_port = serve(args.serve)
        print(f"http://127.0.0.1:{real_port}")
        srv.serve_forever()
        return
    run_daemon()


if __name__ == "__main__":
    main()

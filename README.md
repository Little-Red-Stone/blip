<div align="center">

# Blip

**Native macOS menu-bar app that watches your own software update sources.**

原生 macOS 菜单栏应用 —— 盯住你自己的软件更新源，新版本冒头即刻知晓。

`SwiftUI` · `Python daemon` · `aria2/Rayburst 集成` · `可插拔更新源` · `AI 生成适配器`

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/macOS-13%2B-black?logo=apple)](https://github.com/Little-Red-Stone/blip)
[![Release](https://img.shields.io/github/v/release/Little-Red-Stone/blip)](https://github.com/Little-Red-Stone/blip/releases)

</div>

---

## 这是什么

Blip 是一个常驻菜单栏的原生 macOS 应用：它按你定义的**更新源**并发检查已安装软件的版本，
把新版本一目了然地列出来，下载一步直达你的下载器或浏览器。

> **免责声明 / Disclaimer**
> Blip 是一个通用的版本追踪工具，**不内置、不分发任何更新源或内容**。所有更新源适配器均由用户自行添加，
> 使用者应确保其用法符合当地法律法规及目标网站的服务条款。
> Blip is a general-purpose version tracker. It ships with **no sources bundled** — users add their own.

## 界面

| 追踪列表 | 已装应用 |
|---|---|
| ![watch](docs/screenshots/watch.png) | ![apps](docs/screenshots/apps.png) |
| **搜索下载** | **下载记录** |
| ![search](docs/screenshots/search.png) | ![history](docs/screenshots/history.png) |

## 功能

- **原生体验** — SwiftUI 编写：菜单栏常驻、原生侧栏/卡片/工具栏、⌘R 检查、关窗即缩回菜单栏
- **多源并发搜索** — 一个关键词同时查所有已启用的源，结果按站点分组
- **智能版本比对** — 语义化版本解析；自动忽略 `x86_64` / `ARM` / `FEX` 等构建元数据，避免误报
- **同构建者优先** — 优先推荐同一构建者/组织的更新；新版来自其他构建者时在列表和通知中明确提醒
- **下载分流** — 直链（`.dmg` / `.zip` / magnet…）推送到 Rayburst 或任意 aria2（RPC）；网盘页 / 短链 / 需登录的自动转浏览器
- **下载留档** — 每次下载记录来源、构建者、版本、时间，可导出 JSON
- **可插拔更新源** — 声明式 YAML / JSON API / Python 插件三种适配器格式（[格式文档](docs/adapter-format.md)）
- **AI 生成适配器** — 内置向导：输入站点地址，由你配置的 OpenAI 兼容 API 分析页面并生成适配器草稿，自动试搜验证
- **定时检查** — 每日定时（launchd）+ 系统通知；状态栏一键手动检查

## 系统要求

- macOS 13 及以上，Apple Silicon（构建脚本默认 `arm64-apple-macos13.0`；Intel 需自行修改 target）
- Python 3.11+（后台守护进程）
- Xcode **Command Line Tools**（仅编译用，不需要完整 Xcode）：`xcode-select --install`
- 可选：[Rayburst](https://github.com/) 或任意开启 RPC 的 aria2，用于直链下载

## 快速开始

```bash
git clone https://github.com/Little-Red-Stone/blip.git && cd blip

# 1. 后台依赖
python3 -m venv .venv
.venv/bin/pip install requests pyyaml beautifulsoup4

# 2. 编译前端并组装 Blip.app
./build_app.sh

# 3. 启动 (Blip.app 需留在仓库目录内 —— 它通过同级的 main.py 找到守护进程)
open Blip.app
```

> 不想安装 Swift 工具链？到 [Releases](https://github.com/Little-Red-Stone/blip/releases) 下载预编译的
> `Blip.app`，放进 clone 好的仓库目录替换即可，其余步骤相同。

首次启动：菜单栏出现雷达图标 → 「打开主窗口」→ 设置中添加你的第一个更新源。
守护进程会随应用自动启动；「开机自启」与「每日定时检查」可在设置中一键开启。

## 添加更新源

三种方式（[完整格式文档](docs/adapter-format.md)）：

1. **YAML 模板** — 声明式定义：搜索 URL + CSS 选择器 + 字段映射，几行搞定一个站
2. **AI 向导** — 设置 → 「AI 添加源…」→ 输入站点 URL，由你配置的 OpenAI 兼容 API（任何厂商或本地模型均可）分析生成，预览编辑后保存
3. **Python 插件** — `sources/*.py` 实现两个函数，任意逻辑都能接

适配器文件保存在本地 `sources/` 目录，已被 `.gitignore` 排除 —— 不入库、不上传，完全由你掌控。
社区分享源就是分享一个 YAML 文件。

## 架构

```
Blip.app (SwiftUI: 菜单栏 + 主窗口 + 设置)
   │  HTTP 127.0.0.1:<port>
   ▼
Python daemon (更新源引擎 / 检查编排 / SQLite / 下载器 RPC)
   │
   ├── sources/*.yaml | *.py    ← 你的更新源 (本地, gitignore)
   ├── ~/Library/Application Support/Blip/   (数据库 / 图标缓存 / 日志)
   └── launchd: 每日定时检查
```

## 目录结构

```
App/                  SwiftUI 前端源码
core/
  adapters/           更新源引擎 (声明式解析 / JSON / 插件加载)
  sites/              引擎门面 (统一 search/detail 接口)
  checker.py          检查编排 (搜索→匹配→构建者优先→版本比对)
  versioncmp.py       版本比较 (含构建元数据剥离)
  matcher.py          名称模糊匹配
  groups.py           构建者分组归一化
  rayburst.py         aria2 RPC 集成 + 直链/网页分流
  scanner.py          本机应用扫描
  icons.py            应用图标提取
  db.py               SQLite (追踪 / 下载记录 / 设置 / 版本历史)
docs/                 适配器格式文档 + 界面截图
sources/              你的更新源 (gitignore, 附 example.yaml)
build_app.sh          编译 + 组装 Blip.app
```

## 已知限制

- 应用未签名：首次打开需右键 → 「打开」，或 `xattr -cr Blip.app`
- `Blip.app` 必须位于仓库目录内运行（依赖同级的 `.venv` 与 `main.py`）
- 预编译包仅提供 Apple Silicon 版本
- AI 向导的生成质量取决于所用模型，生成后请检查试搜结果再保存

## 隐私

- 所有数据（追踪记录、下载历史、API Key）仅保存在本机 `~/Library/Application Support/Blip/`
- 不包含任何遥测或统计；除你配置的 AI 接口外，不向任何第三方发送数据

## English

**Blip** is a native macOS menu-bar app that tracks software updates across user-defined sources.
It ships with **no sources** — you add your own via declarative YAML adapters, JSON APIs, or Python plugins,
or let the built-in wizard generate one with any OpenAI-compatible API.

Highlights: concurrent multi-source search · semantic version comparison that ignores build metadata
(`x86_64`/`ARM`/…) · prefers updates from the same builder and warns otherwise · pushes direct links to
Rayburst / any aria2 via RPC and opens everything else in the browser · daily scheduled checks with notifications.

Requirements: macOS 13+, Apple Silicon, Python 3.11+, Xcode Command Line Tools (to build).
See [Quick Start](#快速开始) above — the UI is currently Chinese-only.

## License

[MIT](LICENSE)

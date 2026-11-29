<div align="center">

# Blip

**Native macOS app for tracking software updates across your own update sources.**

原生 macOS 应用 —— 盯住你自己的软件更新源，新版本冒头即刻知晓。

`SwiftUI` · `Python daemon` · `Rayburst/aria2 集成` · `可插拔更新源`

</div>

---

## 这是什么

Blip 是一个原生 macOS 菜单栏应用：它按你定义的**更新源**（网站适配器）并发检查软件版本，
把新版本一目了然地列出来，下载一步直达你的下载器或浏览器。

> **免责声明 / Disclaimer**: Blip 本身是一个通用的版本追踪工具，**不内置、不分发任何更新源或内容**。
> 所有更新源适配器均由用户自行添加，用户应确保其使用方式符合当地法律法规及目标网站的服务条款。
> Blip is a general-purpose version tracker. It ships with **no sources bundled** — users add their own.

## 功能

- **原生体验** — SwiftUI 编写：菜单栏常驻（MenuBarExtra）、原生侧栏/卡片/工具栏、⌘R 快捷键
- **多源并发搜索** — 一个关键词同时查所有已添加的源
- **智能版本比对** — 语义化版本解析，自动忽略架构后缀（`x86_64`/`ARM`/`FEX`）等构建元数据
- **下载分流** — 直链推送 [Rayburst](https://github.com/) (aria2 RPC) 等下载器；网页/短链自动转浏览器
- **可插拔更新源** — 声明式 YAML / JSON API / Python 插件三种适配器格式（[格式文档](docs/adapter-format.md)）
- **AI 生成适配器** — 内置向导调用本机 [opencode CLI](https://opencode.ai) 分析目标站点，自动产出适配器草稿
- **下载留档** — 每次下载记录出处/版本/时间线，可导出 JSON
- **定时检查** — launchd 每日定时 + 系统通知

## 界面

深色卡片式设计 (Linear/Raycast 风)。

| 追踪列表 | 搜索下载 |
|---|---|
| ![watch](docs/screenshots/watch.png) | ![search](docs/screenshots/search.png) |

## 系统要求

- macOS 13+ (Liquid Glass/26+ 特性自动降级)
- Python 3.11+ (后台守护进程)
- 可选: [Rayburst](https://rayburst.app) 或任意 aria2 (带 RPC) 用于直链下载

## 快速开始

```bash
git clone https://github.com/<you>/blip.git && cd blip

# 后台依赖
python3 -m venv .venv
.venv/bin/pip install requests pyyaml beautifulsoup4

# 编译前端 + 组装 Blip.app
./build_app.sh

open Blip.app
```

首次启动：菜单栏出现雷达图标 → 「打开主窗口」→ 设置里添加你的第一个更新源。

## 添加更新源

三种方式（[完整文档](docs/adapter-format.md)）：

1. **YAML 模板** — 声明式定义：搜索 URL + CSS 选择器，几行搞定一个站
2. **AI 向导** — 设置 → 「AI 添加源…」→ 输入站点 URL，本机 opencode 自动分析生成适配器草稿
3. **Python 插件** — `sources/*.py` 实现两个函数，任意逻辑都能接

适配器文件保存在本地 `sources/` 目录，不入库、不分享，完全由你掌控。

## 架构

```
Blip.app (SwiftUI 前端)
   │  HTTP 127.0.0.1:51775
   ▼
Python daemon (sources 引擎 / 检查编排 / SQLite / 下载器 RPC)
   │
   ├── sources/*.yaml|py   ← 你的更新源 (gitignore)
   └── launchd 定时检查
```

## 目录结构

```
App/                 SwiftUI 前端源码
core/
  adapters/          更新源引擎 (声明式解析/JSON/插件加载)
  sites/             引擎门面 (兼容接口)
  checker.py         检查编排 (搜索→匹配→版本比对)
  versioncmp.py      版本比较
  matcher.py         名称模糊匹配
  groups.py          构建者分组归一化
  rayburst.py        aria2 RPC 集成
  scanner.py         本机应用扫描
  icons.py           应用图标提取
  db.py              SQLite
docs/                适配器格式文档
sources/             你的更新源 (gitignore, 附 example.yaml)
build_app.sh         编译 + 组装 .app
```

## License

[MIT](LICENSE)

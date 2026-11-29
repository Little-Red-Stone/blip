# sources/ 目录 — 更新源适配器

此目录存放你的更新源适配器文件, **默认已被 .gitignore 排除, 不会提交到仓库**。

- `*.yaml` / `*.yml` — 声明式站点定义, 格式见 `docs/adapter-format.md`
- `*.py` — Python 插件 (定义 `id/name/color` 与 `search(query)/detail(url)`)
- `example.yaml` — 一个无害的示例模板, 可复制修改

在应用「设置 → 更新源」里也可以直接添加 (粘贴 YAML 或用 AI 向导生成)。

社区分享: 把 YAML 文件发给朋友, 或放到你自己的 gist 供他人下载。

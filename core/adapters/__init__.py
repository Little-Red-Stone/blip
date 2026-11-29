"""更新源适配器: 声明式 YAML 定义 + Python 插件。

sources/ 目录结构:
  sources/*.yaml   声明式站点定义 (见 docs/adapter-format.md)
  sources/*.py     Python 插件 (定义 Source 类)
  sources/README.md

引擎把每个源加载成 Site 兼容对象 (search/detail), 与 checker 无缝对接。
"""

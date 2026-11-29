# 更新源适配器格式 (Adapter Format)

Blip 的更新源 (site adapter) 用 YAML 或 Python 插件声明, 放在本目录:

```
sources/
  my-site.yaml    # 声明式定义
  another.py      # Python 插件
```

> 本目录下的真实适配器文件已在 .gitignore 中排除, 不会被提交到仓库。

## 声明式 YAML

```yaml
id: my-site                 # 唯一标识 (小写字母数字连字符)
name: My Site               # 显示名
color: "#4f8cff"            # 站点主题色
type: html                  # html | json

search:
  url: "https://example.com/search?q={query}"   # {query} 为关键词占位
  item_selector: "article.item"                 # 每个结果条目的重复容器 (CSS)
  fields:
    name:    { selector: "h3 a", attr: text }
    url:     { selector: "h3 a", attr: href, absolute: true }
    version: { selector: ".ver", attr: text }
    icon:    { selector: "img", attr: src, absolute: true }
    date:    { selector: "time", attr: datetime }
    cracker: { selector: ".author", attr: text }

detail:
  title_regex: 'v(\d[\w.\-]*)'              # 可选: 从页面 <title> 提取版本
  kv:                                        # 可选: 键值对型详情 (版本/作者等)
    block_selector: "div.info-block"
    key_selector: "span.key"
    value_selector: "span.value"
    key_map:
      "Version": version
      "Author": cracker
  downloads:
    selector: "a[href]"
    url_regex: "\\.(dmg|zip|pkg|torrent)([?#]|$)"
    exclude_regex: "optional-exclude"
    name_from_url: true
    limit: 30
```

### 字段选项

| 选项 | 说明 |
|---|---|
| `selector` | CSS 选择器 (支持 `:has()`); 在条目/详情块内查询; 留空用容器自身 |
| `attr` | `text` / `html` / `href` / `src` / `datetime` / 任意属性名 (`data-*` 等) |
| `absolute` | 相对 URL 自动补全 |
| `first` | 默认取第一个匹配; `false` 取最后一个 |
| `entity_decode` | HTML 实体解码 (循环解到稳定) |
| `regex_extract` | 正则提取 (有捕获组取组 1) |
| `regex_replace` | `{pattern, replacement}` |
| `template` | `"https://x.com/p/{value}"` 填充提取值 |
| `date_max` | 提取文本中所有日期取最大 |

### 搜索条目里的属性表 (tooltip/attr kv)

有些站点把条目信息放在属性里 (如 `data-tippy-content="<span class=k>版本</span><span class=v>1.0</span>"`):

```yaml
search:
  tooltip_attr: "data-tippy-content"        # 含 HTML 的属性名
  tooltip_host_selector: "h2 a"             # 该属性所在的元素
  tooltip_fields:
    "版本": version
    "作者": cracker
```

## JSON API 型

```yaml
type: json
search:
  url: "https://api.example.com/search?q={query}"
  list_path: data.items          # 结果数组所在路径
  fields:
    name: title                  # 直接取键
    url:
      template: "https://example.com/app/{slug}"   # 模板填充
```

## 详情页内嵌 JSON (Nuxt/Next payload)

```yaml
detail:
  strings_from_script_json: "__NUXT_DATA__"   # 提取该 script 的 JSON 字符串
  downloads:
    exclude_regex: "(analytics|ads)"
```

## Python 插件

```python
# sources/my-site.py
id = "my-site"
name = "My Site"
color = "#4f8cff"

def search(query):
    return [{"name": "...", "version": "1.0", "url": "https://...",
             "date": "", "cracker": "", "icon": ""}]

def detail(url):
    return {"version": "1.0", "cracker": "", "date": "",
            "downloads": [{"host": "...", "url": "...", "name": "...", "direct": False}],
            "extra": {}}
```

## 字段说明

搜索条目: `name`(必), `version`, `url`(必, 详情页), `date`, `cracker`(破解者/组织),
`icon`, `size`, `compat`, `mac`。

详情: `version`, `cracker`, `date`, `downloads[{host,url,name,direct}]`, `extra{}`。

引擎统一处理: 版本比较、架构标记剥离 (x86_64/ARM/FEX 等)、
直链/网页分流 (direct → 外部下载器, 其余 → 浏览器)。

# Surge Relay for macOS

> Script-Hub 多客户端转换工作台：管理、转换、编辑和发布模块，独立转换规则集与脚本，服务 Surge、Loon、Egern、Quantumult X、Stash 和 Shadowrocket。

[![License](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](./LICENSE)
[![Release](https://img.shields.io/github/v/release/junchan0412/SurgeRelay-macOS?label=最新版本)](https://github.com/junchan0412/SurgeRelay-macOS/releases)
[![Platform](https://img.shields.io/badge/Platform-macOS-lightgrey)]()

Surge Relay 将 [Script-Hub](https://github.com/Script-Hub-Org/Script-Hub) 的模块、规则集和脚本转换放进 macOS 原生与 Web 工作台。每个模块独立选择输出客户端，并同步到用户选择的本地目录或 GitHub 仓库；同一来源可维护多个客户端版本。本 fork 基于 [EEliberto/SurgeRelay-macOS](https://github.com/EEliberto/SurgeRelay-macOS) 修改，继续遵守 Apache License 2.0。

当前发布包支持 macOS 15.0 及更高版本。

## 🚀 快速上手

1. 从 [GitHub Releases](https://github.com/junchan0412/SurgeRelay-macOS/releases) 下载最新版 `Surge-Relay-版本.app.zip`，解压后把 `Surge Relay.app` 拖入 `/Applications`。
2. 首次打开如被 Gatekeeper 拦截，可执行一次去隔离：
   ```bash
   xattr -dr com.apple.quarantine "/Applications/Surge Relay.app"
   ```
3. 在“设置 → 发布”分别启用客户端并选择其输出根目录。新配置默认只启用 Surge；也可开启“发布到 GitHub”并配置仓库与 Token。
4. 添加模块并选择输出客户端，可从常用标签复用标签或扫描本地文件。模块列表支持组合筛选、常用筛选、排序、复制为新模块和批量修改；发布前会显示目标、文件及路径冲突。
5. 在“转换工具”粘贴规则或脚本，选择客户端后转换、复制或保存文件。

> 后续更新推荐在 App 内使用“查看更新…”，通过 Sparkle 2 自动拉取并校验签名，无需再次执行 `xattr`。

## ✨ 功能特性

- macOS 与 Web 工作台支持浅色和深色模式。点击统计数字筛选全部、可更新、本地或需要处理的模块，点击最近活动直达对应模块。
- “待处理”集中显示更新失败、本地输出异常、编辑冲突和同步冲突。失败可直接重试，冲突入口打开对应比较页面。批量更新显示完成数、失败模块和逐项重试。
- 模块标签支持集中新增、重命名、删除与筛选。多选可一次调整标签、输出客户端、存放位置和刷新策略，并在确认前展示变更。
- 可复制模块设置生成新草稿，快速创建同类模块。添加时检查相同来源和输出路径，可查看、编辑已有模块，或调整客户端后继续添加。
- 在 macOS 模块详情的“更多操作”或 Web 概览的“管理关系”中打开“调整详情顺序”。选择常用信息或操作即可移到首位，其他项目保持相对顺序。可多次调整或恢复默认，偏好分别保存在本机和当前浏览器。
- 模块列表支持组合标签、客户端、存放位置与更新状态筛选，保存常用组合并按名称、标签、更新时间或状态排序。
- 添加本地文件和批量链接时可先编辑名称、标签和客户端，并查看重复项。模块编辑与正文预览离开前会提示保存或放弃。
- 设置可配置搜索、添加、更新当前模块和切换工作区快捷键，并导出或恢复可移植偏好设置。配置备份不包含凭据或机器路径。
- 活动记录可搜索模块名、结果、提交编号与发布文件名，支持展开文件变更和拷贝完整记录；侧栏直接显示筛选条件并可一键重置。
- 更新流水线最多同时处理 4 个模块，每个模块分别管理缓存与输出；来源检查与原生转换复用下载结果，内容和脚本资源以完整快照提交。
- macOS 与 Web 内容页支持持久草稿与恢复；遇到服务器版本变化时可比较后再保存。
- 模块来源支持 Quantumult X、Loon、Surge，输出支持 Surge、Loon、Egern、Quantumult X、Stash、Shadowrocket；未知自动来源按实际文本识别，原生格式保留内容。
- 转换工具接受文本、HTTP/HTTPS 地址或本地文件，支持规则集、域名集、非域名剩余规则和独立脚本转换。
- 模块“存放位置”与“初始来源”分离建模：本地 / GitHub 存放，订阅 / 远程 / 自写来源，避免混淆。
- 本地与 GitHub 发布可同时开启，每个独立模块可以选择本地、GitHub 或同时存放于两个目标。
- macOS 搜索会先匹配模块信息，再按需搜索完整预览正文。小文件正文缓存合计最多 256 KiB。切换关键词时会重新搜索大文件，清空搜索框后释放正文索引。
- 侧边栏多维度筛选（更新状态、来源、存放位置、状态）+ 排序，筛选与搜索叠加。
- 本地模块源文件在磁盘上被修改后自动重新转换并刷新输出，无需等待刷新间隔（可在设置中关闭）。
- 模块内容编辑器支持撤销/重做、查找与替换（含正则）、跳转到行和切换注释。
- 原生查找与批量替换在后台运行，长文档行号按可见区域绘制；查找最多高亮前 5,000 处，全部替换覆盖整篇文档。
- App 内 Web 管理、菜单栏操作、后台更新、任务取消、发布预览与删除确认。
- 凭据使用配置目录内 AES-256-GCM 本地加密，不依赖系统钥匙串。
- Sparkle 2 自动更新，Release 提供 `.app.zip` 与 `.pkg`。

## 3.8.2 新增快捷键

| 操作 | 快捷键 |
|------|--------|
| 搜索模块 | <kbd>⌘</kbd> + <kbd>K</kbd> |
| 更新当前模块 | <kbd>⌘</kbd> + <kbd>R</kbd> |
| 切换工作区 | <kbd>⌘</kbd> + <kbd>J</kbd> |

## ⌨️ 快捷键

| 操作 | 快捷键 |
|------|--------|
| 工作台 / 活动记录 | <kbd>⌘</kbd> + <kbd>1</kbd> / <kbd>⌘</kbd> + <kbd>2</kbd> |
| 添加模块 | <kbd>⌘</kbd> + <kbd>N</kbd> |
| 更新全部 | <kbd>⌘</kbd> + <kbd>⇧</kbd> + <kbd>R</kbd> |
| 发布到 GitHub | <kbd>⌘</kbd> + <kbd>⇧</kbd> + <kbd>P</kbd> |
| 撤销 / 重做（模块内容编辑器） | <kbd>⌘</kbd> + <kbd>Z</kbd> / <kbd>⌘</kbd> + <kbd>⇧</kbd> + <kbd>Z</kbd> |
| 查找 / 查找并替换 | <kbd>⌘</kbd> + <kbd>F</kbd> / <kbd>⌘</kbd> + <kbd>⌥</kbd> + <kbd>F</kbd> |
| 查找下一个 / 上一个 | <kbd>⌘</kbd> + <kbd>G</kbd> / <kbd>⌘</kbd> + <kbd>⇧</kbd> + <kbd>G</kbd> |
| 跳转到行 | <kbd>⌘</kbd> + <kbd>L</kbd> |
| 切换注释 | <kbd>⌘</kbd> + <kbd>/</kbd> |
| 保存模块内容 | <kbd>⌘</kbd> + <kbd>S</kbd> |

## <a name="capabilities"></a>当前能力

- 项目现状、验证范围和未来计划见 [当前项目报告](./docs/CURRENT_PROJECT_REPORT.md)，开发文档入口见 [文档导航](./docs/README.md)。
- 管理远程 HTTP/HTTPS 模块和本地 `file://` Surge 模块。
- 使用内置 Script-Hub 引擎转换 Quantumult X、Loon 和 Surge 模块。
- `.sgmodule` 与 `.module` 都按 Surge 模块识别，远程 Surge 模块直接抓取并自动写入 `#SUBSCRIBED` 标记，便于 Script-Hub 解析更新。
- Script-Hub 上游默认固定到明确 commit；更新时会记录上游 revision 与脚本 SHA-256 hash。
- 为每个模块配置 Surge `category` 标签、输出文件名、输出文件夹、自定义图标和 Script-Hub 参数。
- 模块关系明确分为“模块存放位置”和“初始来源”：模块可以存放在本地或 GitHub；初始来源优先由 `#SUBSCRIBED originalURL` 判定，存在该记录时归类为订阅来源，没有该记录但更新地址为 HTTP/HTTPS 时归类为远程来源，只有本地文件且无记录时归类为自写模块。
- 本地发布和 GitHub 发布可以同时开启；每个独立模块按自己选择的一个或两个存放目标发布，本地根目录和 GitHub 模块目录共用一套相对输出路径逻辑。
- 本地发布根目录可配置，例如 iCloud Surge 目录；输出文件夹菜单会读取根目录下已有文件夹，也可以新建文件夹。
- GitHub 发布可发布到公开或私有仓库；公开仓库使用 Raw 地址，私有仓库需要配置公共转发地址。
- 每个模块单独转换、预览和发布，拥有自己的文件与存放目标；不再提供总模块和合并功能。
- 支持扫描本地根目录已有 `.sgmodule`，在确认预览后纳入管理。
- 监听本地模块目录：自写本地模块的源文件在 App 外被修改（编辑器、iOS 端 iCloud 同步）后会自动重新转换并刷新输出；判定依据是来源内容 sha256，只处理真正改动过的模块。App 未运行期间的改动会在启动后补扫。
- 模块内容编辑器提供撤销 / 重做、查找与替换（区分大小写、正则表达式、匹配计数、全部替换）、跳转到行、切换注释和缩进操作。
- 支持 App 内 Web 管理、菜单栏操作、后台更新状态、任务取消、发布预览和删除确认。
- GitHub Token 与 Web 管理令牌使用配置目录内的 AES-256-GCM 本地加密文件保存，不依赖系统钥匙串，无开发者账户签名也可正常保存。
- 使用 Sparkle 2 App 内自动更新，Release 产物包含 `.app.zip` 和 `.pkg` 安装包。

## 安装与更新

请从 [GitHub Releases](https://github.com/junchan0412/SurgeRelay-macOS/releases) 下载最新版本。

首次安装可以下载 `Surge-Relay-版本.app.zip`，解压后把 `Surge Relay.app` 拖到 `/Applications`。由于本项目当前使用固定自签名证书签名，没有 Apple Developer ID 公证，首次从浏览器下载后 macOS 可能拦截打开。可以在 Finder 中右键打开，或执行一次：

```bash
xattr -dr com.apple.quarantine "/Applications/Surge Relay.app"
```

后续更新推荐在 App 内使用“查看更新…”。App 会通过 Sparkle 2 从 GitHub Releases 拉取更新包，并校验 Sparkle EdDSA 签名；由于不再由浏览器重新下载 App，通常不需要再次执行 `xattr`。

手动更新备用路径是下载 `Surge-Relay-版本.pkg` 并运行安装器。安装脚本会替换 `/Applications/Surge Relay.app`，并清理安装后 App bundle 的隔离属性。若 macOS 拦截未公证安装器，可在 Finder 中右键打开。

## 管理已有模块

这是当前 fork 最重要的安全边界：Surge Relay 要管理“你已有的原模块”，不是在根目录里制造同名副本。

扫描本地根目录时，App 会读取已有 `.sgmodule` 的 `#!name`、`#!category` 和 Script-Hub `#SUBSCRIBED` 来源记录，并在导入前展示预览。存在可解析的 `originalURL` 时，初始来源显示为对应的订阅格式，并恢复更新地址、Script-Hub 参数和模块标签；没有该记录但更新地址为远程地址时归类为“远程来源”，只有本地文件且无记录时归类为“自写模块”。原文件仍留在原位置，不会被复制到另一个同名位置。导入从当前物理文件建立缓存，不会重新下载订阅来源或立即发布；重复扫描或再次提交导入会被去重，文件位置保持不变。

已经从本地文件确认的 `#SUBSCRIBED` 初始来源会持久保存。转换输出会自动写入或更新 `#SUBSCRIBED` 标记，内容界面会醒目显示该行，方便 Script-Hub 解析更新；后续从 `originalURL` 下载的上游原生模块即使不再包含该标记，也不会覆盖已经确认的来源。启动时 App 会优先用本地物理文件修复缺失的订阅元数据，并在登记文件名与磁盘文件名仅存在空格/连字符差异时纠正本地相对路径。

左侧模块列表按维护状态分组：

- “需要处理”：最近更新失败或本地编辑与上游更新发生冲突。
- “本地模块”：独立输出只写入本地模块根目录，初始来源可以是订阅来源、远程来源或自写模块。
- “GitHub 模块”：独立输出只写入 GitHub 模块目录，初始来源可以是订阅来源、远程来源或自写模块。
- “未分类”：`#SUBSCRIBED` 来源记录无效，或更新地址不是有效的 HTTP/HTTPS/本地文件，需要检查模块内容或更新地址。

模块按配置归入“本地模块”或“GitHub 模块”，双目标模块可以同时出现在两类中；来源类型不改变存放目标。

模块详情页和 Web 管理端都会优先显示“管理关系”：模块存放、初始来源、订阅原始地址、更新地址、登记地址和本地相对路径会按需分开展示。订阅模块从 `originalURL` 更新，远程来源从登记更新地址更新；如果用户最初登记的是另一个转换后地址，则额外显示为“登记地址”，避免把它误认为实际更新地址。判断独立文件写到哪里时看“模块存放”；判断它是由订阅转换、远程更新还是本地编写时看“初始来源”；判断后续从哪里读取内容时看“更新地址”或“订阅原始地址”。

本地发布时，如果某个本地 `file://` 模块的输出路径正好就是它自己的原始路径，App 会跳过写入，避免覆盖你正在使用的原模块。只有当你把模块发布到另一个文件名或另一个文件夹时，才会生成新的独立输出文件。

这类“源文件即输出”的自写模块由文件监听保持同步：你在任何编辑器里改动源文件后，App 会在磁盘事件安静下来后比较来源内容 sha256，只重新转换改动过的模块，再刷新缓存与其他发布目标。可以在“设置 → 自动化 → 同步本地模块改动”关闭该行为，或用旁边的“立即检查”手动比对一次。

本地模块输出使用管理标记，脚本、JSON 和二进制资源保留原始内容并通过受管清单与恢复记录追踪归属。App 只会覆盖或清理已确认受管的文件；遇到未受管同名文件会停止并报错。管理标记必须匹配当前相对路径，损坏标记和被外部替换的资源不会被旧清单自动接管；符号链接、重复目标与文件/目录冲突会在写入前被拒绝。当前登记的本地源文件不会进入旧输出清理预览。旧版本已经记录在发布清单中的输出可以在下一次写入时迁移为带标记文件，但删除旧文件仍需要走发布预览和确认流程。旧配置/输出目录的自动清理也只移除匹配管理标记的文件，无标记同名文件会保留。

将自写模块的来源改为 Loon 等远程订阅且保留原输出位置时，原路径也会正确登记用于后续本地输出。若旧版本已经保存了远程来源却因未受管同名文件而失败，可在模块详情的“本地文件”区点击“接管并更新本地文件…”，比较差异后确认；App 会将原文件备份到配置目录下的 `Backups/LocalOutputAdoption`，再写入当前输出。

调整模块存放文件夹后，如果新位置的模块仍带有旧路径管理标记，App 会核对原发布清单、文件名和订阅来源；归属一致时先备份原文件，再修正为新位置。无法自动确认时，可在“本地文件”中选择“修复路径并更新本地文件…”，比较差异后备份更新。修改存放位置后，新文件写入成功时会清理本次移动所对应的旧受管模块文件；外部修改后的文件、其他模块与已登记自写来源保留。

详情页的“缓存状态”与“本地文件”分别展示转换结果和磁盘文件状态。文件尚未写出时，可点击“写入本地文件”单独补写该模块及其资源，不会发布到 GitHub；文件夹菜单只展示通过校验的用户目录和规划目录，排除 App 内部配置、缓存和备份。

如果你看到清理提示，请先看清楚“将删除的旧文件”列表。App 的目标是清理自己生成过的输出，而不是删除手动维护的原模块、`Surge.conf`、分类文件夹或 `assets` 目录。

模块列表右键菜单提供“编辑（视图编辑 / 文本编辑）/ 在访达中显示（本地模块）/ 更新 / 复制模块 / 拷贝更新地址 / 拷贝输出路径 / 删除”。“更新”只更新该模块；“复制模块”会以唯一名称生成保留全部设置的副本并自动更新；“删除”提供三档：仅从列表移除、删除并清理受管输出、彻底删除（含自写源文件）。彻底删除会连磁盘上的输出 / 源文件一并删除，需确认；受管输出指带 Surge Relay 管理标记的文件。

自定义图标会重写模块输出中的 `#!icon`：来源里的图标缺失或不匹配时自动补齐/替换，未填写自定义图标时保留来源图标。图标地址同时写入模块基本信息，桌面端、Web 管理端和发布产物使用同一个值。

## 发布目标

在设置的“发布”页可以分别开启“发布到本地”和“发布到 GitHub”。两者可以同时开启，但每个独立模块可以选择一个或两个存放目标。工具栏的“发布到 GitHub”只提交 GitHub 模块；“多选 / 发布所选”会按每个模块的存放位置分别发布到本地或 GitHub，不会删除其他已发布文件。所选模块的发布结果按目标分别记录；部分失败时可在侧栏“重试未完成目标”，已成功的目标不会重复执行。重试使用当前模块内容，目录或仓库变化时需重新选择发布。未完成 GitHub 配置时点击“发布到 GitHub”会直接打开设置页；模块搜索框位于左侧边栏，和筛选条件一起作用于模块列表。

开启本地发布后，各客户端使用自己的模块根目录。默认只启用 Surge，Loon、Egern、QX、Stash、Shadowrocket 可分别启用并选择目录。Surge 常见路径类似：

```text
/Users/你的用户名/Library/Mobile Documents/iCloud~com~nssurge~inc
```

每个客户端的根目录可以直接存放模块，也可以建立分类文件夹，例如 `Ads`、`Rewrite/Media`、`Privacy`。编辑器、扫描、本地发布和同步比较使用所选输出客户端的目录；目录和发布清单按工作区保存。关闭全局本地发布后，仍可从已启用客户端的目录登记缓存。共享同一个目录时，各客户端的当前输出和资源互相保护。

更改“配置储存目录”时，App 会迁移 `modules.json`、`settings.json`、Script-Hub 状态、更新历史、备份和手动覆盖内容。迁移成功后，旧目录中的 Surge Relay 配置文件会被清理；原始 `.sgmodule`、`Surge.conf` 和用户文件夹不会被删除。

### GitHub 发布

GitHub 发布需要配置 owner、repository、branch、目录和 Token。模块的输出文件夹逻辑与本地发布一致：根目录表示仓库配置的模块目录本身，子文件夹表示该目录下的相对路径。

公开仓库会直接生成 GitHub Raw 订阅地址。私有仓库需要配合 Cloudflare Worker 转发访问，相关 Worker 示例在 [Deployment/CloudflareWorker](./Deployment/CloudflareWorker)。更完整的私有仓库与 Worker 配置步骤见 [docs/GitHub-Cloudflare-Guide.md](./docs/GitHub-Cloudflare-Guide.md)。

发布前可以生成预览，查看将新增、更新和删除的文件。若检测到需要删除旧路径，App 会要求确认；自动发布也会在需要删除时暂停等待确认。发布时会校验同一次提交中是否存在重复目标路径，并在更新 Git ref 后确认远端指向本次 commit。

## 独立模块管理

新增模块的默认显示名称优先读取来源内容的 `#!name`（支持本地文件、远程地址与订阅原始地址），用户手动填写的名称不会被自动覆盖；来源未提供名称或读取失败时才使用文件名。

每个模块拥有自己的来源、输出客户端、缓存、参数、版本历史和输出文件，可选择本地、GitHub 或双目标存放。同一来源可按客户端分别添加，文件名冲突会自动编号。更新或编辑一个模块只刷新它自己的本地输出；一个模块的文件冲突不会阻止其他模块写出。输出问题在对应模块的“本地文件”区域和“需要处理”筛选中显示，可比较差异、备份原文件后接管更新。

| 输出客户端 | 模块扩展 | 输出内容 |
| --- | --- | --- |
| Surge | `.sgmodule` | Surge 模块 |
| Egern | `.sgmodule` | Script-Hub 的 Surge 兼容模块 |
| Loon | `.plugin` | Loon 插件 |
| Quantumult X | `.conf` | 重写、过滤、MITM 和任务配置 |
| Stash | `.stoverride` | YAML 覆写与脚本提供者 |
| Shadowrocket | `.sgmodule` | Shadowrocket 模块 |

本地扫描保留合法的 `.module` 和 `.lpx` 文件名。Stash 产物带有可识别的 `#SUBSCRIBED` 来源时可以重新登记。切换输出客户端后需更新模块生成新缓存；旧格式手动覆盖保留在历史中，新输出提交成功后移出当前覆盖。历史记录携带客户端格式，恢复时核对类型。

对于 iRingo.WeatherKit 等参数模块，发布文件保留 `#!arguments`、`#!arguments-desc` 和脚本中的 `{{{key}}}` 模板。Relay 中修改参数会更新发布默认值；用户仍可在 Surge 中继续调整，带逗号、空值、URL 和 token 的参数会按原格式保留。

旧配置中的总模块开关、参与合并和独立发布标记会被忽略，所有现有模块保留原 ID、来源、文件名和存放目标并分别管理。旧版生成的汇总文件不会被当作新输出生成；旧文件清理仍遵守受管文件和确认规则。

在原生模块编辑器中，后台更新或发布进行时仍可提交保存。点击“加入待处理队列”会记录当前编辑内容，按工作区持久保存，并在当前任务结束后依次执行。侧栏可查看保存队列，重试失败项目或取消等待项；重启后会继续处理未完成的保存。提交写盘失败会撤回此次请求并保留编辑器草稿；从历史备份恢复的保存项需要核对后重试或取消。

## 转换工具

原生与 Web 工作台均提供“转换工具”。输入地址或粘贴内容，选择输出客户端，再复制或保存结果；转换过程支持取消。工具保留当前工作区的表单，输入或工作区变化后旧响应不会覆盖新结果。

规则集可读取 Surge/Loon、QX、Clash `payload`、纯域名及 IPv4/IPv6 CIDR，六客户端均输出 `.list`；Stash 文件内容为 `payload:` YAML，QX 文件为带策略的纯过滤列表。QX 需要指定 `REJECT`、`DIRECT` 或已有策略名称。Surge/Egern/Stash 还可输出域名集和非域名剩余规则。“释放注释关键字”会启用匹配的注释规则，“删除关键字”移除匹配项，多项使用 `+` 分隔。

独立脚本输出 `.js`。QX 原生脚本可保留，QX 转其它客户端使用 Script-Hub 的共同 API 兼容脚本；通用 Surge/Loon 脚本转 QX 使用本地适配。高级选项提供请求 Header、兼容性处理、前置代码和转换前后处理代码。转换工具的结果直接保存为文件；长期维护的模块继续使用独立模块的更新、历史和发布流程。

## 转换范围与已知限制

- 3.0.0 提供多客户端模块、规则集和独立脚本工作台。
- Egern 使用当前 Script-Hub 的 Surge 兼容模块，不生成 Egern 专有 YAML 配置。
- 无订阅来源的原始 Stash 覆写尚不能作为模块转换输入；规则工具支持 Clash/Stash 规则 `payload`。
- QX 不支持的配置段、规则或脚本特性会返回明确错误。跨格式 QX 模块中的脚本需要配置可公开访问的 GitHub/Worker 地址托管生成资源。
- 当前证据覆盖固定 Script-Hub 引擎、文件事务、API 与界面行为；各客户端实际导入运行和 macOS 15 系统验收需单独执行。

## Web 管理

启用 Web 管理后，App 会在本机启动一个管理服务。默认仅监听本机地址；如果允许局域网访问，建议只在可信网络内使用。

按 ⌘ / Ctrl + K 或在非输入区域按 `/` 可聚焦模块搜索；列表支持方向键、Home / End，实时更新会保留焦点。内容页支持 ⌘ / Ctrl + S 写入，并显示载入、未保存、写入中和读取失败重试状态。保存或恢复期间继续输入的内容会保留为草稿。

“活动记录”显示当前工作区的原生待保存队列、提交顺序和等待/执行/失败状态，可重试失败项或取消等待项。Web 模块配置在任务进行时提示忙碌并保留草稿，任务结束后可再次保存。

Web 管理使用访问令牌建立 `HttpOnly` 会话 cookie，普通 API 和事件流禁用缓存，并对写操作做同源 `Origin` 或 `Referer` 校验。命令行或自动化客户端可以使用 `Authorization: Bearer <token>`；浏览器页面建立会话后不再把原始 token 写入 `sessionStorage`。访问令牌不会出现在诊断报告中。你可以在设置中查看 Web 服务状态、访问范围和令牌存储状态。

## 安全边界

Surge Relay 1.3.x 对 Web 管理、Script-Hub 引擎和 GitHub 发布做了安全收紧：

- Web 管理 HTTP 解析器会拒绝负数、非法或超过 4 MB 的 `Content-Length`，避免异常请求造成崩溃。
- Web 写操作需要同源 `Origin` / `Referer`，或显式 Bearer token；URL query token 只用于首次建立会话。
- Script-Hub 上游模块必须来自 `Script-Hub-Org/Script-Hub` 的固定 tag 或 commit，默认不再使用浮动 `main`。
- Script-Hub 模块里引用的脚本会被强制固定到同一个上游 revision，并记录脚本 SHA-256 hash；同一个固定 revision 的 hash 异常变化会被拒绝。
- JavaScriptCore HTTP bridge 只允许 `http` / `https`，会拦截本机、`.local`、内网、链路本地和保留地址，并把响应体限制为 20 MB。
- GitHub owner、repository 和 branch 会做结构化校验；模块目录仍沿用现有路径规范化逻辑。

当前工程仍保留 `NSAllowsArbitraryLoads=true` 和关闭 App Sandbox。原因是 Surge Relay 需要转换用户添加的任意 HTTP/HTTPS 模块来源，并写入用户选择的本地 Surge/iCloud 目录或执行 GitHub 发布。目前 Apple Developer ID、notarization、ATS 收紧和 App Sandbox 迁移均无时间表，继续以兼容现有来源、目录和安装配置为优先；只有用户来源例外模型、security-scoped bookmarks、旧安装迁移和相关回归测试齐备后才会安排迁移。发布预检会确认这些取舍仍在文档中明确记录；后续收敛路线见 [Release Hardening](./docs/RELEASE_HARDENING.md)。

## 凭据与本地加密

Surge Relay 不再访问系统钥匙串：

- GitHub Token 与 Web 管理令牌保存到配置目录的 `credentials.encrypted`。
- 加密密钥保存在同目录的 `credentials.key`，使用 AES-256-GCM 加密，两个文件权限都限制为当前用户可读写。
- 无开发者账户、未签名或 ad-hoc 签名构建同样可以正常保存和读取凭据。
- 本地加密存储不可用时，App 会暂时沿用旧同步配置中的 GitHub Token，或仅在本次运行内存中保留 Web 管理令牌。
- “凭据”设置页可以主动执行本地加密读写检查，检查会写入并立即删除临时诊断项。

## ❓ 常见问题

- **添加模块后内容为空？** 添加 / 编辑模块后会自动更新（约 2 秒后）；若首次抓取遇到瞬时 404 / 5xx / 网络抖动，App 会自动重试一次。仍为空可点击“更新全部”或模块右键“更新”手动刷新。
- **本地模块没写入指定目录？** 确认已在“设置 > 发布”开启“发布到本地”并配置根目录；独立模块需开启“发布为独立模块”，本地发布时才会写出对应 `.sgmodule`。远程来源本地模块的 `localStorageRelativePath` 是输出路径，只要发布就会写入。
- **GitHub 发布没有反应？** 确认“发布到 GitHub”已开启、仓库与 Token 已配置；如果模块详情显示“本地模块”，全局“发布到 GitHub”不会上传它，请编辑模块并在“模块存放”中选择“GitHub”或“本地与 GitHub”后再发布。“发布所选”会按模块存放位置分别发布；GitHub 模块根目录无需预先创建，首次提交文件时会自动建立路径。
- **首次打开被系统拦截？** 因为当前使用固定自签名证书，未做 Apple Developer ID 公证。执行 `xattr -dr com.apple.quarantine "/Applications/Surge Relay.app"` 一次即可；后续用 App 内“查看更新…”无需再处理。
- **更新失败提示 404 / 403 / 429？** 检查来源链接是否已改名 / 删除 / 分支变化，或仓库访问权限与触发频率限制；网络恢复后重试。

## 📁 项目结构

```text
SurgeRelay/            # 应用主代码（Models / Services / Utilities / Views）
SurgeRelay/WebResources/  # App 内 Web 管理前端（HTML + JS）
SurgeRelayTests/       # 单元测试（发布、GitHub、Web 安全、本地发布、筛选等）
Deployment/            # 部署示例（Cloudflare Worker）
script/                # 构建 / 发布 / 校验脚本
docs/                  # 进阶文档（GitHub-Cloudflare、发布加固、上游同步）
appcast.xml            # Sparkle 更新清单
project.yml            # XcodeGen / 工程版本配置
```

## 开发

本项目是 Xcode macOS App。推荐使用命令行构建，当前维护环境使用：

```bash
./script/build_and_run.sh
```

该入口默认执行 Debug 构建并启动 App；可使用 `--debug`、`--logs`、`--telemetry` 和 `--verify`。隔离 UI 验证使用：

```bash
SURGE_RELAY_RUN_UI_QA=1 ./script/build_and_run.sh --verify
```

需要直接调用 Xcode 时使用：

```bash
DEVELOPER_DIR="$(xcode-select -p)" \
xcodebuild build \
  -project "Surge Relay.xcodeproj" \
  -scheme "Surge Relay" \
  -destination "platform=macOS,arch=arm64" \
  -skipPackagePluginValidation
```

测试构建：

```bash
node --check SurgeRelay/WebResources/web-logic.js
node --check SurgeRelay/WebResources/web-options.js
node --check SurgeRelay/WebResources/web-format.js
node --check SurgeRelay/WebResources/web-markup.js
node --check SurgeRelay/WebResources/web-api.js
node --check SurgeRelay/WebResources/web-state.js
node --check SurgeRelay/WebResources/web-editor.js
node --check SurgeRelay/WebResources/web-feedback.js
node --check SurgeRelay/WebResources/web-preview.js
node --check SurgeRelay/WebResources/app.js
node script/test_web_resources.mjs
node script/test_web_dom_resources.mjs
./script/check_release_configuration.sh

./script/run_swift_qa.sh
```

PR 与 `main` push 使用同一隔离回归入口；日志、xcresult 和执行/跳过摘要保存在 `build/qa-swift/run.*`。

## 发布

正式发布需要 Sparkle EdDSA 私钥和固定自签名 Code Signing 证书。构建脚本会生成 `.app.zip`、`.pkg`、sha256 文件和 Sparkle 签名元数据，并可更新 `appcast.xml`。

发布前可先运行无需证书和 GitHub secret 的配置预检，确认版本号、Sparkle 配置、Web 资源语法和行为/DOM 测试、appcast、entitlement、发布脚本和 GitHub Actions 入口保持一致：

```bash
VERSION=X.Y.Z BUILD=N ./script/check_release_configuration.sh
```

```bash
REQUIRE_SPARKLE_SIGNATURES=1 \
REQUIRE_STABLE_CODESIGN=1 \
VERIFY_APPCAST=1 \
UPDATE_APPCAST=1 \
DEVELOPER_DIR="$(xcode-select -p)" \
./script/build_release_assets.sh
```

本地验证会检查版本号、构建号、签名身份、Sparkle 签名、动态库依赖、zip 元数据、pkg payload 和安装脚本。

本地发布应直接上传已签名并验证的同一组资产，生成的 `appcast.xml` 随版本提交；确认 Release 资产可用后再更新 main 上的 feed。如果使用 `Package Release App` workflow 重新构建同一版本，两次构建的 zip 不会逐字节相同，因此上传完成后必须把 `appcast.xml` 中该版本 `<enclosure>` 的 `length` 和 `sparkle:edSignature` 同步成 Release 上实际资产的值，否则 Sparkle 会因为签名不匹配拒绝更新：

```bash
gh release view vX.Y.Z --repo junchan0412/SurgeRelay-macOS \
  --json assets --jq '.assets[] | "\(.name) \(.size)"'
gh release download vX.Y.Z --repo junchan0412/SurgeRelay-macOS \
  --pattern "Surge-Relay-X.Y.Z.app.zip.sparkle.txt" --dir /tmp --clobber
```

把两个值写回 `appcast.xml` 后重新运行配置预检并提交。线上发布后可继续验证 GitHub Release 资产：

```bash
REQUIRE_SPARKLE_SIGNATURES=1 \
EXPECT_ADHOC_SIGNATURE=0 \
EXPECTED_CODESIGN_AUTHORITY="Surge Relay Self-Signed Code Signing" \
./script/verify_github_release_assets.sh \
  --repo junchan0412/SurgeRelay-macOS \
  --tag vX.Y.Z
```

当前版本、能力、代码规模和发布核对入口见自动生成的 [DEVELOPMENT_STATUS.md](./DEVELOPMENT_STATUS.md)，现状判断与后续计划见 [当前项目报告](./docs/CURRENT_PROJECT_REPORT.md)，Git/upstream 审查快照见 [上游同步边界](./docs/UPSTREAM_SYNC.md)。不要手工编辑自动状态页；使用 `node script/generate_project_status.mjs` 刷新，或使用 `node script/generate_project_status.mjs --check` 检查是否过期。

## 工作区、模板与恢复

在设置的“工作区”页新建、重命名或切换工作区。每次只运行一个工作区，各自保存模块、GitHub仓库、凭据、草稿、版本历史和缓存。新工作区从空内容开始，默认只启用本地 Surge，GitHub、Web 和自动发布关闭；按需配置其它客户端。切换会等待旧任务取消和落盘，不可取消的提交结束前不能切换。

点击工作区旁的“迁移…”选择新位置。应用先保存并等待任务结束，把配置与缓存放入新位置的 `Configuration`、`Cache`，更新登记后载入；模块身份、草稿、历史、凭据和工具表单保留。各客户端发布目录仍使用原设置。目标已有同名数据或属于其它工作区时会拒绝覆盖；迁移失败保留原数据。旧配置与缓存目录重叠时，旧缓存中的用户文件会留在原处并提示。

模块编辑器可保存常用配置为模板；从模板创建时补填名称和来源地址。模板保存转换、分类、相对输出位置及刷新偏好，不携带凭据和正文。

模块详情提供“发布前检查”和“版本历史”。检查结果显示文件与行号：确定错误阻止发布，兼容性与重复项提醒可核对后继续。历史保存正文及配套脚本，支持比较与回退；回退操作只更新缓存、保留未保存草稿并暂停该模块自动刷新；本次不发布，之后的发布仍按现有发布设置执行，也可点击“发布当前模块”。

## 刷新策略与执行明细

每个模块可继承全局刷新周期、指定间隔或设为仅手动。普通失败按1–60分钟退避；手动操作可跳过普通退避，但遵守来源服务器的Retry-After截止时间。详情显示下次重试和连续失败情况。

活动记录的性能明细区分下载、转换、缓存和发布，未知字节数显示未采集。内容字节不等于实际网络或物理磁盘流量，各并行阶段时间不能直接相加当作总耗时。Script-Hub转换在独立helper中执行，支持超时与取消。

Web端支持逐目标发布预览/确认/重试、同步差异比较和历史回退。发布确认绑定预览内容与目标；内容、仓库或工作区变化后需要重新预览。未保存草稿按工作区独立保留，服务器版本变化时先比较再保存。

## 开源协议

本 fork 继续遵守原项目 Apache License 2.0。仓库中的第三方依赖、图标与资源声明见 [LICENSE](./LICENSE) 和 [THIRD_PARTY_NOTICES.md](./THIRD_PARTY_NOTICES.md)。

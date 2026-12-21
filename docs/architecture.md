# 枝语 1.1 架构

枝语把一棵对话树保存在本机。**一次生成只用一个新的临时线程，历史由选中节点的祖先链决定。** 因此，用户可以回到同一个前提多次提问，重启应用后也能从任意已完成节点继续。应用无需保存或恢复 Codex 线程 ID。

本文面向维护者。安装、操作和构建步骤见 [README](../README.md)。

## 组件与职责

```mermaid
flowchart LR
    subgraph App["枝语.app"]
        UI["WKWebView<br/>对话树、编辑器、Markdown"]
        Host["Swift / AppKit<br/>Host"]
        Engine["ChatEngine<br/>登录与生成任务"]
        RPC["AppServer<br/>Transport 实现"]
        UI <-->|"命令与事件"| Host
        Host <--> Engine
        Engine <--> RPC
    end
    Host <-->|"原子写入与读取"| DB[("trees.json")]
    RPC <-->|"标准输入输出"| CLI["本机 codex app-server"]
    CLI <--> Profile[("独立配置、凭据和状态")]
    CLI <-->|"联网生成"| Service["OpenAI"]
    Host -->|"打开授权页"| Browser["系统浏览器"]
```

| 模块 | 职责与取舍 |
| --- | --- |
| [原生主程序](../src/main.swift) | AppKit 管理窗口、菜单、单实例锁、剪贴板和文件面板。系统 WebKit 加载随应用打包的静态页面，无需额外浏览器运行时或本地 HTTP 服务。构建目标见 [build.sh](../build.sh)。 |
| [树模型](../ui/tree.js) | 管理父子关系、节点编号、路径和删除规则。纯 JavaScript 模型不依赖 WebKit 通信。 |
| [界面](../ui/app.js) | 维护当前树、草稿、模型选择与流式输出。用 DOM 绘制节点、SVG 绘制连线。布局先计算各子树的叶节点数，再按深度和跨度分配位置。 |
| [协议与任务](../src/Codex.swift) | `ChatEngine` 执行账号与隔离检查，协调生成和取消。`Transport` 允许测试替换传输层。`AppServer` 负责启动本地进程、按行收发 JSON 和匹配请求。 |
| [隔离配置](../src/config.toml) | 应用启动子进程时将配置写入自己的 Codex 目录。要修改默认设置，请更改仓库里的配置并重新构建。 |

本地对话库采用单个 JSON 文件，便于备份和检查。全量序列化的成本随对话库增大，画布重排的成本随当前树增大。处理大数据量时，应分别测量保存、布局和 Markdown 渲染时间。

## 启动与登录

1. `Host` 创建私有数据目录，设置 `umask 077`，用 `instance.lock` 获取非阻塞排他锁。拿不到锁就停止启动，防止多个实例同时写入。
2. `WKWebView` 使用非持久化网站数据存储。页面的 `boot()` 通过 `window.webkit.messageHandlers.zhiyu.postMessage({cmd, data})` 调用宿主。先加载本地树，再连接 Codex。首次启动创建示例树。离线时仍可浏览、编辑草稿和「仅保存」。
3. `Host.connect` 关闭旧引擎，按预设顺序查找 ChatGPT 桌面版、Codex 桌面版或常用命令行安装位置的可执行文件。启动 `codex app-server --stdio`，发送启用实验性接口的 `initialize`。仅在返回的 `codexHome` 与预期目录解析符号链接后一致时发送 `initialized`。
4. `account/read` 查询独立目录的登录状态。登录时，宿主调用 `account/login/start` 并指定 `chatgpt`，校验返回的 HTTPS 地址和允许的主机后交给系统浏览器。登录完成通知或窗口重新获得焦点时刷新账号。取消登录使用对应的 `loginId`。
5. 每次生成前再次读取账号。仅接受 `type = chatgpt`，不回退到 API Key。登录凭据由 Codex 在应用专属目录中管理，页面无需接收令牌。使用同一账号时，Codex 权限、额度和组织策略仍由该账号及工作区决定。参见 [OpenAI 的身份验证说明](https://learn.chatgpt.com/docs/auth)。

### 模型与推理强度

登录后，宿主通过 `model/list` 分页读取可见模型，按模型标识去重，向页面返回 `{id, name, isDefault, defaultEffort, efforts}`。这里的 `id` 取自协议中的 `model`。`efforts` 是按原顺序去重的可选强度字符串数组，`defaultEffort` 是模型建议的默认值。[强度选择模块](../ui/effort.js) 只翻译显示名称，协议值保持原样。新档位即使没有对应译名也可以显示。

`db.model` 是当前模型选择，`db.efforts` 按模型 ID 记录上次选择的强度。读取旧库时，缺失的偏好表初始化为空对象。用户主动退出账号会清空当前模型和强度偏好，保留历史节点。

- **跟随模型。** 生成节点的 `effort` 为空字符串，发送时省略 `turn/start.effort`。这也适用于没有可选档位的模型。历史节点缺少该字段时，界面不补写推测的档位。
- **指定强度。** `Effort.snapshot` 同时保存强度和具体模型 ID，即使选择器显示「默认模型」。宿主在发送前重新读取模型列表，验证该模型支持指定值。创建线程后还要核对实际模型 ID，再注入历史。不支持、无法核实或模型发生变化时停止发送。发送期间更改菜单不会影响已创建的任务。

## 树与快照

`trees.json` 的格式版本独立于应用版本。当前使用 `version = 1`。

| 层级 | 主要字段 | 约束 |
| --- | --- | --- |
| 对话库 | `trees`、`current`、`model`、`efforts`、`panel`、`collapsed` | `current` 指向所选树。界面偏好和历史分开使用。 |
| 树 | `id`、`title`、`active`、`nodes`、`drafts` | 空树的 `active` 为空。按当前节点 ID 保存下一条草稿，根节点创建前用 `root`。 |
| 节点 | `id`、`parent`、`tag`、`next`、`q`、`a`、`state`、`title`、`created`、`model`、`effort` | 根的 `parent` 为空。UUID 标识节点，`tag` 仅供显示。父节点排在子节点之前，`next` 分配下一个子节点编号。 |

快照通过共享已完成的祖先实现。每个节点只存自己这一轮内容。`Tree.path` 建立 ID 索引，从目标沿 `parent` 回溯到根，按从根到目标的顺序返回。找不到父节点或出现循环时中止。`Tree.history` 只允许 `note` 和 `done`，提取每轮的 `q` 与 `a`。

```text
A  共同前提（仅保存）
├── B  方案一
│   └── B1  追问
└── C  方案二
```

生成 B1 时，先取 A 的用户消息、B 的用户消息和助手回答，再把 B1 的问题作为新输入。C 的内容、草稿、标题、显示编号和祖先的模型参数都不进入对话历史。A 即使只在本机保存过，也会随这次请求发送。

- 修改 B 会把修改稿放回 A 下，发送后创建 B 的兄弟节点。修改根会创建新树。重命名只改变标题。
- `pending`、`error`、`cancelled` 不能作为后续对话的父节点。失败或取消的叶节点可重试，重试从其父节点重建历史，清除本次未完成回答。
- 删除分支时按父节点在前的顺序扫描，连同所有后代和对应草稿一起移除。若子树内存在生成任务则拒绝删除。调整存储顺序时需要一并修改删除算法和画布布局。

## 一次生成的协议顺序

```mermaid
sequenceDiagram
    participant UI as 页面
    participant E as ChatEngine
    participant S as Codex App Server
    UI->>UI: 取祖先快照，创建 pending 节点并请求保存
    UI->>E: generate(id, text, history, model, effort)
    E->>S: account/read
    S-->>E: 账号类型
    opt 指定推理强度
        E->>S: model/list
        S-->>E: 当前可见模型与档位
    end
    E->>S: thread/start（新临时线程）
    S-->>E: 线程 ID 与隔离参数
    E->>E: 校验隔离，失败则结束任务
    opt 祖先历史非空
        E->>S: thread/inject_items
        S-->>E: 确认历史写入
    end
    E->>S: turn/start（新问题，可选 effort）
    S-->>E: turn ID
    loop 流式回答
        S-->>E: item/agentMessage/delta 或 item/completed
        E-->>UI: stream(id, text)
    end
    S-->>E: turn/completed
    E->>S: thread/unsubscribe
    E-->>UI: done(id, text, error, cancelled)
    UI->>UI: 更新节点并请求保存
```

`thread/inject_items` 将历史按原始角色写入临时线程。问题对应 `user/input_text`，非空回答对应 `assistant/output_text`。没有历史时跳过注入。注入失败时停止，避免模型在缺少前提时回答。完整协议见 [Codex App Server 文档](https://learn.chatgpt.com/docs/app-server)。

这种设计无需维护本地树与远端线程的长期映射，也不依赖 `thread/fork` 或 `thread/resume`。代价是每次请求都要重新提交整条路径。长路径会增加输入量，并受模型上下文长度限制。

### 并发、流式输出与取消

- **三种标识各有用途。** 递增的请求 ID 匹配协议响应，`threadId` 将通知路由到生成任务，节点 ID 把结果写回正确的树。切换选中节点不会切换已有任务的目标。
- **并发上限为五个任务。** 同一节点不能重复提交。传输层串行写入标准输入，后台按行读取标准输出，回到主队列分发回调。每个请求的响应超时为 45 秒，此时限不代表整轮生成的最长时间。
- **文本按消息项合并。** 每个任务独立记录消息项的顺序与内容。增量追加，完整消息替换同 ID 的增量。出现正式回答后滤掉已标为 `commentary` 的进度消息。仅有进度消息或空回答的轮次按失败处理。
- **取消按任务生效。** 已取得轮次 ID 时发送 `turn/interrupt`。若取消先于启动确认，回调会核对任务对象，在获得 ID 后补发中断。结束任务时移出任务表，对已获得的线程 ID 请求取消订阅。页面只更新仍处于 `pending` 的节点。

## 隔离与安全边界

应用在当前 macOS 用户的 Application Support 下建立 `Zhiyu` 目录。下表路径均相对该目录。

| 路径 | 内容 |
| --- | --- |
| `trees.json` | 本地对话、草稿和界面选择，未单独加密。切换 ChatGPT 账号不会切换这份对话库。 |
| `codex-home/` | 独立 `CODEX_HOME`，含配置和可能存在的敏感登录凭据。不要随问题报告或备份公开。 |
| `state/` | 独立 `CODEX_SQLITE_HOME`，用于 Codex 自身状态。 |
| `empty/` | 子进程与临时线程使用的专用工作目录，不指向用户项目。 |

子进程环境只继承少量系统变量，另外设置搜索路径和专属目录。配置关闭历史持久化、记忆读写、外部记忆导入、搜索、应用、插件和 Shell 工具。应用不修改日常 Codex 的配置或复用其会话文件。

每次 `thread/start` 都指定空环境列表、空动态工具列表、明确的基础与开发者指令、只读沙箱和 `approvalPolicy = never`。在传递历史和问题前，响应必须包含有效线程 ID，并确认以下条件。

- `thread.ephemeral = true` 且 `isolatedDynamicTools = true`。
- `modelProvider = openai`，`instructionSources` 为空数组。
- `sandbox.type = readOnly`。

缺少确认字段时拒绝继续。宿主拒绝服务端发起的工具、权限和审批请求。工具隔离依赖 [Codex 的实验性接口](https://github.com/openai/codex/blob/main/codex-rs/app-server/README.md#isolated-dynamic-tools-experimental)，更换 CLI 版本后应重新验证。组织管理的策略和钩子仍可能生效。

页面只从打包资源加载，宿主只接受入口页面主框架的桥接请求。[内容安全策略](../ui/index.html) 禁止页面直接联网和加载外部脚本。[Markdown 渲染器](../ui/markdown.js) 转义原始 HTML，不嵌入远程图片。用户点击的 HTTP(S) 链接交给系统浏览器。

上述措施隔离本机对话、工具和记忆。生成仍会将选中路径和新问题发送给 OpenAI，服务端数据处理受账号和工作区策略约束。目录权限也无法防止以同一 macOS 用户身份运行的其他进程读取数据。剪贴板和导出文件由系统及用户管理。

## 故障恢复与验证

| 情况 | 处理方式 |
| --- | --- |
| 本地文件无法读取或版本不兼容 | 停止正常初始化，保留原文件。退出应用后先复制 `trees.json`，再检查格式或恢复备份。 |
| 保存失败 | 界面显示提示。原子写入降低文件被部分覆盖的风险，内存中尚未成功写入的改动仍可能丢失。先导出重要路径。 |
| 登录失败、模型不可用或隔离检查失败 | 检查账号权限、可用模型和 CLI 兼容性，重新连接后手动重试。不要绕过隔离检查。 |
| App Server 断开或页面进程退出 | 断开时结束任务并更新连接状态。页面进程退出时宿主关闭引擎并重新加载。重启后，文件中遗留的 `pending` 变为 `cancelled`，不会自动重发。 |

- 修改协议层时，用 [EngineTests.swift](../tests/EngineTests.swift) 的模拟传输检查账号拦截、隔离响应、消息角色、强度校验、并发与取消时序。
- 更换 CLI 时，用 [Handshake.swift](../tests/Handshake.swift) 检查初始化、授权地址、临时线程和注入流程。该检查取消登录且不发起模型生成，无法验证账号的实际生成权限。
- 修改树或界面时，使用 [Verify.swift](../tests/Verify.swift) 在同一独立测试目录连续启动两次，验证分叉、修改、草稿和重启恢复。

# 枝语 · Zhiyu

在 macOS 上把一次对话分成多条独立路径。写好共同前提 A，分别向 B、C、D 三个方向提问，再回到任一节点继续。画布高亮的路径就是下一次提问会带上的历史。

**1.1.0** 增加了推理强度选择。枝语从 Codex 获取当前模型支持的档位，按模型保存上次选择。切换强度不会改变已完成的问答。

[使用指南](docs/usage.md) · [架构与技术路线](docs/architecture.md) · [维护与后续开发](docs/maintenance.md) · [版本记录](CHANGELOG.md)

![枝语的对话树、当前路径和推理强度菜单](docs/effort.png)

*图中采用内置示例和模拟模型列表。登录后，可选模型和档位由当前账号与本机 Codex 决定。*

## 五分钟上手

### 环境要求

| 项目 | 要求 |
| --- | --- |
| 系统 | Apple 芯片 Mac，构建目标为 macOS 14 或更新版本 |
| 编译 | Xcode Command Line Tools，包含 Swift、macOS SDK 和签名工具 |
| 对话服务 | 兼容的 Codex App Server。建议先安装或更新 ChatGPT 桌面版，再运行枝语 |
| 登录 | 有 Codex 使用权限和可用额度的 ChatGPT 账号 |
| 可选工具 | Node.js 20 或更新版本，仅用于 JavaScript 测试 |

界面使用系统 WebKit，无需安装 npm 依赖。若 Mac 尚未安装开发工具，可在终端运行 `xcode-select --install`，按系统提示完成安装。需要联网进行账号授权和 AI 生成。

### 构建与运行

在已获得仓库权限的账号下克隆，或在 GitHub 下载并解压源码，再从源码根目录运行构建脚本。

```sh
git clone https://github.com/1973yyy1999-hue/Zhiyu.git
cd Zhiyu
./build.sh
open "./枝语.app"
```

脚本编译 arm64 可执行文件、复制本地资源并使用本机临时签名。应用未经 Apple 公证。重新构建前请退出正在运行的旧版本。也可以通过 `./build.sh "$PWD/dist/枝语.app"` 指定输出位置。

### 第一次分叉

1. 左下角点击「登录 ChatGPT」，在系统浏览器完成授权。枝语有自己的登录目录，首次使用需单独登录。使用同一账号会共享其 Codex 额度，无需提供 API Key。
2. 按 **⌘N**，输入「我想开一家 60 平米的社区书店，预算有限」，点 **仅保存** 创建 A。
3. 在输入框下方选择模型和 **推理 · 自动**。可以保留「跟随模型」，也可以选列表中的具体档位。
4. 发送「如何布置阅读区？」创建 B。选回 A，发送「如何组织第一场共读会？」创建 C。
5. 点击 B，发送「给我一份家具清单」。这次生成会带上 A 和 B，C 的内容留在另一条路径。

## 设计要点

- **快照式分支**　完成的消息通过父节点共享，修改旧问题会另开一条路径。草稿按节点保存。可在其他分支生成时继续操作，最多并发 5 个回答。
- **模型与推理强度**　通过 `model/list` 读取能力。显式选择时先校验，再传给 `turn/start.effort`。自动模式省略该字段。重试采用重试时的选择。
- **对话与记忆隔离**　使用独立的 Codex 配置、状态和空工作目录。每轮通过临时线程和角色化的历史注入构建上下文。工具隔离、只读沙箱或账号检查不通过时停止发送。
- **本地记录**　支持树视图、路径导航、Markdown 显示、代码复制和当前路径导出。记录位于 `~/Library/Application Support/Zhiyu/trees.json`，未另行加密。不要上传包含凭据的整个数据目录。

「仅保存」不会立即向模型发送请求。以后在其子节点提问时，这段前提会进入所选路径。AI 生成会把相关路径和新问题发送给 OpenAI。服务端数据处理和额度受账号及工作区政策约束。详见[使用指南中的数据边界](docs/usage.md#数据与隐私)。

## 开发与验证

```sh
./tests/unit.sh
./tests/run.sh local
./tests/run.sh local
```

第一条命令运行 Swift 模拟传输测试。检测到 Node.js 时也会执行强度选择、快照与 Markdown 测试。后两条命令需在可打开窗口的 Mac 上执行。使用同一名称运行两次，首次创建隔离的测试数据，第二次验证重启恢复。下一轮测试换一个新名称。测试的模型选择采用模拟目录，不需提交真实问题。

单独检查本机协议兼容性时，可运行以下命令。该程序会发起并立即取消测试登录，检查隔离线程、历史注入和会话释放，不打开登录页或生成回答。

```sh
mkdir -p work cache
xcrun swiftc -swift-version 5 -module-cache-path cache src/Codex.swift tests/Handshake.swift -o cache/handshake
./cache/handshake
```

**兼容性提示**　1.1 在 Apple 芯片 Mac 上使用 Codex CLI `0.179.0-alpha.5.1` 验证。工具隔离依赖实验性字段，其他版本需先检查兼容性。模型目录返回的档位仍可能受服务端策略限制。

## 源码导航

| 入口 | 负责内容 |
| --- | --- |
| [src/main.swift](src/main.swift) | 应用窗口、页面通信、本地持久化、文件导出 |
| [src/Codex.swift](src/Codex.swift) | 子进程、账号授权、模型能力、流式请求和任务取消 |
| [src/config.toml](src/config.toml) | 枝语专属的 Codex 配置模板 |
| [ui/tree.js](ui/tree.js) · [ui/effort.js](ui/effort.js) | 树路径和快照、按模型管理强度 |
| [ui/app.js](ui/app.js) · [ui/markdown.js](ui/markdown.js) | 交互、画布、流式渲染和 Markdown |
| [tests](tests) · [md-test](md-test) | 协议与界面回归测试、渲染器测试 |
| [docs](docs) | 使用说明、技术路线、兼容性与后续维护计划 |

当前只接入 Codex。Antigravity 仍处于[方案评估](docs/maintenance.md#antigravity-验证方案)阶段。

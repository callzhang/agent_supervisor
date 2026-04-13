# Codex Supervisor macOS UI 设计

这个设计直接来源于 [`codex_supervisor.py`](../codex_supervisor.py) 的运行模型，不是另起炉灶的聊天壳子。核心目标是把 Python 里已经存在的三件事可视化：

1. 会话配置与启动
2. 实时事件流观察
3. 自动继续 / 停止的决策解释

## 产品定位

这是一款面向开发者的 macOS 桌面监督台，用来包住 `codex exec` 的多轮执行过程。它适合下面这类任务：

- 长时间修复代码、跑测试、重试验证
- 需要自动 resume，但又不希望“为什么停下”不可见
- 需要区分“任务完成”“模型被阻塞”“基础设施故障”“重复输出卡住”

## 从 Python 到 UI 的映射

### 1. `parse_args()` -> 左侧 Run Config

Python 中的参数：

- `prompt`
- `workdir`
- `model`
- `done-when-contains`
- `done-cmd`
- `max-iterations`
- `repeat-threshold`
- `resume-prompt`
- `full-auto`
- `dangerously-bypass-approvals-and-sandbox`

在 macOS 中应映射为一个可编辑的配置面板：

- 顶部常用参数常驻显示
- 详细参数放到 `Settings` 窗口
- 危险模式单独高亮，不与普通模式混排

### 2. `run_codex()` -> 中央 Event Timeline

Python 当前已经把 stdout 里的 JSON event 和非 JSON 行拆出来，并做了分类输出。桌面端最重要的不是“仿终端”，而是把事件变成结构化时间线：

- `Agent Message`
- `Running Command`
- `Command Output`
- `Thought`
- `System`

每一类事件都应该具备：

- 类型颜色
- 图标
- 时间戳
- 可复制的正文
- 长输出折叠 / 展开

### 3. `decide_next_action()` -> 右侧 Decision Inspector

这部分是这个工具真正的价值。不是只显示“停了”，而是解释“为什么停”。

应展示：

- 当前动作：`continue / stop_done / stop_blocked / stop_error / stop_stalled`
- 命中的规则
- `last_message`
- `exit_code`
- `done_cmd` 是否通过
- 是否命中 infra / blocked / repeat / question 规则

这会让监督行为从“黑盒自动化”变成“可审计自动化”。

## 信息架构

主窗口建议采用三栏结构：

### 左栏：Session / Iterations

- 当前运行状态
- 概览指标
- 每个 iteration 的摘要
- 可快速跳到最新 iteration

### 中栏：Event Timeline

- 选中 iteration 的完整事件流
- 搜索事件与输出
- 命令输出以等宽字体显示
- 便于阅读的卡片式布局，而不是纯日志堆叠

### 右栏：Inspector

- 决策原因
- 本轮观测结果
- 当前运行参数
- resume prompt

## 交互原则

### 原生感

UI 应优先使用 SwiftUI 的桌面模式，而不是 iPad 化布局：

- `NavigationSplitView`
- 独立 `Settings`
- 工具栏里放 `Start / Stop / Jump to Latest`
- 支持文本选择与复制

### 冷静而工程化

这个工具不是展示型产品，不需要花哨动效。视觉重点应是：

- 决策状态一眼可见
- 命令 / 输出 /消息有清晰层次
- 长时间运行时仍然稳定、易扫读

### 明确区分“内容”和“控制”

- 中栏只负责观测
- 右栏负责解释
- 左栏负责导航与会话切换

这样不会把控制按钮和大量日志搅在一起。

## 已落地原型

项目里已经增加了一个 SwiftUI 原型：

- [`Package.swift`](../Package.swift)
- [`Sources/AgentSupervisorMac/CodexSupervisorMacApp.swift`](../Sources/AgentSupervisorMac/CodexSupervisorMacApp.swift)
- [`Sources/AgentSupervisorMac/ContentView.swift`](../Sources/AgentSupervisorMac/ContentView.swift)
- [`Sources/AgentSupervisorMac/Models.swift`](../Sources/AgentSupervisorMac/Models.swift)
- [`Sources/AgentSupervisorMac/CodexRunner.swift`](../Sources/AgentSupervisorMac/CodexRunner.swift)
- [`Sources/AgentSupervisorMac/SettingsView.swift`](../Sources/AgentSupervisorMac/SettingsView.swift)

当前版本已经接入真实 `codex exec` 进程：

- 通过 `Process` 调用 `codex exec --json -o ...`
- 流式读取 stdout 并解析 JSON event
- 在 Swift 里复刻 `Observation -> Decision` 的监督逻辑
- 支持 `Start / Stop` 和首轮 `resume --last`
- 会把 `done command` 本身和它的输出一起写进时间线
- 会把配置与 iteration 历史落盘，重开应用后仍可继续查看
- 会为每次启动分配 session 编号，避免历史 iteration 混淆
- 会捕获 `thread.started` 里的 codex session id，并在侧栏 / Inspector 中展示
- 支持在设置里填写特定 `Resume Session ID`，首轮可直接恢复指定 codex 会话，而不只依赖 `resume --last`
- 支持按 session 过滤 iteration，以及按事件类型过滤时间线
- 提供 `Clear History`，可以清空本地持久化状态
- 启动前会做 preflight，检查 `workdir` 和 `codex bin` 是否可执行

## 本地联调

如果当前机器没有真实 `codex` 可执行文件，可以把 `Codex Bin` 指向仓库里的 mock binary：

- [`scripts/mock_codex`](../scripts/mock_codex)

这个 mock binary 会兼容以下调用形态：

- `mock_codex exec --cd ... --json -o ... "prompt"`
- `mock_codex exec --cd ... --json -o ... resume --last "prompt"`

它会：

- 输出和真实 `codex exec --json` 相同风格的 JSON 行事件
- 写入 `-o` 指定的 `last_message` 文件
- 根据 prompt 内容模拟 `done / question / infra_error / continue` 等分支

这样可以先验证桌面端的进程接线、时间线展示和决策逻辑，再切回真实 `codex`。

设置页里还提供了一个快捷按钮：

- `Use Mock Codex In This Repo`

它会把 `Codex Bin` 自动切到当前 `workdir/scripts/mock_codex`。

配套的契约测试脚本在：

- [`scripts/test_mock_codex_contract.py`](../scripts/test_mock_codex_contract.py)

可直接运行：

```bash
python3 scripts/test_mock_codex_contract.py
```

如果想用一条命令同时检查 mock 契约和本机 Swift 环境，可运行：

```bash
scripts/dev_check_codex_supervisor_mac.sh
```

这个脚本会优先使用 `swift`，如果不在 `PATH`，也会尝试通过 `xcrun --find swift` 找到 Xcode 自带 toolchain。

如果已经在 macOS 上并且只想直接编译桌面端，可运行：

```bash
scripts/build_codex_supervisor_mac.sh
```

也可以显式指定构建配置：

```bash
scripts/build_codex_supervisor_mac.sh release
```

还没有做的部分：

- 更细粒度的暂停 / 恢复控制
- 更明确的 session 管理视图

## 下一步实现建议

如果要继续把它打磨成更完整的产品，下一步应该是：

1. 增加 session 历史与持久化
2. 增加更强的错误恢复和 infra retry 视图
3. 视需要补充“只读查看历史运行”模式

## 为什么这样设计

`codex_supervisor.py` 的本质不是聊天，而是一个自动化监督器。  
所以桌面 UI 的中心不该是“输入框”，而该是：

- 监督状态
- 执行时间线
- 决策可解释性

这也是这套 macOS 设计和普通 AI Chat App 最大的区别。

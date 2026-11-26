# 右 Ctrl 本地听写 · mac-local-dictation

在 Codex、微信等输入框里轻按 **右 Ctrl**，边说边看浅灰色草稿，再按一次就校对术语并写入光标处。适合用中文口述、夹杂 README、Claude、Codex 等英文词的场景。录音、识别、术语校对和个人词典都在自己的 Mac 上，日常使用免费，无需账号或 API Key。

## 让 Agent 安装

把下面这句话发给**运行在目标 Mac 上**的 Codex，或其他支持 Agent Skills、能执行本地命令的 Agent。

> 请安装 GitHub 上 JasperCQ/mac-local-dictation 的 mac-local-dictation Skill，并使用它在这台 Mac 上配置和打开「快捷键听写」。请帮我检查环境、下载模型并构建应用，需要我操作系统授权时告诉我。

也可以使用 Node.js 和 npm 提供的 npx 安装 Skill，在交互提示中选择目标 Agent。

```sh
npx skills add JasperCQ/mac-local-dictation
```

安装后可以这样调用：

> 用 mac-local-dictation 帮我启动右 Ctrl 听写，我想在微信输入框里试一句中英混说。

## 需要什么

- **Apple 芯片 Mac**，能运行 Swift 编译器和 MLX。应用构建目标为 macOS 14+，实际系统兼容性还取决于对应版本的 MLX。开发机实测为 32 GB Apple 芯片 Mac。
- 键盘能发出 **右 Control**。如果键盘只有左 Control（许多 MacBook 内置键盘如此），需要外接带右 Ctrl 的键盘，或自行把一个键映射为右 Control。
- 安装 Skill 的命令需要 Node.js、npm 和 Git。构建应用需要 Xcode Command Line Tools、uv，首次下载模型与 Python 环境需要联网。两份量化权重约 3 GB，请另留依赖和缓存空间。使用公开模型，无需付费订阅。
- 首次使用时，请本人授予应用**麦克风**和**辅助功能**权限。Skill 安装后，Agent 还需要完成模型配置和应用构建。

## 如何听写

1. 点击输入框，轻按并松开右 Ctrl 开始说话。浅灰草稿显示在光标附近；应用未提供光标坐标时，预览靠近输入区域。
2. 再按一次右 Ctrl，本地模型校对术语并写入。它使用系统粘贴，剪贴板会变为本次定稿。按 Esc 可以取消，发送由你决定。
3. 遇到反复写错的专业词，选中刚写入的错词，在菜单栏「听写 → 更正选中的词…」保存正确拼法。Codex 和微信共用这份本机词典。

## 它怎么工作

本地 **Qwen3-ASR-0.6B 4-bit** 生成实时草稿。结束听写时，先应用个人词典，再由 **Qwen3-4B-Instruct-2507 4-bit** 结合上下文从原词和相似术语中选择。校对超时时，直接提交词典处理后的草稿。语音模型完全漏掉的词仍可能需要手动补入。[语音模型](https://huggingface.co/mlx-community/Qwen3-ASR-0.6B-4bit) · [文本模型](https://huggingface.co/mlx-community/Qwen3-4B-Instruct-2507-4bit)

本仓库包含 Skill、Swift 应用源码和安装脚本。模型在首次配置时从对应仓库下载，授权条款见各自模型卡。应用源码及 Skill 使用 [MIT 许可](LICENSE)。

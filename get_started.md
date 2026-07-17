# Get Started：让本地 AI Agent 接管远程服务器执行任务

这份文档面向第一次使用 `remote-server-cowork` 的用户。你不需要先理解 Skill 的内部结构，只需要准备一台能 SSH 登录的远程机器，然后按下面的故事走一遍，就能看到效果。

## 你遇到的问题

假设你现在有一个本地项目，但本地机器跑不了某些任务：

- 本地是 Mac，没有 NVIDIA GPU。
- 你需要在远程机器上跑 CUDA / TensorRT / 大模型推理 / benchmark。
- 你不想一直手动切换本地 shell、远程 shell、编辑器、日志目录和文件传输命令。
- 你希望 AI Agent 能帮你同步代码、远程执行、拉回结果并整理结论。

`remote-server-cowork` 的目标就是解决这个问题：

```text
本地机器：AI Agent 读代码、改代码、写文档、分析结果
远程机器：只负责执行本地跑不了的任务
```

## 5 分钟跑通第一条链路

### 第 1 步：安装 Skill

克隆仓库后，在项目根目录执行：

```bash
bash install.sh --target all
```

这会同时安装到：

- Codex: `${CODEX_HOME:-$HOME/.codex}/skills/remote-server-cowork`
- Claude Code: `$HOME/.claude/skills/remote-server-cowork`

如果你只用其中一个：

```bash
bash install.sh --target codex
bash install.sh --target claude
```

安装后，建议新开一个 Codex 或 Claude Code session，让它重新发现 Skill。

### 第 2 步：准备 SSH alias

你需要先保证自己能从本地登录远程机器。

推荐把连接信息写到 `~/.ssh/config`，例如：

```sshconfig
Host remote-gpu-dev
  HostName 1.2.3.4
  User root
  Port 22
  IdentityFile ~/.ssh/id_remote_gpu
  IdentitiesOnly yes
  ServerAliveInterval 30
  ServerAliveCountMax 4
```

然后本地手动确认一次：

```bash
ssh remote-gpu-dev 'hostname && pwd && whoami'
```

如果是 GPU 机器，再确认：

```bash
ssh remote-gpu-dev 'nvidia-smi'
```

注意：私钥只保存在本地。你不需要、也不应该把私钥内容发给 AI Agent。

### 第 3 步：在项目里创建一个本次任务目录

建议每次远程协作都用独立目录，避免日志和产物到处散落：

```bash
mkdir -p remote-runs/20260624_remote_test/{results,wheels,artifacts}
```

你也可以让 Agent 帮你创建。目录名建议用 `remote-runs/` 或你项目自己的约定，关键是不要和源码混在一起。

### 第 4 步：直接把任务交给 Agent

在 Codex 或 Claude Code 里输入下面这段，把里面的路径替换成你的项目实际情况：

```text
Use $remote-server-cowork.

我的本地项目在当前目录。
远程机器 SSH alias 是 remote-gpu-dev。
远程项目目录希望放在 /mnt/workspace/my-project。
本次测试目录使用 remote-runs/20260624_remote_test。

请帮我：
1. 验证 SSH 和远程基础环境。
2. 检查远程 Python / GPU / CUDA 相关信息。
3. 设计一个白名单同步方案，只同步远程执行需要的代码和配置，不要同步整个 remote-runs 全量目录、logs、.venv、dataset。
4. 把必要文件同步到远程。
5. 在远程执行一个最小 smoke test。
6. 把日志和环境报告拉回本地 remote-runs/20260624_remote_test/results。
7. 总结我现在是否已经具备继续远程调试的条件。
```

如果你已经知道要跑的命令，可以直接写进去：

```text
Use $remote-server-cowork.

远程机器 SSH alias 是 remote-gpu-dev，远程项目目录是 /mnt/workspace/my-project。
请把当前 repo 的 src、tests、pyproject.toml、poetry.lock 同步过去，然后在远程执行：

python -m my_package.benchmark --input remote-runs/20260624_remote_test/artifacts/model.onnx --batch-sizes 1,8,32

要求：
- stdout/stderr 保存到远程 remote-runs/20260624_remote_test/results/benchmark.log
- benchmark 产生的 json/csv 报告拉回本地
- 最后给我一份简短结论，包括环境、命令、结果文件路径、失败原因或下一步建议
```

### 第 5 步：看到预期效果

一次成功的最小流程结束后，你应该能在本地看到类似结构：

```text
remote-runs/20260624_remote_test/
  results/
    remote_doctor.txt
    smoke_test.log
    benchmark.log
    benchmark_report.json
```

Agent 的最终总结应该包含：

- 远程 hostname / GPU / Python / CUDA / 关键依赖版本。
- 同步了哪些文件，没有同步哪些大目录。
- 远程执行了什么命令。
- 日志和报告拉回到了哪里。
- 当前是否可以继续做正式远程调试。
- 如果失败，下一步应该查什么。

## 一个完整用户故事

小林在本地 Mac 上开发一个模型部署项目。模型已经能导出 ONNX，但他本地没有 NVIDIA GPU，所以无法验证 TensorRT engine build 和 GPU benchmark。

过去他的做法是：

1. 本地改代码。
2. 手动 `rsync` 到远程 GPU 机器。
3. SSH 到远程执行命令。
4. 命令失败后手动翻日志。
5. 回本地改代码。
6. 再同步、再执行、再拉日志。

每一步都不难，但不断切换上下文很容易打断思路。

装好 `remote-server-cowork` 后，他只需要告诉 Agent：

```text
Use $remote-server-cowork.
我需要在 remote-gpu-dev 上验证 TensorRT build。
本地是 source of truth，远程只负责执行。
请白名单同步代码，跑 build/parity/benchmark，拉回日志和 engine，然后总结结果。
```

之后 Agent 会按稳定流程推进：

```text
检查 SSH
  -> 检查 GPU / Python / TensorRT
  -> 准备远程任务目录
  -> 白名单同步代码和模型 artifact
  -> 远程执行 TensorRT build
  -> 保存日志和 report
  -> 拉回本地
  -> 汇总结论和后续建议
```

小林仍然负责技术判断，例如“这个数值误差是否可接受”“这个 benchmark 是否支持上线”。但机械操作、文件同步、日志拉取和过程记录交给 Agent 处理。

## 你可以直接复制的 Prompt 模板

### 模板 A：第一次连接远程机器

```text
Use $remote-server-cowork.

这是我第一次用这台远程机器。
SSH alias: <your-ssh-alias>
远程工作目录: <remote-project-root>
本地任务目录: remote-runs/<date>_<task>

请只做准备和环境检查：
1. 验证 SSH 能连通。
2. 检查 hostname、whoami、pwd、uname。
3. 如果有 GPU，检查 nvidia-smi。
4. 检查 python、pip、rsync，以及项目需要的关键 Python package。
5. 把环境报告保存并拉回本地任务目录。
6. 不要修改远程系统配置，不要安装依赖。
```

### 模板 B：同步代码并跑 smoke test

```text
Use $remote-server-cowork.

SSH alias: <your-ssh-alias>
远程项目目录: <remote-project-root>
本地任务目录: remote-runs/<date>_<task>

请帮我设计并执行白名单同步：
- 同步 src、tests、pyproject.toml、lock file 和必要配置。
- 不同步 .git、.venv、remote-runs 全量目录、logs、dataset、历史 checkpoint。
- 如需同步大 artifact，请单独同步到本次任务目录。

同步后，在远程执行：
<your-smoke-test-command>

请保存日志，拉回本地，并总结执行结果。
```

### 模板 C：远程跑 benchmark 并拉回结果

```text
Use $remote-server-cowork.

SSH alias: <your-ssh-alias>
远程项目目录: <remote-project-root>
本地任务目录: remote-runs/<date>_<task>

请在远程执行 benchmark：
<your-benchmark-command>

要求：
- 使用远程项目目录作为工作目录。
- stdout/stderr 写入本次任务目录下的 results/benchmark.log。
- benchmark 生成的 json、csv、txt report 都拉回本地。
- 如果生成二进制 artifact，请计算大小和 sha256。
- 最后总结关键指标和结果路径。
```

## 常见问题

### Agent 会不会看到我的 SSH 私钥？

不会，前提是你按推荐方式使用本地 SSH config。Agent 只需要执行 `ssh <alias> ...`，不需要读取私钥文件内容。

你应该避免把私钥内容复制到聊天窗口，也不要让 Agent `cat ~/.ssh/id_xxx`。

### 为什么推荐白名单同步，而不是 rsync 整个 repo？

因为真实项目里经常有很大的目录：

- `remote-runs/`、`outputs/`、`logs/`
- `.venv/`
- dataset
- checkpoint
- 历史实验结果

如果靠 exclude，很容易漏掉某个大目录。白名单同步更可控：只传远程执行需要的文件。

### 远程机器上可以直接改代码吗？

可以，但不建议把远程改动当作长期 source of truth。

推荐策略：

- 正式源码优先在本地改。
- 远程只改临时脚本、debug runner、本次任务目录里的文件。
- 如果远程改了 tracked 源码，在里程碑或会话结束前拉回本地并看 `git diff`。

### 这个 Skill 会帮我自动创建云 GPU 实例吗？

不会。

它关注的是“已有一台 SSH 可访问远程机器后，如何让本地 Agent 高效协作”。创建实例、开通公网、配置安全组、绑定 EIP 等动作涉及云权限、成本和安全边界，应该由用户明确决策。

### 远程执行失败怎么办？

失败也是有效结果。一次好的失败记录应该包含：

- 执行命令。
- 工作目录。
- 远程环境版本。
- 完整日志路径。
- 错误摘要。
- 已排除的原因。
- 下一步建议。

`remote-server-cowork` 的价值不只是跑成功，也包括让失败可复现、可分析。

## 下一步

当你已经跑通第一条链路后，可以继续让 Agent 做更完整的远程工作：

- 构建 TensorRT engine。
- 对比 ONNXRuntime 和 TensorRT 输出误差。
- 跑不同 batch size 的 benchmark。
- 拉回二进制 artifact 并计算 checksum。
- 写部署验证报告。
- 把临时命令沉淀成项目 CLI 或 CI job。

想看一个完整的端到端真实案例？查看 [examples/](./examples/) 目录，里面有详细的执行过程模拟和预期结果。

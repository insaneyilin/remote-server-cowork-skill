# remote-server-cowork

A universal Agent Skill for Claude Code and Codex that codifies the “local AI agent + remote server execution” collaboration workflow.

`remote-server-cowork` 是一个面向 Claude Code 和 Codex 的通用 Agent Skill，用于”本地 AI agent + 远程服务器执行环境”的协作流程。

第一次使用建议先读：[Get Started](./get_started.md)。

它不绑定某个云厂商，也不绑定特定框架。适用场景包括：

- 本地没有 NVIDIA GPU，需要在远程机器上验证 CUDA / TensorRT / ONNXRuntime / benchmark。
- 本地代码仓库是 source of truth，远程服务器只是执行环境。
- 需要通过 SSH 和 rsync 反复同步代码、模型 artifact、日志和 report。
- 需要把远程调试过程沉淀成可复现、可追溯的工程流程。

## 设计目标

这个 Skill 借鉴了公开社区里几类相关方案的优点：

- 类似 `remote-run-ssh` 的“远程 GPU 执行 + artifact 拉回”思路。
- 类似 OpenHands / SSH skills 的通用 SSH 操作能力。
- 类似 CloudRouter / RunPod skills 的远程算力编排意识。
- 类似 VibeShell / MCP SSH 工具的“让 Agent 管理远程 shell”的交互方式。

但它刻意不做成云资源管理器，也不做成某个平台的 SDK 包装。它的核心价值是工作流约束：

- 本地是控制面，远程是执行面。
- 私钥只留在本地。
- 代码优先本地修改。
- 远程同步使用白名单。
- 中间产物集中放在任务目录。
- 结果、日志、checksum 和报告必须拉回本地。
- 关键环境和失败路径要记录下来。

## 目录结构

```text
remote-server-cowork-skill/
  README.md
  get_started.md
  install.sh
  uninstall.sh
  LICENSE
  .gitignore
  examples/
    finetune-qwen2vl-llamafactory-dsw/
      README.md
  skill/
    remote-server-cowork/
      SKILL.md
      agents/openai.yaml
      references/
        security.md
        provider-notes.md
      scripts/
        remote_doctor.sh
        rsync_whitelist.sh
        pull_results.sh
        remote_job_status.sh
        bootstrap_remote.sh
```

`skill/remote-server-cowork/` 是标准 Skill 目录，可以直接复制到 Claude Code 或 Codex 的 skills 目录。外层 README 和安装脚本是为了方便分发，不属于 Skill 运行时必须内容。

## 安装

克隆仓库后，在项目根目录执行：

```bash
bash install.sh --target all
```

同时安装到 Codex 和 Claude Code。

只安装到 Codex：

```bash
bash install.sh --target codex
```

只安装到 Claude Code：

```bash
bash install.sh --target claude
```

安装到项目本地目录：

```bash
bash install.sh --target codex --dest /path/to/project
```

上面的命令会安装到 `/path/to/project/.codex/skills/remote-server-cowork`。

默认路径：

- Codex: `${CODEX_HOME:-$HOME/.codex}/skills/remote-server-cowork`
- Claude Code: `$HOME/.claude/skills/remote-server-cowork`

安装脚本会先删除目标目录里的旧版本，再复制当前 `skill/remote-server-cowork/`。

## 使用方式

Codex 或 Claude Code 中可以直接说：

```text
Use $remote-server-cowork to verify my SSH access to remote-gpu-dev, sync this repo by whitelist, run TensorRT benchmark remotely, and pull logs back locally.
```

也可以自然语言触发，例如：

```text
我本地没有 GPU，需要让 agent 通过 SSH 去远程 T4 机器上跑 TensorRT build 和 benchmark，同时把日志拉回本地分析。
```

Skill 触发后，Agent 会按以下顺序工作：

1. 明确本地 repo、远程 host alias、远程目录和本次测试目录。
2. 检查 SSH 和远程环境。
3. 建立任务级目录。
4. 用白名单同步必要文件。
5. 在远程执行命令并保存日志。
6. 拉回结果、日志、报告和重要 artifact。
7. 在本地总结环境、命令、结果、失败和后续建议。

## 端到端示例

| 场景 | 云环境 | 框架 | 链接 |
| --- | --- | --- | --- |
| LoRA 微调 Qwen2-VL | 阿里云 PAI-DSW (A10) | LLaMA Factory | [examples/finetune-qwen2vl-llamafactory-dsw](./examples/finetune-qwen2vl-llamafactory-dsw/) |

这些示例展示了完整的用户 prompt、Agent 执行动作和预期结果。如果你使用其他云或框架，流程是完全类似的——只需替换 SSH alias、远程路径和执行命令。

## 推荐 SSH 配置

把连接细节放进 `~/.ssh/config`：

```sshconfig
Host remote-gpu-dev
  HostName <host-or-ip>
  User <user>
  Port <port>
  IdentityFile ~/.ssh/<private-key-file>
  IdentitiesOnly yes
  ServerAliveInterval 30
  ServerAliveCountMax 4
```

之后让 Agent 只使用：

```bash
ssh remote-gpu-dev 'hostname && nvidia-smi'
```

这样私钥仍然留在本地，Agent 不需要读取私钥内容。

## 白名单同步示例

创建 `sync_manifest.txt`：

```text
pyproject.toml
poetry.lock
src
tests
remote-runs/20260623_gpu_test/checkpoints/best_model.pt
```

同步：

```bash
bash skill/remote-server-cowork/scripts/rsync_whitelist.sh \
  remote-gpu-dev \
  /mnt/workspace/project \
  sync_manifest.txt \
  .
```

大文件建议单独传，避免全量 repo 同步误带旧数据：

```bash
rsync -av --progress --partial \
  remote-runs/20260623_gpu_test/wheels/ \
  remote-gpu-dev:/mnt/workspace/project/remote-runs/20260623_gpu_test/wheels/
```

## 远程环境检查示例

```bash
bash skill/remote-server-cowork/scripts/remote_doctor.sh \
  remote-gpu-dev \
  remote-runs/20260623_gpu_test/results/remote_doctor.txt
```

报告会包含：

- hostname / user / uname
- `nvidia-smi`
- Python 版本
- PyTorch / ONNX / ONNXRuntime / TensorRT 版本
- `trtexec` / `rsync` 等工具是否存在

## 远程依赖安装示例

```bash
# 从本地 requirements 文件安装
bash skill/remote-server-cowork/scripts/bootstrap_remote.sh \
  remote-gpu-dev \
  /mnt/workspace/project \
  ./requirements-remote.txt

# 只检查远程已安装的包
bash skill/remote-server-cowork/scripts/bootstrap_remote.sh \
  remote-gpu-dev \
  /mnt/workspace/project \
  --check-only
```

## 远程后台任务管理示例

```bash
# 启动后台任务（保存 PID）
ssh remote-gpu-dev 'cd /mnt/workspace/project && \
  mkdir -p task && { \
    nohup python train.py > task/train.log 2>&1 & \
    echo $! > task/train.pid; \
  }'

# 查询任务状态
bash skill/remote-server-cowork/scripts/remote_job_status.sh \
  remote-gpu-dev \
  /mnt/workspace/project/task/train.pid \
  /mnt/workspace/project/task/train.log
```

输出：
```
STATUS=RUNNING PID=12345 ELAPSED=01:23:45
CMD=python train.py
--- LOG (last 30 lines): /mnt/workspace/project/task/train.log ---
...
```

## 拉回结果示例

```bash
# 拉回整个 results 目录
bash skill/remote-server-cowork/scripts/pull_results.sh \
  remote-gpu-dev \
  /mnt/workspace/project/task/results \
  ./remote-runs/task/results

# 只拉回 json 和 log 文件
bash skill/remote-server-cowork/scripts/pull_results.sh \
  remote-gpu-dev \
  /mnt/workspace/project/task \
  ./remote-runs/task \
  --include "*.json" --include "*.log"
```

## 安全边界

这个 Skill 明确要求：

- 不读取、不打印、不复制私钥。
- 不默认开放公网端口。
- 不默认访问生产数据。
- 不默认修改系统 driver / CUDA / kernel。
- 不默认删除远程目录。
- 不把远程生成的临时代码当成 source of truth。

需要用户明确确认的动作：

- 公网暴露、NLB / DNAT / EIP / security group 调整。
- 删除、格式化、停止实例、重装驱动。
- 访问生产数据库、生产 bucket、客户数据。
- 上传模型到生产 bucket 或执行模型转正。
- 启动高成本实例或长期任务。

## 目前边界

它是 instruction-first workflow，不是全自动云平台编排工具。它不会自动创建云 GPU 实例，也不会替代 Terraform、Ansible、RunPod CLI 或云厂商 SDK。

这也是有意为之：不同团队的云权限、网络、成本、安全边界差异很大。把 Skill 做成工作流约束，比做成强绑定平台的脚本更容易复用。

后续可以考虑增加：

- provider-specific references：例如 Aliyun DSW、RunPod、EC2、GCP VM 的详细配置说明。
- `remote_workspace_archive.sh`：打包远程任务目录用于长期归档。

## 验证

安装后建议新开一个 Codex / Claude Code session，验证 Skill 是否出现在可用 Skill 列表中。

如果你有 Codex skill validator，也可以用它检查：

```bash
python <path-to-validator>/quick_validate.py skill/remote-server-cowork
```

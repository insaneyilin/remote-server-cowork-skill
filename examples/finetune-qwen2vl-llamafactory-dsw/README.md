# 示例：在阿里云 PAI-DSW 上使用 LLaMA Factory LoRA 微调 Qwen2-VL

本示例完整展示了一次"本地 AI Agent + 远程 GPU 服务器"协作微调多模态模型的全过程。你可以把它当作参考，了解 `remote-server-cowork` 这个 Skill 实际用起来是什么样子。

**适用对象**：本地 Mac 没有 NVIDIA GPU，需要在远程 GPU 机器上跑训练/微调任务的开发者。

**预计时间**：Agent 交互约 20-30 分钟（含训练等待）。

**前置条件**：

- 一个已启动的阿里云 PAI-DSW 实例（GPU 类型 A10 或更高）
- DSW 实例已开启 SSH 访问（在 PAI 控制台 -> 实例详情 -> 远程连接中获取）
- 本地已配置好 SSH 免密登录
- 远程实例上已 clone 好 LLaMA Factory（或愿意让 Agent 帮你 clone）

> 本示例基于 LLaMA Factory v0.9+ 和 Qwen2-VL-2B-Instruct。如果你使用更新版本且命令有变化，7 步工作流仍然适用——只需调整执行命令。

---

## 1. 场景说明

```text
本地 Mac（无 GPU）                      远程 PAI-DSW（A10 24GB）
─────────────────────                   ─────────────────────────
AI Agent 在这里运行                      SSH 可达的执行环境
写 prompt、改配置、分析结果               CUDA 12.x + PyTorch + Transformers
通过 rsync 推送数据和配置                 运行 LLaMA Factory 训练
拉回日志、loss 曲线、adapter             存放模型权重和临时产物
```

**目标**：用 LoRA 在 200 条自定义 VQA 数据上微调 Qwen2-VL-2B，评估效果，把 adapter 拉回本地。

**为什么需要这个 Skill**：如果手动操作，你需要反复切换本地终端和远程 shell，手动 rsync，手动翻日志。用了这个 Skill，Agent 按标准流程自动推进，你只需要做技术判断（比如 loss 是否收敛、评估指标是否可接受）。

---

## 2. SSH 配置

在 PAI 控制台找到 DSW 实例的 SSH 连接信息后，写入 `~/.ssh/config`：

```sshconfig
Host dsw-gpu
  HostName China-East-Region-Endpoint   # PAI 控制台 -> 实例 -> 远程连接 -> SSH 地址
  User root
  Port China-East-Region-Port           # DSW 通常使用非标准端口
  IdentityFile ~/.ssh/id_dsw
  IdentitiesOnly yes
  ServerAliveInterval 30
  ServerAliveCountMax 4
```

> DSW 的 SSH 端点格式因地域不同而异。上海地域通常是 `dsw-gateway-cn-shanghai.data.aliyun.com` + 一个动态端口。具体以控制台显示为准。

本地手动验证一次：

```bash
ssh dsw-gpu 'hostname && nvidia-smi --query-gpu=name,memory.total --format=csv,noheader'
```

预期输出类似：

```
dsw-xxxxx
NVIDIA A10, 23028 MiB
```

---

## 3. 用户 Prompt

以下是你在 Claude Code 或 Codex 中输入的完整 prompt：

```text
Use $remote-server-cowork.

我的本地项目在当前目录。
远程机器 SSH alias 是 dsw-gpu。
远程项目目录是 /mnt/workspace/LLaMA-Factory。
本次任务目录使用 remote-runs/20260714_qwen2vl_lora。

请帮我完成以下任务：
1. 验证 SSH 和远程 GPU 环境。
2. 把本地 data/ 目录下的自定义 VQA 数据集和 configs/qwen2vl_lora_sft.yaml 配置文件同步到远程。
3. 在远程用 LLaMA Factory CLI 启动 LoRA 微调训练。
4. 训练结束后，把日志、loss 记录、adapter 模型拉回本地。
5. 给我一份总结报告，包括环境、训练参数、结果和下一步建议。
```

这个任务适合 Skill 的 Iterative Session 模式。以下把一次完整会话展开为 7 个示例步骤。

---

## 4. Agent 执行过程

### Step 1：明确边界

Agent 首先确认工作参数：

```text
确认工作边界：
- 本地 repo：/Users/you/projects/my-vqa-finetune
- 远程 SSH alias：dsw-gpu
- 远程项目目录：/mnt/workspace/LLaMA-Factory
- 本次任务目录：remote-runs/20260714_qwen2vl_lora
- 预期产物：LoRA adapter、训练日志、loss 曲线
```

### Step 2：验证远程环境

Agent 先用 helper 收集环境信息，并把报告直接保存在本地任务目录：

```bash
bash skill/remote-server-cowork/scripts/remote_doctor.sh \
  dsw-gpu \
  remote-runs/20260714_qwen2vl_lora/results/remote_doctor.txt
```

然后针对本次训练补充检查：

```bash
ssh dsw-gpu 'set -e; hostname; whoami; uname -a'
```

```
dsw-7f8b2c
root
Linux dsw-7f8b2c 5.15.0-1052-aws #57-Ubuntu SMP x86_64 GNU/Linux
```

```bash
ssh dsw-gpu 'nvidia-smi'
```

<details>
<summary>nvidia-smi 完整输出</summary>

```
Thu Jul 14 10:23:45 2026
+-----------------------------------------------------------------------------+
| NVIDIA-SMI 535.129.03   Driver Version: 535.129.03   CUDA Version: 12.2     |
|-------------------------------+----------------------+----------------------+
| GPU  Name        Persistence-M| Bus-Id        Disp.A | Volatile Uncorr. ECC |
| Fan  Temp  Perf  Pwr:Usage/Cap|         Memory-Usage | GPU-Util  Compute M. |
|===============================+======================+======================|
|   0  NVIDIA A10          On   | 00000000:00:07.0 Off |                    0 |
|  0%   32C    P8    15W / 150W |      0MiB / 23028MiB |      0%      Default |
+-------------------------------+----------------------+----------------------+
```

</details>

```bash
ssh dsw-gpu python - <<'PY'
import platform
import torch, transformers, peft
print(f"Python: {platform.python_version()}")
print(f"PyTorch: {torch.__version__}, CUDA available: {torch.cuda.is_available()}")
print(f"Transformers: {transformers.__version__}")
print(f"PEFT: {peft.__version__}")
PY
```

```
Python: 3.10.14
PyTorch: 2.3.0+cu121, CUDA available: True
Transformers: 4.44.2
PEFT: 0.12.0
```

```bash
ssh dsw-gpu 'command -v llamafactory-cli && llamafactory-cli version'
```

```
/opt/conda/bin/llamafactory-cli
LLaMA Factory v0.9.1
```

Agent 确认环境满足要求，基础环境报告已经写入本地 `remote_doctor.txt`。

### Step 3：准备任务目录

```bash
ssh dsw-gpu 'mkdir -p /mnt/workspace/LLaMA-Factory/remote-runs/20260714_qwen2vl_lora/{results,logs}'
```

同时在本地创建对应目录：

```bash
mkdir -p remote-runs/20260714_qwen2vl_lora/results
```

### Step 4：白名单同步

Agent 生成同步清单 `remote-runs/20260714_qwen2vl_lora/sync_manifest.txt`：

```text
data/my_vqa_dataset.json
data/dataset_info.json
data/images/
configs/qwen2vl_lora_sft.yaml
```

> 注意：LLaMA Factory 本身已经在远程，不需要同步。只推送自定义数据和训练配置。

执行同步：

```bash
rsync -az --progress \
  --files-from=remote-runs/20260714_qwen2vl_lora/sync_manifest.txt \
  ./ dsw-gpu:/mnt/workspace/LLaMA-Factory/
```

```
sending incremental file list
data/my_vqa_dataset.json
          45,230 100%   12.50MB/s    0:00:00 (xfr#1, to-chk=202/204)
data/dataset_info.json
             312 100%  304.69kB/s    0:00:00 (xfr#2, to-chk=201/204)
data/images/
...
configs/qwen2vl_lora_sft.yaml
           1,024 100%    1.00MB/s    0:00:00 (xfr#203, to-chk=0/204)
```

Agent 确认 204 个文件同步完成（200 张图片 + 数据集 JSON + dataset_info + 配置）。

### Step 5：远程执行训练

训练配置文件 `configs/qwen2vl_lora_sft.yaml` 内容如下：

```yaml
### model
model_name_or_path: Qwen/Qwen2-VL-2B-Instruct

### method
stage: sft
do_train: true
finetuning_type: lora
lora_target: all
lora_rank: 8
lora_alpha: 16

### dataset
dataset: my_vqa_dataset
template: qwen2_vl
cutoff_len: 2048

### output
output_dir: remote-runs/20260714_qwen2vl_lora/results/adapter_model
logging_dir: remote-runs/20260714_qwen2vl_lora/logs

### train
per_device_train_batch_size: 2
gradient_accumulation_steps: 4
num_train_epochs: 3
learning_rate: 1.0e-4
lr_scheduler_type: cosine
warmup_ratio: 0.1
bf16: true
logging_steps: 10
save_steps: 50
```

Agent 启动后台训练并保存 PID：

```bash
ssh dsw-gpu 'cd /mnt/workspace/LLaMA-Factory && \
  { \
    nohup llamafactory-cli train configs/qwen2vl_lora_sft.yaml \
      > remote-runs/20260714_qwen2vl_lora/results/train.log 2>&1 & \
    echo $! > remote-runs/20260714_qwen2vl_lora/results/train.pid; \
  }'
```

训练期间，Agent 用 helper 查询进程并查看日志尾部：

```bash
bash skill/remote-server-cowork/scripts/remote_job_status.sh \
  dsw-gpu \
  /mnt/workspace/LLaMA-Factory/remote-runs/20260714_qwen2vl_lora/results/train.pid \
  /mnt/workspace/LLaMA-Factory/remote-runs/20260714_qwen2vl_lora/results/train.log \
  --tail 40
```

```text
STATUS=RUNNING PID=12345 ELAPSED=00:06:18
CMD=llamafactory-cli train configs/qwen2vl_lora_sft.yaml
```

<details>
<summary>训练日志片段（尾部）</summary>

```
[2026-07-14 10:35:12] ***** Running training *****
[2026-07-14 10:35:12]   Num examples = 200
[2026-07-14 10:35:12]   Num Epochs = 3
[2026-07-14 10:35:12]   Instantaneous batch size per device = 2
[2026-07-14 10:35:12]   Total train batch size (w. parallel & accumulation) = 8
[2026-07-14 10:35:12]   Gradient Accumulation steps = 4
[2026-07-14 10:35:12]   Total optimization steps = 75
...
{'loss': 2.341, 'learning_rate': 4.2e-05, 'epoch': 0.4}
{'loss': 1.856, 'learning_rate': 8.9e-05, 'epoch': 0.8}
{'loss': 1.204, 'learning_rate': 1.0e-04, 'epoch': 1.2}
{'loss': 0.873, 'learning_rate': 9.1e-05, 'epoch': 1.6}
{'loss': 0.612, 'learning_rate': 7.0e-05, 'epoch': 2.0}
{'loss': 0.489, 'learning_rate': 4.5e-05, 'epoch': 2.4}
{'loss': 0.421, 'learning_rate': 2.1e-05, 'epoch': 2.8}
...
[2026-07-14 10:47:38] ***** Training completed *****
[2026-07-14 10:47:38]   Training Loss: 0.42
[2026-07-14 10:47:38]   Total training time: 12min 26s
```

</details>

约 12 分钟后，状态变为 `STATUS=NOT_RUNNING`，日志尾部显示 `Training completed`。Agent 据此确认训练完成。

### Step 6：拉回结果

```bash
bash skill/remote-server-cowork/scripts/pull_results.sh \
  dsw-gpu \
  /mnt/workspace/LLaMA-Factory/remote-runs/20260714_qwen2vl_lora/results \
  remote-runs/20260714_qwen2vl_lora/results

bash skill/remote-server-cowork/scripts/pull_results.sh \
  dsw-gpu \
  /mnt/workspace/LLaMA-Factory/remote-runs/20260714_qwen2vl_lora/logs \
  remote-runs/20260714_qwen2vl_lora/results/logs
```

Agent 验证 adapter 文件完整性：

```bash
ls -lh remote-runs/20260714_qwen2vl_lora/results/adapter_model/
```

```
total 28M
-rw-r--r-- 1 user staff  682 Jul 14 10:47 adapter_config.json
-rw-r--r-- 1 user staff  28M Jul 14 10:47 adapter_model.safetensors
-rw-r--r-- 1 user staff  414 Jul 14 10:47 README.md
-rw-r--r-- 1 user staff  238 Jul 14 10:47 special_tokens_map.json
-rw-r--r-- 1 user staff 1.2K Jul 14 10:47 training_args.bin
```

### Step 7：总结与报告

Agent 在本地生成总结报告（见下一节）。

---

## 5. 本地结果目录

任务完成后，本地项目中新增的文件结构：

```text
remote-runs/20260714_qwen2vl_lora/
  sync_manifest.txt
  results/
    remote_doctor.txt
    train.log
    train.pid
    logs/
      events.out.tfevents.1720949712...
    adapter_model/
      adapter_config.json
      adapter_model.safetensors
      README.md
      special_tokens_map.json
      training_args.bin
```

---

## 6. Agent 总结报告示例

以下是 Agent 在任务结束时输出的总结（也会保存在本地）：

---

### 微调总结 — Qwen2-VL-2B LoRA on Custom VQA

#### 远程环境

| 项目 | 值 |
|------|-----|
| 主机 | dsw-gpu (dsw-7f8b2c, 上海地域) |
| GPU | NVIDIA A10 24GB |
| Driver | 535.129.03 |
| CUDA | 12.2 |
| Python | 3.10.14 |
| PyTorch | 2.3.0+cu121 |
| Transformers | 4.44.2 |
| PEFT | 0.12.0 |
| LLaMA Factory | 0.9.1 |

#### 训练配置

| 参数 | 值 |
|------|-----|
| 基座模型 | Qwen/Qwen2-VL-2B-Instruct |
| 微调方法 | LoRA (rank=8, alpha=16, target=all) |
| 数据集 | 200 条自定义 VQA |
| Batch size (effective) | 8 (2 x 4 accumulation) |
| Epochs | 3 |
| Learning rate | 1e-4 (cosine, warmup 10%) |
| Precision | bf16 |

#### 结果

| 指标 | 值 |
|------|-----|
| 最终训练 loss | 0.42 |
| 训练时长 | 12 min 26s |
| Adapter 大小 | 28 MB |
| GPU 峰值显存 | ~18 GB |

#### 本地产物路径

- Adapter: `remote-runs/20260714_qwen2vl_lora/results/adapter_model/`
- 训练日志: `remote-runs/20260714_qwen2vl_lora/results/train.log`
- TensorBoard logs: `remote-runs/20260714_qwen2vl_lora/results/logs/`

#### 下一步建议

1. 在验证集上跑评估：再给 Agent 一个 prompt，让它在远程跑 `llamafactory-cli eval`
2. 如果指标满意，合并 adapter：`llamafactory-cli export` 生成完整模型
3. 本地测试推理（2B 模型 CPU 可跑，速度较慢）
4. 记得关闭 DSW 实例以节省费用

---

## 7. 变体与建议

### 换更大的模型

如果用 Qwen2-VL-7B，主要调整：
- GPU 需要 A100 40GB 或使用 QLoRA（4bit 量化 + LoRA）
- 配置中加 `quantization_bit: 4`
- Batch size 可能需要降到 1

### 换不同数据集格式

LLaMA Factory 支持多种数据格式。多模态数据需要在 `dataset_info.json` 中注册：

```json
{
  "my_vqa_dataset": {
    "file_name": "my_vqa_dataset.json",
    "formatting": "sharegpt",
    "columns": {
      "messages": "conversations",
      "images": "images"
    }
  }
}
```

### 多 GPU 训练

DSW 如果有多卡实例，在配置中加：

```yaml
deepspeed: examples/deepspeed/ds_z2_config.json
```

或直接在命令前加 `CUDA_VISIBLE_DEVICES=0,1`。

### 费用提醒

- PAI-DSW A10 实例约 10-15 元/小时（按量付费，具体以控制台为准）
- 本示例训练约 12 分钟，总计费用约 2-3 元
- **训练结束后记得停止实例**

---

## 8. 其他云平台适配

这个 Skill 不绑定阿里云。如果你用其他平台，只需调整 SSH 配置和远程路径：

| 概念 | PAI-DSW | RunPod | Lambda Labs | AWS/GCP |
|------|---------|--------|-------------|---------|
| SSH 获取方式 | PAI 控制台 -> 远程连接 | Pod SSH endpoint | Instance SSH | EC2/GCE SSH |
| 默认用户 | root | root | ubuntu | ec2-user / ubuntu |
| 工作目录 | /mnt/workspace | /workspace | /home/ubuntu | /home/ubuntu |
| GPU 选择 | 创建实例时选 | Pod 模板 | Instance type | Instance type |
| 持久化 | 实例停止后 /mnt/workspace 保留 | Volume mount | 实例存活期间 | EBS/PD |

**核心不变的是**：验证、同步、执行、拉回、总结这条主线在所有平台上都一样。本示例只是把 Iterative Session 展开成了 7 个具体步骤；切换平台时主要调整 SSH 配置和远程路径。

# CI: macOS arm64 (Metal) 编译腿 设计

- 日期: 2026-12-22
- 分支: `feat/ci-mac-arm64`（批次 `ci-mac-arm64`，基于 master `0e544472b`）
- 状态: 已批准（方案 A）

## 背景

fork 的发布流水线 `.github/workflows/build-combined-backends.yml`（push master /
workflow_dispatch 触发，产物发 OSS、Hugging Face、ModelScope）目前只有 6 个产物：
cuda / hip / sycl + vulkan，各 Windows x64 与 Ubuntu x64。缺 macOS arm64 产物，
Apple Silicon 机器拿不到引擎。

上游 `release.yml` 的 `macos-cpu` 腿已有 arm64 Metal 构建，但只在打 tag 时运行，
且只发 GitHub Releases、不进 OSS，无法直接复用。

## 目标 / 非目标

目标:
- `build-combined-backends.yml` 新增 macOS arm64 产物 `llama-metal-macos-arm64.zip`，
  随现有 publish-oss / publish-hf / publish-modelscope 一同发布，manifest / sha256 逻辑不变。
- `miaosoft/scripts/install/install.sh` 支持 macOS：安装到
  `{PREFIX}/engine/llama-cpp-macos/{gpu_vendor}/{version}`。

非目标:
- macOS Vulkan（MoltenVK）、Intel x64 macOS。
- `install.bat` 不动。
- install 脚本改动不加入 push paths 过滤（避免为改脚本跑整轮构建）。

## 方案对比

| 方案 | 结论 |
|---|---|
| A: 在 build-combined-backends.yml 加 mac 腿，复用 publish | 采用；改动集中，`*.zip` 通配自动带上新产物 |
| B: 独立 workflow build-macos.yml | 弃；要复制 OSS / HF / ModelScope 三套发布逻辑 |
| C: 启用上游 release.yml macOS 腿 | 弃；tag 触发、只发 GitHub Releases、不进 OSS |

后端选型: 仅 Metal。Apple Silicon 上 Metal 即原生 GPU 路径，Vulkan 经 MoltenVK
无实际收益，上游 release 也不出 macOS Vulkan。

## 设计

### 1. 构建任务 `metal-macos-arm64`

- `runs-on: macos-latest`（GitHub 当前映射 Apple Silicon），
  `if` 与其他构建腿相同（排除 schedule / touch-only）。
- `continue-on-error: true`：首期非阻塞，mac 腿失败不拖累另外 6 个产物发布；
  稳定后改为阻塞。
- 步骤: Clone（浅克隆，BUILD_NUMBER / COMMIT 显式传入，不需要全量历史）
  -> Test install script -> ccache（key `combined-macos-latest-metal`，2G）
  -> Compute version（与其他腿相同） -> Build -> Pack -> Upload。
- Build 对齐上游 `release.yml` macos-cpu arm64 腿:
  - shared 构建（CMake 在 macOS 默认 shared），`CMAKE_INSTALL_RPATH='@loader_path'` +
    `CMAKE_BUILD_WITH_INSTALL_RPATH=ON`，dylib 与可执行文件同目录即可加载；不设 `GGML_BACKEND_DL`，单后端无需 DL。
    不走静态：`BUILD_SHARED_LIBS=OFF` 时 ggml-rpc 的 Apple RDMA 弱链接符号无法解析
    （ggml/src/ggml-rpc/CMakeLists.txt:39-43），上游 macos-cpu 腿同样是 shared。
  - `-DGGML_METAL_EMBED_LIBRARY=ON`（shader 内嵌进二进制，分发不依赖源码目录；`GGML_METAL` 在 Apple 上默认 ON，不显式传）。
  - `-DCMAKE_OSX_DEPLOYMENT_TARGET=13.3`（macOS Ventura 13.3+ 可运行）。
  - `-DCMAKE_BUILD_TYPE=Release`、`LLAMA_BUILD_NUMBER` / `LLAMA_BUILD_COMMIT`、现有 `CMAKE_ARGS`。
  - 目标 `llama-cli llama-server ggml-rpc-server`，`-j $(sysctl -n hw.logicalcpu)`。
- Pack: `build/bin` 写 VERSION、拷 `install.sh` 与 LICENSE，
  `zip -r -y llama-metal-macos-arm64.zip`（与其他腿同为 zip，publish 用 `*.zip` 通配）。

### 2. 缓存保活 `cache-keepalive-mac`

- `runs-on: macos-latest`，仅 schedule / touch-only 运行，
  restore-keys 前缀 `ccache-combined-macos-latest-metal-`。
- 必须在本 workflow 内（跨 workflow restore 不到缓存，见文件头注释）。

### 2b. install 脚本回归测试 `install-script-test`

- ubuntu-22.04，运行 `miaosoft/scripts/install/test-install.sh`（mock `uname` 分别走 Darwin / Linux 分支）。
- 阻塞型，列入三个 publish 的 `needs`：所有产物都打包 install.sh，脚本坏了不该发。
- mac 腿 Clone 后也跑一遍（真实 Darwin + bash 3.2）。

### 3. 发布

- publish-oss / publish-hf / publish-modelscope 的 `needs` 加 `metal-macos-arm64` 与 `install-script-test`。
- 下载用 `merge-multiple` + `*.zip` 通配，mac 包自动纳入；manifest / sha256 不改。

### 4. 触发路径

- push paths 加 `ggml/src/ggml-metal/**`，Metal shader / 源码改动触发构建。

### 5. 文件头注释

- "6 combined-backend deliverables" 改为 7，补 mac 腿一句说明。

### 6. install.sh 跨平台安装路径

- `uname -s` 为 Darwin -> `engine/llama-cpp-macos/{gpu_vendor}/{version}`，
  否则保持 `engine/llama-cpp-linux/...`。
- 头部注释与 help 文案改为 Linux/macOS，其余逻辑（参数解析、环境变量写入、复制）不动。

## 验证

- YAML 可解析（PyYAML），可装则跑 actionlint。
- Git Bash 下 mock `uname` 分别走 Darwin / Linux 分支，检查安装目录与复制结果；CI 由阻塞任务 `install-script-test` 跑同一脚本。
- `git diff --check` 无空白错误。
- 真实构建结果以 push 后 GitHub Actions 运行为准。

## 流程说明

- 用户选择本批直接在主工作区 `feat/ci-mac-arm64` 分支工作，放弃 worktree 隔离
  （工作区外建目录被沙箱拒绝、审批不可用），主工作区无其他 WIP（仅未跟踪 `.zcode/`）。
- 合回 master 与 push 前单独向用户确认。
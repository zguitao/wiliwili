# wiliwili Switch `nvtegra` 硬解崩溃修复文档与安装说明

- **基于版本**：`xfangfang/wiliwili` v1.6.0（`88e5876`，OpenGL 版）
- **修复分支**：`https://github.com/zguitao/wiliwili/tree/fix-switch-nvtegra-uaf`
- **发布页面**：`https://github.com/zguitao/wiliwili/releases/tag/v1.6.0-nvtegra-fix`
- **成品 Build ID**：`ED36B9B3BE7B1A7D07A6463261D055542DDFCAF9`

---

## 一、问题现象与根因分析

### 1. 现象
在 Nintendo Switch（大气层 Atmosphère）上使用原版 `wiliwili v1.6.0` 播放 B 站视频时，会在特定视频/集数的固定时间点或重复播放时卡死并报错退出：**「由于发生错误，软件已关闭。」**（大气层错误码 `2168-0002` / `0x4A8`，`Data Abort`）。

### 2. 根因定位
通过对 Switch 内存卡 `atmosphere/crash_reports/` 下全部 19 份历史崩溃日志进行反汇编，确认全部崩溃均来自内置 `switch-ffmpeg 7.1` 的 **`nvtegra` 硬件解码模块**（`libavcodec/nvtegra_decode.c`）：
- `FFNVTegraDecodeFrame` 结构体中保存了指向解码器上下文 `FFNVTegraDecodeContext` 的无引用计数裸指针 `tf->ctx`；
- 当视频重播、跳帧或流参数变化触发 `ff_nvtegra_decode_uninit()` 释放 `ctx` 后，解码队列里尚未完成收尾的 `AVFrame` 在执行 `fdd->post_process` 回调（`ff_nvtegra_wait_decode()`）时，仍会访问已释放的 `tf->ctx`，触发 **Use-After-Free**：
  - 访问已被清零的 `ctx->hw_device_ref` → 空指针解引用崩溃（`Address = 0x8`）；
  - 访问已被复用的内存 → 野指针解引用崩溃（如 `Address = 0x95b2302b1028d8a8`）；
  - 写入已释放内存 → 破坏 `malloc` 堆链表，导致后续硬解帧池分配时崩溃。
- 此外，`ff_nvtegra_wait_decode()` 在检查 `if (!tf->in_flight)` 之前就直接解引用了 `ctx->hw_device_ref->data`；`nvtegra_fdd_priv_free()` 在判空 `if (!tf)` 前解引用了 `tf->ctx`；`ff_nvtegra_start_frame()` 在缓冲池分配失败时未清理 `fdd->hwaccel_priv`。

---

## 二、修复内容与仓库改动清单

| 文件路径 | 改动说明 |
| :--- | :--- |
| `scripts/switch/ffmpeg/nvtegra_uaf_fix.patch` | 核心补丁：从 `FFNVTegraDecodeFrame` 移除裸指针 `tf->ctx`，改为独立持有 `av_buffer_ref(ctx->hw_device_ref)` 引用计数并保存 `channel` / `status_off` / `is_nvjpg`；提前 `in_flight` 与空指针检查；修复 `start_frame` 失败路径悬空指针。 |
| `scripts/switch/ffmpeg/PKGBUILD` | 在 `prepare()` 阶段自动应用 `nvtegra_uaf_fix.patch`。 |
| `scripts/build_switch.sh` | 在 `devkitpro/devkita64` 容器中现场通过 `dkp-makepkg` 编译并安装修补后的 `switch-ffmpeg`，再编译链接 `wiliwili.nro`（保留 `-DBUILTIN_NSP=ON` 与 4 核软解）。 |
| `.github/workflows/build_switch_fix.yml` | 专用 Switch 修复版 GitHub Actions 自动编译工作流。 |

---

## 三、安装方法

### 情况 A：已有旧版 wiliwili（覆盖升级，最常用）
1. 从 Release 页面下载 **`wiliwili-NintendoSwitch-v1.6.0-nvtegra-fix.zip`**；
2. 将 Switch 通过数据线连接电脑，在 Switch 上打开 **DBI → Run MTP Responder**（或拔出内存卡用读卡器连电脑）；
3. 将压缩包里的 `switch` 文件夹解压覆盖到 **Switch 内存卡根目录**（确保最终路径为 `SD:/switch/wiliwili/wiliwili.nro`）；
4. 拔线后直接点击 Switch 桌面原有的 wiliwili 图标即可使用（不会丢失原有 B 站登录状态和设置）。

### 情况 B：全新 Switch / 重装系统后首次安装
1. 按上述步骤将 `switch` 文件夹解压到 **Switch 内存卡根目录**（`SD:/switch/wiliwili/wiliwili.nro`）；
2. 在 Switch 上**按住 `R` 键点击任意一款游戏**（或点击相册）进入 **hbmenu（自制软件菜单）**，找到并打开 `wiliwili`；
3. 如需在 Switch 桌面生成快捷图标：进入 wiliwili 的 **设置 → 实用工具**，点击安装桌面图标即可（本修复版已内置 NSP 转发器）；
4. 安装完成后，以后直接从 Switch 桌面点击 wiliwili 图标启动即可。

### 推荐播放设置
- **硬件解码**：开启（本版本已修复硬解崩溃，支持 H.264 / H.265 原生硬解）
- **解码缓存**：`0 MB`（关闭，避免占用 Switch 有限内存）
- **默认画质**：`1080P60` 或 `1080P 高清`（Switch 最高输出 1080P，无需强制拉取 4K）

---

## 四、后续如需自行重新编译
本仓库已配置好 GitHub Actions（`.github/workflows/build_switch_fix.yml`）：
1. 打开 GitHub 仓库的 **Actions** 页面；
2. 选择左侧的 **Build Switch nvtegra UAF Fix**；
3. 点击 **Run workflow**（分支选择 `fix-switch-nvtegra-uaf`），约 10 分钟后即可在产物（Artifacts）中下载最新编译好的 `wiliwili.nro`。

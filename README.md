# 桌面小灵宠 · Desktop Spirit Pet

本分支基于 `1dc9c18`，包含桌宠和 TreeDock 的性能优化。桌宠复用任务解析结果，按需启动消息监测，详情面板收起时减少重绘。TreeDock 合并了窗口定位和工作区维护，音乐暂停时停止计算音柱，播放时仍每 40 毫秒刷新。

## 安装 0.0.3

在 [GitHub Releases](https://github.com/ChiHo120/desktop-spirit-pet/releases/tag/v0.0.3) 下载 `desktop-layout-0.0.3-windows-x64.zip`。完整解压，打开 `安装.exe`，选择桌宠和任务栏的安装目录。登录自启默认不勾选。升级前请先退出旧版并备份原目录。详见[安装说明](installer/安装说明.txt)。

ZIP 已包含便携版 Rainmeter 4.5.28.3936、音频插件、对应源码和许可。安装不需要联网下载依赖。桌宠的账户额度和网络信息功能可能访问对应服务。本项目自编译的程序未做代码签名，可用随附的 SHA-256 文件核对下载内容。

## 从源码构建优化版

在 64 位 Windows PowerShell 5.1 下，从仓库根目录运行以下命令。构建使用 Windows 自带的 .NET Framework 4.x 编译器和系统 WinRT 元数据，在 Windows 11 x64 上验证。

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\installer\Build-Optimized.ps1
```

脚本只在新目录生成文件，不启动程序，也不读取本机的会话、快捷方式和应用清单。再次构建可以用 `-OutputRoot .\build-next` 指定新目录。

- **独立桌宠**　双击 `build\pet\start.bat`。该目录含 GPU 采样库 `SpiritGpu.dll`。直接从仓库启动时若缺少该库，桌宠会回退到 PowerShell 性能计数器。
- **更新已有布局**　先备份原目录，退出桌宠、文件夹窗口、Rainmeter 和 TreeDock 后台程序。将 `build\pet` 和 `build\tasks` 中的内容分别合并到原桌宠和任务栏目录，保留原有配置、资源与快捷方式。在任务栏目录用 Windows PowerShell 运行 `.\redesign-docks.ps1 -NoLaunch` 重新生成顶栏和侧栏，然后运行 `.\启动桌面布局.ps1`。

更新构建依赖已有的便携版 Rainmeter、音频插件、`dock-preferences.json` 和 `install.json`。首次安装请使用上面的完整安装包。

构建完整 ZIP 时，需准备 [Rainmeter 4.5.28.3936 x64 便携版程序](https://github.com/rainmeter/rainmeter/releases/tag/v4.5.28.3936) 和[同版本源码压缩包](https://codeload.github.com/rainmeter/rainmeter/zip/refs/tags/v4.5.28.3936)。脚本会核验所用文件的 SHA-256 和运行程序的签名。将下方示例路径改为实际路径，输出目录必须为新目录。

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\installer\Build-Package.ps1 -RainmeterDir .\vendor\Rainmeter -RainmeterSourceZip .\vendor\rainmeter-source.zip -OutputRoot .\build\release
```

## 性能实测

音乐未播放时，按相同进程范围在优化前后各采样约 90 秒。下表为测试电脑的平均值。CPU 按整机逻辑处理器总容量计算，内存采用私有工作集。

| 范围 | 优化前 CPU | 优化后 CPU | 优化前内存 | 优化后内存 |
| --- | ---: | ---: | ---: | ---: |
| 桌宠 | 3.04% | 0.65% | 142.4 MiB | 188.6 MiB |
| 桌宠、顶栏、侧栏、文件夹和辅助进程合计 | 5.49% | 1.30% | 250.4 MiB | 225.8 MiB |

整组 CPU 占用下降约 76%，私有工作集下降约 10%。桌宠单独的私有工作集增加了 46.2 MiB。两轮的活跃任务数和进程运行时长有差异，其他环境的结果可能不同。

## 功能

- 显示 CPU 使用率、频率、内存、GPU 使用率以及可读取的热区温度。
- 展示磁盘总用量，点击后展开各盘信息，同时显示磁盘读写活动。
- 显示网络速度、Wi-Fi 地址，以及识别到的 VPN 公网和隧道地址。
- 显示电池、开机时长和设备信息。
- 右上角显示 Codex 会员周额度已用百分比，悬停查看重置时间。Codex 约每 2 分钟刷新，独立的 Token API 额度约每 30 秒刷新，也可右键立即刷新。
- 支持拖动、收起、置顶、托盘找回和可选的开机启动。
- 支持滚轮、滑条和右键菜单缩放，范围为 10%–140%。

## 启动

适用于 Windows 桌面环境，使用系统自带的 Windows PowerShell 5.1 与 WPF。已在 Windows 11 上运行；不同设备的传感器可用性可能不同。

1. 下载仓库并解压，或克隆到本地。
2. 双击 `start.bat`。
3. 拖动小灵宠调整位置，单击在屏幕右上角展开/收起详情卡，右键打开菜单。详情卡的“×”只收起详情，退出小灵请用右键菜单。

也可以在项目目录运行：

```powershell
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\pet.ps1
```

启动命令中的 `ExecutionPolicy Bypass` 仅作用于该 PowerShell 进程，不修改系统持久执行策略。脚本使用 UTF-8 BOM 编码，修改时请保留编码以兼容 Windows PowerShell。

## 额度显示

每次启动默认收起详情面板，头顶常驻 Codex 额度；Token API 仅在可用时以同款 `Token` + 臻彩 `API` 徽章与臻彩流光金额显示，暂时不可用或未连接时自动隐藏。点击小灵或头顶额度区，会在小灵所在屏幕的工作区右上角展开详情，小灵本体留在原位；再次点击或点击详情卡“×”收起。每次展开都会重新定位到右上角，缩放或内容变长时也会保持在屏幕内，超长内容可滚动查看。悬停各行可看说明与更新时间。

Codex 额度默认启用。小灵通过本机 Codex 的 [App Server](https://developers.openai.com/codex/app-server/) 查询会员用量，优先使用本机的 %LOCALAPPDATA%\Codex2\codex-home，目录不存在时沿用 Codex 默认环境。仅为查询子进程指定配置目录，不修改系统环境变量。小灵不直接读取登录文件，也不需要填写 API Key。

头顶优先显示 7 天窗口的已用百分比，进度条随用量增加。只有短周期时会标明实际周期。悬停或展开可查看各周期的用量、重置时间（本地时间）和套餐。网络失败时会标明缓存，退出登录后清除旧读数。

API 额度默认关闭。右键小灵，选择“设置额度连接…”，输入 API Key 并启用 API 额度。Key 使用当前 Windows 用户的 DPAPI 加密，保存在 `%LOCALAPPDATA%\桌面小灵宠\quotas.json`；明文 Key 不写入项目或日志。输入框留空会保留已存 Key，清除操作需点击保存才生效。若旧 Key 因 Windows 用户或加密数据变化而无法解密，小灵会明确要求重新输入；不会自动删除或发送该密文。

Token API 主值只显示每日剩余。优先采用接口的每日窗口或订阅日额度，不使用钱包总余额。对于 `unrestricted` Key，接口只返回日用量：在设置中填写仪表盘的“每日上限（美元）”，小灵按北京时间当天的实际消费估算剩余。上限保存在本机，后台上限调整后需同步修改；若账户还有其他 Key，账户共享额度以仪表盘为准。留空且接口无日上限时显示“每日剩余未知”。

当前 API 地址为 `http://token.acerobotics.com/v1`，连接没有加密，Key 可能被截获。必须主动勾选设置中的 HTTP 明文传输确认项才能启用请求。此处查询的是所填 API Key 对应的额度，可能与 [API 仪表盘](http://token.acerobotics.com/dashboard) 显示的账户总额度不同。

额度在独立后台任务中约每 30 秒更新；右键“立即刷新额度”可提前查询。界面显示最后成功更新时间，断网或临时查询失败时保留本次运行最近成功的读数并标记为缓存；缓存不会作为最新额度显示，也不会保存到磁盘。

## AI 工作

头顶额度条下方会浮出一条“AI 工作”列表，实时显示当前正在运行的 Codex 任务和 Devin 会话：标题、项目文件夹、当前步骤和已运行时长，最多列出 6 条。数据完全在本机读取（Codex 会话日志与 Devin 本地数据库，只读不写），约每 2 秒后台刷新；这条列表是点击穿透的，不会挡住下面窗口的操作。右键菜单中的“显示 AI 工作”可以开关它，选择会保存在 `window.json`。展开详情卡时列表自动隐藏。

## 设置与网络请求

窗口位置、置顶和缩放设置保存在 `%LOCALAPPDATA%\桌面小灵宠\window.json`，每次启动默认收起详情面板；运行日志也保存在该目录。右键菜单中可启用或关闭开机启动。

检测到 VPN 后，公网 IP 与位置查询会请求 `ip-api.com`（HTTP），失败时尝试 `ipwho.is`（HTTPS）。这些服务能够看到发起请求的公网 IP；位置结果是 IP 地理信息，可能与实际位置不同。内网隧道地址在本机读取并显示，不作为查询参数发送给上述服务。

温度取决于固件暴露的 ACPI 热区，不一定等同于 CPU 核心温度；GPU、网络和其他性能计数器也可能因设备、驱动或系统环境而不可用。

## 文件

| 文件 | 用途 |
| --- | --- |
| `pet.ps1` | WPF 窗口、动画、交互与后台采样 |
| `sensors.ps1` | 性能计数器、硬件、电池及网络信息读取 |
| `codex-quota.ps1` | 通过 Codex 客户端查询并解析会员额度 |
| `token-quota.ps1` | 查询、解析 API Key 对应的额度 |
| `quota-settings.ps1` | 额度设置弹窗与 DPAPI 加密存储 |
| `quota-worker.ps1` | 额度后台轮询、刷新与内存缓存 |
| `ai-tasks.ps1` | 运行中 Codex/Devin 任务的本地只读探测 |
| `start.bat` | 双击启动入口 |
| `check-place.ps1` | IP 位置标签的示例检查 |

本机专属快捷方式、项目记忆和运行输出不包含在仓库内。

## 检查

读取硬件快照（输出可能包含本机和网络信息，请勿直接公开）：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\pet.ps1 -SelfTest
```

检查位置标签：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\check-place.ps1
```

检查真实额度连接（按照保存的启用状态和 HTTP 确认设置发起请求）：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\pet.ps1 -QuotaSelfTest
```

运行不访问真实账户的额度 fixture 检查：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\test-codex-quota.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\test-token-quota.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\test-quota-worker.ps1
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\tests\test-quota-settings.ps1
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\tests\test-pet-quota-layout.ps1
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\tests\test-pet-details-window.ps1
```

离屏检查额度设置弹窗布局并生成预览（不读取设置或密钥）：

```powershell
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\tests\test-quota-settings-layout.ps1
```

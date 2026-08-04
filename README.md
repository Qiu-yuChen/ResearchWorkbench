# Research Workbench

A transparent, local-first macOS desktop workspace for researchers, graduate students, supervisors, and research labs.

Research Workbench brings infrastructure health, repositories, paper discovery, conference deadlines, projects, meeting transcripts, calendars, secrets, and local Codex allowance into one native dashboard. It targets Apple Silicon and is built with SwiftUI and AppKit without third-party runtime dependencies.

![Research Workbench dashboard](Preview.png)

中文说明见[下方](#中文说明)。

## Highlights

- Transparent desktop mode: pin the window beside desktop icons while regular windows remain above it.
- One-step desktop mode: the top button pins the workspace and locks movement and resizing. Click the app icon in the Dock to return to editing.
- Infrastructure: HTTP, HTTPS, SSH, and TCP health checks; SSH nodes also report GPU users, utilization, VRAM, CPU cores, memory, load, and root-disk usage with percentages and absolute capacity.
- Git activity: local branch, working-tree changes, ahead/behind counts, recent commit, public GitHub status, and Workflow shortcuts.
- Secure vault: passwords and API keys live in macOS Keychain, never in the JSON workspace file.
- Paper inbox: Microsoft OAuth device-code flow, local Outlook email filtering, DOI/arXiv extraction, and Zotero export.
- Conference radar: live data from the open-source [ccfddl/ccf-deadlines](https://github.com/ccfddl/ccf-deadlines) project, favorites, countdowns, and Calendar export.
- Research projects: stages, owners, progress, tasks, and target dates.
- Meeting memory: live microphone transcription or imported-audio transcription through Apple Speech.
- Schedule: read and create events in macOS Calendar.
- Codex allowance: reads recent `token_count` events from local `~/.codex/sessions`; authentication files are never read.
- English and Simplified Chinese UI, selectable inside the app.
- Configurable lab/team name and header tagline for general community use.

## Requirements

- Apple Silicon Mac (`arm64`)
- macOS 14 Sonoma or newer
- Xcode 16+ or compatible Command Line Tools

## Build

```bash
git clone https://github.com/Qiu-yuChen/ResearchWorkbench.git
cd ResearchWorkbench
chmod +x build-app.sh
./build-app.sh
open "dist/Research Workbench.app"
```

The script builds a release-only `arm64` executable, creates the `.app`, installs the bilingual resources and icon, applies an ad-hoc local signature, and produces a distributable ZIP in `dist/`.

For development, open `Package.swift` in Xcode or run:

```bash
swift test --arch arm64
swift run ResearchWorkbench
```

## Language and Branding

Open **Settings → Workspace & Language** to choose English or Simplified Chinese. Applying a language relaunches the app. The same panel lets you replace the default organization name and header tagline without changing source code.

## Integrations

### Outlook

1. Register an application in Microsoft Entra.
2. Add the **Mobile and desktop applications** platform and enable public-client flows.
3. Add delegated permissions `Mail.Read`, `User.Read`, and `offline_access`.
4. Enter the Application (client) ID in Research Workbench; `common` works as the tenant for multi-tenant/personal accounts.
5. Use the device-code button and complete authorization in the browser.

Access and refresh tokens are stored in macOS Keychain.

### Zotero

Create a Zotero API key with item-write permission. Enter the Zotero User ID and API key in Settings. The key is stored in macOS Keychain.

### SSH resource monitoring

Use key-based SSH and add the host to `~/.ssh/config`, then enter that `Host` alias as the SSH target in Workbench. Monitoring is non-interactive and never stores a server password. The remote host must already be present in `known_hosts`; connect once in Terminal if needed. Linux CPU, memory, load, and root-disk metrics use `/proc` and `df`. NVIDIA GPU metrics use `nvidia-smi`, with `gpustat --json` used when available to identify active users and aggregate their process and VRAM usage.

## Local Data and Privacy

Research Workbench has no analytics and no project-owned backend.

- Workspace data: `~/Library/Application Support/ResearchWorkbench/workbench.json`
- Meeting recordings: `~/Library/Application Support/ResearchWorkbench/Recordings/`
- Conference cache: `~/Library/Caches/ResearchWorkbench/`
- Secrets and OAuth tokens: macOS Keychain service `org.researchworkbench.app`

Network requests are limited to configured health endpoints and enabled public integrations. Local Git inspection does not run pull, push, checkout, or modify repositories.

## Current Boundaries

- Public GitHub metadata works without a token; private remote metadata is not yet connected to a PAT.
- Apple Speech availability and quality depend on the selected language, macOS, and network state.
- Outlook requires each user or organization to register its own Microsoft Entra public client.
- Conference data is community maintained; verify critical submission times on the official conference website.
- Release archives are ad-hoc signed. Public distribution should use your Apple Developer ID and notarization workflow.

## Contributing

Issues and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) and [SECURITY.md](SECURITY.md). The project is released under the [MIT License](LICENSE).

---

## 中文说明

Research Workbench 是一款面向研究生、导师和科研团队的透明 macOS 桌面工作台，采用 SwiftUI/AppKit 原生开发，只支持 Apple Silicon。

主要功能包括：

- 透明桌面固定模式；普通窗口会覆盖工作台。
- 一步式桌面固定：顶部按钮会同时将工作台固定到桌面层，并锁定窗口移动和缩放；点击 Dock 中的应用图标即可返回编辑。
- HTTP/HTTPS/SSH/TCP 服务器状态监控；SSH 节点还会显示 GPU 使用者、GPU/CPU 占用、核心数、内存、负载和根分区的百分比及绝对容量。
- 本地 Git 分支、未提交修改、ahead/behind、最近提交和公开 GitHub 状态。
- macOS Keychain 密码与 API Key 存储。
- Outlook 设备码登录、论文邮件筛选、DOI/arXiv 提取及 Zotero 推送。
- CCF 截止日期、收藏、倒计时和系统日历写入。
- 科研项目、任务、成员、进度和目标日期。
- 组会实时录音转写及已有音频导入。
- macOS 日历与本机 Codex 余量。
- 中文/英文界面切换及自定义实验室名称。

在“设置 → 工作区与语言”中可以切换中文或英文，并修改实验室/团队名称。切换语言后应用会自动重新启动。

SSH 资源监控采用无交互密钥登录，不在工作台中保存服务器密码。请先在 `~/.ssh/config` 中配置 Host 别名并在终端连接一次，然后把该别名填入服务器的“SSH 目标”。Linux 系统指标来自 `/proc` 和 `df`；GPU 指标优先使用 `nvidia-smi`，检测到 `gpustat` 时会补充进程数量。

首次使用日历、麦克风和语音识别时，macOS 会显示权限提示。如果曾拒绝，可在“系统设置 → 隐私与安全性”中重新开启。

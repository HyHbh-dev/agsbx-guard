# CHANGELOG

## v1.2.0 — 修 systemd 误判 + 登录钩子降级

现场事故复盘（Debian 13 LXC 容器）：脚本明明跑在 systemd 下，却退化成 `nohup` 裸跑、
没有任何服务托管；进程一死节点就永久躺平。且 `.bashrc` 里的"自动恢复"钩子在下次登录时
直接**重装整个脚本**，导致 UUID、端口、Argo 域名全变。三处修复：

### 修复

- **`pidof systemd` 误判**：容器里 `pidof systemd` 常取不到（即使 systemd 是 PID 1）。
  新增 `has_systemd()`：`[ -d /run/systemd/system ] || pidof systemd`，全局 11 处
  检测点统一替换。判对之后才会走 systemd 分支，生成 `Restart=always` 单元。
- **登录钩子降级**：`.bashrc` 里原来写的是"重新执行完整安装脚本"（`bash ~/bin/agsbx`
  并注入全部变量），一次登录就可能换掉 UUID/端口/隧道域名。现改为**只调用 `guard.sh`
  重启服务**，不再重装、不再改配置。
- **`guard.sh` 支持 systemd**：原来只有 OpenRC 分支，systemd 机器上 `command -v rc-service`
  失败后直接 `exit 0`，等于没有自愈。现按 `/run/systemd/system` 分流，用
  `systemctl is-active` + `restart`。

### 新增

- **`/root/agsbx/node.sh`**：临时隧道的域名每次重启都会变，这个脚本从 `argo.log` 取最新域名，
  结合 `sb.json` 的 uuid / path 输出可直接导入的 `vmess://` 链接与明文参数。卸载时一并清理。

## v1.1.0 — 上游同步机制

### 新增

- **上游同步流水线**：`upstream/argosbx.sh.orig`（基线快照）+ `patches/agsbx-guard.patch`（纯补丁）
  + `.github/workflows/sync-upstream.yml`（每周比对上游 → 重放补丁 → `bash -n` → 开 PR；
  冲突则开 Issue）。只开 PR 不直改 main。

### 变更

- 脚本内三处回指地址（`url`、`agsbxurl`、帮助文案）由 `yonggekkk/argosbx` 改为本仓库。
  这是 fork 的关键修正：原先任何"重装/修复/rep"都会去上游拉原版脚本，把守护补丁冲掉。

### 说明

- 曾尝试内置默认参数（`vmpt="" cfip=... argo=vmpt`），已**移除**：脚本行为与上游保持一致，
  传参方式不变，避免在别人的机器上产生非预期安装。

## v1.0.0 — 守护增强首版

基线：`yonggekkk/argosbx` main 分支（2838 行）。
所有改动都在 `argosbx.sh` 内，新增 116 行 / 删除 124 行，无新增外部依赖。

### 新增

- **`svc_write()` 统一服务生成器**：一次调用同时生成 systemd unit 与 OpenRC init 脚本，
  统一切换到 `supervise-daemon`（OpenRC）/ `Restart=always`（systemd），崩溃 3 秒内自动拉起。
  - OpenRC：`supervisor="supervise-daemon"`、`respawn_delay=3`、`respawn_max=0`、`pidfile`、
    `output_log`/`error_log` 指向 `/root/agsbx/*.log`、`start_pre()` 清理僵死 pid 并建日志目录。
  - systemd：`Restart=always`、`RestartSec=3s`、`StartLimitIntervalSec=0`、
    `StandardOutput/Error=append:<日志>`。
  - 无 systemd / 无 OpenRC 的极端环境仍回退到 `nohup`，日志改为追加而非丢弃。
- **`guard_install()` 兜底自检**：生成 `/root/agsbx/guard.sh`，挂 `*/5` cron。
  - 日志超过 `AGS_MAX_LOG`（默认 20MB）即截断：`argo.log`、`sing-box.log`、`xray.log`。
  - 遍历 `sing-box` / `xray` / `argo` / `argo-temp`，`status` 非 started 就 restart。
- **`argo-temp` 服务**：临时 Argo 隧道从 `nohup` 裸跑改为受托管服务，随系统启动。

### 修复

- **僵死 pidfile**：上游 `command_background` 写 `/run/*.pid`，进程被 OOM 杀掉后文件残留，
  `rc-service start` 报 `already been started` 而实际进程不存在，节点无法恢复。改为 `start_pre` 先删除。
- **临时隧道域名取错**：上游 `grep trycloudflare.com | awk 'NR==2'` 在隧道重启后仍返回**第一个**
  （已失效）域名，导致生成的节点链接指向死域名。改为取日志中最后一个 URL：
  `grep -aoE 'https://[a-z0-9-]+\.trycloudflare\.com' | tail -n1`。
- **双隧道冲突**：Alpine 下上游除写服务外还写 `/etc/local.d/alpineargosbx.start` 开机 `nohup`，
  与服务托管叠加会同时跑两条隧道、域名互相覆盖。现在有 systemd/OpenRC 时删除该钩子。
- **日志无限增长**：`argo.log` 无上限，实测 2 天可达 128MB，1GB 磁盘的小机器会被写满。
- **sing-box 日志噪音**：`level: info` 每连接多行，改为 `warn`（可用 `SB_LOG_LEVEL` 覆盖）。

### 卸载增强

- `del` 流程新增清理：`argo-temp` 服务、`argot.service`、`guard.sh`、`sing-box.log`、`xray.log`、
  `crontab` 里的 `agsbx/guard.sh` 行。

### 已验证

- Alpine 3.24 + OpenRC 0.63：生成 init 脚本 → `rc-service start` → `kill -9` → 8 秒内自动重启
  （PID 变化、`status: started` 保持），测试服务已清理。
- `bash -n argosbx.sh` 语法检查通过。
- 仓库锁定 `eol=lf`，避免 Windows 下 CRLF 导致 `$'\r': not found`。

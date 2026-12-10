# CHANGELOG

## v1.1.0 — 预设参数 + 上游同步

### 新增

- **内置预设参数**：全新机器、不带任何参数运行时自动等价于
  `vmpt="" cfip="bestip.hyhbh.cc.cd" argo="vmpt"`（Vmess-WS + Argo 临时隧道）。
  - 生效条件：`AGSBX_PRESET != off`、`$# == 0`、且 `/root/agsbx/{sing-box,xray}` 都不存在。
  - `AGSBX_PRESET=off` 完全恢复上游交互行为；显式传协议参数时预设不介入。
- **上游同步流水线**：`upstream/argosbx.sh.orig`（基线快照）+ `patches/agsbx-guard.patch`（378 行纯补丁）
  + `.github/workflows/sync-upstream.yml`（每周比对上游 → 重放补丁 → `bash -n` → 开 PR；
  冲突则开 Issue）。只开 PR 不直改 main。

### 变更

- 脚本内三处回指地址（`url`、`agsbxurl`、帮助文案）由 `yonggekkk/argosbx` 改为本仓库。
  这是 fork 的关键修正：原先任何"重装/修复/rep"都会去上游拉原版脚本，把守护补丁冲掉。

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

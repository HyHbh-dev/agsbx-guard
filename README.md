# agsbx-guard

基于 [yonggekkk/argosbx](https://github.com/yonggekkk/argosbx) 的**守护增强版**。
上游仓库：<https://github.com/yonggekkk/argosbx> ｜ 本项目：<https://github.com/HyHbh-dev/agsbx-guard>

上游脚本在 Alpine/OpenRC 上使用 `command_background=yes + pidfile` 启动 sing-box / xray / cloudflared
——这只是一个"后台运行"，**进程崩溃后不会自动拉起**，而且残留的 pidfile 会让 `rc-service start`
直接报 `already been started`，于是一次 OOM 就能让节点永久躺平，只能重装或重启服务器。

本仓库在原脚本基础上补齐了守护与日志治理，其余功能、菜单、交互完全保持上游原样。

## 改变了什么

| 项目 | 上游 | 本仓库 |
|---|---|---|
| OpenRC 守护 | `command_background=yes`，崩溃不拉起 | `supervise-daemon` + `respawn_delay=3` + `respawn_max=0`，崩溃 3 秒自愈 |
| Systemd 守护 | `Restart=on-failure` | `Restart=always` + `RestartSec=3s` + `StartLimitIntervalSec=0` |
| 僵死 pidfile | 残留导致 start 失败 | `start_pre()` 里先 `rm -f` 再启动 |
| 临时 Argo 隧道 | `nohup` 裸跑，**完全没有服务托管**，只有开机钩子 | 独立 `argo-temp` 服务，随系统启动、崩溃自愈 |
| 临时隧道域名解析 | `awk 'NR==2'`，隧道重启后取到**旧域名** | 取日志中**最后一个** `https://xxx.trycloudflare.com` |
| 开机钩子冲突 | Alpine 下额外写 `/etc/local.d/alpineargosbx.start`，与守护服务重复起隧道 | 有 systemd/openrc 时自动删除该钩子 |
| sing-box 日志 | `level: info`，每连接刷多条 | 默认 `warn`，可用 `SB_LOG_LEVEL=info` 覆盖 |
| 日志体积 | `argo.log` 无上限，2 天可涨到 128MB | `guard.sh` 超 20MB 自动截断（`AGS_MAX_LOG` 可调） |
| 兜底自检 | 无 | 每 5 分钟 `guard.sh`：日志截断 + 服务失活重启 |
| 卸载 | `del` 不清新增文件 | `del` 一并清理 `argo-temp`、`guard.sh`、日志、cron |

## 快速开始

```bash
# 一行安装（推荐，跑完看菜单选 1 安装即可）
bash <(curl -Ls https://raw.githubusercontent.com/HyHbh-dev/agsbx-guard/main/argosbx.sh)

# 带备份的安装器（会先把现有服务定义备份到 /root/agsbx-backup-<时间戳>）
bash <(curl -Ls https://raw.githubusercontent.com/HyHbh-dev/agsbx-guard/main/install.sh)

# 或者下载后执行（可留档、可 diff）
curl -LfsS -o argosbx.sh https://raw.githubusercontent.com/HyHbh-dev/agsbx-guard/main/argosbx.sh
bash argosbx.sh
```

安装完会多打印一行 `守护已启用(supervise-daemon/Restart=always + 每5分钟自检)`。

## 环境变量

| 变量 | 默认 | 说明 |
|---|---|---|
| `SB_LOG_LEVEL` | `warn` | sing-box 日志级别，排查问题时可设 `info` |
| `AGS_MAX_LOG` | `20971520` | `guard.sh` 的日志截断阈值（字节），仅改 `guard.sh` 内生效 |

## 守护行为验证

装完后可以自己验一遍（用 sing-box 举例）：

```bash
rc-service sing-box status          # status: started
kill -9 $(pgrep -f 'agsbx/sing-box') # 手动打死
sleep 5
rc-service sing-box status          # 仍是 started，PID 已变
```

systemd 系统用 `systemctl status sb` 同理。

## 仍然存在的限制（脚本层面无法解决）

1. **临时隧道域名会变**：`cloudflared tunnel --url` 每次重启都会分配新域名。守护能保证进程活着，
   但域名变了就必须重新导入节点。要彻底摆脱这个问题，请用**固定隧道**（`ARGO_DOMAIN` + `ARGO_AUTH`）。
2. **小内存机器**：128MB 容器里 cloudflared(~44MB) + sing-box(~36MB) 已占 60% 以上，本脚本只能降低
   OOM 后的停机时间，不能降低内存占用。真正的解法是加内存或换 KVM。
3. **不修改上游的协议实现**：节点配置、CDN 优选 IP、WARP 等逻辑与原版完全一致。

## 与上游同步

```bash
# 拉上游最新版，再应用一次补丁（补丁点见 CHANGELOG.md）
git remote add upstream https://github.com/yonggekkk/argosbx.git 2>/dev/null
curl -LfsS -o /tmp/up.sh https://raw.githubusercontent.com/yonggekkk/argosbx/main/argosbx.sh
diff -u argosbx.sh /tmp/up.sh | head -100   # 先看上游改了什么
```

补丁集中在三处：`svc_write` / `guard_install` 函数定义、`installsb`+`installxray`+`ins` 里的服务启动调用、
以及临时隧道域名解析和开机钩子分支。

## 免责声明

仅供自有服务器运维使用。脚本会写入 `/etc/init.d`、`/etc/systemd/system`、`crontab` 并注册开机自启，
请先确认目标机器是你有管理权的服务器。

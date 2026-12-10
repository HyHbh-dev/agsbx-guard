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
| 脚本内回指地址 | `url`/`agsbxurl` 都指向上游，重装或"修复"会被拉回原版、守护丢失 | 全部改为本仓库，重装仍带守护 |
| 默认参数 | 需手工拼 `vmpt="" cfip=... argo=...` | 全新机器直接跑即加载预设 |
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

## 预设参数

本仓库内置了一套预设，**全新机器直接跑、不带任何参数**就会自动按下面这套安装：

```bash
vmpt="" cfip="bestip.hyhbh.cc.cd" argo="vmpt"
```

等价于上游的 `vmpt="" cfip=... argo="vmpt" bash argosbx.sh`，即 **Vmess-WS + Argo 临时隧道 + 自定义 CDN 优选域名**。

生效条件（三个都满足才会自动载入，避免误覆盖已装环境）：

1. `AGSBX_PRESET` 不是 `off`
2. 命令行没带参数（`$# -eq 0`）
3. 机器上还没有 `/root/agsbx/sing-box` 与 `/root/agsbx/xray`

```bash
# 关闭预设，恢复上游的交互式行为
AGSBX_PRESET=off bash <(curl -Ls https://raw.githubusercontent.com/HyHbh-dev/agsbx-guard/main/argosbx.sh)

# 换 CDN 域名 / 换协议，显式传参即可（预设不会介入）
cfip="你的域名1 你的域名2" argo="vwpt" vwpt="" \
  bash <(curl -Ls https://raw.githubusercontent.com/HyHbh-dev/agsbx-guard/main/argosbx.sh)
```

> 注意：`cfip` 支持空格分隔两个域名（`cdnip1 cdnip2`）。只给一个时第二个为空，
> 部分 CDN 节点可能显示不全，建议补一个。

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

## 上游更新，这里会自动更新吗

**不会自动更新。** 这是一个 vendored fork（把上游脚本 + 补丁固化成本仓库的一份完整文件），
不是 fork 分支也不是 git submodule，上游改了 `yonggekkk/argosbx` 不会传导过来。

本项目提供了两条同步路径：

### 1) 自动：GitHub Actions（推荐）

`.github/workflows/sync-upstream.yml` 每周一 03:00 UTC 跑一次（也可手动 `Run workflow`）：

```
拉上游最新 argosbx.sh
      ↓
和 upstream/argosbx.sh.orig（本地基线）比对
      ↓ 没变 → 结束
      ↓ 变了
用 patches/agsbx-guard.patch 重放守护补丁
      ↓ bash -n 通过
更新基线 + 重新生成补丁 → 开 PR（等你 review 合并）
      ↓ 冲突
开 Issue 并贴出冲突详情，等你手工 rebase
```

**它只开 PR，不会直接改 `main`**——因为上游改了什么你必须在合并前看一眼，
尤其要确认没有新增绕过 `svc_write` 的服务启动点。

### 2) 手动：三步搞定

```bash
# 1. 取上游新版
curl -LfsS -o upstream/argosbx.sh.orig \
  https://raw.githubusercontent.com/yonggekkk/argosbx/main/argosbx.sh

# 2. 在干净副本上重放补丁
mkdir -p /tmp/b && cp upstream/argosbx.sh.orig /tmp/b/argosbx.sh
cd /tmp/b && patch -p1 < <仓库>/patches/agsbx-guard.patch && bash -n argosbx.sh

# 3. 覆盖回来 + 重新生成补丁
cp /tmp/b/argosbx.sh <仓库>/argosbx.sh
# 补丁用 git 重新生成一次，保持 a/ b/ 前缀：
```

### 目录结构

```
argosbx.sh                    # 打补丁后的完整脚本（对外发布的那个）
patches/agsbx-guard.patch     # 相对上游基线的纯补丁，378 行，可独立 review
upstream/argosbx.sh.orig      # 上游基线快照，用来判断"上游有没有变"
.github/workflows/sync-upstream.yml
```

补丁的验证方式（本地随时可复现）：

```bash
cp upstream/argosbx.sh.orig /tmp/x.sh && cd /tmp
patch -p1 < <仓库>/patches/agsbx-guard.patch
# 结果应与 argosbx.sh 字节级一致
```

## 免责声明

仅供自有服务器运维使用。脚本会写入 `/etc/init.d`、`/etc/systemd/system`、`crontab` 并注册开机自启，
请先确认目标机器是你有管理权的服务器。

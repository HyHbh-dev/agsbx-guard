#!/usr/bin/env bash
# agsbx-guard 安装器：带备份的一键部署
# 用法:
#   bash install.sh                 # 使用默认 raw 地址
#   AGSBX_URL=<你的raw地址> bash install.sh
set -euo pipefail

RAW_URL="${AGSBX_URL:-https://raw.githubusercontent.com/HyHbh-dev/agsbx-guard/main/argosbx.sh}"
TMP="$(mktemp /tmp/agsbx-guard.XXXXXX.sh)"
trap 'rm -f "$TMP"' EXIT

if [ "$(id -u)" -ne 0 ]; then
  echo "请用 root 运行" >&2
  exit 1
fi

echo "==> 下载脚本: $RAW_URL"
if command -v curl >/dev/null 2>&1; then
  curl -LfsS "$RAW_URL" -o "$TMP"
else
  wget -q "$RAW_URL" -O "$TMP"
fi

# 防止 CRLF 脚本
if grep -q $'\r' "$TMP"; then
  echo "==> 检测到 CRLF 换行，自动转换为 LF"
  sed -i 's/\r$//' "$TMP"
fi

bash -n "$TMP" || { echo "脚本语法检查失败，已中止" >&2; exit 1; }

# 备份现有服务定义，便于回滚
STAMP="$(date +%Y%m%d%H%M%S)"
BK="/root/agsbx-backup-$STAMP"
mkdir -p "$BK"
for f in /etc/init.d/sing-box /etc/init.d/xray /etc/init.d/argo /etc/init.d/argo-temp \
         /etc/systemd/system/sb.service /etc/systemd/system/xr.service \
         /etc/systemd/system/argo.service /etc/systemd/system/argot.service; do
  [ -f "$f" ] && cp -a "$f" "$BK/" 2>/dev/null || true
done
crontab -l >"$BK/crontab.bak" 2>/dev/null || true
echo "==> 已备份到 $BK"

echo "==> 启动安装脚本"
exec bash "$TMP" "$@"

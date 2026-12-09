#!/bin/sh
# ============================================================
#  ID.Light 超速提醒 —— 一键部署
#  在电脑上执行（需要能 ssh root 登录车机），不要拿到车机上跑
#  用法：sh install.sh [车机IP]，默认 10.173.189.1
# ============================================================
set -e

HOST="${1:-10.173.189.1}"
DIR=$(cd "$(dirname "$0")" && pwd)
SSHOPT="-o StrictHostKeyChecking=no -o ConnectTimeout=8"
D=/data/lge/ssu
HOOK=/data/lge/wlan/hook.sh

say() { echo "[*] $*"; }
die() { echo "[!] $*" >&2; exit 1; }

say "目标车机 $HOST"

# ---------- 1. 环境检查 ----------
ssh $SSHOPT root@$HOST 'echo ok' >/dev/null 2>&1 || die "SSH 登录失败，请先确认免密登录可用（端口 22）"
say "SSH 正常"

SPD=$(ssh $SSHOPT root@$HOST "curl -s -6 -m 3 'http://[fd53:7cb8:383:3::73]:29721/DisplaySpeed/speeds/'" 2>/dev/null || true)
case "$SPD" in
  *velocityPrimary*) say "DisplaySpeed 可用（仪表车速源就绪）" ;;
  *) die "读不到 DisplaySpeed 服务。请确认车型/固件匹配（本方案基于 MEB ICAS3 2995 中国版）" ;;
esac

NAV=$(ssh $SSHOPT root@$HOST "curl -s -6 -m 3 'http://[::1]:1337/navinterface/contents/'" 2>/dev/null || true)
case "$NAV" in
  *speedLimit*) say "MXNavi 导航接口可用（限速源就绪）" ;;
  *) die "读不到 navinterface/contents。导航引擎未启动或固件不同" ;;
esac

SL=$(ssh $SSHOPT root@$HOST "curl -s -6 -m 3 'http://[fd53:7cb8:383:3::73]:49520/smartlight/purposes/'" 2>/dev/null || true)
case "$SL" in
  *purposeId*) say "SmartLight 可用（ID.Light 灯效通道就绪）" ;;
  *)
    say "SmartLight 直连失败，尝试经 80 端口重定向获取实际地址"
    SL=$(ssh $SSHOPT root@$HOST "curl -s -6 -i 'http://[::1]:80/smartlight/' | grep -i '^Location'" 2>/dev/null || true)
    [ -n "$SL" ] || die "找不到 SmartLight 服务"
    say "重定向：$SL"
    die "本版本脚本把灯光服务地址写死在脚本顶部 SL=...，请按上面重定向到的新地址修改 src/sl_speed.sh 中的 SL 与 DSPD 后重试"
    ;;
esac

# ---------- 2. 拷贝脚本 ----------
say "创建 $D"
ssh $SSHOPT root@$HOST "mkdir -p $D"

say "上传 sl_speed.sh"
ssh $SSHOPT root@$HOST "cat > $D/sl_speed.sh && chmod 755 $D/sl_speed.sh" < "$DIR/src/sl_speed.sh"
say "上传 boot.sh"
ssh $SSHOPT root@$HOST "cat > $D/boot.sh && chmod 755 $D/boot.sh" < "$DIR/src/boot.sh"

ssh $SSHOPT root@$HOST "sh -n $D/sl_speed.sh && sh -n $D/boot.sh" || die "脚本语法检查失败"
say "语法检查通过"

# ---------- 3. 挂开机自启（挂在 autostart.sh，绝不动 hook.sh）----------
AT=/lge/app_rw/ssh/smartlight-agl/autostart.sh
if ssh $SSHOPT root@$HOST "grep -q 'ssu/boot.sh' $AT 2>/dev/null"; then
  say "自启入口已存在，跳过"
else
  say "写入自启入口 $AT（该脚本在 sshd 启动之后才执行，不会影响 SSH）"
  cat "$DIR/tools/patch_autostart.sh" | ssh $SSHOPT root@$HOST "cat > /tmp/patch_autostart.sh && sh /tmp/patch_autostart.sh; rm -f /tmp/patch_autostart.sh" \
    || die "写入自启失败。若已生成 $AT.bak-* 备份，还原它即可"
fi

# ---------- 4. 启动 ----------
say "启动服务"
ssh $SSHOPT root@$HOST "for p in \$(ps -ef | awk '\$9 == \"$D/boot.sh\" || \$9 == \"$D/sl_speed.sh\" { print \$2 }'); do kill -9 \$p 2>/dev/null; done; sleep 1" || true
ssh $SSHOPT root@$HOST "setsid sh $D/boot.sh </dev/null >/dev/null 2>&1 &" >/dev/null 2>&1 || true

sleep 8
ssh $SSHOPT root@$HOST "cat $D/sl_speed.log 2>/dev/null | tail -5; echo '---'; ps -ef | grep '[s]su/sl_speed.sh'"

echo
echo "============================================================"
echo " 部署完成。日志：$D/sl_speed.log"
echo " 修改阈值：编辑 $D/sl_speed.sh 里 t=l*8/100 的 8（百分比）后重启"
echo " 卸载：sh uninstall.sh $HOST"
echo "============================================================"

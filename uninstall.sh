#!/bin/sh
# ============================================================
#  ID.Light 超速提醒 —— 卸载 / 回滚
#  用法：sh uninstall.sh [车机IP]            停止运行，移除自启，保留文件与日志
#        sh uninstall.sh [车机IP] --purge    停止运行，移除自启，删除 /data/lge/ssu
# ============================================================

HOST="${1:-10.173.189.1}"
PURGE="$2"
case "$PURGE" in --purge|--remove|--clean) PURGE=1 ;; *) PURGE=0 ;; esac

DIR=$(cd "$(dirname "$0")" && pwd)
SSHOPT="-o StrictHostKeyChecking=no -o ConnectTimeout=8"
D=/data/lge/ssu
HOOK=/data/lge/wlan/hook.sh

say() { echo "[*] $*"; }

say "目标车机 $HOST"

# ---------- 1. 停止进程 ----------
say "停止守护进程"
ssh $SSHOPT root@$HOST "for p in \$(ps -ef | awk '\$9 == \"$D/boot.sh\" || \$9 == \"$D/sl_speed.sh\" { print \$2 }'); do kill -9 \$p 2>/dev/null; done; sleep 1; ps -ef | grep '[s]su/'; echo 'stopped'" 2>/dev/null || true

# ---------- 2. 熄灭可能残留的灯效 ----------
say "清空灯效队列"
ssh $SSHOPT root@$HOST "
Q='http://[fd53:7cb8:383:3::73]:49520/smartlight/queuedpurposes'
for i in \$(curl -s -6 \"\$Q/\" 2>/dev/null | sed 's/},{/}\n{/g' | grep '\"purpose\":\"/smartlight/purposes/55a53ccd' | grep -o '\"id\":\"[0-9a-f-]\{36\}\"' | cut -d'\"' -f4); do
  curl -s -6 -X DELETE \"\$Q/\$i\" >/dev/null 2>&1
done
echo \"queue: \$(curl -s -6 \"\$Q/\")\"
" 2>/dev/null || true

# ---------- 3. 移除自启入口 ----------
AT=/lge/app_rw/ssh/smartlight-agl/autostart.sh
if ssh $SSHOPT root@$HOST "grep -q 'ssu/boot.sh' $AT 2>/dev/null"; then
  TS=$(date +%Y%m%d-%H%M%S)
  say "备份当前 autostart.sh -> $AT.bak-$TS"
  ssh $SSHOPT root@$HOST "cp -a $AT $AT.bak-$TS"
  # 优先按标记整段删除
  ssh $SSHOPT root@$HOST "sed '/# >>> idlight-speed-warn >>>/,/# <<< idlight-speed-warn <<</d' $AT > $AT.new && mv -f $AT.new $AT"
  # 兜底：清掉旧版残留（早期版本没打标记）
  ssh $SSHOPT root@$HOST "grep -v -E 'ssu/boot\.sh|ID\.Light 超速提醒|sshd 兜底|sleep 45; /bin/netstat' $AT > $AT.new && mv -f $AT.new $AT"
  # 折叠多余空行 + 去掉文件末尾空行（反复装卸不累积）
  ssh $SSHOPT root@$HOST "awk '{ L[NR]=\$0 } END { n=NR; while (n>0 && L[n] ~ /^[[:space:]]*\$/ ) n--; blank=0; for (i=1;i<=n;i++) { if (L[i] ~ /^[[:space:]]*\$/) { if (blank) continue; blank=1 } else blank=0; print L[i] } }' $AT > $AT.new && mv -f $AT.new $AT"
  if ssh $SSHOPT root@$HOST "sh -n $AT" 2>/dev/null; then
    say "自启入口已移除"
  else
    say "语法检查失败，还原"
    ssh $SSHOPT root@$HOST "cp -a $AT.bak-$TS $AT"
    echo "[!] 请手工检查 $AT"
  fi
else
  say "自启入口不存在，跳过"
fi

# 兼容旧版本：如果曾经挂在 hook.sh 上，也一并清掉
if ssh $SSHOPT root@$HOST "grep -q 'ssu/boot.sh' $HOOK 2>/dev/null"; then
  TS=$(date +%Y%m%d-%H%M%S)
  say "检测到旧版 hook.sh 钩子，一并移除（备份 $HOOK.bak-$TS）"
  ssh $SSHOPT root@$HOST "cp -a $HOOK $HOOK.bak-$TS && grep -v 'ssu/boot.sh' $HOOK > $HOOK.new && mv -f $HOOK.new $HOOK && chmod 755 $HOOK"
  ssh $SSHOPT root@$HOST "sh -n $HOOK" 2>/dev/null || ssh $SSHOPT root@$HOST "cp -a $HOOK.bak-$TS $HOOK"
fi

# ---------- 4. 删除文件 ----------
if [ "$PURGE" = "1" ]; then
  say "删除 $D"
  ssh $SSHOPT root@$HOST "rm -rf $D"
else
  say "保留 $D（含历史日志）；需要彻底清除加 --purge"
fi

echo
echo "============================================================"
echo " 已停止并移除自启。若想恢复成部署前的 autostart.sh："
echo "   ls -lt /lge/app_rw/ssh/smartlight-agl/autostart.sh.bak-* | tail -1"
echo "   cp -a <最早的备份> /lge/app_rw/ssh/smartlight-agl/autostart.sh"
echo " 重启车机后不会再有本功能。"
echo "============================================================"

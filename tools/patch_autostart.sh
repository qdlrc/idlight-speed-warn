#!/bin/sh
# 手动部署用：把开机启动入口追加到 smartlight-agl/autostart.sh
# 在车机上执行：sh patch_autostart.sh
# 前提：/data/lge/ssu/boot.sh 已存在且可执行
#
# 为什么不改 hook.sh：
#   hook.sh 是车机自己用来拉起 sshd（持久化 root 通道）的脚本，
#   在里面插行一旦出问题，SSH 会跟着一起起不来，人就得去车里接键盘。
#   autostart.sh 则是 hook.sh 第 183 行才调用的子脚本，执行时机在
#   sshd 启动之后 —— 即使这里写坏，最多影响 CarPlay 箭头联动，碰不到 SSH。

A=/lge/app_rw/ssh/smartlight-agl/autostart.sh
D=/data/lge/ssu
HOOK=/data/lge/wlan/hook.sh

LINE1="[ -x $D/boot.sh ] && ( sleep 6; setsid sh $D/boot.sh </dev/null >/dev/null 2>&1 ) &"
LINE2="( sleep 45; /bin/netstat -lnt 2>/dev/null | grep -q ':22 ' || sh $HOOK >/dev/null 2>&1 ) &"

[ -f "$A" ] || { echo "[!] 找不到 $A，机型不符；本脚本不改 hook.sh（那是 SSH 引导脚本）"; exit 1; }
[ -x "$D/boot.sh" ] || { echo "[!] 找不到可执行的 $D/boot.sh，先上传脚本"; exit 1; }

if grep -q 'ssu/boot.sh' "$A"; then
  echo "[*] 已存在启动行，跳过"
  grep -n 'ssu/boot.sh' "$A"
  exit 0
fi

TS=$(date +%Y%m%d-%H%M%S)
cp -a "$A" "$A.bak-$TS" || { echo "[!] 备份失败"; exit 1; }
echo "[*] 备份 -> $A.bak-$TS"

{
  echo ""
  echo "# >>> idlight-speed-warn >>>（整段删除即卸载，卸载脚本会自动处理）"
  echo "$LINE1"
  if [ -f "$HOOK" ]; then
    echo "$LINE2"
  fi
  echo "# <<< idlight-speed-warn <<<"
} >> "$A"

if sh -n "$A"; then
  echo "[*] 写入成功，语法检查通过"
  grep -n 'ssu/boot.sh' "$A"
else
  echo "[!] 语法检查失败，还原"
  cp -a "$A.bak-$TS" "$A"
  exit 1
fi

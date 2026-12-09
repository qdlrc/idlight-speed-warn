#!/bin/sh
# ID.Light 超速提示 —— 开机启动器
# 由 /lge/app_rw/ssh/smartlight-agl/autostart.sh 在开机时拉起（不要挂在 hook.sh 上）
# 负责等待服务就绪、单实例、崩溃重启

D=/data/lge/ssu
SPD='http://[fd53:7cb8:383:3::73]:29721/DisplaySpeed/speeds/'
LOG=$D/boot.log

log() {
  [ -f "$LOG" ] && [ "$(wc -c < "$LOG" 2>/dev/null || echo 0)" -ge 131072 ] && mv -f "$LOG" "$LOG.1" 2>/dev/null
  echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"
}

# 单实例：已经在跑就退出
if ps -ef | awk '$9=="/data/lge/ssu/sl_speed.sh"' | grep -q .; then
  log "already running, skip"
  exit 0
fi

# 等显示车速服务就绪（最多 180 秒）
i=0
while [ $i -lt 90 ]; do
  if curl -s -6 -m 2 "$SPD" 2>/dev/null | grep -q velocityPrimary; then
    log "DisplaySpeed ready after $((i*2))s"
    break
  fi
  sleep 2
  i=$((i + 1))
done

# 崩溃自动重启
while :; do
  log "launch sl_speed.sh"
  sh $D/sl_speed.sh
  log "sl_speed.sh exited rc=$?, restart in 5s"
  sleep 5
done

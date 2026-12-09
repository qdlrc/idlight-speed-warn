#!/bin/sh
# 超速 -> 点亮 ID.Light 原生橙色 (SmartLight purpose 32 / turtle)
# 速度源：车机显示车速 DisplaySpeed/velocityPrimary（= 仪表表显值，整数 km/h）
# 规则：表显 >= 限速×(1+8%) 亮（向上取整）；表显 <= 门槛-1 灭
# 只操作 RSI 灯效队列，不改任何持久化配置

SL='http://[fd53:7cb8:383:3::73]:49520'
Q=$SL/smartlight/queuedpurposes
PURPOSE=/smartlight/purposes/55a53ccd-81c5-5e74-bcd9-8ebb49cb6746
PURPOSE_ID=55a53ccd-81c5-5e74-bcd9-8ebb49cb6746
DSPD='http://[fd53:7cb8:383:3::73]:29721/DisplaySpeed/speeds/'
NAV='http://[::1]:1337/navinterface/contents/'
LOG=/data/lge/ssu/sl_speed.log

OURID=""
MAXRUN=0            # 0 = 不限制
REFRESH=6           # 定时续投（实际主要靠队列空即补投）
MISS=0              # 表显读取连续失败计数

log() {
  [ -f "$LOG" ] && [ "$(wc -c < "$LOG" 2>/dev/null || echo 0)" -ge 262144 ] && mv -f "$LOG" "$LOG.1" 2>/dev/null
  echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"
}

light_on() {
  hdr=$(curl -s -6 -m 3 -i -X POST -H 'Content-Type: application/json' \
        -d "{\"name\":\"32\",\"purpose\":\"$PURPOSE\"}" "$Q/" 2>/dev/null)
  loc=$(echo "$hdr" | grep -i '^Location' | tr -d '\r' | sed 's#.*/##')
  if [ -n "$loc" ]; then
    OURID=$loc
    log "LIGHT ON  id=$loc"
  else
    log "LIGHT ON  FAILED $(echo "$hdr" | head -1)"
  fi
}

light_off() {
  [ -z "$OURID" ] && return 0
  curl -s -6 -m 3 -X DELETE "$Q/$OURID" >/dev/null 2>&1
  log "LIGHT OFF id=$OURID"
  OURID=""
}

queue_count() {
  curl -s -6 -m 2 "$Q/" 2>/dev/null | grep -o '"queuePosition"' | wc -l
}

cleanup() { light_off; log "EXIT"; }
trap cleanup EXIT INT TERM HUP

# 启动清理：只删 purpose 指向目标的残留
curl -s -6 -m 2 "$Q/" 2>/dev/null | sed 's/},{"id"/}\n{"id"/g' > /tmp/sl_q.tmp
while read -r line; do
  case "$line" in
    *"$PURPOSE_ID"*)
      iid=$(echo "$line" | grep -o '"id":"[0-9a-f-]\{36\}"' | head -1 | cut -d'"' -f4)
      if [ -n "$iid" ]; then
        curl -s -6 -m 2 -X DELETE "$Q/$iid" >/dev/null 2>&1
        log "CLEAN stale $iid"
      fi
      ;;
  esac
done < /tmp/sl_q.tmp
rm -f /tmp/sl_q.tmp

log "START poll=1s src=DisplaySpeed rule: disp>=limit*(1+8%) on / below threshold-1 off"
start=$(date +%s)
on=0
cnt_on=0
cnt_off=0
lastbeat=0
last_post=0

while :; do
  now=$(date +%s)
  el=$((now - start))
  if [ "$MAXRUN" != "0" ] && [ $el -gt $MAXRUN ]; then
    log "MAXRUN reached"
    break
  fi

  # 表显车速（整数，就是仪表上的数字）
  dflat=$(curl -s -6 -m 2 "$DSPD" 2>/dev/null | tr -d '\t ')
  DSP=$(echo "$dflat" | sed 's/},{"id"/}\n{"id"/g' \
        | grep -F '"name":"velocityPrimary"' \
        | grep -o '"currentValue":[0-9.]*' | head -1 | cut -d: -f2)

  # 限速
  r=$(curl -s -6 -m 2 "$NAV" 2>/dev/null)
  flat=$(echo "$r" | tr -d '\t ')
  LIM=$(echo "$flat" | grep -o '"speedLimit":[0-9]*' | head -1 | cut -d: -f2)
  [ -z "$LIM" ] && LIM=0

  # 8% 阈值向上取整：限速 60 -> +5（64.8 进位），50 -> +4，30 -> +3
  OVADD=$(awk -v l="$LIM" 'BEGIN{ if (l<=0) { print 0; exit } t=l*8/100; c=int(t); if (c<t) c++; print c }')

  if [ -z "$DSP" ]; then
    MISS=$((MISS + 1))
    # 连续 3 次读不到表显 -> 临时改用 GNSS，门槛下移 2（GNSS 比表显低约 3）
    if [ $MISS -ge 3 ]; then
      G=$(echo "$flat" | grep -o '"speed":[0-9.]*' | head -1 | cut -d: -f2)
      [ -z "$G" ] && G=0
      over=$(awk -v s="$G" -v l="$LIM" -v a="$OVADD" 'BEGIN{ print (l>0 && s>=l+a-3) ? 1 : 0 }')
      under=$(awk -v s="$G" -v l="$LIM" -v a="$OVADD" 'BEGIN{ print (l<=0 || s<=l+a-4) ? 1 : 0 }')
      SRC="gnss:$G"
    else
      sleep 1
      continue
    fi
  else
    MISS=0
    over=$(awk -v s="$DSP" -v l="$LIM" -v a="$OVADD" 'BEGIN{ print (l>0 && s>=l+a) ? 1 : 0 }')
    under=$(awk -v s="$DSP" -v l="$LIM" -v a="$OVADD" 'BEGIN{ print (l<=0 || s<=l+a-1) ? 1 : 0 }')
    SRC="disp:$DSP"
  fi

  if [ "$FORCE_ON" = "1" ]; then over=1; under=0; fi

  if [ "$over" = "1" ]; then cnt_on=$((cnt_on + 1)); cnt_off=0; else cnt_on=0; fi
  if [ "$under" = "1" ]; then cnt_off=$((cnt_off + 1)); cnt_on=0; else cnt_off=0; fi

  if [ $on -eq 0 ] && [ $cnt_on -ge 2 ]; then
    on=1
    log "TRIGGER $SRC limit=$LIM"
    light_on
    last_post=$now
  fi

  if [ $on -eq 1 ] && [ $cnt_off -ge 2 ]; then
    on=0
    log "CLEAR   $SRC limit=$LIM"
    light_off
  fi

  if [ $on -eq 1 ]; then
    if [ $((now - last_post)) -ge $REFRESH ]; then
      light_off; light_on; last_post=$now
    elif [ "$(queue_count)" = "0" ]; then
      log "REPOST (queue empty)"
      light_on; last_post=$now
    fi
  fi

  if [ $((el - lastbeat)) -ge 30 ]; then
    lastbeat=$el
    log "HB $SRC limit=$LIM thr=$((LIM + OVADD)) on=$on"
  fi

  sleep 1
done

#!/bin/sh
# 环境探测：确认三个关键服务都能读，并打印一条真实数据
# 在车机上执行：sh probe.sh

SL='http://[fd53:7cb8:383:3::73]:49520'
DSPD='http://[fd53:7cb8:383:3::73]:29721/DisplaySpeed/speeds/'
NAV='http://[::1]:1337/navinterface/contents/'

echo "=== 1. 仪表车速 DisplaySpeed ==="
D=$(curl -s -6 -m 3 "$DSPD" 2>/dev/null)
if echo "$D" | grep -q velocityPrimary; then
  echo "  OK"
  echo "$D" | tr -d '\t ' | sed 's/},{/}\n{/g' | grep -F 'velocityPrimary"' | head -1
  echo "$D" | tr -d '\t ' | sed 's/},{/}\n{/g' | grep -F 'velocityPrimaryHiRes"' | head -1
else
  echo "  FAIL: 读不到 DisplaySpeed（车型/固件可能不同）"
fi

echo "=== 2. 地图限速 MXNavi ==="
N=$(curl -s -6 -m 3 "$NAV" 2>/dev/null)
if echo "$N" | grep -q speedLimit; then
  echo "  OK"
  echo "$N" | tr -d '\t ' | grep -o '"speedLimit":[0-9]*' | head -1
  echo "$N" | tr -d '\t ' | grep -o '"speed":[0-9.]*' | head -1
  echo "$N" | tr -d '\t ' | grep -o '"street[^,]*' | head -1
else
  echo "  FAIL: 读不到 navinterface/contents"
fi

echo "=== 3. 灯光精灵 SmartLight ==="
S=$(curl -s -6 -m 3 "$SL/smartlight/purposes/" 2>/dev/null)
if echo "$S" | grep -q purposeId; then
  echo "  OK: $(echo "$S" | grep -o '"purposeId"' | wc -l) 个灯效"
else
  echo "  FAIL: 直连失败，试试经 80 端口重定向："
  echo "  curl -s -6 -i 'http://[::1]:80/smartlight/' | head -12"
fi

echo "=== 4. 当前灯效队列 ==="
curl -s -6 -m 3 "$SL/smartlight/queuedpurposes/" 2>/dev/null
echo

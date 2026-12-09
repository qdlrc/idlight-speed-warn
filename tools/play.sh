#!/bin/sh
# 试播单个灯效，看颜色和节奏
# 用法：sh play.sh <purpose编号> [秒数]
#   sh play.sh 32        # 播 turtle（橙色脉冲）默认 8 秒
#   sh play.sh 68 15     # 播 DFB 橙色 15 秒
# 编号用 list_purposes.sh 查

ID="${1:?用法: sh play.sh <purpose编号> [秒数]}"
SEC="${2:-8}"
SL='http://[fd53:7cb8:383:3::73]:49520'
Q=$SL/smartlight/queuedpurposes

# 从服务端反查 UUID
UUID=$(curl -s -6 -m 5 "$SL/smartlight/purposes/" 2>/dev/null | sed 's/},{/}\n{/g' \
       | grep "\"purposeId\":$ID," | grep -o '"id":"[0-9a-f-]\{36\}"' | head -1 | cut -d'"' -f4)
if [ -z "$UUID" ]; then
  echo "找不到编号 $ID，先跑 list_purposes.sh 看可用编号"
  exit 1
fi

echo "$(date +%H:%M:%S) 播放 purpose=$ID uuid=$UUID ${SEC}s"

# 先清空队列，避免叠加
for i in $(curl -s -6 "$Q/" 2>/dev/null | grep -o '"id":"[0-9a-f-]\{36\}"' | cut -d'"' -f4); do
  curl -s -6 -X DELETE "$Q/$i" >/dev/null 2>&1
done
sleep 0.3

HDR=$(curl -s -6 -i -X POST -H 'Content-Type: application/json' \
      -d "{\"name\":\"$ID\",\"purpose\":\"/smartlight/purposes/$UUID\"}" "$Q/" 2>/dev/null)
QID=$(echo "$HDR" | grep -i '^Location' | tr -d '\r' | sed 's#.*/##')
echo "  入队 id=$QID"

sleep "$SEC"

if [ -n "$QID" ]; then
  curl -s -6 -X DELETE "$Q/$QID" >/dev/null 2>&1
fi
# 兜底：清掉同编号残留（效果通常自限 4-20 秒，此举保证立即熄灭）
for i in $(curl -s -6 "$Q/" 2>/dev/null | sed 's/},{/}\n{/g' | grep "\"name\":\"$ID\"" | grep -o '"id":"[0-9a-f-]\{36\}"' | cut -d'"' -f4); do
  curl -s -6 -X DELETE "$Q/$i" >/dev/null 2>&1
done
echo "$(date +%H:%M:%S) 结束，queue=$(curl -s -6 "$Q/" 2>/dev/null)"

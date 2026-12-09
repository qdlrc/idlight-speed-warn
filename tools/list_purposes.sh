#!/bin/sh
# 列出灯光单元上全部可用灯效（编号 / 分类 / 名称 / 来源 / UUID）
# 在车机上执行：sh list_purposes.sh
# 输出可用于选效果，UUID 直接填进 sl_speed.sh 的 PURPOSE 变量

SL='http://[fd53:7cb8:383:3::73]:49520'
TMP=/tmp/purposes.json

curl -s -6 -m 5 "$SL/smartlight/purposes/" > "$TMP" 2>/dev/null
if ! grep -q purposeId "$TMP"; then
  echo "读取失败。先确认灯光服务地址："
  echo "  curl -s -6 -i 'http://[::1]:80/smartlight/' | head -12"
  exit 1
fi

echo "总数: $(grep -o '\"purposeId\"' "$TMP" | wc -l)"
echo
printf '%-4s %-16s %-18s %-12s %s\n' ID 分类 名称 取值 UUID
echo "------------------------------------------------------------------------------"

sed 's/},{/}\n{/g' "$TMP" | awk -F'"' '
{
  id=""; pid=""; cat=""; fn=""; fv=""; pr="";
  if (match($0,/"id":"[0-9a-f-]+"/))      { id=substr($0,RSTART+6,RLENGTH-7) }
  if (match($0,/"purposeId":[0-9]+/))     { pid=substr($0,RSTART+12,RLENGTH-12) }
  if (match($0,/"functionCategory":"[^"]*"/)) { cat=substr($0,RSTART+21,RLENGTH-22) }
  if (match($0,/"functionName":"[^"]*"/)) { fn=substr($0,RSTART+17,RLENGTH-18) }
  if (match($0,/"priority":[0-9]+/))      { pr=substr($0,RSTART+11,RLENGTH-11) }
  if (pid != "") printf "%-4s %-16s %-18s prio=%-7s %s\n", pid, cat, fn, pr, id
}' | sort -n

echo
echo "把选中的 UUID 填到 sl_speed.sh："
echo "  PURPOSE=/smartlight/purposes/<UUID>"
echo "  PURPOSE_ID=<UUID>"
rm -f "$TMP"

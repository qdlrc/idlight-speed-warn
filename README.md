# 大众 MEB 车机：超速自动点亮 ID.Light 灯光精灵

从原车车机直接读「地图限速」和「仪表车速」，超速时让前挡下方的 **ID.Light 灯带播橙色警示**。
不改固件、不改配置、不装 App、不需要摄像头识别标志、**不需要开启导航**。

在 VW MEB（ICAS3 车机，固件 2995 中国版）上完整跑通并路试验证。

**只读感知 + 只操作灯效队列**：不改固件、不改车辆配置、不写标定值，灯效队列是内存态，重启即清空。

## 已验证环境

| 项目 | 值 |
|---|---|
| 车型/主机 | VW MEB，ICAS3（MIB3 架构：QNX + AGL + Android） |
| 固件版本 | 2995.00 中国版 |
| 车机 HMI | `de.vw.mib`，HCI 1.1.134，变体 ICAS_CHN |
| 车机内核 | Linux 4.14 aarch64 |
| 灯带 | ID.Light（灯光精灵），SmartLight 服务 `0.2.0` |
| 接入方式 | `ssh root@<车机IP>`，端口 22 |

实测通过：限速 60/50/40/30 多路段触发与熄灭、不开导航、停车不误亮、连续两次重启自动拉起。

## 快速开始

```bash
git clone https://github.com/liangrencong/idlight-speed-warn.git
cd idlight-speed-warn
ssh root@10.173.189.1 "sh" < tools/probe.sh    # 先探测，三根管子都通再往下
sh install.sh 10.173.189.1                     # 一键部署（自动备份、不动 hook.sh）
sh uninstall.sh 10.173.189.1                   # 卸载
```

前提只有一个：能 `ssh root@<车机IP>` 免密登录。细节、调参、踩坑见下文。


---

## 1. 成品行为

| 场景 | 结果 |
|---|---|
| 限速 60，表显 65 及以上 | 橙色脉冲亮起 |
| 限速 60，表显回落到 64 及以下 | 熄灭 |
| 限速 30，表显 33 及以上 | 亮；回落到 32 熄灭 |
| 限速 50，表显 54 及以上 | 亮；回落到 53 熄灭 |
| 限速 120，表显 130 及以上 | 亮；回落到 129 熄灭 |
| 该路段无地图限速数据（`speedLimit=0`） | 不亮 |
| 停车、熄火、无导航 | 正常判定，不误亮 |

阈值按比例算：**默认 `表显 ≥ 限速 ×(1+8%)`**，向上取整；留 1 km/h 滞回（`≤ 门槛−1` 熄灭）防止边界抖动。

| 限速 | 门槛 | 实际宽 | 熄灭线 |
|---|---|---|---|
| 30 | 33 | +10%（2.4 进位） | 32 |
| 40 | 44 | +10%（3.2 进位） | 43 |
| 50 | 54 | +8% | 53 |
| 60 | 65 | +8.3% | 64 |
| 80 | 87 | +8.8% | 86 |
| 100 | 108 | +8% | 107 |
| 120 | 130 | +8.3% | 129 |

低限速时因整数取整，相对幅度会略大于 8%（限速 30 实际是 +3 = 10%），这是「至少超 8%」的必然结果。

---

## 2. 适用与前提

**必须满足：**

1. 车机可 `ssh root@<车机IP>` 免密登录（本方案实测端口 **22**）。这是全部前提里唯一「有门槛」的一条，通常需要自行开启车机 SSH。
2. 车机是大众 MEB 平台 ICAS3（QNX + AGL + Android，MIB3 架构），本方案在 **2995.00 中国版** 验证。
3. 车上有 ID.Light（灯光精灵）灯带。

**不需要：**

- 不需要 VZE 摄像头识牌（多数车未激活，`mode: vzeFoDProtected`，属付费功能）
- 不需要 MIB 导航处于导航状态
- 不需要联网、不需要第三方 App、不需要 root 改固件分区

**固件不同会怎样：** 三个服务地址里的 IPv6 后缀（`fd53:7cb8:383:3::73`）和端口可能变。用 `tools/probe.sh` 一测就知道，改脚本顶部三个 URL 即可。

---

## 3. 原理：三根管子接起来

```
┌──────────────────┐   speedLimit   ┌──────────────────┐   POST/DELETE   ┌─────────────────┐
│ MXNavi 导航引擎  │ ─────────────► │  sl_speed.sh     │ ──────────────► │ SmartLight 灯光 │
│ [::1]:1337       │                │  每秒比对一次    │  queuedpurposes │ 单元 ::73:49520 │
└──────────────────┘                └──────────────────┘                 └─────────────────┘
┌──────────────────┐   velocityPrimary      ▲
│ DisplaySpeed     │ ───────────────────────┘
│ ::73:29721       │   仪表表显车速（整数 km/h）
└──────────────────┘
```

| 用途 | 服务 | 地址 | 关键字段 |
|---|---|---|---|
| 地图限速 | MXNavi RSI | `http://[::1]:1337/navinterface/contents/` | `speedLimit`（0=无数据） |
| 仪表车速 | DisplaySpeed | `http://[fd53:7cb8:383:3::73]:29721/DisplaySpeed/speeds/` | `velocityPrimary`（整数 km/h） |
| 灯效执行 | SmartLight | `http://[fd53:7cb8:383:3::73]:49520/smartlight/queuedpurposes/` | POST 入队 / DELETE 撤下 |

**三个「为什么不用别的」：**

- **为什么不用氛围灯？** 氛围灯（`[::1]:49207/lighting/`）的 `activeRGBColor` 是策略禁写属性，POST 直接 `403 forbidden attribute`；只写亮度会额外触发一个白色呼吸灯效，反而盖掉颜色。氛围灯和 ID.Light 是两条独立通道。
- **为什么不用 GNSS 车速？** 导航的 `speed` 是 GNSS 多普勒，抖动 ±1.5 km/h，且仪表按法规比真实值高报约 5%（表显 65 时 GPS 只有 62），用它永远对不上表显。DisplaySpeed 给的就是仪表数字本身。
- **为什么不用摄像头识牌？** VZE 未激活时 `trafficSignDetections` 只返回 `mode:"vzeFoDProtected"`，拿不到任何限速值。

---

## 4. 接口实际长相

### 4.1 限速（每帧一次 GET）

```bash
curl -s -6 'http://[::1]:1337/navinterface/contents/'
```

```json
{"status":"ok","data":[{
  "id":"b9c69f9e-...",
  "speed":63.2,
  "speedLimit":60,
  "carPosition":{"latitude":...,"longitude":...},
  "administrativeArea":"<省><市><区>",
  "street":"<当前道路名>", ...}]}
```

注意两点：**字段值前面带制表符**（`"speed":\t0`），解析前必须先 `tr -d '\t '`；`speedLimit=0` 表示当前 link 没有限速数据。

### 4.2 仪表车速

```bash
curl -s -6 'http://[fd53:7cb8:383:3::73]:29721/DisplaySpeed/speeds/'
```

含 `velocityPrimary`（整数，仪表显示值）、`velocityPrimaryHiRes`（0.01 分辨率）、`velocitySecondary`（mph）。

### 4.3 灯效

```bash
# 点亮（201 Created，Location 头给出队列项 id）
curl -s -6 -i -X POST -H 'Content-Type: application/json' \
  -d '{"name":"32","purpose":"/smartlight/purposes/55a53ccd-81c5-5e74-bcd9-8ebb49cb6746"}' \
  'http://[fd53:7cb8:383:3::73]:49520/smartlight/queuedpurposes/'

# 熄灭（DELETE 同一个 id）
curl -s -6 -X DELETE 'http://[fd53:7cb8:383:3::73]:49520/smartlight/queuedpurposes/<id>'
```

- 颜色由固件按 `purpose` 决定，**我们只决定「播什么」「什么时候停」，不写任何颜色值**。
- 效果自带时长（purpose 32 约 **4 秒**，68 约 20 秒），到期车机自动从队列移除。所以脚本在「队列空了就立刻补投」，视觉上连续。
- `name` 只是自定义标签，用于自己识别和清理残留。

---

## 5. 灯效清单（25 个）

编号用 `tools/list_purposes.sh` 现查最准，下表是 2995 中国版实测记录：

| 编号 | 用途（推测） | 颜色/观感 | 编号 | 用途（推测） | 颜色/观感 |
|---|---|---|---|---|---|
| 4 | 下车告别 | 白 | 44 | SOC + 充电 | 绿 |
| 8 | 导航变道 A | 蓝 | 45 | 亮度调节 | 白呼吸 |
| 9 | 导航变道 B | 蓝 | 47 | SOC | 绿 |
| 24 | 语音助手·左 | 蓝 | 53 | 助手关闭 | 蓝 |
| 27 | 语音助手·说话 | 蓝 | 55 | ACC 自适应巡航 | 蓝 |
| 28 | 语音助手·思考 | 蓝 | 57 | HoD 接管提醒 | 橙 |
| 32 | **turtle 动力受限** | **橙色脉冲** ★ | 58 | HoD 严重接管 | 橙 |
| 33 | SOC 电量 | 绿 | 61 | LGW 车道偏离·左扫 | 橙 |
| 34 | SOC 电量 | 绿 | 63 | LGW 车道偏离·右扫 | 橙 |
| 35 | SOC 电量 | 绿 | 65 | LGW 车道偏离·中扫 | 橙 |
| 40 | SOC + 充电 | 绿 | 66 | DFB 疲劳·变体 | 橙 |
| 42 | SOC + 充电 | 绿 | 68 | DFB 疲劳 | 橙，节奏缓 |
| 43 | SOC + 充电 | 绿 | | | |

**本项目默认选 32（turtle）**：橙色、4 秒一循环，补投后自然形成脉冲呼吸感，不刺眼。

已验证的 UUID（固件不同可能变，务必以脚本输出为准）：

```
32 → 55a53ccd-81c5-5e74-bcd9-8ebb49cb6746  ★
68 → 2658a4b9-4992-57e3-9976-88acd3a418b6
65 → 43f30aae-ace4-5906-8df3-d6c5d04ad178
66 → 61320916-e6d7-5f93-a603-f39efbd39d5f
61 → 3734b6aa-318e-5eae-a400-e2cc6d57932a
63 → 58b4506e-f526-5eeb-90ae-4c4681b6fca7
55 → 3a6512ca-af11-5ce5-b2ec-b0ff3e14ab5e
57 → 2adb7eed-ac3e-56b9-a5ff-dd5bec6e34d2
4  → 1d9b0b7e-ec57-5870-9a8d-5486c9fc39aa
9  → 16013f71-0253-5f30-9154-c8881eb71a80
24 → 3daf7f13-1af5-57c2-bc6c-ce3b9fcd52d7
28 → 04b6de3b-eb68-5af0-8af2-2c08508e1e62
34 → 2d95da9c-5a74-52e8-9f9d-d44799287f27
40 → 5cb4a37e-dcc6-561a-bb27-4c6edb52cfa3
53 → 290eb50d-32e4-5229-816a-c25d248b42de
```

> 效果名称是按功能编号推断的，颜色是实际播放时观察记录的。同一编号在不同固件上可能换了素材，**先 `play.sh` 试一遍再定**。

---

## 6. 部署（三步）

把整个目录拷到电脑上，在电脑执行（需要能 ssh 到车机）。

```bash
# 1. 先探测环境，确认三根管子都通
scp -r idlight-speed-warn root@10.173.189.1:/tmp/
ssh root@10.173.189.1 "sh /tmp/idlight-speed-warn/tools/probe.sh"

# 2. 试灯效，挑一个你喜欢的（可选）
ssh root@10.173.189.1 "sh /tmp/idlight-speed-warn/tools/play.sh 32 10"

# 3. 一键部署（自动备份自启脚本，不改 hook.sh）
sh install.sh 10.173.189.1
```

不想用一键脚本的话，手动等价命令见第 9 节。

**部署后文件布局：**

```
/data/lge/ssu/            ← 可写持久分区，重启不丢
├── sl_speed.sh           主逻辑（1 秒轮询、灯效续投、退出清队列）
├── boot.sh               开机启动器（等服务就绪 / 单实例 / 崩溃重启）
├── sl_speed.log          运行日志（>256KB 自动轮转）
└── boot.log              启动日志
```

---

## 7. 验证

```bash
# 运行状态
ssh root@10.173.189.1 "ps -ef | grep '[s]su/'"

# 日志（车机时间是 UTC，北京时间 +8）
ssh root@10.173.189.1 "cat /data/lge/ssu/sl_speed.log"

# 看触发记录
ssh root@10.173.189.1 "grep -E 'TRIGGER|CLEAR' /data/lge/ssu/sl_speed.log"
```

正常日志长这样：

```
23:41:43 START poll=1s src=DisplaySpeed rule: disp>=limit*(1+8%) on / below threshold-1 off
23:42:13 HB disp:0 limit=30 thr=33 on=0
22:36:16 TRIGGER disp:66 limit=60
22:38:00 CLEAR   disp:64 limit=60
```

`TRIGGER` 行里的 `disp:` 是触发瞬间的仪表车速，`limit=` 是当时的地图限速，`thr=`（在心跳里）是当前算出的门槛，三者对照就能判断阈值是否合适。

---

## 8. 调参

改 `/data/lge/ssu/sl_speed.sh` 后，重启进程生效：

```bash
ssh root@10.173.189.1 "sh /path/to/edit.sh"   # 用 vi 直接改也行
ssh root@10.173.189.1 "for p in \$(ps -ef | awk '\$9==\"/data/lge/ssu/sl_speed.sh\"{print \$2}'); do kill -9 \$p; done"
```

`boot.sh` 会在 5 秒内自动重新拉起。

| 想改 | 改哪里 |
|---|---|
| 阈值比例（8% → 10%） | 改 `t=l*8/100` 里的 `8`；两处判定都用 `l+a` 与 `l+a-1`，不用动 |
| 换灯效 | `PURPOSE` / `PURPOSE_ID` 两个变量 |
| 轮询更快 | 末尾 `sleep 1` → `sleep 0.5` |
| 缩短补投空档 | `REFRESH=6` 改小（主要靠队列空即补投，影响不大） |
| 表显读不到时是否回退 GNSS | `MISS>=3` 那段逻辑，不需要可删 |

**关于表显 vs 真实车速：** 仪表按法规高报约 3–5%，所以「表显超 8%」时真实车速可能还没真正超 8%。这套方案做的是「表显超了就提醒」，符合「跟表显对齐」的预期；若想按真实车速判定，把比例调小并改用 GNSS 车速源（精度会下降，见第 3 节）。

---

## 9. 开机自启是怎么做的（重点：不要动 `hook.sh`）

车机的根分区是 **只读 ext4**，`/etc` 写不进去，装不了 systemd unit。可写的持久分区只有 `/data`（sda20）和 `/lge/app_rw`（sda48）。

开机链是：

```
systemd → /lge/app_rw/wlan/wlan_startup.sh → /data/lge/wlan/hook.sh
                                              ├─ 拉起 sshd（持久化 root 通道）
                                              └─ 第 183 行 → smartlight-agl/autostart.sh
```

**正确的挂载点是 `autostart.sh`，不是 `hook.sh`。**

```sh
# /lge/app_rw/ssh/smartlight-agl/autostart.sh 末尾追加
[ -x /data/lge/ssu/boot.sh ] && ( sleep 6; setsid sh /data/lge/ssu/boot.sh </dev/null >/dev/null 2>&1 ) &
( sleep 45; /bin/netstat -lnt 2>/dev/null | grep -q ':22 ' || sh /data/lge/wlan/hook.sh >/dev/null 2>&1 ) &
```

第一条是本体；第二条是 SSH 兜底（开机 45 秒后若 22 还没监听，再跑一次 `hook.sh`，`hook.sh` 本身是幂等的）。

### 为什么不能在 `hook.sh` 里插行（真实事故）

第一版就是插在 `hook.sh` 里的：位置合法、`sh -n` 通过、连续两次重启都正常。**第三次重启后 SSH 再也没起来**——`hook.sh` 同时负责拉起 `sshd`，它的时序一乱，人和车就都失联了，只能坐进车里接 OTG 键盘手工跑脚本恢复。

车机没有持久 journal（`/var/log/journal` 不存在），启动记录查不到，**无法证明也无法排除**是那一行导致的。但这正说明：**任何挂在 SSH 引导脚本上的改动，代价都是不可接受的**，因为失败方式是"把自己锁在门外"。

改挂 `autostart.sh` 后，风险范围被限制住了：它由 `hook.sh` 第 183 行在 sshd 启动**之后**才调用，写坏了最多影响 CarPlay 箭头联动，SSH 一定还在。部署脚本已按此实现，`hook.sh` 一个字节都不碰。

**为什么必须 `setsid`：** 用 `nohup ... &` 启动的进程，在 SSH 断连约 80 秒后会被系统杀掉；`setsid` 让进程脱离会话、PPID 变 1，才能长期存活。

手动等价命令（不用 install.sh 时）：

```bash
ssh root@10.173.189.1 "mkdir -p /data/lge/ssu"
ssh root@10.173.189.1 "cat > /data/lge/ssu/sl_speed.sh && chmod 755 /data/lge/ssu/sl_speed.sh" < src/sl_speed.sh
ssh root@10.173.189.1 "cat > /data/lge/ssu/boot.sh && chmod 755 /data/lge/ssu/boot.sh" < src/boot.sh
ssh root@10.173.189.1 "cat > /tmp/pa.sh && sh /tmp/pa.sh" < tools/patch_autostart.sh
ssh root@10.173.189.1 "setsid sh /data/lge/ssu/boot.sh </dev/null >/dev/null 2>&1 &"
```

---

## 10. 卸载 / 回滚

```bash
sh uninstall.sh 10.173.189.1            # 停进程、移除自启、熄灭残留灯效，保留日志
sh uninstall.sh 10.173.189.1 --purge    # 再额外删除 /data/lge/ssu
```

想恢复成部署前的 `autostart.sh`，还原最早的备份即可：

```bash
ssh root@10.173.189.1 "ls -lt /lge/app_rw/ssh/smartlight-agl/autostart.sh.bak-* | tail -1"
ssh root@10.173.189.1 "cp -a <最早的备份> /lge/app_rw/ssh/smartlight-agl/autostart.sh"
```

> 旧版本（挂在 `hook.sh` 上的）用 `uninstall.sh` 也能清干净：脚本会检测 `hook.sh` 里是否还有残留行并一并移除。

灯效队列是**内存态**，重启车机自动清空，不会留下任何残留灯效。

---

## 11. 踩坑清单

| 现象 | 原因与解法 |
|---|---|
| `curl 127.0.0.1:80` 连不上 | 服务发现只绑 IPv6 环回，必须 `curl -6 'http://[::1]:80/'` |
| `/smartlight/` 返回 307 | 真正的灯光服务在另一个 ECU，跟随 `Location` 到 `[fd53:...::73]:49520` |
| 解析车速/限速永远是空 | 字段值前有制表符，先 `tr -d '\t '` 再 grep |
| 脚本上传后 `: command not found` | Windows 换行 CRLF 污染。必须 LF，用编辑器确认或 `tr -d '\r'` 转一次 |
| 后台进程 SSH 一断就死 | `nohup` 无效，必须 `setsid`，并确认 `ps` 里 PPID=1 |
| `pkill -f sl_speed.sh` 把 SSH 自己也杀了 | ssh 命令行里含有同样的字符串，被模式匹配到。用括号技巧 `[s]l_speed` 或 `awk '$9=="..."'` |
| 改颜色 POST 返回 403 | 氛围灯 `activeRGBColor` 是策略禁写属性。颜色只能由固件按 purpose 给，走 SmartLight 队列 |
| 写亮度后有白色呼吸 | 亮度写入会自动触发 purpose 45，盖掉想要的颜色，所以本项目不碰亮度 |
| SIGTERM 杀不掉脚本 | `kill -9` 才有效 |
| 日志时间对不上 | 车机时钟是 UTC，北京时间 +8 |
| 重启后 SSH 连不上、灯也不亮 | 自启行曾插在 `hook.sh`（SSH 引导脚本）里，时序一乱就把自己锁在门外。改挂 `autostart.sh`；恢复靠 `hook.sh.bak-*` 备份 + 车内 OTG 键盘 |

---

## 12. 边界与风险

- **只读感知 + 只操作灯效队列**：没有修改任何车辆配置、固件、标定值。氛围灯亮度试过并已还原为原值 50/50/70。
- **判定口径是表显**，仪表法定高报 3–5%，所以「表显超 3 km/h」时真实车速可能并未超。这是刻意选择：和驾驶员看到的数字一致。
- **地图限速的准确性取决于地图数据**，施工路段、临时限速牌不会被识别；没有 VZE 的车也不可能读路边标志。
- **ID.Light 是共享资源**，车机会按优先级仲裁。本项目用的 turtle（32）优先级中等，遇到 HoD/紧急接管等更高优先级效果会被抢占，属正常现象。
- **自启依赖 `autostart.sh`**，如果车辆做 OTA 或恢复出厂，这个钩子可能被覆盖；升级后重新执行一次 `tools/patch_autostart.sh` 即可（幂等）。
- **不要为了自启去改 `hook.sh`**：它是 SSH 的引导脚本，改坏的后果是把自己锁在车外（见第 9 节真实事故）。

---

## 13. 文件说明

```
idlight-speed-warn/
├── README.md              本文档
├── LICENSE                MIT
├── install.sh             一键部署（电脑上执行）
├── uninstall.sh           一键卸载 / 回滚
├── src/
│   ├── sl_speed.sh        主逻辑：读限速 + 读表显 + 判定 + 点灯
│   └── boot.sh            开机启动器：等待服务、单实例、崩溃重启
└── tools/                 车机端调试脚本（拷到车机执行）
    ├── probe.sh           探测三个服务是否可用，打印一条真实数据
    ├── list_purposes.sh   列出全部灯效编号 / 类别 / 优先级 / UUID
    ├── play.sh            试播指定灯效 N 秒，例如 sh play.sh 32 10
    └── patch_autostart.sh 手动部署用：往 autostart.sh 追加启动行（幂等 + 备份 + 校验），不碰 hook.sh
```

**许可与免责：** 供技术参考。修改车辆电子系统存在风险，请自行评估；生产/运营车辆、租赁车辆请先获得授权。作者不对任何直接或间接损失负责。

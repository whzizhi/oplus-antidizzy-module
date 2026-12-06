# 移植笔记：Find X8 / ColorOS 16 晕动舒缓显示（AntiDizzy）

> 公开版（已脱敏，原文档含设备隐私信息的部分已处理）
> 上游项目：`MieAiiii/oplus-antidizzy-module`（MIT 协议）

---

## 0. 本文内容

1. 改动说明（桥接 APK Patch8 / service.sh 守护 / WebUI 双主题）
2. 真机验证结果
3. 附：审查者注（已知问题与建议修复）

---

## 1. 项目背景

- **上游**：[MieAiiii/oplus-antidizzy-module](https://github.com/MieAiiii/oplus-antidizzy-module) —— KernelSU + LSPosed 模块「晕动舒缓显示（欧加通用）」，给缺少该功能的 OPPO/一加/realme ColorOS 机型补全原生防晕动圆点。MIT 协议，保留 LICENSE 与上游版权即可自由 fork。
- **我们**：在 OPPO Find X8 / ColorOS 16 / Android 16 上移植成功并做了增强。真机已验证小球显示与运行完全正常。
- 本次工作是纯软件层修改：KernelSU 模块脚本 + KernelSU WebUI + 桥接 APK（LSPosed 模块，注入 system_server）的 smali 级修复。

---

## 2. 本分支文件清单

| 文件 | 仓库路径 | 说明 |
|---|---|---|
| service.sh | `module/service.sh` | 原版基础上新增 enable 守护（见 3.2） |
| index.html | `module/webroot/index.html` | WebUI miuix / Material 3 双主题版（见 3.3） |
| AntiDizzyBridge-patch8.1-signed.apk | **Release 附件**（tag `findx8-patch8.1`） | 桥接 APK Patch8 审查修复版（源码库不放二进制，与上游 .gitignore 策略一致） |
| AntiDizzyBridge.apk | `module/files/AntiDizzyBridge.apk` | service.sh 实际安装的桥接副本，已同步为修复版 |
| 本文档 | `docs/port-findx8-notes.md` | 移植笔记 |

---

## 3. 改动内容与审查要点

### 3.1 桥接 APK Patch8（smali 级修改，已真机验证）

对象是 `com.workbuddy.antidizzybridge` 的 `Bridge.smali`。背景：此前版本有 3 处 if 分支极性写反 + 重力阈值问题，导致 `dispatch()` 提前返回、alpha 恒 -1.0、View 永不创建。Patch8 修复如下：

| # | 位置 | 修改 | 语义 |
|---|---|---|---|
| 1 | `dispatch()` 开头 | `sEvCtor` 判空 `if-nez` → `if-eqz` | 反射成功后非空应继续，原写法导致第 4 行必 return |
| 2 | `ensureView()` 开头两处 | `sCreateView`/`fView` 判空 `if-eqz` → `if-nez` | 非空应继续，原写法导致永不创建 View |
| 3 | `dispatch()` alpha 判定段 | 整段重写 | 原版语义：!enabled→0；mode==2→恒 1.0；mode==0→1.0；mode==1→车载检测或 5s 近期内有运动→1.0 否则 0 |
| 4 | `buildEvent()` | `.locals 2→3`；`values[10] = z + 10.5f`（常量 `0x41280000`） | 宿主 `blendMode` 阈值 AVERAGE=10.2/ VARIANCE=0.03，线性加速度（去重力）量级 0~3 永不达标，注入重力均值/方差均达标 |
| 5 | `dispatch()` sInstances 分支 | `isEmpty` 判定 `if-nez` → `if-eqz` | 语义收拾（非空列表应走 Map 分支） |

**审查要点**：① 各分支极性是否与语义一致；② `buildEvent` 的寄存器使用（p1/p2/p3 是参数 x/y/z，p3 被改写后不再使用，合法）；③ G=10.5f 的取值理由：>10.2 均值阈值且保留抖动传导（方差 ≥0.03）。

> 注：本分支发布的 APK 为 **Patch8 审查修复版**——在上述修改基础上另修复了审查发现的 A1/A2 两处极性问题（见文末附录），smali 已逐行复核、dex2oat 校验通过。

**构建链**（设备上无 java，用 dalvikvm 跑 smali 3.0.9）：smali assemble → dex2oat 校验 rc=0 → 4 字节对齐重打包（resources.arsc/classes.dex STORED）→ apksig v2 签名。

### 3.2 service.sh 守护（新增）

**问题**：ColorOS 会周期性把 `oplus_customize_antidizzy_enable` 重置为 0（疑似 OplusFeatureAntiDizzy 回写），每次重启后必须手动开。

**方案**：service.sh 末尾追加后台循环（5 秒轮询）：
- 发现 enable 被关时查前台（`dumpsys activity activities` 的 mResumedActivity/topResumedActivity）：前台是 `settings/Settings/kernelsu/weishu` → 判定**用户主动关闭**，进入尊重模式不再强制；否则 → 判定**系统重置**，自动写回 1
- 尊重模式在 enable 重新变 1 后自动解除
- 同时守护 `force_off=0`（仅在非尊重模式）
- 逃生口：`touch /data/local/tmp/motion_cues_guard_off` 停掉守护

**审查要点**：① toybox/busybox 兼容（`grep -iE`、`case` 通配）；② dumpsys 输出在不同 ColorOS 版本的字段差异；③ 后台子进程随 service.sh 生命周期退出的行为。

**真机测试已通过**：模拟系统重置（前台非设置）→ 7 秒内自动恢复 1；设置页前台手动关 → 保持 0 不被抢开。

### 3.3 WebUI 双主题（新增）

`module/webroot/index.html` 全量替换为双主题版：
- miuix（HyperOS 风格）/ Material 3 两套主题，顶部栏一键切换
- 删除大标题、M3 图标对称化
- 与原 WebUI 功能等价（同一组 Settings 键），仅 UI 层改造

**审查要点**：纯前端 HTML/CSS/JS 单文件，看 JS 与 KernelSU WebUI API 的交互（`ksu.exec` 类接口）是否与原版一致。

---

## 4. 真机验证结果（Patch8，全绿）

- `logcat -s AntiDizzyBridge`：反射四项 true，`ready: source=LINEAR_ACCELERATION`，`sens=100Hz`，**`alpha=1.0`**（修复前恒 -1.0）
- `dumpsys display`：**`mAntiDizzyView=created`**，`mCurrentAntiDizzySettings=true`
- `dumpsys SurfaceFlinger`：`AntiDizzyView#12960 z=2147483646`，**frame 持续递增**（修复前恒 2）
- 屏幕小球可见、运作正常（用户肉眼确认）

---

## 5. 上传与合规注意事项

1. **不要上传**：任何签名私钥材料（keystore / key.pem / sig.bin 等），绝不入 git
2. 桥接 APK 放 **Release 附件**（源码库不放二进制，与上游 .gitignore「构建产物不入库、从 Release 下载」策略一致）；模块运行时副本 `module/files/AntiDizzyBridge.apk` 同步更新为修复版
3. MIT 合规：保留 `LICENSE` 与原作者署名（module.prop 的 author 字段也建议保留并追加）
4. commit 拆分：WebUI 双主题 / service.sh 守护 / 桥接 APK Patch8 / docs 各一个 commit

---

## 6. 设备与环境

- 机型：OPPO Find X8，Android 16 / SDK 36，ColorOS 16（具体构建号略）
- Root：KernelSU；注入框架：LSPosed + YukiZygisk；目标进程 system_server
- 模块实例：`/data/adb/modules/motion_cues_port/`
- 运行期开关：`oplus_customize_antidizzy_enable`（secure int，会被系统重置）、`oplus_customize_antidizzy_mode`（0/1/2）、`oplus_customize_antidizzy_force_off`

---

## 附：审查者注（2026-12-05，代码审查发现与修复记录）

以下为独立代码审查（对照 `decode_patch5` 原版语义逐行核实）发现的问题。**A1/A2 已修复并包含在本分支发布的 APK 中**（smali 复核 + dex2oat 校验通过；完整真机复测建议在 system_server 重载后按第 4 节清单再跑一遍）。

### A1（P0，✅ 已修复）alpha 判定段 mode==1 / mode==2 语义互换

`Bridge.smali` `dispatch()` alpha 段（Patch8 初版）：

```smali
iget v3, p0, ...->mode:I
const/4 v4, 0x2
if-ne v3, v4, :pa_one      # ← mode != 2 就跳 alpha=1.0
if-eqz v3, :pa_one         # ← mode == 0 也 1.0
# 落到这里的是 mode==2，却走了车载/近 5s 门控
```

实际效果：**mode==1（自动）恒 1.0，mode==2（常驻）反被门控**，与原版语义相反。初版真机验证通过是因为测试时 `sLastMotionAt` 处于 5s 窗口内（或 isInVehicle() 为真）；手机静置超过 5s 后，常驻模式下 alpha 会掉到 0，小球淡出。

**修复（已应用）**：`if-ne v3, v4, :pa_one` → `if-eq v3, v4, :pa_one`（mode==2 → 恒 1.0；mode==0 → 1.0；mode==1 → 门控，即为文档语义）。

### A2（P1，✅ 已修复）ensureView 的 View 实例判空极性也写反了

`ensureView()` 第三处检查（Patch8 初版保持不动的那处）：

```smali
invoke-virtual {v0, p1}, Field;->get(...)   # 取 mAntiDizzyView
move-result-object v0
if-eqz v0, :ret        # ← view 为 null 反而 return
```

对照原版（decode_patch5 内联逻辑）：`if-nez v5, :cond_7`（**view 非空才跳过创建**）。故此处应为 `if-nez`。初版效果：View 为空时备用创建路径失效；View 已存在时反而每 3s 重复请求创建（宿主侧 no-op，仅产生多余日志）。初版小球能显示，是因为宿主 `handleDrawingStatus` 在事件流恢复后自行创建了 View，掩盖了此缺陷。

**修复（已应用）**：`if-eqz v0, :ret` → `if-nez v0, :ret`（修复后 `requested createAntiDizzyView` 日志只应在 View 缺失时出现）。

### A3（P2，⏳ 遗留，可选）service.sh 守护的行为边界

- 前台判定依赖 `dumpsys` 字段名（`mResumedActivity|topResumedActivity`），个别版本首行可能是布尔行不含包名，会把「用户主动关闭」误判为「系统重置」而抢开；建议改为提取行内 `pkg/Activity` 再匹配。
- 用户在设置里关掉后若 5s 内离开设置页，可能被抢开（轮询窗口竞态）；更稳的方案是结合磁贴点击日志（`AntiDizzyTileService: onClick`）或意图标记文件。
- `force_off` 守护在 enable==1 时也会把用户的 `force_off=1` 写回 0，如需保留用户强关能力需调整条件。
- 逃生口文件一旦创建守护永久退出（直到下次重启），属设计行为。
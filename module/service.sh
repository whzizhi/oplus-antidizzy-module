#!/system/bin/sh
# 安装注入模块（Xposed 模块，首次需在 LSPosed 中启用并勾选「系统框架」，然后重启）
MODDIR=${0%/*}
LOG=/data/local/tmp/motion_cues_port.log
PKG=com.workbuddy.antidizzybridge
APK="$MODDIR/files/AntiDizzyBridge.apk"
TMP=/data/local/tmp/AntiDizzyBridge.apk

for i in $(seq 1 90); do
  [ "$(getprop sys.boot_completed)" = "1" ] && break
  sleep 1
done
sleep 3

# ---- 安装「卸载墓碑」 ----
# 模块被删除后，KernelSU 只会删 /data/adb/modules/motion_cues_port，
# 不管 APK、Settings、LSPosed 注入。所以把清理脚本放到模块目录之外的
# /data/adb/service.d/，下次开机会检查模块是否还在：
#   还在   → 什么都不做
#   不在了 → 清残留并自删
SD=/data/adb/service.d
if [ -d "$SD" ] || mkdir -p "$SD" 2>/dev/null; then
  cp -f "$MODDIR/cleanup.sh" "$SD/motion_cues_cleanup.sh" 2>/dev/null
  chmod 755 "$SD/motion_cues_cleanup.sh" 2>/dev/null
fi

if ! pm path "$PKG" >/dev/null 2>&1; then
  cp -f "$APK" "$TMP"
  chmod 644 "$TMP"
  chcon u:object_r:shell_data_file:s0 "$TMP" 2>/dev/null
  pm install -r -g "$TMP" >> "$LOG" 2>&1
  echo "bridge: installed — 请在 LSPosed 启用『AntiDizzy Bridge』并勾选『系统框架』后重启" >> "$LOG"
fi

# ---- enable 守护（ColorOS 会周期性把 oplus_customize_antidizzy_enable 重置为 0）----
# 策略：发现开关被关时检查前台——前台是设置/KernelSU 判定为用户主动关闭（进入尊重模式，
# 不再强制），否则判定为系统回写重置（自动写回 1）。用户重新打开后守护自动恢复。
# 逃生口: touch /data/local/tmp/motion_cues_guard_off 可停掉守护
(
  G_RESPECT=0
  while :; do
    [ -f /data/local/tmp/motion_cues_guard_off ] && break
    if [ "$(getprop sys.boot_completed)" = "1" ]; then
      cur=$(settings get secure oplus_customize_antidizzy_enable 2>/dev/null)
      if [ "$cur" = "1" ]; then
        G_RESPECT=0
      elif [ "$G_RESPECT" != "1" ]; then
        fg=$(dumpsys activity activities 2>/dev/null | grep -iE "mResumedActivity|topResumedActivity" | head -1)
        case "$fg" in
          *settings*|*Settings*|*kernelsu*|*weishu*) G_RESPECT=1 ;;
          *) settings put secure oplus_customize_antidizzy_enable 1; cur=1 ;;
        esac
      fi
      if [ "$G_RESPECT" != "1" ]; then
        foff=$(settings get secure oplus_customize_antidizzy_force_off 2>/dev/null)
        [ "$foff" != "0" ] && settings put secure oplus_customize_antidizzy_force_off 0
      fi
    fi
    sleep 5
  done
) >/dev/null 2>&1 &

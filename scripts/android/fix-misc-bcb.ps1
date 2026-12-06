# 修复「每次冷启动卡 unlock 界面」：把出厂 misc 写回（只动 misc 一个分区，1 MB 小块）
#
# 背景：本机 fastboot 只能写 1 MB 级小块，8 MB 的 init_boot 必然 "Too many links" 失败；
#       misc 恰好是 1 MB，且写它不会碰引导链 / 不会丢解锁记录 / 不会丢 root。
#
# 用法：
#   1) 手机处于 fastboot 模式（fastboot devices 能看到序列号）
#   2) powershell -ExecutionPolicy Bypass -File fix-misc-bcb.ps1 -MiscImage C:\path\misc.bin
param(
  [Parameter(Mandatory=$true)][string]$MiscImage,
  [string]$Fastboot = 'C:\Users\DINGJINJIN\Downloads\输入文件夹名称\Compressed\_fix\pt_r29\platform-tools\fastboot.exe'
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path $MiscImage)) { throw "misc 镜像不存在: $MiscImage" }

"== fastboot: $Fastboot"
& $Fastboot devices
if ($LASTEXITCODE -ne 0) { throw 'fastboot 无法执行' }

"== 写前状态"
& $Fastboot getvar partition-size:misc
& $Fastboot getvar current-slot

"== 写入 misc（出厂镜像，清空 BCB）"
& $Fastboot flash misc $MiscImage
if ($LASTEXITCODE -ne 0) { throw '写入 misc 失败' }

"== 重启进系统"
& $Fastboot reboot

"== 开机后请用 adb 复核（需要 root）："
"   adb shell su -c \"sha256sum /dev/block/by-name/misc\"     # 应为 f7d5933b62f1508ed9c878f5c6cd50d761da9eed9ccd4fca4c0c01741454e273"
"   adb shell getprop ro.boot.verifiedbootstate                # 应仍为 orange"
"   adb shell getprop ro.boot.flash.locked                     # 应仍为 0"

# Magisk 迁移与系统级改造记录

> 日期：2026-11-08 ~ 11-09
> 设备：MEIZU Note 16（M521Q / UMS9621S）· Flyme 12.0.1.7A · Android 15
> 内核：5.15.149-android13-8-gbc2d40003b67-ab428（GKI 5.15）
> 结果：**KernelSU(LKM) → Magisk v31.1**，模块 system 挂载恢复，字体替换成功

---

## 一、为什么要换掉 KernelSU

### 根因：overlayfs 不支持 f2fs 作 upperdir

KernelSU 的模块挂载依赖 overlayfs。本机三个可写分区**全部是 f2fs**：

```
/dev/block/dm-56 on /data     type f2fs
/dev/block/dm-47 on /cache    type f2fs
/dev/block/dm-51 on /metadata type f2fs
```

手动挂载直接报错：

```
$ mount -t overlay overlay -o lowerdir=/data/.../l,upperdir=/data/.../u,workdir=/data/.../w /mnt/x
mount: 'overlay'->'/mnt/x': Invalid argument
[ 4553.320560] overlayfs: filesystem on '/data/local/tmp/ov/u' not supported
```

**后果**：所有依赖 `/system` 覆盖的模块永远不生效。实测证据：

| 检查项 | KernelSU 下 | 应为 |
|---|---|---|
| `systemless-hosts` 的 hosts | 系统 `/system/etc/hosts` 只有 **2 行** | 15 万行 |
| `sqlite3` 模块二进制 | `/system/bin/sqlite3` **不存在** | 存在 |
| `BuiltIn-BusyBox` | `/system/xbin/busybox` **不存在** | 存在 |
| 普通 App 进程挂载数 | **0** | 非 0 |

试过关闭 `kernel_umount` 特性 + 重启，**无效**，说明不是配置问题，是内核 overlayfs 不完整。

### 为什么 Magisk 能解决

Magisk 用 **magic mount（bind mount + tmpfs）**，不依赖 overlayfs，所以 f2fs 完全不影响。

---

## 二、迁移过程（不经过 BROM）

### 1. 备份现行镜像

```
init_boot_a → init_boot_kernelsu.img   SHA256 8578c958b180ac31…
原厂         _backup/init_boot_a.bin     SHA256 6064dabd83c6da27…
```

### 2. 离线打补丁（在设备上跑 Magisk 自己的脚本）

从 `Magisk-v31.1.apk` 解包：

```
assets/boot_patch.sh
assets/util_functions.sh
lib/arm64-v8a/libmagiskboot.so → magiskboot
lib/arm64-v8a/libmagiskinit.so → magiskinit
lib/arm64-v8a/libmagisk.so     → magisk
lib/arm64-v8a/libinit-ld.so    → init-ld
```

在手机 `/data/local/tmp/magisk_patch/` 下执行：

```sh
BOOTMODE=false sh boot_patch.sh init_boot_stock.img
```

关键输出：

```
- Stock boot image detected
- Patching ramdisk
Add file [init] (100750)          ← init 被替换为 magiskinit
Create directory [overlay.d]
Add file [overlay.d/sbin/magisk.xz]
Backup [init] -> [.backup/init.xz]
Repack to boot image: [new-boot.img]
```

### 3. 校验补丁正确性

```sh
magiskboot unpack new-boot.img
magiskboot cpio ramdisk.cpio ls
# init  184KB   ← 原 init 的备份在 .backup/
# overlay.d
```

### 4. dd 直接写入（没走 BROM）

BL 已解锁（`/proc/cmdline` 里 `bl.lock=2`），init_boot 只有 8 MB，dd 足够安全：

```sh
dd if=/data/local/tmp/magisk_patch/new-boot.img \
   of=/dev/block/by-name/init_boot_a bs=4096 conv=fsync
# 2048+0 records in / out，rc=0
# 读回 SHA256 = edc6ad2a614ab7ca…  与源文件一致
```

> 之所以不用 BROM：这台机器的 USB 链路不稳，BROM 组合键也一直没进得去。
> dd 写入 8 MB 只需 0.03 秒，配合 `conv=fsync` + 读回校验足够可靠。

### 5. 重启结果

```
magiskd 运行中（PID 554）
ro.boot.verifiedbootstate = orange    ← 真实状态（PIF 伪装由模块接管后才变 green）
模块挂载：/system/bin/sqlite3、/system/etc/hosts 全部出现
```

---

## 三、迁移验证

| 项目 | 结果 |
|---|---|
| Magisk 版本 | v31.1 |
| 模块总数 | 22（KernelSU 时代的模块**全部被接管，无需重装**） |
| `/system/bin/sqlite3` | 1,464,144 字节 ✅ |
| `/system/etc/hosts` | 生效 ✅ |
| Zygisk | 已启用 |
| Zygisk 模块 | `playintegrityfix`、`zygisk-sui`、`zygisk-detach` 已加载 |
| Vector | `vectord` 运行，通知栏「Vector 已加载」 |
| DenyList 强制 | `magisk.db` settings `denylist=1` |

---

## 四、adb shell root 被 Magisk 硬拒绝 → 自举方案

### 问题

```sh
$ /debug_ramdisk/su -c id
Permission denied

$ logcat | grep Magisk
W Magisk : su: request rejected (2000)
```

**Magisk 31 对 uid 2000（adb shell）的 su 请求直接拒绝**，不弹窗、不记录。
关闭「身份验证」「限制超级用户权能」都无效——这是设计如此。

### 解决：自制 `rootshell` 模块

`service.sh` 在开机时启动一个只监听本机的 root shell：

```sh
BB=/data/adb/magisk/busybox
"$BB" nc -l -p 9999 -e /system/bin/sh
```

使用方式（端口不对外暴露，只能通过 adb）：

```powershell
adb forward tcp:9999 tcp:9999
# 然后 PC 连 127.0.0.1:9999，输入命令即为 root
```

验证：

```
uid=0(root) gid=0(root) groups=0(root) context=u:r:magisk:s0
```

---

## 五、DenyList 配置

```sh
magisk --denylist add <包名> <进程名>     # 注意：必须两个参数，只给一个不生效
```

已加入 5 个：

| 应用 | 包名 |
|---|---|
| 滴滴 | `com.sdu.didi.psnger` |
| 微信 | `com.tencent.mm` |
| 支付宝 | `com.eg.android.AlipayGphone` |
| 淘宝 | `com.taobao.taobao` |
| 京东 | `com.jingdong.app.mall` |

数据库确认：

```sh
magisk --sqlite "SELECT package_name FROM denylist"
# package_name=com.sdu.didi.psnger
# package_name=com.tencent.mm
# ...
```

---

## 六、系统字体替换（MiSans）

### 关键：必须做成 4 个 face 的 TTC

`/system/etc/fonts.xml` 里 CJK 字体是这么引用的：

```xml
<font weight="400" style="normal" index="2" postScriptName="NotoSansCJKJP-Regular">
    NotoSansCJK-Regular.ttc
</font>
```

`index="0"` ~ `index="3"` **四个都被用到**。只做一个 face 的 TTC 会导致加载失败。

### 构建

```python
from fontTools.ttLib import TTFont, TTCollection
fonts = [TTFont('MiSans-Static.ttf') for _ in range(4)]
for i, f in enumerate(fonts):
    for rec in f['name'].names:
        if rec.nameID in (1, 3, 4, 6):
            rec.string = f'MiSans{i}' if rec.nameID in (1, 4) else f'MiSans{i};Regular'
c = TTCollection(); c.fonts = fonts; c.save('MiSans-4faces.ttc')
```

- 源字体：MiSans-Static.ttf（28,967 字形，**20,902 汉字**）
- 产物：7.56 MB（TTC 共享表，4 face 不翻倍）
- 原系统字体：`NotoSansCJK-Regular.ttc` 32,355,424 字节

### 安装与结果

```sh
magisk --install-module /sdcard/Download/misansfont.zip
```

模块结构：

```
misansfont/
├─ module.prop
└─ system/fonts/NotoSansCJK-Regular.ttc   ← 替换目标
```

重启后：

```
/system/fonts/NotoSansCJK-Regular.ttc   7,927,624 字节  ← 已替换
中文渲染正常，无方块
```

---

## 七、系统级去广告增强

### 原状

`systemless-hosts` 模块的 hosts：156,602 行（AdAway 官方 + Pete Lowe）。

### 增强

新增两份中文广告源：

| 来源 | 条数 |
|---|---|
| anti-AD（`privacy-protection-tools/anti-AD`） | 110,670 |
| AdGuard Chinese filter | 251 |

合并逻辑：解析已有 hosts 域名 → 与 anti-AD 取差集 → 新域名按 `127.0.0.1` + `::1` 双写追加。

### 结果

```
/system/etc/hosts   10,272,492 字节 / 368,763 行
新增域名            106,080 个
```

> ⚠️ 注意：hosts 体积到 10 MB 后，每次 DNS 解析都要扫这个大文件，
> 个别低频域名解析可能变慢。如感觉卡顿可回滚到 4 MB 版本。

---

## 八、KeyAttestation 检测结论（重要）

用 `vvb2060/KeyAttestation` 1.8.4 实测：

```
⚠️ AOSP 软件认证根证书
   认证密钥的私钥众所周知，证书链可以被篡改

🔒 引导加载程序已锁定   ← PIF 伪装生效
```

证书链：

| 证书 | 状态 |
|---|---|
| Android Keystore **Software** Attestation Root | AOSP 软件根（私钥公开） |
| Android Keystore Software Attestation Intermediate | ❌ **2026-01-08 已过期** |
| App Attest Key | 有效 |

### 结论

| Play Integrity 等级 | 结果 |
|---|---|
| BASIC | 可能通过（PIF 伪装起作用） |
| DEVICE | ❌ 过不了（软件 keybox） |
| STRONG | ❌ 过不了 |

**不要指望 TrickyStore 的默认 keybox 能让银行类 App 过关。**
真正有效的是 DenyList + Zygisk Assistant 隐藏 root。

---

## 九、回滚方法

### 回到 KernelSU

```sh
dd if=init_boot_kernelsu.img of=/dev/block/by-name/init_boot_a bs=4096 conv=fsync
```

### 回到原厂无 root

```sh
dd if=_backup/init_boot_a.bin of=/dev/block/by-name/init_boot_a bs=4096 conv=fsync
```

（也可以走 BROM 刷入，见《恢复指南》）

### 撤销单项改造

| 改动 | 撤销方式 |
|---|---|
| 字体 | 删除 `/data/adb/modules/misansfont` 后重启 |
| 去广告 | 把 hosts 换回 4 MB 备份版本 |
| DenyList | `magisk --denylist rm <包名>` |
| root 通道 | 禁用/删除 `rootshell` 模块 |

---

## 十、镜像与文件清单

| 文件 | SHA256 前缀 | 说明 |
|---|---|---|
| `_patched/init_boot_magisk.img` | `edc6ad2a…` | Magisk 补丁版（当前使用） |
| `_patched/init_boot_kernelsu.img` | `8578c958…` | KernelSU 版（回滚用） |
| `_backup/init_boot_a.bin` | `6064dabd…` | 原厂（回滚用） |

构建产物（本地，未入库）：

```
_scratch/rootshell.zip        自举 root 通道模块
_scratch/misansfont.zip       MiSans 字体模块
_scratch/hosts_merged.txt     合并后的 hosts（10 MB）
_scratch/MISans-4faces.ttc    4-face MiSans TTC
```

---

## 十一、待办 / 已知问题

1. **hosts 体积偏大**（10 MB / 36.8 万行），如出现解析慢可裁剪
2. **Play Integrity DEVICE/STRONG 无法通过**（软件 keybox 限制）
3. **OTA 未阻断** —— 系统更新会覆盖 init_boot，届时 Magisk 会丢失，需重新打补丁
4. **adb shell 无 root** —— 需要 root 时用 `adb forward tcp:9999` + 自建通道
5. 旧 KernelSU 残留（`/data/adb/ksu`、`/data/adb/ksud`）可清理，未影响运行

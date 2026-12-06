# evidence/ 说明（2026-12-06 增补）

| 文件 | 来源 | 说明 |
|---|---|---|
| `misc_bcb_current_64B.bin` | `dd if=/dev/block/by-name/misc bs=64 count=1`（修复后） | 前 64 字节**全零** = BCB 已清空，冷启动不再进 fastboot |
| `miscdata_unlock_record_current_64B.bin` | `dd if=/dev/block/by-name/miscdata bs=1 skip=8192 count=64`（修复后） | 解锁记录仍在：`ba ce 51 de 3e 9a 1e 0d …`（32B 标识 + 16B 哈希 + 16B 哈希） |
| `miscdata_before_0x2000.bin` | 解锁前快照 | 对照用（原为全零 = 未解锁） |
| `miscdata_after_0x2000.bin` | 解锁后快照 | 对照用 |

## 修复后的整盘哈希（root 直读）

```
misc      f7d5933b62f1508ed9c878f5c6cd50d761da9eed9ccd4fca4c0c01741454e273   ← 与出厂 manifest 一致
miscdata  17d757b6fff35ab228cb4743afedbd1b77ebcd3eb18a19bf34a6e28ed7d08c8b   ← 每次启动都会变（LK 写解锁计数），正常
```

> **不要用 `miscdata` 的整盘哈希做完整性判断**：Linker/LK 每次冷启动都会重写该分区的解锁计数区，
> 同一台健康设备连续两次开机哈希就不同（本次观测序列 `7b8470cd → 15d22b68 → 754a6d83 → b8b9caf7 → 17d757b6`）。
> 判断解锁状态只看 **+8192 起 64 字节是否非零**。

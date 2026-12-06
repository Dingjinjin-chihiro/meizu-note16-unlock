#!/system/bin/sh
set -e
SRC=/data/local/tmp/uboot_b_stock.bin
DST=/dev/block/by-name/uboot_b
echo "== size check"
ls -l $DST
echo "== src hash"
sha256sum $SRC
echo "== write"
dd if=$SRC of=$DST bs=1048576 count=3 conv=fsync 2>&1
sync
echo "== verify"
sha256sum $DST

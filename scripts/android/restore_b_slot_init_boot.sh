#!/system/bin/sh
set -e
SRC=/data/local/tmp/init_boot_b_stock.img
DST=/dev/block/by-name/init_boot_b
echo "== before"
sha256sum $DST
echo "== src"
sha256sum $SRC
echo "== write"
dd if=$SRC of=$DST bs=1048576 count=8 conv=fsync 2>&1
sync
echo "== after"
sha256sum $DST

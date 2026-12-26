#!/system/bin/sh
MODDIR=${0%/*}
BUSYBOXDIR=$MODDIR/busybox
export PATH=/system/bin:$BUSYBOXDIR:$PATH

wait_until_login() {
	# in case of /data encryption is disabled
	while [ "$(getprop sys.boot_completed)" != "1" ]; do
		sleep 1
	done
	# we doesn't have the permission to rw "/sdcard" before the user unlocks the screen
	a="0"
	local test_file="/data/media/0/Android/data"
	while [ ! -e "${test_file}" ]; do
		a="$(($a + 1))"
		test "$a" = "6" && break
		sleep 45s
	done
}

wait_until_login

#配置与日志放在 sdcard，方便直接编辑查看
CONF_DIR="/storage/emulated/0/Android/步数管理配置"
CONF_FILE="${CONF_DIR}/配置.prop"
mkdir -p "${CONF_DIR}/运行日志" 2>/dev/null

#首次刷入或升级后按「读取配置」同步一次，平时不覆盖手改内容
synced_file="$MODDIR/.config_synced"
module_ver="$(sed -n 's/^versionCode=//p' "$MODDIR/module.prop" 2>/dev/null)"
if test ! -f "${CONF_FILE}" ;then
	cp -f "$MODDIR/配置.prop" "${CONF_FILE}" 2>/dev/null
elif test "$(cat "${synced_file}" 2>/dev/null)" != "${module_ver}" ;then
	if grep -qE '^读取配置=否' "$MODDIR/配置.prop" 2>/dev/null ;then
		cp -f "$MODDIR/配置.prop" "${CONF_FILE}" 2>/dev/null
	fi
fi
echo "${module_ver}" > "${synced_file}" 2>/dev/null

test -e $MODDIR/crond && {
chmod -R 777 $MODDIR/crond
crond -c $MODDIR/crond
}

test -e $MODDIR/mod && {
	chmod -R 777 $MODDIR/mod
	until $(dumpsys deviceidle get screen) ;do
		sleep 5
	done
	for i in $MODDIR/mod/*.sh ;do
		$i 2> /dev/null
	done
}


#!/system/bin/sh
#编写作者：@coolapk 10007
#gitee主页https://gitee.com/keytoolazy/mapdepot

id="$(echo "${0%/*}" | cut -d'/' -f5)"
Magisk_mod=$(grep -w -q 'lite_modules' /data/adb/magisk/util_functions.sh && echo "lite_modules" || echo "modules")
MODPATH="/data/adb/$Magisk_mod/$id"

export "PATH=${MODPATH}/busybox:$PATH"


#配置文件：优先读取 sdcard 上的用户配置，缺失时回退模块内置配置
function config_file() {
	local user_file="/storage/emulated/0/Android/步数管理配置/配置.prop"
	test -f "${user_file}" && { echo "${user_file}"; return 0; }
	echo "${MODPATH}/配置.prop"
}

#读取配置
function show_value() {
	local value=$1
	local file="$(config_file)"
	cat "${file}" | grep -E "(^$value=)" | sed '/^#/d;/^[[:space:]]*$/d;s/.*=//g' | sed 's/，/,/g;s/——/-/g;s/：/:/g'
}


function mod_table(){
target_file="$2"
target_script="$1"
#固定每分钟触发，开始/结束/间隔时间改由 steps.sh 运行时判断，改动后无需重启即生效
cat << key > "$target_file"
* * * * * $target_script
key
}

if test $(show_value "手动修改") == 否 ;then
	mod_table "$MODPATH/crond/steps.sh" "$MODPATH/crond/root"
else 
	echo "已选择手动修改！"
	exit 0
fi

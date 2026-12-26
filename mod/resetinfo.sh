#!/system/bin/sh
#编写作者：@coolapk 10007
#gitee主页https://gitee.com/keytoolazy/mapdepot

id="$(echo "${0%/*}" | cut -d'/' -f5)"
Magisk_mod=$(grep -w -q 'lite_modules' /data/adb/magisk/util_functions.sh && echo "lite_modules" || echo "modules")
MODPATH="/data/adb/$Magisk_mod/$id"

export "PATH=${MODPATH}/busybox:$PATH"


#今日步数（content 优先，失败回退 sqlite）
function Count_steps(){
local sqlite_file="${1}"
local today="$(date -d "$(date +%Y-%m-%d)" +%s)000"
local content_steps
content_steps="$(
/system/bin/content query --user 0 --uri "content://com.miui.providers.steps/has_permission" \
	--projection _steps:_end_time --where "_end_time > ${today}" 2>/dev/null \
	| sed 's/.*_steps=\([-0-9]*\).*/\1/' | awk 'NF{s+=$1} END{print s+0}'
)"
case "${content_steps}" in ''|*[!0-9]*) content_steps="" ;; esac
if [ -n "${content_steps}" ] && [ "${content_steps}" -gt 0 ];then
	echo "${content_steps}"
	return
fi
test ! -f "${sqlite_file}" && { echo "无法获取步数"; return; }
local number=0
local today_steps=`
sqlite3 "${sqlite_file}" << EOF
SELECT SUM(_steps) FROM stepstable WHERE _end_time > "${today}";
EOF
`
[[ "$(echo "${today_steps}" | grep -E '[0-9]{1,7}' )" != "" ]] && number="${today_steps}"
if [[ "${number}" = "0" ]] || [[ "${number}" = "" ]];then
	echo "无法获取步数"
else
	echo "$number"
fi
}

#运行步数统计检测
function Running_xiaomi_steps_Count(){
local sqlite_file
for i in /data/data/*mi*/databases/Steps.db /data/user/0/*mi*/databases/Steps.db
do
	if test -f "${i}" ;then
		sqlite_file="${i}"
		break
	fi
done
Count_steps "${sqlite_file}"
}


#修复描述消失
function check_description() {
local description_file="${MODPATH}/module.prop"
local count="$(cat $description_file | grep "^description=" | wc -l)"
local count_all="$(cat $description_file | wc -l)"
if test $count -lt 1 ;then 
	sed -i "/^description=/d" "$description_file"
	sed -i ""$count_all"i description=[已修复]因意外关闭导致的模块描述消失😂！" "$description_file"
	sed -i '/^[[:space:]]*$/d' "$description_file"
fi
}


#修改模块信息
function write_module_info(){
local target_file="$MODPATH/module.prop"
check_description
sed -i "/^description=/c description=今日步数 [ $(Running_xiaomi_steps_Count) ]" "${target_file}"
}

write_module_info

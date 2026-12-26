MODPATH="${0%/*}"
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

#随机取值：支持「最小值-最大值」区间，填单个数字时原样返回
function rand_range(){
local range="${1}"
local min max
case "${range}" in
	*-*-*) echo "${range}"; return 0 ;;
	*-*) min="${range%-*}"; max="${range#*-}" ;;
	*) echo "${range}"; return 0 ;;
esac
case "${min}${max}" in ''|*[!0-9]*) echo "${range}"; return 0 ;; esac
test "${max}" -lt "${min}" && max="${min}"
echo "$(( min + RANDOM % (max - min + 1) ))"
}

#本次增加步数：填区间时区间内随机，填单个数字时保留原有 +0~49 小幅随机
function steps_value(){
local value="$(show_value "${1:-步数}")"
case "${value}" in
	*-*) rand_range "${value}" ;;
	''|*[!0-9]*) echo "0" ;;
	*) echo "$(( value + RANDOM % 50 ))" ;;
esac
}

#日志标签：手动修改
LOG_TAG="手动"

#写入日志（每天一个文件，仅「日志开关=否」时关闭）
function write_log(){
test "$(show_value "日志开关")" = "否" && return 0
local log_name="$(date +%Y-%m-%d).log"
local low_dir="/data/media/0/Android/步数管理配置/运行日志"
local log_dir=
#写入必须走 /sdcard(FUSE) 视图，直接写 /data/media/0 会让文件管理器看到的大小/时间不更新
for log_dir in /storage/emulated/0/Android/步数管理配置/运行日志 /sdcard/Android/步数管理配置/运行日志
do
	mkdir -p "${log_dir}" 2>/dev/null
	test -d "${log_dir}" && break
	log_dir=
done
test -n "${log_dir}" || log_dir="${low_dir}"
mkdir -p "${low_dir}" 2>/dev/null
#文件首次由 /data/media/0 创建，保证 media_rw 属组与可读权限
if test ! -f "${low_dir}/${log_name}" ;then
	: > "${low_dir}/${log_name}" 2>/dev/null
	chown media_rw:media_rw "${low_dir}/${log_name}" 2>/dev/null
	chmod 0664 "${low_dir}/${log_name}" 2>/dev/null
fi
echo "[$(date '+%Y-%m-%d %H:%M:%S')] [${LOG_TAG}] ${1}" >> "${log_dir}/${log_name}" 2>/dev/null
}

#content 写入步数（澎湃4.0起 root shell 无运动权限，官方路径为 content provider），成功返回0
function Add_steps_content(){
#假装时间(单条记录的走路时长，秒)
local fake_second="$(show_value "假装时间")"
local time_last="$(($(date +%s) - $fake_second + $(echo $RANDOM%10 )))"
#增加的步数
steps="$(steps_value "Action步数一次增加")"
local target_steps="${1}"
test "${target_steps}" = "" && target_steps="${steps}"
if /system/bin/content insert --user 0 --uri "content://com.miui.providers.steps/item" \
	--bind _begin_time:l:"${time_last}000" \
	--bind _end_time:l:"`date +%s`999" \
	--bind _mode:i:2 \
	--bind _steps:i:"${target_steps}" >/dev/null 2>&1
then
	write_log "content 写入 ${target_steps} 步"
	return 0
fi
write_log "content 写入失败"
return 1
}

#sqlite 直接写库（content 失败时兜底）
function Add_steps(){
#假装时间(单条记录的走路时长，秒)
local fake_second="$(show_value "假装时间")"
local time_last="$(($(date +%s) - $fake_second + $(echo $RANDOM%10 )))"
#增加的步数
steps="$(steps_value "Action步数一次增加")"
local target_steps="${2}"
local sqlite_file="${1}"
test ! -f "${sqlite_file}" && return
test "${target_steps}" = "" && target_steps="${steps}"
if sqlite3 "${sqlite_file}" << EOF
insert into stepstable (_begin_time,_end_time,_mode,_steps) values("${time_last}000","`date +%s`999",2,"${target_steps}");
EOF
then
	write_log "sqlite 写入 ${target_steps} 步 (${sqlite_file})"
fi
}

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

#运行步数修改（content 优先，失败回退 sqlite 多用户直写）
function Running_xiaomi_steps(){
local i real seen
if Add_steps_content ;then
	return 0
fi
for i in /data/data/*mi*/databases/Steps.db /data/user/*/*mi*/databases/Steps.db
do
	test -f "${i}" || continue
	real="$(readlink -f "${i}")"
	case " ${seen} " in *" ${real} "*) continue ;; esac
	seen="${seen} ${real}"
	Add_steps "${i}"
done
test "${seen}" = "" && write_log "content 与 sqlite 均不可用，本次未写入"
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


echo ""
echo "∞————————————————————————∞"
echo "※运行增加步数命令……"
Running_xiaomi_steps
echo -e "※预计增加步数: ${steps} ……"
after_steps="$(Running_xiaomi_steps_Count)"
echo -e "※增加后步数: ${after_steps}"
write_log "Action 完成，今日步数 ${after_steps}"
echo ""
echo "∞————————————————————————∞"

chmod 777 "$MODPATH/crond/steps.sh"
(
"$MODPATH/crond/steps.sh"
) &

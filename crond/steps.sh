#@coolapk 1007

#模块目录：安装时 setupcrond.sh 会注入绝对路径的 MODPATH，这里兜底按脚本自身位置推算
MODPATH="${MODPATH:-${0%/*}/..}"

#状态文件：记录当前运行状态(idle窗口外/active窗口内/capped已达上限)，跨天自动重置
STATE_FILE="${MODPATH}/.run_state"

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

#日志标签：自动修改
LOG_TAG="自动"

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

#运行时间判断：crontab 固定每分钟触发，开始/结束/间隔时间改动后下一分钟即生效
function check_schedule(){
#手动模式：跳过时间窗口限制，直接进入执行流程
if test "$(show_value "手动修改")" = "是" ;then
	set_state "active" "手动修改=是，跳过时间窗口"
	return 0
fi
local start_time="$(show_value "开始时间")"
local end_time="$(show_value "结束时间")"
local interval_value="$(show_value "间隔时间")"
#配置异常时不做限制，避免模块整点不跑
case "${start_time}${end_time}" in ''|*[!0-9]*) return 0 ;; esac
case "${interval_value}" in ''|*[!0-9-]*) return 0 ;; esac
local now_hour="$(date +%H)"
#去掉前导0，避免被当成八进制
now_hour=$(( ${now_hour#0} + 0 ))

#—— 到达开始时间，自动启动（仅首次进入窗口时记一行）——#
if test "${now_hour}" -lt "${start_time}" ;then
	set_state "idle" "开始时间 ${start_time} 点，未到自动启动时间，等待"
	exit 0
fi

#—— 超过结束时间，自动关闭（仅从 active 切到 idle 时记一行）——#
if test "${now_hour}" -gt "${end_time}" ;then
	set_state "idle" "结束时间 ${end_time} 点，自动关闭"
	exit 0
fi

#在窗口内：已达上限(capped)时不覆盖，避免每分钟重复刷「自动启动/已达限制」两行
local cur_state="$(sed -n 1p "${STATE_FILE}" 2>/dev/null)"
if test "${cur_state}" != "capped" ;then
	set_state "active" "开始时间 ${start_time} 点已到，自动启动"
fi

#间隔判断：间隔时间可填「最小值-最大值」，上次执行时抽到的间隔记在状态文件里
local state_file="${MODPATH}/.next_run"
local next_run=0
if test -f "${state_file}" ;then
	#间隔配置改动后状态作废，保证「改了下一次就生效」
	test "$(sed -n 2p "${state_file}" 2>/dev/null)" = "${interval_value}" && next_run="$(sed -n 1p "${state_file}" 2>/dev/null)"
fi
case "${next_run}" in ''|*[!0-9]*) next_run=0 ;; esac
test "$(date +%s)" -lt "$(( next_run - 30 ))" && exit 0
return 0
}

#状态切换：仅当状态变化时写一行日志，避免每分钟刷屏
function set_state(){
local want="${1}"
local msg="${2}"
local cur="$(sed -n 1p "${STATE_FILE}" 2>/dev/null)"
local cur_day="$(sed -n 2p "${STATE_FILE}" 2>/dev/null)"
#跨天自动重置
if test "${cur_day}" != "$(date +%Y-%m-%d)" ;then
	cur=""
	printf '%s\n%s\n' "${want}" "$(date +%Y-%m-%d)" > "${STATE_FILE}" 2>/dev/null
	write_log "${msg}"
	return 0
fi
if test "${cur}" != "${want}" ;then
	printf '%s\n%s\n' "${want}" "$(date +%Y-%m-%d)" > "${STATE_FILE}" 2>/dev/null
	write_log "${msg}"
fi
}

#记录下次执行时间：间隔时间填「最小值-最大值」时，每次执行后重新随机
function set_next_run(){
local interval_minute="$(rand_range "$(show_value "间隔时间")")"
case "${interval_minute}" in ''|*[!0-9]*) interval_minute=1 ;; esac
test "${interval_minute}" -lt 1 && interval_minute=1
#按整分钟对齐，避免 crond 在每分钟第几秒触发导致间隔被多推一分钟
local now_minute="$(( $(date +%s) / 60 * 60 ))"
printf '%s\n%s\n' "$(( now_minute + interval_minute * 60 ))" "$(show_value "间隔时间")" > "${MODPATH}/.next_run" 2>/dev/null
}

#content 写入步数（澎湃4.0起 root shell 无运动权限，官方路径为 content provider），成功返回0
function Add_steps_content(){
#假装时间(单条记录的走路时长，秒)
local fake_second="$(show_value "假装时间")"
local time_last="$(($(date +%s) - $fake_second + $(echo $RANDOM%10 )))"
#增加的步数
steps="$(steps_value "步数")"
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
steps="$(steps_value "步数")"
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


#写入模块信息和运行步数增加
function write_module_info_main(){
local target_file="$MODPATH/module.prop"
	check_description
if test "$(echo $(show_value "步数限制") | grep -w '^[[:digit:]]*$')" = "";then
#运行增加步数
	Running_xiaomi_steps
	write_log "今日步数 $(Running_xiaomi_steps_Count)"
	sed -i "/^description=/c description=今日步数 [ $(Running_xiaomi_steps_Count) ]，$(date +%T) 随机增加步数 [ $steps ]。" "${target_file}"
	return 0
else
	if test "$(Running_xiaomi_steps_Count)" -ge "$(show_value "步数限制")" ;then
		set_state "capped" "已达今日步数限制 $(show_value "步数限制")，自动关闭"
		sed -i "/^description=/c description=今日步数 [ $(Running_xiaomi_steps_Count) ]，已经到最大步数限制 [ $(show_value "步数限制") ]，已停止增加！" "${target_file}"
		exit 0
	else
		Running_xiaomi_steps
		write_log "今日步数 $(Running_xiaomi_steps_Count)"
		sed -i "/^description=/c description=今日步数 [ $(Running_xiaomi_steps_Count) ]，$(date +%T) 随机增加步数 [ $steps ]，最大步数限制在 [ $(show_value "步数限制") ]步。" "${target_file}"
	fi
fi
}

if test -e $MODPATH/disable -o -e $MODPATH/remove -o -e "${MODPATH%/*}/steps_MIUI_key_add/disable" -o -e "${MODPATH%/*}/steps_MIUI_key_add/remove" ; then
	sed -i "/^description=/c description=[ "$(date +%H:%M)" ]，今日步数 [ $(Running_xiaomi_steps_Count) ]，您已选择手动停止模块！" "${MODPATH%/*}/steps_MIUI_key_add/module.prop"
	sed -i "/^description=/c description=[ "$(date +%H:%M)" ]，您已手动停止模块！" "$MODPATH/module.prop"
	exit 1
fi

if test ! -e "${MODPATH%/*}/steps_MIUI_key_add/disable" -a ! -e "${MODPATH%/*}/steps_MIUI_key_add/remove" ; then
	sed -i "/^description=/c description=手动停用该模块，可以暂停步数模块运行！" "${MODPATH%/*}/steps_MIUI_key_add/module.prop"
fi

#运行时间判断
check_schedule

#写入模块信息
write_module_info_main

#记录下次执行时间（间隔时间支持随机区间）
set_next_run

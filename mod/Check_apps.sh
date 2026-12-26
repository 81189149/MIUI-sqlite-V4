function Enable_all_package(){
if test "${1}" != "" ;then
	pm unhide "${@}" >/dev/null 2>&1
	pm enable "${@}" >/dev/null 2>&1
	pm unsuspend "${@}" >/dev/null 2>&1
	pm install-existing --user 0 "${@}" >/dev/null 2>&1
fi
}

function Check_apps(){
local system_content="$(dumpsys content 2>/dev/null | grep step)"
local package_disable_list="$(pm list package -d | grep -E ':.*(com.mi.health|com.xiaomi.joyose|com.miui.powerkeeper|com.xiaomi.healthkit)$')"
if [[ "${system_content}" = "" ]] || [[ "${package_disable_list}" != "" ]];then
	Enable_all_package "com.miui.powerkeeper"
	Enable_all_package "com.xiaomi.joyose"
	Enable_all_package "com.mi.health"
	Enable_all_package "com.xiaomi.healthkit"
fi
}


until $(dumpsys deviceidle get screen) ;do
	sleep 1m
done

Check_apps



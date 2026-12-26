#!/system/bin/sh

#模块变量
id="$id"
Magisk_mod=$(grep -w -q 'lite_modules' /data/adb/magisk/util_functions.sh && echo "lite_modules" || echo "modules")
key_MODPATH="/data/adb/$Magisk_mod/$id"

#crond配置文件
crond_file="$MODPATH/crond/root"


#为每个脚本写入变量和crond配置文件
for i in $MODPATH/crond/*.sh
do
name="${i##*/}"
sed -i "1i #!/system/bin/sh" "$i"
sed -i "2i #@coolapk 1007" "$i"
sed -i "3i MODPATH="$key_MODPATH"" "$i"
sed -i "4i export PATH=\$MODPATH/busybox:\$PATH" "$i"
#固定每分钟触发，开始/结束/间隔时间改由 steps.sh 运行时判断
cat <<key >> $crond_file
* * * * * $key_MODPATH/crond/$name
key
done





## MIUI步数修改
### 描述：修改MIUI/澎湃(HyperOS)步数，适配至HyperOS 4.0。

功能都在配置文件里


>v5
- 适配澎湃OS 4.0（HyperOS 4.0 / Android 17 / POCO F9 Pro 实机验证）：
  - 步数库已迁移至 `/data/user/0/com.miui.rom/databases/Steps.db`，原 `*mi*` 匹配仍可命中。
  - OS4 的 root shell 不再持有运动权限，`content://com.miui.providers.steps/item` 查询会报 `SecurityException`。
  - 写入改为 **content insert 优先**（`content://com.miui.providers.steps/item`），失败自动回退 sqlite 直写。
  - 今日步数改为 **has_permission 查询优先**（`content://com.miui.providers.steps/has_permission`，带 `--user 0`），失败回退 sqlite。
  - 开机自动启用系统健康服务 `com.xiaomi.healthkit`；安装信息同时显示澎湃版本号。
  - 修复安装提示「未找到数据库」：Magisk 安装器运行在 magiskd 命名空间，`/data/user/0` 不可见，安装期探测改用 `/data/data`；匹配不到库时不再中断安装（运行期走 content provider）。
>v1
- 利用`sqlite3`命令可能会使得步数异常，MIUI会检测，然后选择性同步，能用`content`版本就用`content`版本。
>v2
- 更新`sqlite3`文件。
>v3
- 更新`sqlite3`文件到最新版，用`aarch64-linux-android35-clang`编译，也就是安卓15的sdk，减少体积，优化性能，如果sqlite不能用(应该不会，可以用**v2版本**。
>v4
- 识别`ro.mi.os.version.name`和`ro.miui.ui.version.name`的prop值。
- 更新sqlite文件。

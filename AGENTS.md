# 这个工程：MySQLToolbox

ShellKit 工程：库在 `vendor/shellkit/`，随工程走，不改全局环境。

## 结构

    bin/mysqltoolbox             入口：定位自身 -> 加载库与应用 -> 交互或 cli_run
    lib/bootstrap.sh       基础层入口（给别人引用的就是这层）
    lib/find_shellkit.sh   ShellKit 查找与加载（进程内只载一次）
    lib/mysql.sh        MySQL 领域 API（mysql_*）
    lib/mysql_query.sh  MySQL 连接/查询/脱敏/JSON 辅助层
    lib/registry.sh        命令元数据（mytb_cmd）
    lib/app.sh             装配层：配置 + 加载 commands/*.sh + ext/ 发现
    lib/interactive.sh     交互前端（菜单 + REPL）
    commands/*.sh          子命令，末尾 mytb_cmd 注册自己
    ext/                   扩展
    docs/llms.txt          离线 AI 参考（mysqltoolbox llms）
    tests/                 断言库 + 逐文件执行器
    vendor/shellkit/       ShellKit 1.15.0 副本（可剥离）

## 加一个子命令

新建 `commands/<cmd>.sh`，函数 `cmd_<cmd>`，文件末尾：

    mytb_cmd <cmd> "描述" "<cmd> [选项]" --group "巡检与诊断" --requires "tool1" --risk low

然后 `make test`。命令名带短横会自动派发到下划线函数名。

## 硬约定

- stdout 只给数据；日志一律 `log_*`（stderr）。配置读写走 `conf_get_any` / `conf_set`。
- 出参用 `printf -v`；出参名不能撞保留名。
- 不直接改 `vendor/shellkit/`：升级库版本，而不是就地改。
- ShellKit 落点统一走 `load_shellkit`；同一进程只 source 一次 shellkit。
- 组合复用：`use_toolbox <NAME> [BASE]` 只 source 对方 `lib/bootstrap.sh`。
- 多 toolbox 同进程加载时，公开函数/环境变量必须带本仓库前缀：`mysql_*` / `MYTB_*`。
- 凭证不得进入命令行参数、日志、报告、AI 输出；实例配置只存凭证文件引用，不 `source`。
- Bash 3.2：禁 `declare -A` / `local -n` / `mapfile` / `${v^^}` / `[[ -v ]]`；
  空数组写 `${arr[@]+"${arr[@]}"}`；管道中不用 `head` / `grep -q`。
- 当前 v0.1.0 为骨架：通用层由 `linuxtoolbox` 改名继承，后续按领域逐步裁剪补齐。

## 交付前自检

    bash -n 改过的脚本
    shellcheck -S warning -x bin/mysqltoolbox lib/*.sh commands/*.sh tests/*.sh
    make test
    ./bin/mysqltoolbox --help

退出码 0、没有 FAIL 行、自己看过输出。

## 退出码

0 成功；1 一般错误/巡检 FAIL；2 用法错；3 前置不满足；4 网络失败；5 校验失败。

## 当前范围

已实现：公共层、实例配置、info/ping/health（含在线巡检）、只读状态/变量/库表/结构/索引/线程/复制/GTID/binlog、慢 SQL 摘要与慢日志、锁/事务/死锁/InnoDB/buffer pool/大表/碎片、mysqldump 逻辑备份与校验、xtrabackup/mariabackup 物理热备封装、恢复演练/执行、用户/权限查询、安全审计（账号与关键配置基线）、现场采集脱敏诊断包、参数修改保护、kill 保护、速查/AI/扩展/嵌入。

未实现：复制切换/故障转移、更多版本差异的安全审计规则等。新增 MySQL 查询统一走 `lib/mysql_query.sh`，不要绕过凭证文件或超时封装。

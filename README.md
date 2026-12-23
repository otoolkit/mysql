# MySQLToolbox

[![OToolkit 官网](https://img.shields.io/badge/🌐-OToolkit%20官网-0d7a5f)](https://otoolkit.github.io/)

离线可用、可交互、可扩展的 MySQL 运维工具箱，支持 MySQL / MariaDB / Percona。

> 当前版本 **0.2.0（只读诊断/备份恢复/账号与参数保护）**：公共工程骨架、实例配置、只读诊断、逻辑备份与恢复、物理热备封装、在线健康巡检、账号权限查询与参数修改保护已实现。

> 统一官网：[OToolkit 工具箱矩阵](https://otoolkit.github.io/toolboxes/) · 人工使用：[离线使用指南](https://otoolkit.github.io/usage/) · 可选 AI：[AI 使用指南](https://otoolkit.github.io/ai-guide/) / [llms.txt](https://otoolkit.github.io/llms.txt) · 所属组织：[OToolkit](https://github.com/otoolkit)

> 离线、无 AI 也能完整使用：直接运行 `mysqltoolbox` 进入交互菜单，`mysqltoolbox --help` / `doctor` / `cheat` 均随包提供。

## 快速开始

    ./bin/mysqltoolbox --help
    ./bin/mysqltoolbox version
    ./bin/mysqltoolbox doctor
    ./bin/mysqltoolbox llms

    ./bin/mysqltoolbox instance add demo --host 127.0.0.1
    ./bin/mysqltoolbox instance use demo
    ./bin/mysqltoolbox instance validate demo
    ./bin/mysqltoolbox info
    ./bin/mysqltoolbox ping
    ./bin/mysqltoolbox status
    ./bin/mysqltoolbox replication --json
    ./bin/mysqltoolbox health all --json

    ./bin/mysqltoolbox backup create -o /data/backups/demo-$(date +%Y%m%d)
    ./bin/mysqltoolbox backup verify /data/backups/demo-$(date +%Y%m%d)
    ./bin/mysqltoolbox restore /data/backups/demo-$(date +%Y%m%d)        # 默认演练
    ./bin/mysqltoolbox restore /data/backups/demo-$(date +%Y%m%d) --apply

## 命令

| 命令 | 说明 |
|---|---|
| `version` | 打印工具箱、API 与 ShellKit 版本 |
| `doctor` | 运行环境与工具链自检 |
| `llms` | 打印离线 AI 参考（docs/llms.txt） |
| `ai [guide\|commands\|recipes]` | AI Agent 机器接口 |
| `cheat [list\|show TOPIC]` | 离线命令速查 |
| `instance` | 实例配置管理（list/path/show/add/use/current/remove/validate） |
| `info [-i NAME]` | 工具箱与实例概况（只读） |
| `ping [-i NAME]` | 实例连通性/可用性探测 |
| `health [scope] [-i NAME] [--json]` | 配置/运行时/实例/在线健康巡检（退出码 1 表示有 FAIL） |
| `audit [-i NAME] [--json]` | 安全审计（匿名账号、远程 root、通配账号、弱认证插件与关键配置基线；退出码 1 表示有 FAIL） |
| `collect [-i NAME] [-o DIR] [--json]` | 现场采集脱敏诊断包（目录 + manifest.json + tar.gz + sha256） |
| `status [-i NAME] [--json]` | 实例基础状态（版本、角色、只读、连接/查询计数） |
| `variables [PATTERN]` | 查看全局变量（LIKE 过滤、--limit/--json） |
| `databases` / `tables [DB]` | 数据库清单 / 表清单（近似行数与大小） |
| `schema [DB] [TABLE]` | 列定义；`--create` 查看 SHOW CREATE TABLE |
| `indexes [DB] [TABLE]` | 索引清单；`--unused` 查 performance_schema 未使用索引 |
| `processlist` | 连接/线程列表（SQL 默认脱敏，`--full` 显示更多） |
| `replication` | 复制状态（REPLICA/SLAVE 兼容、多通道、`--json`） |
| `gtid` / `binlog` | GTID/binlog 配置；binlog list/status/events |
| `digest` / `slowlog` | 慢 SQL digest Top N / slow_log 表或本地慢日志文件 |
| `locks` / `transactions` / `deadlocks` | 锁等待 / InnoDB 事务与长事务 / 最近死锁 |
| `innodb` / `bufferpool` | InnoDB 关键指标 / buffer pool 统计 |
| `bigtables` / `fragmentation` | 大表排序 / 表碎片与空洞空间（近似值） |
| `users` / `grants [USER [HOST]]` | 账号清单（不读取口令哈希）/ SHOW GRANTS 权限查询 |
| `param set NAME VALUE` | 修改全局变量演练；`--apply` 执行，`--persist` 持久化（MySQL PERSIST/MariaDB PERSISTENT） |
| `backup [create\|physical\|list\|verify DIR]` | 逻辑备份（mysqldump + manifest + sha256）/ 物理热备（xtrabackup·mariabackup，自动探测） |
| `restore DIR` | 恢复预检/演练；`--apply` 执行导入 |
| `kill ID` | 终止连接/查询演练；`--apply` 执行 |
| `extend` | 扩展管理（list/path/new/doc） |
| `embed` | 嵌出基础库到其他工程（to DIR / api） |
| `api` | 打印公开 API |

## 安全约定

- 所有 SQL 通过凭证文件引用 `--defaults-extra-file=<file>` 连接，禁止在命令行传明文口令。
- 只读查询统一带超时；标识符（库名/表名）与 LIKE 模式做字符校验，防止 SQL 注入。
- `processlist`、`transactions`、`slowlog` 的 SQL 文本默认脱敏并截断。
- 权限不足或 `performance_schema` 未开启时，诊断命令输出 `SKIP` 并返回前置不满足（退出码 3），不伪装成功。
- `restore --apply` 前必须校验备份清单与 sha256；目标实例 `MYTB_ENV=production/prod/online` 时还需 `--confirm-production <实例名>`。
- `kill`、`param set` 默认只演练，`--apply` 才执行并需二次确认。
- 物理热备仅在能访问本机 `datadir` 时执行；缺少 `xtrabackup`/`mariabackup` 时明确返回 SKIP（退出码 3），可用 `MYTB_PHYSICAL_BIN` 指定工具路径。
- `audit` 仅做只读检查，权限不足时输出 `SKIP`；`collect` 采集各命令的脱敏输出，不包含凭证文件路径或口令，目标目录必须为空。

## 实例配置

实例配置保存在 `~/.mysqltoolbox/instances/<name>.conf`，只使用 `KEY=VALUE`，不 `source`。
示例：

    MYTB_ENGINE=mysql
    MYTB_ENV=production
    MYTB_HOST=10.10.10.11
    MYTB_PORT=3306
    MYTB_USER=monitor
    MYTB_DATABASE=business
    MYTB_CREDENTIAL_FILE=/etc/mysqltoolbox/credentials/mysql.cnf
    MYTB_DEPLOYMENT=systemd

配置文件只保存凭证文件引用，不在命令行传明文口令。

## 工程结构

    bin/mysqltoolbox             入口
    lib/bootstrap.sh       基础层入口（embed / use_toolbox 引用这一层）
    lib/mysql.sh        领域 API（mysql_*）
    lib/registry.sh        命令元数据（mytb_cmd）
    lib/app.sh             应用装配层
    lib/interactive.sh     交互菜单 + REPL
    commands/*.sh          子命令（文件末尾 mytb_cmd 注册）
    ext/                   扩展
    docs/llms.txt          离线 AI 参考
    tests/                 测试
    vendor/shellkit/       ShellKit 1.15.0 副本

## 命名约定

- 仓库 / CLI: `mysqltoolbox`
- 产品名: `MySQLToolbox`
- 工程变量前缀: `MYTB_*`；命令注册: `mytb_cmd`；领域 API: `mysql_*`
- 数据目录: `~/.mysqltoolbox/`；日志: `~/.local/share/mysqltoolbox/logs`

## 开发

    make test        # 全部测试
    make lint        # shellcheck（装了才跑）
    make fmt         # shfmt 只检查不改
    make version     # 打印版本
    make completion  # 输出 bash 补全脚本

贡献前请先读 `AGENTS.md`。

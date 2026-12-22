# MySQLToolbox

[![OToolkit 官网](https://img.shields.io/badge/🌐-OToolkit%20官网-0d7a5f)](https://otoolkit.github.io/)

离线可用、可交互、可扩展的 MySQL 运维工具箱，支持 MySQL / MariaDB / Percona。

> 当前版本 **0.1.0（骨架）**：公共工程骨架、实例配置、基础巡检/探测、扩展与嵌入接口已就绪。

> 统一官网：[https://otoolkit.github.io/#mysql](https://otoolkit.github.io/#mysql) · 所属组织：[OToolkit](https://github.com/otoolkit)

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
| `health [scope] [--json]` | 基础健康巡检（退出码 1 表示有 FAIL） |
| `extend` | 扩展管理（list/path/new/doc） |
| `embed` | 嵌出基础库到其他工程（to DIR / api） |
| `api` | 打印公开 API |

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

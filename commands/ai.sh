#!/usr/bin/env bash
#
# ai 子命令 —— 给 AI agent 的机器接口。动作：guide（默认）| commands | recipes

cmd_ai() {
  local __action=""
  cli_opt_init
  cli_opts "$@" || return $?
  __action=${SK_OPTS_LEFT[0]:-guide}
  case "$__action" in
    guide) ai_guide || return $? ;;
    commands) ai_commands || return $? ;;
    recipes) ai_recipes || return $? ;;
    *)
      mysql_suggest_action "$__action" guide commands recipes
      return "$SK_USAGE"
      ;;
  esac
  return 0
}

ai_guide() {
  cat <<'EOF'
# MySQLToolbox AI 使用指南

- 机器可读命令清单: mysqltoolbox ai commands
- 任务配方: mysqltoolbox ai recipes
- 完整离线参考: mysqltoolbox llms
- 优先只读命令；变更类命令必须显式 --apply/--yes 并经过确认。
- stdout 只输出数据；日志与进度在 stderr。
- --json 输出为单行合法 JSON；巡检命令退出码 1 表示有 FAIL 项。
- 退出码: 0 成功 / 1 一般错误或巡检 FAIL / 2 用法错 / 3 前置不满足 / 4 网络失败 / 5 校验失败。
EOF
  return 0
}

ai_commands() {
  local __i=0 __total=0
  __total=${#MYTB_REG_NAME[@]}
  printf '# name\tgroup\trisk\trequires\tusage\tdesc\n'
  while [ "$__i" -lt "$__total" ]; do
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' \
      "${MYTB_REG_NAME[$__i]}" "${MYTB_REG_GROUP[$__i]}" \
      "${MYTB_REG_RISK[$__i]}" "${MYTB_REG_REQUIRES[$__i]}" \
      "${MYTB_REG_USAGE[$__i]}" "${MYTB_REG_DESC[$__i]}"
    __i=$((__i + 1))
  done
  return 0
}

ai_recipes() {
  cat <<'EOF'
# task	command	note
一屏概况	mysqltoolbox info	只读；输出当前实例与客户端信息
健康巡检	mysqltoolbox health all --json	退出码 1=有 FAIL 项；stdout 单行 JSON
注册实例	mysqltoolbox instance add prod-mysql --host 10.0.0.11 --port 3306	文件写入 ~/.mysqltoolbox/instances
连通性探测	mysqltoolbox ping -i prod-mysql	缺少客户端或实例返回 3
实例校验	mysqltoolbox instance validate prod-mysql	检查必填字段与端口
离线速查	mysqltoolbox cheat show locks	输出锁等待排查 SQL
实例状态	mysqltoolbox status --json	只读；版本/角色/只读/连接计数
复制状态	mysqltoolbox replication --json	REPLICA/SLAVE 自动回退，多通道
慢 SQL	mysqltoolbox digest --limit 20 --json	依赖 performance_schema
锁等待	mysqltoolbox locks --json	performance_schema 优先，回退 5.7/MariaDB 视图
长事务	mysqltoolbox transactions --min-seconds 60 --json	SQL 文本默认脱敏
逻辑备份	mysqltoolbox backup create -o DIR	生成 SQL + manifest.json + sha256
备份校验	mysqltoolbox backup verify DIR	校验失败退出码 5
恢复演练	mysqltoolbox restore DIR	默认不执行；--apply 才导入
终止连接	mysqltoolbox kill ID	默认演练；--apply + 二次确认执行
账号清单	mysqltoolbox users --json	不读取口令哈希
权限查询	mysqltoolbox grants USER [HOST] --json	SHOW GRANTS
修改参数	mysqltoolbox param set max_connections 500 --apply	默认演练；--persist 持久化
物理热备	mysqltoolbox backup physical -o DIR	自动探测 xtrabackup/mariabackup，需本机 datadir
在线巡检	mysqltoolbox health all --json	配置/运行时/实例/在线检查
安全审计	mysqltoolbox audit --json	退出码 1=有 FAIL 项；账号与配置基线
现场采集	mysqltoolbox collect -o DIR	生成脱敏诊断包 + manifest + tar.gz
EOF
  return 0
}

mytb_cmd ai "AI 机器接口（guide/commands/recipes）" "ai [guide|commands|recipes]" \
  --group "扩展与基础" --risk low

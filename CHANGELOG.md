# Changelog

## 1.3.4

- 交互菜单退出选项由 `8` 改为 `0`（`0  退出`）；`1`–`7` 仍分别对应开启、状态、关闭、删除账户、关闭并删除、恢复和帮助。
- `8` 和 `00` 视为无效选项；空输入和无效数字的提示改为请输入 `1-7` 或 `0`。

## 1.3.3

- 风险提示只统计可能匹配 RDP / `TermService`（`svchost.exe`）的入站允许规则；Spotify、Steam、游戏、商店应用等按程序或 UWP 包限定的 `LocalPort=Any` 规则不再被当成 TCP 3389 暴露。
- 明确区分 `LocalPort=3389` 与 `LocalPort=Any` 的过宽规则原因，避免把无关应用规则和真正的 3389 规则混在一起。
- 防火墙检查改为批量读取规则及端口/地址/程序/服务过滤器，并按 `InstanceID` 查找，避免在 Windows 11 上对数百条规则逐条查询造成长时间停顿。
- 检查前输出进度提示；过宽规则最多详细列出 12 条，其余以 `... 其余 N 条省略` 汇总，避免刷屏。
- 交互提示前清空长操作期间积压的按键，避免连按回车被后续剪贴板确认、返回菜单或菜单选择误消费。
- 菜单在 `请选择:` 直接回车时静默重新提示；无效选项只显示简短警告并回到 `请选择:`，不再强制 `按回车返回菜单` 并重绘整个菜单。

## 1.3.2

- 修复 Windows PowerShell 5.1 下 `New-LocalUser` 会留下 `UF_PASSWD_NOTREQD`，导致开启 RDP 时误判“账户未要求密码”并回滚新建账户的问题。
- 创建或轮换受管账户后，通过 ADSI `UserFlags` 清除 `PASSWD_NOTREQD`、设置禁止自行改密和密码不过期；必要时回退到 `net user /passwordreq:yes /passwordchg:no`。
- 校验“必须使用密码 / 允许自行改密”时优先读取 `UserFlags`，其次 `Win32_UserAccount`，最后才使用 `Get-LocalUser`；`PasswordRequired` 为 `$null` 时不再直接当成未要求密码。
- `tests/Invoke-Tests.ps1` 在非提升的 Windows 桌面上不再启动默认 `RDP-QuickAccess.bat`，避免 UAC 对话框导致测试挂起；已提升的 Windows CI 仍覆盖该路径。

## 1.3.1

- 默认入口改为编号交互菜单：直接运行 `RDP-QuickAccess.bat` 后输入数字即可执行开启、状态检查、关闭、删除账户、关闭并删除、恢复、帮助或退出。
- 进入交互菜单时只请求一次管理员权限，同一会话中可连续执行多项操作。
- 修改类菜单操作会先要求确认；无效输入会提示并返回菜单。
- 显式参数 `-Enable` / `-Status` / `-Disable` / `-DisableRdp` / `-DeleteAccount` / `-DisableAndDelete` / `-RestoreOriginal` / `-Help` 仍可用于直接调用和自动化；`-Help` 不需要提权。
- 将原来散落在根目录的单次操作 BAT 移到 `scripts/`，根目录保留 `RDP-QuickAccess.bat` 作为主入口。
- `scripts/` 中的 BAT 通过父目录定位 `RDP-QuickAccess.ps1`，继续支持中文和空格路径、提权等待和退出码回传。

## 1.3

- 修改类操作使用机器级互斥锁，避免并发改写账户、防火墙或状态快照。
- BAT 提权后等待实际操作结束，并向调用方返回真实退出码。
- 受管账户 `rdp_access` 要求密码、密码不过期，且不允许自行修改密码。创建账户时使用 Windows PowerShell 5.1 支持的 `-UserMayNotChangePassword`。
- 会话检查对账户名大小写不敏感；`quser` 在无会话时不再被当成检查失败。
- 状态文件读取拒绝重解析点；读取时兼容 UTF-8 BOM。
- 风险提示覆盖 `LocalPort=Any` 且 `RemoteAddress=Any` 的 3389 入站规则。
- Status 增加建议操作；失败横幅显示工具版本。
- 恢复决策抽成可测试函数，并补充状态快照兼容、回滚保护和入口脚本检查。
- 增加 GitHub Actions：Linux 与 Windows（含 Windows PowerShell 5.1）自动检查。

## 1.2

- 支持 Public / Private / Domain 网络配置文件。
- 增加多入口 BAT，拆分 Enable / Disable / Delete / Restore / Status。
- 用 `LastApplied` 记录工具最近写入的注册表值，修复 Disable 后 Restore 误判外部修改的问题。

## 1.0

- 首次发布：局域网 RDP 一键开启、状态检查和完整恢复。

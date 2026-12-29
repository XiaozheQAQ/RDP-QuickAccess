# Changelog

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

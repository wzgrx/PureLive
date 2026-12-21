PureLive Astra · Linux x86-64

完整解压到可执行的用户目录，打开终端，进入解压后的目录，运行 ./astra。
请保留 data、lib、share 目录和两个网页辅助程序。每个版本单独解压，避免混用旧库。
运行需要 GTK 3、WebKitGTK 4.1、兼容的图形和音频服务。文件选择需要桌面会话和对应的 portal 后端。

应用菜单（可选，Python 3）
  python3 desktop.py install
  python3 desktop.py remove
菜单使用当前目录的绝对路径，无需调整 PATH。移动或更新前，先从原目录移除菜单项，
再从新目录注册。此操作只管理当前用户的 Astra 菜单入口，不更改默认播放器。

从旧版迁移前请先导出备份。在“备份与同步”中选择旧版资料目录或导入备份，
核对关注、历史和设置后再清理旧版。移除菜单项不会删除个人资料。

Extract the complete folder, then run ./astra. Keep each version in a separate folder.
To add an optional menu entry, run python3 desktop.py install. Before moving or
replacing the folder, run python3 desktop.py remove from the original directory.

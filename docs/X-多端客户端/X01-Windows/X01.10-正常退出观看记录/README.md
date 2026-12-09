# X01.10 正常退出观看记录

普通Windows生成profile中页面返回的观看记录平衡，四个直接正常关窗的会话仅有开始；另已知video-only来源没有记录。

DesktopShell退出仅保存几何和停止录制，观看recorder靠页面dispose才结束；Store的drained恢复链不代表原始写成功。

只结束本进程当前Store所拥有的观看记录并在销毁前确认写入；保取消、隐藏、最小化和失败恢复边界；IG/Kwai仅放行本地观看记录，不注册Live能力。

当前仍开发中；没有合并、关闭或正式发布。私有正常包和SDK诊断记录不进仓库，也不重绑定旧成品。

## Win32 官方语义核对

2026-12-04 复核 Microsoft Learn：应用处理 [WM_CLOSE](https://learn.microsoft.com/en-us/windows/win32/winmsg/wm-close) 后返回 0，可保留确认与收尾决策；默认 DefWindowProc 会调用 DestroyWindow。因此仅在 Dart 收到观察通知后设置布尔值，不能阻止早先的默认销毁。

[DestroyWindow](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-destroywindow) 会发送 WM_DESTROY/WM_NCDESTROY，且不能跨线程销毁窗口。实现据此在窗口所属线程拦截普通关闭并在明确批准后销毁，失败保留原生错误。文档说明是 API 约束；实际拦截有效性另由六个隐藏 HWND 对照及两轮正常包验证支持。

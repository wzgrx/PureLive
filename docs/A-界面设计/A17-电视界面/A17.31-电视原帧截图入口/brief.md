# 任务书

先读原issue与普通/TV真实代码、AGENTS、PROCESS、UI/ENGINEERING规范。

TV独立播放器增加可达的原视频帧截图动作，复用已实现的捕获和PNG导出链。只能截内核video帧，不抓系统或Flutter UI；保留单飞、支持/播放/busy状态、源变化拒绝晚结果及取消行为。遥控菜单可滚动和访问，文字用TV角色、保持原焦点返回，验证生成颜色帧原始字节。

B独占TV播放器控制/菜单和必要共享action adapter与专项；不碰A的history pane/card/grid。优先复用原room_menu_button与shared video_frame_export能力，避免复制一套捕获器。

先真实入口缺失/行为改前失败，再修复，保必要回归、同尺寸CJK图及完整分析。默认/旧数据兼容，保用户设置，不以FakeEngine黑帧图称原生视频验收。物理手机/账号/原安装不在范围，版本和feeds仅Root处理。

# 执行记录

## 2026-11-30

基线 master c0932e896333967e27cbe3ad05b2866437963836，5.7.3+5149，工作树干净。清点86个历史PR、8个开放PR及最近100条issue/PR；进一步核对完整开放issue列表。四组升级依据官方发布和归档哈希。

#266原报告者已确认5.7.3原机声音恢复、多个平台音画同步；#246报告者确认链接解析恢复。#48新增RTP升级回归；#177原盒子问题仍在，不能标完成。


## 5.7.4 正式交付核对

用户直接授权四组升级、全面审查新增反馈和全部PR，验证后合并与发布。冻结源码 `fd68a2757dc70fb0049d1b9707aa233ce8ed0a57`，源树 `aa2f6dfb4b5f81b06ea26b04952b626b936d0c1b`，完整14成员门禁日志SHA256 `337214bb8167417348a971634ae031e80bb761acbbf931cd09810f39764a981f`。源码PR https://github.com/wzgrx/PureLive/pull/286 已合并，合并提交 `bc2f3b362f0fccf26c6a36438102675086301205` 与冻结源树完全一致。正式发布 https://github.com/wzgrx/PureLive/releases/tag/v5.7.4 。

四组为 Gradle9.9.3；flutter_webrtc1.7.0、dart_webrtc1.9.0、webrtc_interface1.6.0；android_file_picker2.2.2；cli_util0.6.2。新官方归档重新应用本地屏幕共享、ReplayKit与cross_file兼容补丁，未只改版本号。桌面WebRTC缓存按版本/架构隔离并核对官方SHA，四份SDK归档通过；最终WindowsDLL与LinuxSO确认为m150.7871.09。

已盘点历史PR记录，并详细复核本轮11条贡献PR。保留#272/#273/#274/#275/#276/#277/#278/#283贡献者原提交及祖先关系，八条PR已标记merged。作者后续修订已复核，整合中补齐数据恢复原子性、后台解码、编码迁移和Android17授权。最终冻结源树独立运行完整门禁及客户端验收，旧候选记录保留。构建期间新增的#287/#288/#289已分别提交并回读修改意见，保持开放且未合入本版；#288匿名播放回退与#289资源失败回退均有当前候选通过、PR副本失败的独立回归，#287的133项专项通过但请求编码与实际输出仍需区分。

RTP的两处升级回归分别为过时的强制MPEG-TS解复用和Android缺失RTP/SDP内核能力，均已修正。新旧内核及强制/自动解复用定位记录保留，最终三ABI包的API26强导入与16KB检查通过。正常Windows与Android包均观察到变化的RTP画面；Android使用空白API27模拟器，生成RTP经保持包字节的ADB TCP隧道送入本地UDP。RTP依赖沿用已公开的native-libmpv-0.42.0-ff9.1-rtp-b2及固定摘要，原生源码和清单未改变，通过绑定记录核对依赖构建提交与本次客户端提交。API37 QEMU渲染线程崩溃、模拟器UDP重定向失败及早期失败日志保留；两次变化帧不作为长时无中断或原运营商组播已验收的证明。

其他修复包括相同密文临时读取失败的有界恢复、详情失败先两次确认再自动换台、关注网格卡片时间独立位置、多画面真实绘制裁剪、电视回放同会话全屏和Windows首内容呈现恢复。对应红绿、真实页面、像素及生命周期回归与完整门禁通过。备份的正常Android混淆包实测合并3到4、仅关注覆盖4到3，其他数据库表和设置摘要完全相同；完整文件仅关注范围、二次确认、旧扁平格式恢复及横竖屏1.5倍文字均已检查。桌面六种编码选项可完整显示，Android实际数据库确认旧false迁移auto。Android17原生拒绝/允许回调与系统状态一致，使用同源独立profile诊断包和仅供模拟器的软件渲染元数据；正式包渲染配置未改变，不宣称API37正常渲染或原手机已验收。#281原双屏Windows环境、#177原盒子及#270未复现现象保留复验；#282卡片大小、#284主页回放入口等未交付需求继续开放。

十个同源客户端和摘要文件完成草稿完整回读、公开匿名完整下载与生产/远端SHA256核对。Android/Windows/Linux正常入口首页和变化HLS画面通过；Linux成品由私有音频服务捕获非零PCM，实测440.023Hz、RMS1480.579。五个系统原生文件及中断录制MP4可解码回归通过；Android content URI连续20次完整读取前后描述符为79/79且数量受控，缺失URI拒绝。Apple同源CI 46487326680、两次独立Mac成品启动和重开通过，iOS模拟器及Mac首页截图已实际查看，遮挡/最小化/手动暂停策略通过。实际producer及job记录已核对，没有用旧候选的CI结果替代本次。未操作共享实体设备、正式Windows安装、主机音频服务或用户账号数据；自有测试进程已关闭，生成数据与证据保留。

旧更新源PR https://github.com/wzgrx/pure_live/pull/48 仅同步version.json与releases.json。原归档SDK目录已被外部移除，新SDK带来的分析诊断另存为被否决的尝试；恢复官方SHA校验的隔离Flutter3.47.8/Dart3.13.7后运行并保留基线完整门禁。其源树、更新文件、工具链及日志摘要再次核对一致后复用，不宣称为每个客户端候选重跑基线；最终两JSON候选重新执行完整门禁。相同六项版本页历史失败、无新增；旧解析、版本比较、选包及全部229条历史保留独立通过。按用户本次发布指令及既有“所有决定自己决定，不要再问我”委托记录D-101，仅限5.7.4旧库两JSON，不声称新取得逐版人工确认。现代仓库继续执行完整14成员收尾门禁。

六项历史失败：
- features/version/version_page_test.dart: reads the repository update files as 3.x does
- features/version/version_page_test.dart: shows the failure and checks again on retry
- features/version/version_page_test.dart: the release history lists releases and opens one
- features/version/version_page_test.dart: U.12b the start-up check and the version page tell the about page about a newer version
- features/version/version_page_test.dart: U.12b history: "版本历史", "最新" and "当前", no file size; close at the top right (c2, c11, c12)
- features/version/version_page_test.dart: the release history shows both panes on a wide window

正式发布后已回复#48/#271/#285/#261/#256/#281/#270/#282/#284/#265/#259/#247，关闭已交付的#271/#285/#261/#256/#265/#259/#247，部分修复及原设备问题按实际边界继续跟踪。

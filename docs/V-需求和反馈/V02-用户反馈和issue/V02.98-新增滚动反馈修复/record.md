# V02.98 开发记录

2026-12-03：刷新发现并纳入本批；当前没有完整门禁/成品/公开发布成功结论。

## 2026-12-04 #318 原机录像与机型补充

新回复7408298380提供OPPO OPD2405/OP6159L1、mt6897、Android16/API36，以及当前应用/显示均60Hz信息。15.167771秒原录像已按实际附件字节取回并校验SHA256=3a95ffd9c5b3eeb097084cbbeded162d1fe1447daf2c4599d9a240325d766d04。实际查看四个时间点画面：横屏深色斗鱼目录、五列密集卡片、封面/头像/状态与固定站点栏，滚动位置不同；没有把静帧、录制帧率或录像元数据当应用UI/栅格耗时。

按国内型号核对[OPPO官方商城](https://www.opposhop.cn/cn/web/products/30899.html?us=search)及[MediaTek官方天玑8350规格](https://www.mediatek.com/products/smartphones/mediatek-dimensity-8350)：Mali-G615MC6，避免混用海外OPD2406资料；设备最大刷新能力与本次60Hz配置不能混为一谈。

对照Flutter上游[滚动卡顿168788](https://github.com/flutter/flutter/issues/168788)、[其他设备闲置唤醒帧时序190371](https://github.com/flutter/flutter/issues/190371)、[不同Mali芯片GLES卡死193428](https://github.com/flutter/flutter/issues/193428)。这些仅为候选现象，当前无同签名trace，不宣布同根因，也不据此关闭渲染器或修改用户系统/内核设置。

已回复[本帖新证据](https://github.com/wzgrx/PureLive/issues/318#issuecomment-7408871403)。原OPD2405最终源码性能验收尚未完成，保留开放；独立研究输出issue318-opd2405-recording-r1保存录像、来源、帧与明确边界。现有图片预算、缓存和绘制边界优化继续按最终候选验证，不由硬件名称直接宣告修好。

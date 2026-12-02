# D01.38 小红书游客弹幕

与E02.16共用临时游客初始化。RWP认证、room注册、具体广播订阅逐一等待成功回执后才报告就绪。解码该房间LIVE推送中的text与refresh，并按网页文案呈现进场、潜水观看、点赞、关注、加入粉丝团和礼物；保留服务端原昵称，不还原掩码。member_count是同时在线，uv是累计。批次单条损坏不影响后续，按消息ID有界去重（礼物按 transaction_id 合并 gift_comment 与 gift_dock_and_effect），退出取消初始化和关闭原生连接。每轮连续认证失败最多强制更新一次，不无限开网页。

2026-12-02：普通文本和进场等事件都会带 `fans_group.fans_level` 与 `intimate_name`（有 `group_name` 时优先），显示成网页同款粉丝牌。

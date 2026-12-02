# D04.3 记录

已保留T0红日志issue306307-actual-caller-baseline；51项定向与issue306307-actual-caller-fixed实际通过，固定输入源文件hash和探针hash另存。首轮唯一旧void同步时序回归以conditional-await修复，未改旧测试断言。包级全回归/成品/完整14仍待执行。

完整live_danmaku包1783项、两平台协议141项、overlay34项实际通过。独立48条件重放所有Picture缓存录制数不增加，不当设备FPS；发现既定5秒pending寿命在零尺寸时未清理的独立空转缺陷，已先红后绿、将expiry从仅enter移至tick非held时检查，恢复有效layout后新消息可进入；重放edge由pending1/ticker1变0/0，纯pin/FPS策略未改。

对虎牙10098做12秒被动公开样本：59条assembled WS message、27849B、最大1334B，chat44/online1、连接正常并清理idle，无账号读取/聊天发送/正文与签名保留。此样本证实常见小包也须走新后台路径，不等同报告者原机FPS或唯一病因。所有实际worker/ACK/消息数/epoch计数原日志保留；最终整仓和成品仍待执行。

# A09.15 任务书

## 范围和验收

修复packages/live_ui/lib/src/widgets/live_room_card.dart名称宽度分配，新增overflow_marquee_text.dart及导出，扩展room_card_appearance.dart及apps/pure_live/lib/features/settings/appearance_pages.dart和中英文翻译；live_store仅卡片配置导入校验。保留3.x旧设置键和操作，不修改播放内核、电视路径、签名或更新JSON。

三个阶段：修改前名称宽度红回归；布局、偏好与生命周期实现；全量门禁、实际Flutter图、对应正式成品复验。所有数据使用本地固定样本，测试定时器至少1秒。

必须覆盖显示时长开关、三个滚动目标、旧配置默认、严格导入、备份往返、字体1/1.5/2倍、320/393/740/1280宽、受限/状态/人数不碰撞、短文本不动、减少动画、后台/不可见停动、dispose和点击长按不变。主播名行与标题行保留相同可用宽度；无FittedBox缩字号掩盖布局错误。

本轮仅本地组件、隔离桌面和自建模拟器，不操作共享或物理手机。5.8.0保持草稿，旧tag及已公开过的5151字节保留，后续版本需更高build且重新冻结验证，禁止把旧证据重绑新提交。

## 最终默认值

按用户最后明确要求，显示已播时长默认false，文字滚动默认none；老配置缺字段同样false/none，已明确选择保留。关闭时长是默认展示，开启后仍须保留独立区域和滚动验证。

# 开发记录

r9门禁中仅只读定位并在WORK准备patch，ROOT/source tree保持122ab6af不变；完整失败结束后登记修复。旧Noto QA较窄成两列，未暴露默认字体的一列高卡视口不足，不能把两者混作同一场景通过。


新fixture首轮3绿测量发生在焦点动画未完成，保留为未settle控制，不冒业务红。补真实hasFocus与1.05高度核验后，新fixture与旧history都得到同一541.5875失败；最小patch后新3+旧history6+旧grid/navigation2共11实际绿，2叶分析0，Noto原用例单独1绿。Root回读两叶/真实red-green和两张当前图，旧history文件字节20d2c50b完全不改。接新r10完整门禁，r9仍失败。

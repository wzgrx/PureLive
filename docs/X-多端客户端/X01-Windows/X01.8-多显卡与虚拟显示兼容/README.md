# X01.8 多显卡与虚拟显示兼容

来源：[327](https://github.com/wzgrx/PureLive/issues/327)。

核已发布DLL/源码、实际adapter与device-lost路径、上游和报告证据，先定位再最小修复，不改用户驱动或全局GPU设置。

实际附日志直接证明两次room_notes已存在；version2及四列匹配来自报告者自述，GPU矩阵/温度和排除项未附原始evtx/dump，不把它们当本机已验证结论。当前全14尚未重跑、未合并/关闭/发布。

独立同步防御：真实ProducerCommit不再忽略Signal失败，也不将GetCompletedValue的设备移除哨兵误当帧完成。故障为sticky原子状态，消费者不发布空句柄descriptor；停止新帧通知/健康pulse，资源保留至既有注销完成，Resize不能复活坏设备。测试宏注入不进入release。WARP真实故障红后四模式实绿，正式布局旧resize/dimensions/完整插件构建另核。

没有改变GPU偏好、驱动、VDD或自动重建引擎；这种防御不能证明报告者的原始崩溃根因或已恢复。原生日志仅记录一次安全HRESULT，报告偏移只到abort，继续等待原始调用栈。

# 合并审查

Root/C已接受精确5叶同步故障防御。Signal HRESULT先判失败、不推进slot/counter；设备移除哨兵不当完成；原子sticky故障不被Resize清除，消费者整体返回nullptr而非空句柄descriptor。故障不发新帧/健康pulse，保既有Unregister完成后的资源释放边界，不在consumer线程重建。

实际WARP原失败三项+正常pending控制→修后四模式绿；无testing宏的旧resize/dimensions/release-hooks三项绿，当前VideoOutput对象重编译。私有harness依赖/Unicode宏失败均保留。issue327-windows-source-review.json绑定准确叶、exe/object和阶段收据。

本接受不等于原报告GPU/VDD根因已确认/已修复。完整插件链接、最终普通客户端、原机调用栈与复验仍独立，未关闭327或发布。

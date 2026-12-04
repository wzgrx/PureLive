# J02.2 降级再升级的数据迁移

来源：[327](https://github.com/wzgrx/PureLive/issues/327)。

真实SQLite重现已发布旧版noop降级回写version、保留已有表；兼容结构幂等补缺并保留所有行。

实际附日志直接证明两次room_notes已存在；version2及四列匹配来自报告者自述，GPU矩阵/温度和排除项未附原始evtx/dump，不把它们当本机已验证结论。当前全14尚未重跑、未合并/关闭/发布。

实现采用当前DDL生成一次隔离内存参考结构，避免另维护列清单。开启迁移时取得单writer锁后重读stamp，整体核对已存在表/index的列、PK/unique、排序/collation、外键与当前table flags；匹配者保留，仅补缺项。当前schema没有CHECK，额外CHECK/STRICT/WITHOUT ROWID均拒绝。所有数据行不重写、不DROP；结构不兼容先拒绝并回滚，临时busy_timeout结束后恢复原值。

DDL与当前目标版本在同一事务提交，补上本次迁移的stamp窗口；Drift回调后仍会执行它自己的版本写入，不承诺不同未来二进制任意并发完全兼容。已有旧版noop再次降标时仍能按结构安全重入。真实11项已通过，最后全门禁与正常客户端另验。

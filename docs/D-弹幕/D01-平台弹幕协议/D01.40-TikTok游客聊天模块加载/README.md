# D01.40 TikTok游客聊天模块加载

来源：[229](https://github.com/wzgrx/PureLive/issues/229)。接D01.19，保留旧阶段不做记录；本次维护者要求重新实现和验证。既有目录/直播身份与原生接收协议分开，不能把公开视频Explore或fake握手当Live聊天通过。

当前实际Windows隔离游客15个目录项、同房fresh详情已取得正例。R6被动同runtime确认wlmu映射undefined、官方factory使用wlm，app模块由tu变t；不启动SDK、不业务探测而只核绑定。改为唯一、完整有界扫描同realm官方bootstrap工厂，解析其lazy import及配置依赖；不执行路由React/视频工厂、不改另一份build随机模块表、不复用账号。

模块全表最多4096/32MiB、分批让出UI，扫描未完成/歧义/格式未知即失败；块仅请求一次、总deadline有界并保收尾预算。等待acrawler前后都校当前req/table/factory/manifest所有者；所选房、付费/私密/订阅与平台拒绝门禁保持。原生仅接SDK产生的当前访客URL，不构造外部签名。

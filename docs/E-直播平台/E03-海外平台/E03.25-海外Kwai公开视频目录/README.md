# E03.25 海外Kwai公开视频目录

来源：[312](https://github.com/wzgrx/PureLive/issues/312)。实际海外www.kwai.com匿名自然请求及无Cookie Native复核已取得目录14/10或15项，官方selected endpoint按photo_id_str精确返回所选项，同行媒体Range206/1024B/ftyp正例。不是国内快手，也不是从主播名或discover/live词推断实时直播。

实现独立VideoCatalogSource/PublicVideoSource/RefreshableVideoCatalogSource，使用官网Film&TV、Comedy、Liferecord、Sports四类。初版只展示实际MP4，不虚构HD、Live或无限页；仅有真实cursor才续载，无cursor作有限快照。选定详情每次重新请求并匹配全精度字符串ID，临时媒体URL不永久缓存，读媒体能力有界并关闭响应。

普通/TV共用动态视频来源入口，单独海外Kwai名称，不添加不可靠LiveSite。无账号库、CookieJar或外部签名服务；主捕获文件和临时媒体URL不提交。

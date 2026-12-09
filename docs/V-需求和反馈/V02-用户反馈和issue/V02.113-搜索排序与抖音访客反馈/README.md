# V02.113 搜索排序与抖音访客反馈

#336与#329新回复纳同一版本。已加载结果排序不额外搜索全站；抖音拒绝直搜时不得伪装成无结果，分区兜底保留但明确范围。

## 根因与证据

- 本机匿名实时请求仅使用内存访客会话，不读取真实用户凭据。直播直搜 HTTP200/status_code2483，分区检索 HTTP200/status_code0。网络观察不能证明其他地区、官方App或登录态完全相同。
- 当前适配器在两条直搜被拒后尝试匹配分区；旧实现分区无匹配就返回空列表，掩盖了实际NeedsLogin/RiskControl。修正仅在没有直搜真实答复、分区也空时保留原访问拒绝；有效分区直播与真正直搜空结果仍保留。
- UI说明改为明确直搜可能需登录或验证，访客分区兜底不等于全站昵称搜索。网页继续搜索仍保留，不承诺平台未开放的匿名直搜。
- 只参考[上游搜索实现](https://github.com/liuchuancong/pure_live/blob/master/lib/core/site/douyin/douyin_search.dart)与[公开接口项目的搜索限制说明](https://github.com/Evil0ctal/Douyin_TikTok_Download_API/blob/main/documents/en/11-api.md)，没有复用第三方凭据或执行远端代码。

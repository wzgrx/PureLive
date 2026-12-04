# A17.32 电视高卡焦点安全边距

r9完整门禁TV960-large真实失败：stop时间bottom541.5875超过view540+0.5。默认Ahem宽字形使目录变单列，cell936×711.5；既有焦点1.05外伸17.7875，而旧滚动留白仅12。528+17.7875−4.2=541.5875，与实际结果精确吻合。

修复目标是实际焦点视口空间：默认上下内容padding与reveal margin共同考虑外伸及ring余量，末行maxScrollExtent也必须有可滚空间。保旧margin下界、水平padding和显式调用方padding；不降字号、不放宽阈值、不强制QA字体，不改原本地时间记录层。


当前默认上下边距采用max(原值，cellHeight×焦点增长率/2＋缩放后的外描边)，水平先确定cell尺寸，再计算垂直边距，无循环依赖；reveal使用对应上下实际margin，末行有真实scroll extent。

![Noto大字历史](verify/issue309-tv-history-960-large.png)

![原房间信息大字](verify/issue309-tv-room-960-large.png)

两图为生成数据的真实Flutter组件。超高卡允许封面随滚动裁切，修复不承诺把高于视口的整卡同时放下，也未改变水平/显式padding合同。

part of 'main.dart';

// Local fixture names and cover IDs match Studio's library.js.
const shows = [
  ["fly_2", "雪山之巅，徒步大本营", "山野阿澈", "12.6万", "走向雪线", "ON THE TRAIL"],
  ["eat_0", "深夜窑炉 · 手作披萨", "小北的厨房", "8.5万", "炉火正好", "夜食堂  LIVE"],
  ["sleep_8", "潮起时，远方的灯塔", "林间的风", "6.7万", "海岸来信", ""],
  ["fly_9", "开着小蓝去旅行", "日落放映社", "3.8万", "一路向南", "ROAD TRIP"],
  ["eat_5", "周五的城市音乐会", "耳朵电台", "2.9万", "City Jam", "RADIO 97.3"],
  ["fly_10", "晚霞与古城的钟声", "小鹿在路上", "2.3万", "暮色降临", ""],
  ["fly_4", "住进海风里 | 慢直播", "阿海漫游记", "1.9万", "岛屿日记", "ISLAND LIFE"],
  ["sleep_7", "直播画一座彩色小镇", "小陆画室", "1.3万", "画里有光", ""],
  ["fly_0", "北境的冬天，雪中木屋", "无声剧场", "9286", "初雪", "WINTER"],
  ["eat_8", "海边集市的晚餐", "七号厨房", "8660", "海味", ""],
  ["fly_3", "徒步穿越云端之城", "阿南的背包", "5231", "云上之城", "WALK  03"],
  ["eat_9", "一杯咖啡的时间", "半夏咖啡", "3270", "COFFEE", "手冲课堂"],
];
late final List catalog;
bool applies(String name, String device) {
  final ios = device.startsWith('ios') || device == 'ipad';
  final win = device == 'windows' || device == 'miniwin';
  final desktop = win || device == 'mac' || device == 'linux';
  final android = !ios && !desktop;
  return switch (name) {
    '通用' => true,
    'Android' => android,
    '除 iOS 外' => !ios,
    '桌面端' => desktop,
    'Android 或 iOS' => !desktop,
    'Windows 或 Linux' => win || device == 'linux',
    'Windows' => win,
    '电视模式' => false,
    'macOS' => device == 'mac',
    'Android、Windows 或支持高刷新率的 iOS 设备' => android || win || ios,
    _ => throw StateError('Unknown availability $name'),
  };
}

const hints = {
  'category.navigation': '首页底栏、平板侧栏、多画面入口',
  'category.appearance': '主题、语言、字号、卡片与加载动画',
  'category.playback': '清晰度、画面比例、小窗与回看',
  'category.danmaku': '弹幕外观、关键字和屏蔽规则',
  'category.platforms': '平台顺序、首选直播平台与刷新间隔',
  'category.recording': '清晰度、保存目录与空间限制',
  'category.accounts': '平台登录与授权管理',
  'category.general': '启动方式、代理、日志与缓存',
  'category.iptv': '频道列表、节目单与更新间隔',
  'category.remoteCast': '连接设备、跨屏播放',
  'category.backupSync': '导入、导出、WebDAV',
  'category.about': '版本记录、许可与开源项目',
};
const icons = [
  Icons.palette_outlined,
  Icons.menu,
  Icons.movie_outlined,
  Icons.chat_bubble_outline,
  Icons.fiber_manual_record_outlined,
  Icons.account_box_outlined,
  Icons.apps,
  Icons.tv,
  Icons.storage,
  Icons.cast,
  Icons.settings_outlined,
  Icons.info_outline,
];
List<SettingsEntry> entries(String profile) {
  final result = <SettingsEntry>[];
  for (final x in catalog) {
    if (!applies(x['availability'] as String, profile)) continue;
    final key = x['id'] as String;
    final index = catalog
        .where((e) => (e['id'] as String).startsWith('category.'))
        .toList()
        .indexOf(x);
    result.add(
      SettingsEntry(
        key,
        x['title'] as String,
        x['section'] as String,
        hint:
            hints[key] ?? (x['appearance'] == true ? '' : x['hint'] as String),
        appearance: x['appearance'] == true,
        icon: index < 0 ? Icons.tune : icons[index],
      ),
    );
  }
  return result;
}

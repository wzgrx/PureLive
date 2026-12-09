part of 'settings_catalog.dart';

void _addAppearanceAndNavigation(_Catalog c) {
  c
    // ---- appearance (U.6b) ----
    ..section = SettingsSection.appearance
    ..group = 'settings_group_theme'
    ..add(
      'theme_mode',
      'change_theme_mode',
      (context, entry) => ThemeModeTile(entry: entry),
      desc: 'change_theme_mode_subtitle',
      settings: [Settings.themeMode],
      keywords: ['dark', 'light', '深色', '浅色', '夜间', '暗色'],
    )
    ..link(
      'custom_background',
      'custom_background_title',
      AppIcons.themeColor,
      page: (_) => const CustomBackgroundPage(),
      desc: 'custom_background_desc',
      settings: [Settings.customBackground],
      keywords: ['壁纸', '背景', 'background', 'wallpaper'],
    )
    ..add(
      'pure_black',
      'settings_pure_black',
      (context, entry) => PureBlackTile(entry: entry),
      desc: 'settings_pure_black_desc',
      settings: [Settings.pureBlackTheme],
      keywords: ['black', 'OLED', 'AMOLED', '黑色', '夜间'],
    )
    ..add(
      'theme_color',
      'change_theme_color',
      (context, entry) => ThemeColorTile(entry: entry),
      desc: 'change_theme_color_subtitle',
      settings: [Settings.themeColorSwitch],
      keywords: ['color', 'colour', '颜色', '主题色'],
    )
    ..toggle(
      'dynamic_color',
      'enable_dynamic_color',
      Settings.enableDynamicTheme,
      AppIcons.dynamicColor,
      desc: 'enable_dynamic_color_subtitle',
      keywords: ['Material You', 'monet', '壁纸'],
      when: _notIos,
    )
    ..toggle(
      'liquid_glass',
      'enable_liquid_glass',
      Settings.liquidGlass,
      AppIcons.liquidGlass,
      desc: 'enable_liquid_glass_subtitle',
      keywords: ['Liquid Glass', 'glass', 'blur', '玻璃', '毛玻璃', '透明'],
    )
    ..add(
      'liquid_glass_frost',
      'liquid_glass_frost',
      (context, entry) => SettingSliderTile(
        entry: entry,
        setting: Settings.liquidGlassFrost,
        icon: AppIcons.liquidGlassFrost,
        min: 0,
        max: 1,
        marks: const [0.5],
        enabledBy: Settings.liquidGlass,
        format: (value) => '${(value * 100).round()}%',
      ),
      desc: 'liquid_glass_frost_subtitle',
      settings: [Settings.liquidGlassFrost],
      keywords: ['Liquid Glass', 'glass', 'frost', '玻璃', '毛玻璃', '磨砂', '透明', '通透'],
    )
    ..toggle(
      'home_bottom_bar_wide',
      'enable_home_bottom_bar_wide',
      Settings.homeBottomBarOnWide,
      AppIcons.homeBottomBar,
      desc: 'enable_home_bottom_bar_wide_subtitle',
      keywords: ['平板', '折叠屏', '底栏', '侧栏', '导航栏', 'tablet', 'bottom bar', 'rail'],
      when: _mobile,
    )
    ..toggle(
      'home_bottom_bar_compact',
      'enable_home_bottom_bar_compact',
      Settings.homeBottomBarCompact,
      AppIcons.homeBottomBarCompact,
      desc: 'enable_home_bottom_bar_compact_subtitle',
      keywords: ['底栏', '导航栏', '高度', '紧凑', '矮', 'bottom bar', 'height', 'compact'],
    )
    ..add(
      'loading_style',
      'change_loading_style',
      (context, entry) => LoadingStyleTile(entry: entry),
      desc: 'change_loading_style_subtitle',
      settings: [Settings.loadingStyle, Settings.loadingStyleColorSwitch],
      keywords: ['loading', '加载', '动画'],
      opens: true,
    )
    ..group = 'settings_group_cards_lists'
    ..link(
      'room_card',
      'room_card_settings',
      AppIcons.roomCardSettings,
      page: (_) => const RoomCardSettingsPage(),
      desc: 'room_card_settings_subtitle',
      settings: [
        Settings.roomCardMobileSize,
        Settings.roomCardSize,
        Settings.roomCardMobilePreset,
        Settings.roomCardDesktopPreset,
        Settings.roomCardMobileConfig,
        Settings.roomCardDesktopConfig,
      ],
      keywords: ['card', '卡片', '封面', '圆角'],
    )
    ..add(
      'cross_spacing',
      'cross_axis_spacing',
      (context, entry) => SpacingTile(entry: entry, setting: Settings.crossAxisSpacing, icon: AppIcons.columnSpacing),
      desc: 'cross_axis_spacing_subtitle',
      settings: [Settings.crossAxisSpacing],
      keywords: ['间距', 'spacing', '网格'],
    )
    ..add(
      'main_spacing',
      'main_axis_spacing',
      (context, entry) => SpacingTile(entry: entry, setting: Settings.mainAxisSpacing, icon: AppIcons.rowSpacing),
      desc: 'main_axis_spacing_subtitle',
      settings: [Settings.mainAxisSpacing],
      keywords: ['间距', 'spacing', '网格'],
    )
    ..toggle(
      'page_scroll_top',
      'show_scroll_to_top',
      Settings.pageShowScrollTop,
      AppIcons.scrollToTop,
      desc: 'show_scroll_to_top_subtitle',
      keywords: ['置顶', 'top'],
    )
    ..link(
      'page_settings',
      'page_settings',
      AppIcons.pageSettings,
      subpage: SettingsSubpage.paging,
      desc: 'settings_page_settings_desc',
      keywords: ['分页', 'page'],
      when: _desktop,
    )
    ..group = 'settings_group_language_ui'
    ..add(
      'language',
      'change_language',
      (context, entry) => LanguageTile(entry: entry),
      desc: 'change_language_subtitle',
      settings: [Settings.language],
      keywords: ['language', '语言', '中文', for (final language in AppLanguage.values) language.displayName],
    )
    // M14.1: the TV interface. The app follows a change at once (it builds
    // the other interface's routes), so no restart is needed.
    ..choice(
      'ui_mode',
      'ui_mode',
      Settings.uiMode,
      AppIcons.uiMode,
      () => _keyed(
        const {'auto': 'ui_mode_auto', 'phone': 'ui_mode_phone', 'tv': 'ui_mode_tv'},
        const {'auto': 'ui_mode_auto_desc'},
      ),
      desc: 'ui_mode_desc',
      keywords: ['TV', '电视', '遥控器', 'remote', 'phone', '手机', '界面'],
    )
    ..group = 'settings_group_fonts'
    ..add(
      'app_font',
      'settings_font',
      (context, entry) => FontFamilyTile(entry: entry, setting: Settings.fontFamilyName, icon: AppIcons.appFont),
      desc: 'settings_font_desc',
      settings: [Settings.fontFamilyName, Settings.fontFamilyFileName],
      keywords: ['font', '字体'],
      opens: true,
    )
    ..add(
      'text_scale',
      'settings_text_size',
      (context, entry) => TextScaleTile(entry: entry),
      desc: 'settings_text_size_desc',
      settings: [Settings.textScaleFactor],
      keywords: ['font', '字号', '缩放', '文字', 'text size'],
    )
    ..link(
      'font_sizes',
      'font_settings_title',
      AppIcons.fontSizes,
      page: (_) => const FontSizesPage(),
      desc: 'settings_font_sizes_row_desc',
      settings: [
        Settings.fontSizeBodySmall,
        Settings.fontSizeBodyMedium,
        Settings.fontSizeBodyLarge,
        Settings.fontSizeTitleMedium,
        Settings.fontSizeTitleLarge,
      ],
      keywords: ['字号', 'font size'],
    )
    // The pager of computers (3.x showed it on any screen wider than 680,
    // where phones have no pager; U.6b c6).
    ..subpage = SettingsSubpage.paging
    ..group = 'settings_group_pager'
    ..toggle(
      'page_size_selector',
      'show_page_size_selector',
      Settings.pageShowSizeSelector,
      AppIcons.pageSizeSelector,
      desc: 'show_page_size_selector_subtitle',
      keywords: ['分页', 'page'],
      when: _desktop,
    )
    ..toggle(
      'page_goto',
      'show_goto_button',
      Settings.pageShowGotoButton,
      AppIcons.pageGoto,
      desc: 'show_goto_button_subtitle',
      keywords: ['分页', '跳转', 'page'],
      when: _desktop,
    )
    ..add(
      'page_size_options',
      'page_size_options_manage',
      (context, entry) => PageSizeOptionsTile(entry: entry),
      settings: [Settings.pageSizeOptions],
      keywords: ['分页', 'page'],
      when: _desktop,
    )
    ..number(
      'page_default_size',
      'settings_page_default_size_title',
      Settings.pageDefaultSize,
      AppIcons.pageDefaultSize,
      presets: const [0, 12, 20, 30, 40, 60],
      label: (value) => value == 0 ? i18n('settings_page_size_auto') : '$value',
      desc: 'settings_page_default_size_hint',
      unit: 'items_per_page',
      keywords: ['分页', 'page'],
      when: _desktop,
    )
    ..subpage = null
    // ---- navigation (U.6b) ----
    ..section = SettingsSection.navigation
    ..group = 'settings_nav_group_home'
    ..toggle(
      'multiview',
      'multiview_title',
      Settings.enableMultiView,
      AppIcons.multiview,
      desc: 'settings_nav_multiview_desc',
      keywords: ['多画面', 'multi'],
    )
    ..group = 'settings_nav_group_bar'
    ..toggle(
      'navigation_auto_hide',
      'home_navigation_auto_hide',
      Settings.homeNavigationAutoHide,
      AppIcons.homeBottomBarCompact,
      desc: 'home_navigation_auto_hide_desc',
      when: _android,
    )
    ..toggle(
      'navigation_mobile_labels',
      'mobile_navigation_labels',
      Settings.mobileNavigationLabels,
      AppIcons.homeBottomBarCompact,
      desc: 'mobile_navigation_labels_desc',
      when: _mobile,
    )
    ..toggle(
      'navigation_desktop_labels',
      'desktop_navigation_labels',
      Settings.desktopNavigationLabels,
      AppIcons.homeBottomBarCompact,
      desc: 'desktop_navigation_labels_desc',
      when: _desktop,
    )
    ..add(
      'home_menus',
      'settings_home_menus',
      (context, entry) => HomeMenusList(entry: entry),
      settings: [Settings.savedMenuIds],
      keywords: ['菜单', '底栏', '导航', 'menu', 'tab', '关注', '热门', '分区', '录制中心'],
    );
}

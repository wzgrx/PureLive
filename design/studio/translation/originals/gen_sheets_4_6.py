# -*- coding: utf-8 -*-
from studio_core import (
    BRAIN_DIR, icon, scene_bg, qr_svg, sysbar_html, wrap_sheet, render_sheet
)

def build_sheet_04():
    extra_css = """
    .s4-layout {
      display: grid;
      grid-template-columns: 1180px 393px;
      gap: 26px;
      align-items: start;
    }
    .ipad-shell {
      width: 1180px; height: 856px; display: flex; flex-direction: column;
      background: #F4F6FA; color: #11141C;
    }
    .ipad-body {
      flex: 1; display: grid; grid-template-columns: 76px 228px 1fr; min-height: 0;
    }
    /* Exact 76px White Left Navigation Rail matching after_Backup--ipad.png */
    .rail {
      background: #FFFFFF; border-right: 1px solid #DFE4EC;
      display: flex; flex-direction: column; align-items: center;
      padding: 12px 6px 14px; gap: 6px;
    }
    .rail-item {
      width: 60px; padding: 7px 2px; border-radius: 12px;
      display: flex; flex-direction: column; align-items: center; gap: 3px;
      font-size: 11px; font-weight: 500; color: #3F4859;
    }
    .rail-item.on {
      background: #E2ECFF; color: #235BC6; font-weight: 650;
    }
    /* Exact Settings Master Tree (4 groups x 12 items, ZERO 13th top-level entry!) */
    .tree {
      background: #FFFFFF; border-right: 1px solid #DFE4EC;
      padding: 10px 10px 14px; display: flex; flex-direction: column;
    }
    .tree-head {
      height: 36px; display: flex; align-items: center; gap: 10px;
      padding: 0 6px 6px; font-size: 15px; font-weight: 700; color: #11141C;
    }
    .tree-grp {
      font-size: 11.5px; font-weight: 650; color: #235BC6;
      padding: 10px 8px 4px;
    }
    .tree-item {
      height: 37px; padding: 0 10px; border-radius: 11px;
      display: flex; align-items: center; gap: 9px;
      font-size: 13px; font-weight: 500; color: #11141C;
    }
    .tree-item.on {
      background: #E2ECFF; color: #235BC6; font-weight: 650;
    }
    /* Detail Workspace matching after_Backup--ipad.png + after_DanmakuSettings--ipad.png */
    .detail-pane {
      background: #F4F6FA; display: flex; flex-direction: column; min-width: 0;
    }
    .detail-top {
      height: 52px; padding: 0 20px; display: flex; align-items: center; gap: 10px;
      background: #F4F6FA; border-bottom: 1px solid #DFE4EC;
    }
    .detail-grid {
      flex: 1; padding: 14px 20px 16px;
      display: grid; grid-template-columns: 1fr 1fr; gap: 16px; align-items: start;
    }
    .preview-canvas {
      background: #101520; border-radius: 14px; min-height: 112px;
      padding: 18px 16px; display: flex; flex-direction: column;
      align-items: center; justify-content: center; text-align: center;
    }
    .chip-row {
      display: flex; gap: 8px; margin-top: 9px;
    }
    .chip {
      flex: 1; height: 34px; border-radius: 10px; background: #E9EEF7; color: #3F4859;
      font-size: 12.5px; font-weight: 550; display: flex; align-items: center; justify-content: center;
    }
    .chip.on { background: #E2ECFF; color: #235BC6; font-weight: 650; }
    .dark .chip { background: #1E2330; color: #BDC8DB; }
    .dark .chip.on { background: #203457; color: #93BAFF; }
    .phone-dark {
      width: 393px; height: 856px; display: flex; flex-direction: column;
      background: #0F1116; color: #F2F4F8;
    }
    """

    ipad_panel = f'''
    <div>
      <div class="panel-caption">
        <span class="lbl">① iPad 浅色设置中心 · 实时字幕与翻译（1:1 复刻 #route.Backup--ipad 双列白卡美学）</span>
        <span class="tag">76px Rail + 4 组 12 项设置树（弹幕与屏蔽子页）+ 双列白卡 · 零 Emoji</span>
      </div>
      <div class="device-tablet ipad-shell">
        {sysbar_html(False, "12:28")}
        <div class="ipad-body">
          <!-- 76px White Left Rail -->
          <div class="rail">
            <div style="margin-bottom:8px;padding:6px">{icon("collapse", 19, "#11141C")}</div>
            <div class="rail-item">{icon("heart", 18, "#3F4859")}<span>关注</span></div>
            <div class="rail-item">{icon("fire", 18, "#3F4859")}<span>热门</span></div>
            <div class="rail-item">{icon("grid4", 18, "#3F4859")}<span>分区</span></div>
            <div class="rail-item">{icon("record", 18, "#3F4859")}<span>录制中心</span></div>
            <div class="rail-item">{icon("search", 18, "#3F4859")}<span>搜索</span></div>
            <div class="rail-item">{icon("history", 18, "#3F4859")}<span>历史记录</span></div>
            <div style="flex:1"></div>
            <div class="rail-item on">{icon("settings", 18, "#235BC6", True, "#DCEBFF")}<span>设置</span></div>
          </div>

          <!-- 228px Settings Master Tree: EXACT 4 groups x 12 items -->
          <div class="tree">
            <div class="tree-head">{icon("back", 17, "#11141C")} <span>设置</span></div>

            <div class="tree-grp">界面与外观</div>
            <div class="tree-item">{icon("palette", 18, "#235BC6")}<span>外观与主题</span></div>
            <div class="tree-item">{icon("menuLines", 18, "#235BC6")}<span>导航与布局</span></div>

            <div class="tree-grp">播放与互动</div>
            <div class="tree-item">{icon("film", 18, "#235BC6")}<span>播放与解码</span></div>
            <div class="tree-item on">{icon("chatBubble", 18, "#235BC6", True, "#DCEBFF")}<span>弹幕与屏蔽</span></div>
            <div class="tree-item">{icon("record", 18, "#235BC6")}<span>录制设置</span></div>

            <div class="tree-grp">平台与来源</div>
            <div class="tree-item">{icon("userBox", 18, "#235BC6")}<span style="flex:1">平台账号</span><span class="badge neutral" style="font-size:10px">未登录</span></div>
            <div class="tree-item">{icon("grid4", 18, "#235BC6")}<span>平台与刷新</span></div>
            <div class="tree-item">{icon("tv", 18, "#235BC6")}<span>IPTV 直播源</span></div>

            <div class="tree-grp">互联、数据与系统</div>
            <div class="tree-item">{icon("db", 18, "#235BC6")}<span>备份与同步</span></div>
            <div class="tree-item">{icon("cast", 18, "#235BC6")}<span>遥控与投屏</span></div>
            <div class="tree-item">{icon("settings", 18, "#235BC6")}<span>通用与网络</span></div>
            <div class="tree-item">{icon("info", 18, "#235BC6")}<span>关于与更新</span></div>
          </div>

          <!-- Detail Workspace (#F4F6FA canvas) -->
          <div class="detail-pane">
            <div class="detail-top">
              {icon("back", 18, "#11141C")}
              <span style="font-size:16px;font-weight:700;color:#11141C">实时字幕与翻译</span>
              <span class="badge neutral" style="font-weight:500">弹幕与屏蔽 · 子页面</span>
              <div style="flex:1"></div>
              <span class="badge">PureLive AI 发行版</span>
              {icon("search", 18, "#3F4859")}
            </div>

            <div class="detail-grid">
              <!-- LEFT COLUMN: Preview + Mode & Input + Cloud Provider (Mode-converged, no mixed offline cards) -->
              <div style="display:flex;flex-direction:column;gap:10px">
                <!-- Pure #101520 Preview Canvas + OUTSIDE Chips & Meta -->
                <div>
                  <div class="preview-canvas">
                    <div class="cap-zh" style="font-size:16px">感谢大家来看今天的直播！</div>
                    <div class="cap-src" style="font-size:12px;margin-top:4px">오늘 방송에 와 주셔서 감사합니다!</div>
                  </div>
                  <div class="chip-row">
                    <div class="chip on">已定稿</div>
                    <div class="chip">稳定预览</div>
                    <div class="chip">草稿中</div>
                  </div>
                  <div class="tnum" style="font-size:11.5px;color:#536179;margin-top:6px;padding:0 2px">
                    译文 16sp · 原文 12sp · 底衬 74% · 描边开（本地静态样例）
                  </div>
                </div>

                <!-- Mode & Input Card -->
                <div>
                  <div class="studio-sec-head"><span>运行模式与输入</span><span class="cnt">按模式动态收敛</span></div>
                  <div class="studio-card">
                    <div style="padding:10px 12px">
                      <div class="seg">
                        <div class="seg-item on">云端 BYOK</div>
                        <div class="seg-item">局域网翻译主机</div>
                        <div class="seg-item">本机离线</div>
                      </div>
                    </div>
                    <div class="studio-row" style="min-height:46px;padding:8px 14px">
                      {icon("globe", 20, "#235BC6")}
                      <div class="row-text"><div class="row-title">默认目标语言</div><div class="row-sub">源语言自动检测 · 输出简体中文</div></div>
                      {icon("chevron", 16, "#536179")}
                    </div>
                    <div class="studio-row" style="min-height:46px;padding:8px 14px">
                      {icon("cc", 20, "#235BC6")}
                      <div class="row-text"><div class="row-title">优先使用已有字幕</div><div class="row-sub">存在外挂/原生字幕轨时直接文本翻译</div></div>
                      <div class="sw on"></div>
                    </div>
                  </div>
                </div>

                <!-- Cloud Provider Card (ONLY shown in Cloud BYOK mode!) -->
                <div>
                  <div class="studio-sec-head"><span>云端服务商与测速</span><span class="cnt">仅本机凭据库</span></div>
                  <div class="studio-card">
                    <div class="studio-row" style="min-height:46px;padding:8px 14px">
                      {icon("cloud", 20, "#235BC6")}
                      <div class="row-text"><div class="row-title">语音识别与文本翻译</div><div class="row-sub">Deepgram Nova-3 · GPT-4o-mini（滑窗 4 句）</div></div>
                      {icon("chevron", 16, "#536179")}
                    </div>
                    <div class="studio-row" style="min-height:46px;padding:8px 14px">
                      {icon("key", 20, "#235BC6")}
                      <div class="row-text"><div class="row-title">API 密钥与自定义地址</div><div class="row-sub tnum">sk-••••3f9a · 平台安全凭据库加密存储</div></div>
                      {icon("chevron", 16, "#536179")}
                    </div>
                    <div class="studio-row" style="min-height:46px;padding:8px 14px">
                      {icon("speed", 20, "#235BC6")}
                      <div class="row-text"><div class="row-title">连接状态</div><div class="row-sub tnum">鉴权通过 · 182 ms · 支持原生 final</div></div>
                      <div class="btn" style="height:30px;font-size:12px">测试连接</div>
                    </div>
                    <div class="studio-row" style="min-height:40px;padding:8px 14px;background:#FAFBFD">
                      {icon("shield", 18, "#536179")}
                      <div class="row-text"><div class="row-sub" style="margin:0;color:#536179">API 密钥、自定义地址、离线模型与字幕缓存均不随 WebDAV 与局域网双向同步</div></div>
                      <span style="font-size:11.5px;font-weight:600;color:#235BC6;white-space:nowrap">隔离详情 ›</span>
                    </div>
                  </div>
                </div>
              </div>

              <!-- RIGHT COLUMN: Appearance & Gating + Budget & Usage + Glossary -->
              <div style="display:flex;flex-direction:column;gap:10px">
                <div>
                  <div class="studio-sec-head"><span>字幕外观与静音门控</span></div>
                  <div class="studio-card">
                    <div style="padding:10px 14px 12px">
                      <div class="row-title" style="margin-bottom:8px">外观预设</div>
                      <div style="display:grid;grid-template-columns:repeat(4,1fr);gap:7px">
                        <div class="chip" style="height:30px;font-size:12px">清爽</div>
                        <div class="chip" style="height:30px;font-size:12px">影院</div>
                        <div class="chip" style="height:30px;font-size:12px">高对比</div>
                        <div class="chip on" style="height:30px;font-size:12px">默认</div>
                      </div>
                    </div>
                    <div class="slider-row">
                      <div class="slider-top"><span class="row-title">译文字号</span><span class="slider-val">16.0 sp</span></div>
                      <div class="slider-track"><div class="slider-fill" style="width:52%"><div class="slider-thumb"></div></div></div>
                    </div>
                    <div class="slider-row">
                      <div class="slider-top"><span class="row-title">原文字号</span><span class="slider-val">12.0 sp</span></div>
                      <div class="slider-track"><div class="slider-fill" style="width:36%"><div class="slider-thumb"></div></div></div>
                    </div>
                    <div class="slider-row">
                      <div class="slider-top"><span class="row-title">底衬不透明度</span><span class="slider-val">74%</span></div>
                      <div class="slider-track"><div class="slider-fill" style="width:74%"><div class="slider-thumb"></div></div></div>
                    </div>
                    <div class="studio-row" style="min-height:44px;padding:8px 14px">
                      <div class="row-text"><div class="row-title">文字描边</div></div>
                      <div class="sw on"></div>
                    </div>
                    <div class="studio-row" style="min-height:44px;padding:8px 14px">
                      <div class="row-text"><div class="row-title">宽屏优先放下方黑边区</div></div>
                      <div class="sw on"></div>
                    </div>
                    <div class="studio-row" style="min-height:46px;padding:8px 14px">
                      <div class="row-text"><div class="row-title">静音幻觉门控</div><div class="row-sub">严格 · 适合歌回与纯音乐直播</div></div>
                      {icon("chevron", 16, "#536179")}
                    </div>
                  </div>
                </div>

                <div>
                  <div class="studio-sec-head"><span>用量与预算</span><span class="cnt">超额强制熔断</span></div>
                  <div class="studio-card">
                    <div class="studio-row" style="min-height:46px;padding:8px 14px">
                      {icon("wallet", 20, "#235BC6")}
                      <div class="row-text">
                        <div class="row-title">今日估算用量 · <span class="tnum" style="color:#235BC6">¥1.42</span></div>
                        <div class="row-sub">2026-12 单价表本地估算 · 服务端用量暂不可用</div>
                      </div>
                    </div>
                    <div class="studio-row" style="min-height:46px;padding:8px 14px">
                      {icon("shield", 20, "#235BC6")}
                      <div class="row-text">
                        <div class="row-title">每日预算熔断上限</div>
                        <div class="row-sub tnum">¥10.00 / 天 · 触顶后停止新增收费请求</div>
                      </div>
                      {icon("chevron", 16, "#536179")}
                    </div>
                  </div>
                </div>

                <div>
                  <div class="studio-sec-head"><span>词典与术语</span></div>
                  <div class="studio-card">
                    <div class="studio-row" style="min-height:48px;padding:8px 14px">
                      {icon("glossary", 20, "#235BC6")}
                      <div class="row-text">
                        <div class="row-title">分房间术语表</div>
                        <div class="row-sub tnum">已配置 3 个房间 · 48 条词条 · 房间 &gt; 主播 &gt; 全局</div>
                      </div>
                      {icon("chevron", 16, "#536179")}
                    </div>
                  </div>
                </div>
              </div>
            </div>
          </div>
        </div>
      </div>
    </div>
    '''

    # Companion Phone Dark Single-Column Folded (PureLive Standard 0-ONNX showcase!)
    phone_panel = f'''
    <div>
      <div class="panel-caption">
        <span class="lbl">② 手机深色单栏折叠态</span>
        <span class="tag">393×852 · Standard 0 ONNX 示范</span>
      </div>
      <div class="device-frame dark phone-dark">
        {sysbar_html(True, "12:28")}
        <div style="height:48px;padding:0 14px;display:flex;align-items:center;gap:10px;border-bottom:1px solid #1E2330">
          {icon("back", 19, "#F2F4F8")}
          <span style="font-size:15.5px;font-weight:700;color:#F2F4F8;flex:1">实时字幕与翻译</span>
          <span class="badge neutral">Standard</span>
        </div>

        <div style="flex:1;padding:12px 14px;display:flex;flex-direction:column;gap:11px;overflow:hidden">
          <!-- Pure #101520 Preview + Outside Chips -->
          <div>
            <div class="preview-canvas" style="min-height:96px;padding:14px 12px;border:1px solid #22293A">
              <div class="cap-zh" style="font-size:15px">感谢大家来看今天的直播！</div>
              <div class="cap-src" style="font-size:11.5px;margin-top:3px">오늘 방송에 와 주셔서 감사합니다!</div>
            </div>
            <div class="chip-row" style="margin-top:8px">
              <div class="chip on" style="height:30px;font-size:11.5px">已定稿</div>
              <div class="chip" style="height:30px;font-size:11.5px">稳定预览</div>
              <div class="chip" style="height:30px;font-size:11.5px">草稿中</div>
            </div>
          </div>

          <!-- PureLive Standard 2-option Segment (NO fake disabled offline option!) -->
          <div>
            <div class="studio-sec-head"><span>运行模式</span><span class="cnt">标准版 0 ONNX</span></div>
            <div class="studio-card">
              <div style="padding:9px 11px">
                <div class="seg">
                  <div class="seg-item on">云端 BYOK</div>
                  <div class="seg-item">局域网翻译主机</div>
                </div>
              </div>
              <div class="studio-row" style="min-height:44px;padding:7px 12px">
                {icon("aiOffline", 20, "#93BAFF")}
                <div class="row-text">
                  <div class="row-title">了解 PureLive AI 手机离线增强版</div>
                  <div class="row-sub">标准版零模型增量 · 离线识别可另装独立变体</div>
                </div>
                {icon("chevron", 15, "#A6B0C3")}
              </div>
            </div>
          </div>

          <!-- Cloud Provider Card (Dark) -->
          <div>
            <div class="studio-sec-head"><span>云端服务商</span></div>
            <div class="studio-card">
              <div class="studio-row" style="min-height:44px;padding:7px 12px">
                {icon("cloud", 20, "#93BAFF")}
                <div class="row-text"><div class="row-title">Deepgram Nova-3 · GPT-4o-mini</div><div class="row-sub tnum">鉴权通过 · 182 ms · 支持原生 final</div></div>
                {icon("chevron", 15, "#A6B0C3")}
              </div>
              <div class="studio-row" style="min-height:44px;padding:7px 12px">
                {icon("key", 20, "#93BAFF")}
                <div class="row-text"><div class="row-title">API 密钥</div><div class="row-sub tnum">sk-••••3f9a · 仅本机安全存储</div></div>
                <div class="btn" style="height:28px;font-size:11.5px">测速</div>
              </div>
              <div class="studio-row" style="min-height:42px;padding:7px 12px">
                {icon("shield", 19, "#A6B0C3")}
                <div class="row-text"><div class="row-sub" style="margin:0">密钥、模型与字幕缓存不随 WebDAV 与局域网同步</div></div>
              </div>
            </div>
          </div>

          <!-- Appearance & Glossary -->
          <div>
            <div class="studio-sec-head"><span>外观与术语表</span></div>
            <div class="studio-card">
              <div class="studio-row" style="min-height:44px;padding:7px 12px">
                {icon("sliders", 20, "#93BAFF")}
                <div class="row-text"><div class="row-title">字幕样式与静音门控</div><div class="row-sub">默认预设 · 译 16sp / 原 12sp · 严格门控</div></div>
                {icon("chevron", 15, "#A6B0C3")}
              </div>
              <div class="studio-row" style="min-height:44px;padding:7px 12px">
                {icon("glossary", 20, "#93BAFF")}
                <div class="row-text"><div class="row-title">分房间术语表</div><div class="row-sub tnum">3 个房间 · 48 条词条</div></div>
                {icon("chevron", 15, "#A6B0C3")}
              </div>
            </div>
          </div>
        </div>
      </div>
    </div>
    '''

    body = f'''
    <div class="s4-layout">
      {ipad_panel}
      {phone_panel}
    </div>
    <div class="spec-footer">
      <span><strong>#route.Backup--ipad 核心对标验收：</strong>严守 4 组 12 个 _SettingsArea（挂入「弹幕与屏蔽」子页）· 预览窗恢复 #101520 纯净画布并将三态 Chip 移至外侧 · 全页 20px AstraIcons · 零 Emoji / 零厚投影</span>
      <span>对齐基线：after_Backup--ipad / after_DanmakuSettings--ipad / after_Backup--androidDark</span>
    </div>
    '''

    html = wrap_sheet(
        title="Studio 设置中心 — 「实时字幕与翻译」核心对标页",
        subtitle="iPad 浅色双栏（PureLive AI 模式动态收敛）+ 手机深色单栏折叠（PureLive Standard 0 ONNX 示范）· WebDAV 双向隔离",
        code="SHEET 04 / 06",
        meta_right="PureLive Studio (astra-6.3-max)<br/>核心美学标杆页 · 2× HiDPI",
        body_html=body,
        dark_board=False,
        extra_css=extra_css,
    )
    render_sheet("sheet_04", html, BRAIN_DIR / "translate_sheet_04_studio_settings_ipad.png", 1670, 1050)


def build_sheet_05():
    extra_css = """
    .s5-grid {
      display: grid;
      grid-template-columns: 740px 475px 435px;
      gap: 20px;
      align-items: start;
    }
    .col-shell {
      background: #F4F6FA; border-radius: 18px; border: 1px solid #D8E0EC;
      box-shadow: 0 14px 34px rgba(15, 23, 42, 0.10);
      overflow: hidden; display: flex; flex-direction: column;
    }
    .col-top {
      height: 50px; padding: 0 16px; background: #FFFFFF; border-bottom: 1px solid #DFE4EC;
      display: flex; align-items: center; gap: 10px;
    }
    .col-body {
      padding: 14px 16px 16px; display: flex; flex-direction: column; gap: 11px;
    }
    .prog-track {
      height: 4px; border-radius: 4px; background: #E2E8F2; overflow: hidden; margin-top: 6px;
    }
    .prog-fill {
      height: 4px; border-radius: 4px; background: #235FD0;
    }
    .edge-grid {
      display: grid; grid-template-columns: 1fr 1fr; gap: 8px;
    }
    .edge-card {
      background: #FFFFFF; border-radius: 12px; padding: 9px 11px;
      box-shadow: inset 0 0 0 1px color-mix(in srgb, #DFE4EC 75%, transparent);
    }
    .pair-code {
      font-size: 26px; font-weight: 800; letter-spacing: 0.14em; color: #235BC6;
      font-variant-numeric: tabular-nums;
    }
    .gl-row {
      display: flex; align-items: center; gap: 10px; padding: 10px 13px;
    }
    .gl-row + .gl-row { border-top: 1px solid #DFE4EC; }
    """

    # Column 1: PureLive AI Offline Model Manager + Mandatory Read-Only Guardrails
    col1 = f'''
    <div>
      <div class="panel-caption">
        <span class="lbl">① PureLive AI 手机全离线模型管理与只读护栏</span>
        <span class="tag">动态计数 5 项 · 零 SenseVoice / NLLB / 3B LLM / ML Kit</span>
      </div>
      <div class="col-shell" style="min-height:836px">
        <div class="col-top">
          {icon("back", 18, "#11141C")}
          <span style="font-size:15px;font-weight:700;color:#11141C;flex:1">本机离线模型管理</span>
          <span class="badge">ARM64 · 8 GB 已通过准入</span>
        </div>

        <div class="col-body">
          <!-- Read-only Mandatory Guardrail Banner (Amber high-contrast #7A5200 >= 5.6:1) -->
          <div class="guard-banner warn">
            {icon("shield", 20, "#7A5200")}
            <div style="flex:1">
              <div style="font-size:13px;font-weight:700;color:#7A5200">性能与温控护栏（强制生效 · 不可关闭）</div>
              <div style="font-size:11.5px;color:#6E4A00;line-height:1.48;margin-top:2px" class="tnum">
                整条端侧管线共享上限 ≤ 2 线程 · AI 增量内存目标 ≤ 400 MB（&gt;500 MB 强制降级）· RTF &gt; 0.7 持续 30s 停预览 · 严重温控立即保护 · 离线故障绝不自动切付费云端
              </div>
            </div>
          </div>

          <!-- Storage & Runtime Memory Bar -->
          <div class="studio-card" style="padding:11px 14px">
            <div style="display:flex;align-items:center;justify-content:space-between;gap:10px">
              <div>
                <div style="font-size:13px;font-weight:650;color:#11141C" class="tnum">模型磁盘占用 221 MB · 预计运行内存 235 / 400 MB</div>
                <div style="font-size:11.5px;color:#536179;margin-top:2px">下载前自动核算峰值空间（含解包、SHA-256 校验与原子切换）</div>
              </div>
              <div class="btn" style="height:30px;font-size:12px">清理临时缓存</div>
            </div>
            <div style="height:7px;border-radius:999px;background:#E9EEF7;overflow:hidden;margin-top:9px;display:flex;gap:2px">
              <div style="width:8%;background:#235BC6"></div>
              <div style="width:32%;background:#4E86EC"></div>
              <div style="width:19%;background:#93BAFF"></div>
            </div>
            <div style="display:flex;gap:14px;font-size:11px;color:#536179;margin-top:6px" class="tnum">
              <span>● VAD 15 MB</span><span>● Zipformer 118 MB</span><span>● 日→中 88 MB</span><span style="margin-left:auto;color:#235BC6;font-weight:600">清理缓存不删已就绪权重</span>
            </div>
          </div>

          <!-- Dynamic Count Model List (EXACT 5 items, NO SenseVoice!) -->
          <div>
            <div class="studio-sec-head">
              <span>离线模型包（Silero VAD + Zipformer INT8 + MarianMT）</span>
              <span class="cnt tnum">5 项 · 已安装 2 项</span>
            </div>
            <div class="studio-card">
              <!-- Item 1 -->
              <div class="studio-row" style="min-height:58px;padding:9px 14px">
                {icon("aiOffline", 20, "#235BC6", True, "#DCEBFF")}
                <div class="row-text">
                  <div class="row-title">Silero VAD <span style="font-size:11px;font-weight:500;color:#536179">v5 · 语音活动检测</span></div>
                  <div class="row-sub tnum">15 MB 磁盘 · 估算 ~15 MB 内存 · 清单许可 MIT · 活跃使用中禁止删除</div>
                </div>
                <span class="badge">已就绪</span>
              </div>
              <!-- Item 2 -->
              <div class="studio-row" style="min-height:58px;padding:9px 14px">
                {icon("aiOffline", 20, "#235BC6", True, "#DCEBFF")}
                <div class="row-text">
                  <div class="row-title">Streaming Zipformer INT8 <span style="font-size:11px;font-weight:500;color:#536179">真流式多语 ASR</span></div>
                  <div class="row-sub tnum">118 MB 磁盘 · 估算 ~110 MB 内存 · 参考 RTF 0.18 · 支持流式前缀</div>
                </div>
                <span class="badge">已就绪</span>
              </div>
              <!-- Item 3 (Downloading 64%) -->
              <div class="studio-row" style="min-height:66px;padding:9px 14px">
                {icon("download", 20, "#235BC6")}
                <div class="row-text">
                  <div style="display:flex;justify-content:space-between;align-items:center">
                    <span class="row-title">MarianMT / Bergamot INT8（日 → 中）</span>
                    <span class="tnum" style="font-size:11.5px;font-weight:650;color:#235BC6">下载中 64% · 56.3 / 88 MB</span>
                  </div>
                  <div class="prog-track"><div class="prog-fill" style="width:64%"></div></div>
                  <div class="row-sub tnum" style="margin-top:4px">估算 ~110 MB 内存 · 断点续传校验摘要 · 完成后执行试加载</div>
                </div>
                <div class="btn" style="height:30px;font-size:12px">暂停</div>
              </div>
              <!-- Item 4 -->
              <div class="studio-row" style="min-height:56px;padding:9px 14px">
                {icon("aiOffline", 20, "#536179")}
                <div class="row-text">
                  <div class="row-title">MarianMT / Bergamot INT8（英 → 中）</div>
                  <div class="row-sub tnum">92 MB 磁盘 · 估算 ~112 MB 内存 · 离线直译语对包</div>
                </div>
                <div class="btn soft" style="height:30px;font-size:12px">下载</div>
              </div>
              <!-- Item 5 -->
              <div class="studio-row" style="min-height:56px;padding:9px 14px">
                {icon("aiOffline", 20, "#536179")}
                <div class="row-text">
                  <div class="row-title">MarianMT / Bergamot INT8（韩 → 中）</div>
                  <div class="row-sub tnum">86 MB 磁盘 · 估算 ~108 MB 内存 · 离线直译语对包</div>
                </div>
                <div class="btn soft" style="height:30px;font-size:12px">下载</div>
              </div>
            </div>
          </div>

          <!-- 4 Mandatory Guardrail & Failure State Cards -->
          <div>
            <div class="studio-sec-head"><span>端侧异常与准入护栏态对照（9 态生命周期闭合）</span></div>
            <div class="edge-grid">
              <div class="edge-card">
                <div style="display:flex;align-items:center;gap:6px;margin-bottom:4px">
                  <span class="badge warn">低于 6 GB 硬件阻断</span>
                </div>
                <div style="font-size:11.5px;color:#3F4859;line-height:1.45">4 GB 设备硬禁启本机离线并置灰下载，引导使用云端或局域网翻译主机。</div>
              </div>
              <div class="edge-card">
                <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:4px">
                  <span class="badge warn">&gt;500 MB 内存降级</span>
                  <span style="font-size:11px;font-weight:600;color:#235BC6">重新检查</span>
                </div>
                <div style="font-size:11.5px;color:#3F4859;line-height:1.45">依次释放本地译文/识别保障播录；回差稳定后才可恢复，绝不切付费云端。</div>
              </div>
              <div class="edge-card">
                <div style="display:flex;align-items:center;gap:6px;margin-bottom:4px">
                  <span class="badge red">试加载失败自动回滚</span>
                </div>
                <div style="font-size:11.5px;color:#3F4859;line-height:1.45">新版校验或试加载失败时原子保留旧版 1.2.0，零残留损坏权重。</div>
              </div>
              <div class="edge-card">
                <div style="display:flex;align-items:center;gap:6px;margin-bottom:4px">
                  <span class="badge neutral">峰值磁盘不足阻断</span>
                </div>
                <div style="font-size:11.5px;color:#3F4859;line-height:1.45" class="tnum">含解包与切换空间需 260 MB，当前可用 110 MB，下载前直接拦截提示。</div>
              </div>
            </div>
          </div>
        </div>
      </div>
    </div>
    '''

    # Column 2: LAN Companion Discovery & QR Pairing
    col2 = f'''
    <div>
      <div class="panel-caption">
        <span class="lbl">② 局域网翻译主机（Companion）配对</span>
        <span class="tag">复刻 peer.dart · 主动发现 + 二维码 + TLS</span>
      </div>
      <div class="col-shell" style="min-height:836px">
        <div class="col-top">
          {icon("companion", 20, "#235BC6", True, "#DCEBFF")}
          <span style="font-size:15px;font-weight:700;color:#11141C;flex:1">连接局域网翻译主机</span>
          <div class="btn" style="height:28px;font-size:11.5px">{icon("refresh", 13, "#11141C")} 扫描</div>
        </div>

        <div class="col-body">
          <div class="guard-banner soft">
            {icon("shield", 18, "#235BC6")}
            <div style="font-size:11.5px;color:#1D489E;line-height:1.48">
              主机默认仅监听本机回环；局域网访问须在主机端开启配对认证与 TLS 加密。未开启翻译时禁止后台静默 mDNS 扫描。
            </div>
          </div>

          <div>
            <div class="studio-sec-head"><span>局域网发现的主机</span><span class="cnt tnum">2 台可用</span></div>
            <div class="studio-card">
              <div class="studio-row" style="min-height:58px;padding:9px 13px">
                {icon("companion", 20, "#235BC6", True, "#DCEBFF")}
                <div class="row-text">
                  <div class="row-title">Studio-RTX4080.local</div>
                  <div class="row-sub tnum">CUDA GPU · 4 ms · Whisper Large-v3 + NLLB</div>
                </div>
                <span class="badge">已连接</span>
              </div>
              <div class="studio-row" style="min-height:58px;padding:9px 13px">
                {icon("companion", 20, "#536179")}
                <div class="row-text">
                  <div class="row-title">MacMini-M4.local</div>
                  <div class="row-sub tnum">CoreML · 7 ms · Zipformer + MarianMT</div>
                </div>
                <div class="btn soft" style="height:30px;font-size:12px">连接</div>
              </div>
            </div>
          </div>

          <!-- QR Code + 6-digit One-Time Pairing Code -->
          <div>
            <div class="studio-sec-head"><span>扫码配对（手机 / 电视免输 IP）</span></div>
            <div class="studio-card" style="padding:14px;display:flex;gap:14px;align-items:center">
              <div style="flex:none">{qr_svg(122)}</div>
              <div style="flex:1;min-width:0">
                <div style="font-size:12px;color:#536179">6 位一次性配对码</div>
                <div class="pair-code">482 917</div>
                <div style="font-size:11.5px;color:#536179;line-height:1.48;margin-top:4px">
                  打开主机端 PureLive Translate Companion 扫码，或在电视端展示二维码配对。
                </div>
                <div class="tnum" style="font-size:11px;color:#235BC6;margin-top:5px;font-weight:600">TLS SHA-256 指纹已固定 · 有效 04:32</div>
              </div>
            </div>
          </div>

          <!-- Manual Connection -->
          <div>
            <div class="studio-sec-head"><span>手动连接与协议握手</span></div>
            <div class="studio-card" style="padding:12px 14px;display:flex;flex-direction:column;gap:9px">
              <div>
                <div style="font-size:11.5px;color:#536179;margin-bottom:4px">服务地址（HTTPS / WSS）</div>
                <div class="tnum" style="height:36px;border-radius:10px;border:1px solid #235FD0;background:#F8FAFE;padding:0 11px;display:flex;align-items:center;font-size:12.5px;color:#11141C">
                  https://192.168.1.24:9420
                </div>
              </div>
              <div style="display:flex;gap:8px;align-items:center">
                <div style="flex:1;height:34px;border-radius:10px;border:1px solid #DFE4EC;background:#FFFFFF;padding:0 11px;display:flex;align-items:center;font-size:12px;color:#536179" class="tnum">配对码：482917</div>
                <div class="btn primary" style="height:34px;font-size:12px">测试握手</div>
              </div>
              <div style="font-size:11px;color:#536179;line-height:1.45" class="tnum">
                握手校验 <code style="color:#235BC6">/v1/health</code> · <code style="color:#235BC6">/v1/capabilities</code> · <code style="color:#235BC6">/v1/models</code> · 配对地址、密钥与证书指纹仅存本机，受 WebDAV 与局域网双向隔离保护。
              </div>
            </div>
          </div>
        </div>
      </div>
    </div>
    '''

    # Column 3: Room Glossary Management
    col3 = f'''
    <div>
      <div class="panel-caption">
        <span class="lbl">③ 分房间术语表（Glossary）管理</span>
        <span class="tag">房间 &gt; 主播 &gt; 全局 · 语对绑定防误杀</span>
      </div>
      <div class="col-shell" style="min-height:836px">
        <div class="col-top">
          {icon("glossary", 20, "#235BC6", True, "#DCEBFF")}
          <span style="font-size:15px;font-weight:700;color:#11141C;flex:1">术语表管理</span>
          <div class="btn soft" style="height:28px;font-size:11.5px">+ 新增词条</div>
        </div>

        <div class="col-body">
          <!-- Scope Segment -->
          <div class="seg">
            <div class="seg-item on">当前房间 (12)</div>
            <div class="seg-item">主播级 (8)</div>
            <div class="seg-item">全局 (28)</div>
          </div>

          <div style="padding:8px 11px;border-radius:11px;background:#FFFFFF;border:1px solid #DFE4EC;font-size:11.5px;color:#3F4859;line-height:1.48">
            <strong style="color:#235BC6">生效优先级</strong>：当前平台房间 &gt; 主播级 &gt; 全局（同域最长匹配优先）。每次修改递增 <code style="color:#235BC6">glossaryRevision</code>，仅对新句生效，绝不改写历史定稿。
          </div>

          <!-- Search & Language Pair Filter -->
          <div style="display:flex;gap:8px">
            <div style="flex:1;height:34px;border-radius:17px;background:#E9EEF7;border:1px solid #DFE4EC;padding:0 11px;display:flex;align-items:center;gap:6px;font-size:12px;color:#536179">
              {icon("search", 14, "#536179")} 搜索原文或译名
            </div>
            <div class="btn soft" style="height:34px;font-size:12px">日 → 中 {icon("chevronDown", 12, "#235BC6")}</div>
          </div>

          <!-- Glossary Entries -->
          <div>
            <div class="studio-sec-head"><span>日 → 中 生效词条（语对严格绑定）</span><span class="cnt tnum">5 / 12</span></div>
            <div class="studio-card">
              <div class="gl-row">
                <div style="flex:1">
                  <div style="font-size:13.5px;font-weight:650;color:#11141C">草 <span style="color:#536179;font-weight:400">→</span> <span style="color:#235BC6">哈哈</span></div>
                  <div style="font-size:11px;color:#536179;margin-top:2px">仅日→中生效（防跨语种误杀）· 统一 NFC / 全半角</div>
                </div>
                <span class="badge">当前房间</span>
              </div>
              <div class="gl-row">
                <div style="flex:1">
                  <div style="font-size:13.5px;font-weight:650;color:#11141C">歌枠 <span style="color:#536179;font-weight:400">→</span> <span style="color:#235BC6">歌回</span></div>
                  <div style="font-size:11px;color:#536179;margin-top:2px">日→中 · 原生词表 / LLM 上下文提示</div>
                </div>
                <span class="badge neutral">全局</span>
              </div>
              <div class="gl-row">
                <div style="flex:1">
                  <div style="font-size:13.5px;font-weight:650;color:#11141C">スパチャ <span style="color:#536179;font-weight:400">→</span> <span style="color:#235BC6">醒目留言 (SC)</span></div>
                  <div style="font-size:11px;color:#536179;margin-top:2px">日→中 · 覆盖同义直译</div>
                </div>
                <span class="badge neutral">全局</span>
              </div>
              <div class="gl-row">
                <div style="flex:1">
                  <div style="font-size:13.5px;font-weight:650;color:#11141C">配信 <span style="color:#536179;font-weight:400">→</span> <span style="color:#235BC6">直播</span></div>
                  <div style="font-size:11px;color:#536179;margin-top:2px">日→中 · 主播「星空ミオ」跨平台生效</div>
                </div>
                <span class="badge" style="background:#EDF2FC;color:#3F4859">主播级</span>
              </div>
              <div class="gl-row">
                <div style="flex:1">
                  <div style="font-size:13.5px;font-weight:650;color:#11141C">推し <span style="color:#536179;font-weight:400">→</span> <span style="color:#235BC6">主推</span></div>
                  <div style="font-size:11px;color:#536179;margin-top:2px">日→中 · 允许随 WebDAV 偏好同步</div>
                </div>
                <span class="badge" style="background:#EDF2FC;color:#3F4859">主播级</span>
              </div>
            </div>
          </div>

          <!-- Import/Export & Engine Privacy Note -->
          <div class="studio-card" style="padding:11px 13px;display:flex;flex-direction:column;gap:8px;margin-top:auto">
            <div style="display:flex;gap:8px">
              <div class="btn" style="flex:1;height:32px;font-size:12px">批量导入 JSON</div>
              <div class="btn" style="flex:1;height:32px;font-size:12px">导出术语表</div>
            </div>
            <div style="font-size:11px;color:#536179;line-height:1.45">
              批量导入冲突提供「保留现有 / 覆盖 / 跳过」三选一；使用云端引擎时，命中的术语将随待译文本一同发送。
            </div>
          </div>
        </div>
      </div>
    </div>
    '''

    body = f'''
    <div class="s5-grid">
      {col1}
      {col2}
      {col3}
    </div>
    <div class="spec-footer">
      <span><strong>端侧离线与安全红线：</strong>PureLive AI 仅纳入 Silero VAD + Streaming Zipformer INT8 + MarianMT/Bergamot（5 项动态计数）· 护栏强制只读不可关 · Companion 凭据/指纹与模型权重双向隔离出 WebDAV</span>
      <span>对齐基线：after_Backup--ipad / after_RecordSettings--ipad / peer.dart</span>
    </div>
    '''

    html = wrap_sheet(
        title="PureLive AI 全离线模型管理 · 局域网翻译主机配对 · 术语表",
        subtitle="Silero VAD / Zipformer INT8 / MarianMT 语对包与只读温控内存护栏 · Companion 主动发现与扫码配对 · 语对绑定分房间术语表",
        code="SHEET 05 / 06",
        meta_right="PureLive Studio (astra-6.3-max)<br/>v1.1 终审设计稿 · 2× HiDPI",
        body_html=body,
        dark_board=False,
        extra_css=extra_css,
    )
    render_sheet("sheet_05", html, BRAIN_DIR / "translate_sheet_05_offline_ai_companion.png", 1760, 1045)


def build_sheet_06():
    extra_css = """
    .s6-top {
      display: grid;
      grid-template-columns: 1fr 310px;
      gap: 20px;
      align-items: stretch;
      margin-bottom: 18px;
    }
    .tv-frame {
      height: 618px; border-radius: 18px; overflow: hidden;
      background: #0D1017; position: relative;
      border: 1px solid #2B3548; box-shadow: 0 18px 42px rgba(4, 8, 17, 0.42);
    }
    .tv-pill {
      height: 42px; padding: 0 14px; border-radius: 11px;
      background: #1C2331; color: #E2E9F7; font-size: 13.5px; font-weight: 600;
      display: inline-flex; align-items: center; justify-content: center; white-space: nowrap;
      border: 1px solid rgba(255,255,255,0.08);
    }
    /* Bottom bar active/selected pill when modal is open: soft blue, STRICTLY NO 2px solid white focus ring! */
    .tv-pill.selected-passive {
      background: #203457; color: #B5CEFF; border: 1px solid rgba(147,186,255,0.45);
    }
    .tv-modal {
      position: absolute; top: 146px; left: 50%; transform: translateX(-50%);
      width: 530px; background: #151B28; border-radius: 21px;
      border: 1px solid #2C3850; padding: 12px 15px 10px;
      box-shadow: 0 22px 54px rgba(0, 0, 0, 0.72); z-index: 6;
    }
    .tv-row {
      height: 36px; padding: 0 13px; border-radius: 10px;
      background: #1C2331; display: flex; align-items: center; justify-content: space-between;
      font-size: 13.5px; color: #E5ECFA; margin-top: 5px;
    }
    /* THE SINGLE 2px SOLID WHITE FOCUS RING ON THE ENTIRE TV SCREEN! */
    .tv-row.dpad-focus {
      background: #2A487A; color: #FFFFFF; font-weight: 700;
      border: 2px solid #FFFFFF;
    }
    .rec-shell {
      background: #F4F6FA; border-radius: 18px; border: 1px solid #D8E0EC;
      box-shadow: 0 14px 34px rgba(15, 23, 42, 0.09); overflow: hidden;
    }
    .rec-grid {
      display: grid; grid-template-columns: 1fr 1fr; gap: 14px; padding: 14px 18px 18px;
    }
    .rec-card {
      background: #FFFFFF; border-radius: 14px;
      box-shadow: inset 0 0 0 1px color-mix(in srgb, #DFE4EC 75%, transparent);
      padding: 13px 15px; display: flex; flex-direction: column; gap: 10px;
    }
    .rec-foot {
      display: flex; align-items: center; justify-content: space-between;
      padding-top: 9px; border-top: 1px solid #EDF1F7;
    }
    """

    # Top Section: Android TV 1280x720 + D-Pad Modal (SINGLE white focus ring inside modal!) + Side Spec Card
    tv_section = f'''
    <div>
      <div class="panel-caption">
        <span class="lbl">① Android TV 远场双语字幕与 D-Pad 翻译模态菜单（1280×720 过扫描 5% 安全区）</span>
        <span class="tag">0xCC0D1017 远场底衬 · 全屏唯一 2px 实白焦点框位于最顶层菜单内（底栏无双白框）</span>
      </div>
      <div class="s6-top">
        <div class="tv-frame">
          {scene_bg("tv_concert")}
          <!-- Subtle top scrim -->
          <div style="position:absolute;top:0;left:0;right:0;height:86px;background:linear-gradient(180deg,rgba(4,8,17,0.75) 0%,rgba(4,8,17,0) 100%);z-index:2"></div>
          <!-- TV Header within 5% overscan safe margin -->
          <div style="position:absolute;top:18px;left:46px;right:46px;display:flex;align-items:center;justify-content:space-between;z-index:5">
            <span style="font-size:20px;font-weight:700;color:#F3F6FF">星空ミオ · 深夜歌回</span>
            <span class="tnum" style="font-size:17px;font-weight:600;color:#E2E8F5">21:30</span>
          </div>

          <!-- Far-Field Bilingual Subtitle (100% unobstructed above modal, 0xCC0D1017 scrim, 5% overscan safe) -->
          <div style="position:absolute;left:64px;right:64px;top:54px;z-index:5;display:flex;justify-content:center">
            <div style="background:rgba(13,16,23,0.80);border:1px solid rgba(255,255,255,0.14);border-radius:12px;padding:9px 22px;text-align:center;max-width:780px">
              <div style="font-size:22px;font-weight:700;color:#FFFFFF;line-height:1.30;text-shadow:0 1.5px 3px rgba(0,0,0,0.92)">下一首唱大家点歌最多的《夜に駆ける》！</div>
              <div style="font-size:15.5px;font-weight:450;color:#DCE6F5;margin-top:3px;line-height:1.28">次はリクエストが一番多かった「夜に駆ける」を歌います！</div>
            </div>
          </div>

          <!-- TV Modal Dim Scrim (subtle so both subtitle & bottom bar remain crystal clear) -->
          <div style="position:absolute;inset:0;background:rgba(4,8,17,0.34);z-index:4"></div>

          <!-- Centered TV D-Pad Modal (#151B28, radius 21px, y=146..504, zero overlap!) -->
          <div class="tv-modal">
            <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:4px;padding:0 4px">
              <div style="display:flex;align-items:center;gap:8px">
                {icon("cc", 20, "#B5CEFF", True, "#254573")}
                <span style="font-size:16.5px;font-weight:700;color:#F3F6FF">实时字幕与翻译</span>
              </div>
              <span class="badge" style="background:#2A487A;color:#DCEBFF">局域网翻译主机</span>
            </div>

            <div class="tv-row">
              <span>实时翻译</span>
              <span style="color:#B5CEFF;font-weight:650">开启</span>
            </div>
            <div class="tv-row">
              <span>输入来源</span>
              <span style="color:#CAD3DE">◀ 语音识别 ▶</span>
            </div>
            <!-- ONLY 2px SOLID WHITE FOCUS RING ON ENTIRE TV SCREEN -->
            <div class="tv-row dpad-focus">
              <span>推理方式</span>
              <span>◀ 局域网翻译主机 (RTX4080) ▶</span>
            </div>
            <div class="tv-row">
              <span>目标语言</span>
              <span style="color:#CAD3DE">◀ 简体中文 ▶</span>
            </div>
            <div class="tv-row">
              <span>显示方式</span>
              <span style="color:#CAD3DE">◀ 双语 ▶</span>
            </div>
            <div class="tv-row">
              <span>字幕偏移</span>
              <span class="tnum" style="color:#CAD3DE">◀ +0.0 秒 ▶</span>
            </div>
            <div class="tv-row">
              <span>配置局域网翻译主机（扫码配对）</span>
              {icon("chevron", 17, "#B8C3D8")}
            </div>

            <div style="margin-top:10px;text-align:center;font-size:12px;color:#B8C3D8;letter-spacing:0.02em">
              上下移动 &nbsp;&nbsp; 左右切换 &nbsp;&nbsp; 确定 操作 &nbsp;&nbsp; 返回 关闭菜单
            </div>
          </div>

          <!-- Bottom gradient + TV Control Bar (100% unobstructed, PASSIVE selected pill, ZERO white focus ring!) -->
          <div style="position:absolute;left:0;right:0;bottom:0;height:102px;background:linear-gradient(180deg,rgba(4,8,17,0) 0%,rgba(4,8,17,0.92) 56%);z-index:5"></div>
          <div style="position:absolute;left:46px;right:46px;bottom:34px;display:flex;align-items:center;justify-content:center;gap:10px;z-index:5">
            <div class="tv-pill">暂停</div>
            <div class="tv-pill tnum">原画1080P60</div>
            <div class="tv-pill">线路1</div>
            <div class="tv-pill">弹幕</div>
            <div class="tv-pill selected-passive">翻译</div>
            <div class="tv-pill">关注</div>
            <div class="tv-pill">刷新</div>
            <div class="tv-pill">房间列表</div>
            <div class="tv-pill">设置</div>
          </div>
          <div style="position:absolute;left:0;right:0;bottom:10px;text-align:center;font-size:12px;color:#B8C3D8;z-index:5">
            左右选择 &nbsp;&nbsp; 确定 操作 &nbsp;&nbsp; 返回 隐藏控件（弹窗打开期间暂停底栏自动隐藏）
          </div>
        </div>

        <!-- Side TV Spec Card (6-level return stack & TV rules) -->
        <div class="col-shell" style="background:#131722;border-color:#263044;color:#F2F4F8">
          <div style="padding:14px 16px;border-bottom:1px solid #242E42;display:flex;align-items:center;gap:8px">
            {icon("tv", 19, "#93BAFF")}
            <span style="font-size:14px;font-weight:700">TV 交互与护栏契约</span>
          </div>
          <div style="padding:14px 16px;display:flex;flex-direction:column;gap:12px;font-size:12px;line-height:1.5;color:#CBD5E1;flex:1">
            <div>
              <div style="color:#93BAFF;font-weight:700;margin-bottom:4px">1. 全屏唯一主焦点铁律</div>
              菜单打开后，底栏「翻译」退为淡蓝已选态，唯一 <code style="color:#FFFFFF">2px solid #FFF</code> 焦点框在最顶层弹窗内部，背景控件屏蔽焦点。
            </div>
            <div>
              <div style="color:#93BAFF;font-weight:700;margin-bottom:4px">2. 正交菜单拆分</div>
              「输入来源」与「推理方式」独立成行，不再混放进同一选择器；低性能 TV 默认关闭草稿刷新与普通聊天翻译，首选局域网翻译主机。
            </div>
            <div>
              <div style="color:#93BAFF;font-weight:700;margin-bottom:4px">3. 6 级返回退栈 &amp; 焦点恢复</div>
              <div style="padding:8px 10px;border-radius:10px;background:#0D1017;border:1px solid #242E42;font-size:11px;color:#B8C3D8;line-height:1.55">
                软键盘 → 二级确认弹窗<br/>→ 主机配对弹窗 → 翻译菜单<br/>→ 播放器底栏 → 退出直播间
              </div>
            </div>
            <div style="margin-top:auto;padding:9px 10px;border-radius:10px;background:#1A2334;border:1px solid #2B3952;font-size:11.5px;color:#DCE8FF">
              TV 设置中心严守既有 <strong>6 项侧栏</strong>，翻译配置挂入「弹幕设置」内部。
            </div>
          </div>
        </div>
      </div>
    </div>
    '''

    # Bottom Section: Recorder Center iPad 2-Column White Cards (4 Post-Processing Bilingual .srt States)
    rec_section = f'''
    <div>
      <div class="panel-caption">
        <span class="lbl">② 录制中心 — 录播成片双语 .srt 后处理导出卡片（与直播观看会话彻底解耦）</span>
        <span class="tag">共享 ResourceArbiter 运行中抢占让渡 · 多文件 .partial 原子提交 · 零虚报精度</span>
      </div>
      <div class="rec-shell">
        <div style="padding:12px 18px 10px;background:#F4F6FA;border-bottom:1px solid #DFE4EC;display:flex;align-items:center;gap:12px">
          {icon("back", 18, "#11141C")}
          <span style="font-size:15.5px;font-weight:700;color:#11141C">录制中心</span>
          <div style="display:flex;gap:6px;margin-left:8px">
            <div class="btn" style="height:30px;font-size:12px;background:#E9EEF7;color:#3F4859">任务</div>
            <div class="btn soft" style="height:30px;font-size:12px;border:1px solid #B7D1FF">已保存文件</div>
          </div>
          <div style="display:flex;gap:6px;margin-left:8px">
            <span class="badge">全部 4</span>
            <span class="badge neutral">生成中 1</span>
            <span class="badge warn">已让渡 1</span>
            <span class="badge neutral">已完成 1</span>
            <span class="badge red">失败 1</span>
          </div>
          <div style="flex:1"></div>
          {icon("folder", 18, "#3F4859")}
          {icon("settings", 18, "#3F4859")}
        </div>

        <div class="rec-grid">
          <!-- Card 1: Generating 68% -->
          <div class="rec-card">
            <div style="display:flex;align-items:center;gap:11px">
              <div style="width:68px;height:42px;border-radius:8px;overflow:hidden;position:relative;flex:none">{scene_bg("jp_vtuber")}</div>
              <div style="flex:1;min-width:0">
                <div style="font-size:14px;font-weight:700;color:#11141C">星空ミオ · 深夜歌回</div>
                <div class="tnum" style="font-size:11.5px;color:#536179;margin-top:2px">已保存 · 00:42:18 · 1.86 GB · MP4 完好</div>
              </div>
              {icon("more", 17, "#536179")}
            </div>
            <div>
              <div style="display:flex;justify-content:space-between;align-items:center;font-size:12px">
                <span style="color:#235BC6;font-weight:650">离线识别与翻译中</span>
                <span class="tnum" style="color:#235BC6;font-weight:650">68% · 28:40 / 42:18</span>
              </div>
              <div style="height:4px;border-radius:4px;background:#E9EEF7;margin-top:6px;overflow:hidden">
                <div style="width:68%;height:4px;background:#235FD0;border-radius:4px"></div>
              </div>
              <div style="font-size:11.5px;color:#536179;margin-top:5px">输出目标：.bilingual.srt + .zh-CN.srt（独立 .partial 写入）</div>
            </div>
            <div class="rec-foot">
              <span style="font-size:12.5px;font-weight:600;color:#235BC6">查看详情</span>
              <div class="btn soft" style="height:32px;font-size:12px">暂停生成</div>
            </div>
          </div>

          <!-- Card 2: Preempted by active recording (ResourceArbiter) -->
          <div class="rec-card">
            <div style="display:flex;align-items:center;gap:11px">
              <div style="width:68px;height:42px;border-radius:8px;overflow:hidden;position:relative;flex:none">{scene_bg("en_dev")}</div>
              <div style="flex:1;min-width:0">
                <div style="font-size:14px;font-weight:700;color:#11141C">DevAlex · 60fps Engine</div>
                <div class="tnum" style="font-size:11.5px;color:#536179;margin-top:2px">已保存 · 01:12:05 · 3.14 GB · MP4 完好</div>
              </div>
              {icon("more", 17, "#536179")}
            </div>
            <div>
              <div style="display:flex;align-items:center;gap:8px">
                <span class="badge warn">已让渡 · 等待录制结束</span>
                <span class="tnum" style="font-size:11.5px;color:#7A5200;font-weight:600">检查点 24:10</span>
              </div>
              <div style="font-size:11.5px;color:#536179;margin-top:6px;line-height:1.45">
                新直播录制启动已立即抢占资源（录制零等待）；分段检查点已落盘，录制结束后核验成片续跑、不重复计费。
              </div>
            </div>
            <div class="rec-foot">
              <span style="font-size:12.5px;font-weight:600;color:#235BC6">查看详情</span>
              <div class="btn" style="height:32px;font-size:12px">取消任务</div>
            </div>
          </div>

          <!-- Card 3: Completed / Atomic Multi-File Commit (ZERO fake <0.2s claim!) -->
          <div class="rec-card">
            <div style="display:flex;align-items:center;gap:11px">
              <div style="width:68px;height:42px;border-radius:8px;overflow:hidden;position:relative;flex:none">{scene_bg("kr_vertical")}</div>
              <div style="flex:1;min-width:0">
                <div style="font-size:14px;font-weight:700;color:#11141C">하루Haru · 서울 야경 산책</div>
                <div class="tnum" style="font-size:11.5px;color:#536179;margin-top:2px">已保存 · 00:26:40 · 1.05 GB · MP4 完好</div>
              </div>
              {icon("more", 17, "#536179")}
            </div>
            <div>
              <div style="display:flex;align-items:center;gap:8px">
                <span class="badge">已生成双语字幕</span>
                <span class="tnum" style="font-size:11.5px;color:#536179">共 386 条 · 逐文件原子提交通过</span>
              </div>
              <div style="font-size:11.5px;color:#536179;margin-top:6px;line-height:1.45">
                已导出 <code style="color:#235BC6">.bilingual.srt</code> 与 <code style="color:#235BC6">.zh-CN.srt</code>（通过 6 项时间轴完整性校验，单调递增时间序无误）。
              </div>
            </div>
            <div class="rec-foot">
              <span style="font-size:12.5px;font-weight:600;color:#235BC6">分享字幕</span>
              <div class="btn soft" style="height:32px;font-size:12px">打开文件夹</div>
            </div>
          </div>

          <!-- Card 4: Failed with intact MP4 + Primary Retry -->
          <div class="rec-card">
            <div style="display:flex;align-items:center;gap:11px">
              <div style="width:68px;height:42px;border-radius:8px;overflow:hidden;position:relative;flex:none">{scene_bg("mountain")}</div>
              <div style="flex:1;min-width:0">
                <div style="font-size:14px;font-weight:700;color:#11141C">耳朵电台 · 城市音乐会</div>
                <div class="tnum" style="font-size:11.5px;color:#536179;margin-top:2px">已保存 · 00:54:12 · 2.20 GB · 原录播视频完好无损</div>
              </div>
              {icon("more", 17, "#536179")}
            </div>
            <div>
              <div style="display:flex;align-items:center;gap:8px">
                <span class="badge red">字幕生成失败</span>
                <span style="font-size:11.5px;color:#B82838;font-weight:600">云端接口超时（分段 4/6）</span>
              </div>
              <div style="font-size:11.5px;color:#536179;margin-top:6px;line-height:1.45">
                成片状态与字幕任务分表独立存储（翻译异常致录制失败 = 0）；重试将从已完成检查点续跑或切换离线引擎。
              </div>
            </div>
            <div class="rec-foot">
              <span style="font-size:12.5px;font-weight:600;color:#235BC6">查看原因</span>
              <div class="btn primary" style="height:32px;font-size:12px">重试</div>
            </div>
          </div>
        </div>
      </div>
    </div>
    '''

    body = f'''
    {tv_section}
    {rec_section}
    '''

    html = wrap_sheet(
        title="Android TV 远场双语字幕 · D-Pad 菜单 · 录播双语 .srt 后处理",
        subtitle="TV 过扫描安全区与全屏唯一实白焦点框铁律 · 录制中心成片解耦后处理、运行中抢占检查点与多文件原子提交",
        code="SHEET 06 / 06",
        meta_right="PureLive Studio (astra-6.3-max)<br/>v1.1 终审设计稿 · 2× HiDPI",
        body_html=body,
        dark_board=False,
        extra_css=extra_css,
    )
    render_sheet("sheet_06", html, BRAIN_DIR / "translate_sheet_06_tv_recording.png", 1680, 1325)


if __name__ == "__main__":
    build_sheet_04()
    build_sheet_05()
    build_sheet_06()

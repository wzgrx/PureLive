# -*- coding: utf-8 -*-
from studio_core import (
    BRAIN_DIR, icon, scene_bg, sysbar_html, wrap_sheet, render_sheet
)

def build_sheet_01():
    extra_css = """
    .s1-grid {
      display: grid;
      grid-template-columns: 393px 1fr 485px;
      gap: 24px;
      align-items: start;
    }
    .phone { width: 393px; height: 852px; display: flex; flex-direction: column; }
    .room-top {
      height: 54px; padding: 0 12px; display: flex; align-items: center; gap: 10px;
      background: #0F1116;
    }
    .avatar {
      width: 34px; height: 34px; border-radius: 50%; flex: none;
      display: flex; align-items: center; justify-content: center;
      font-weight: 700; font-size: 13px; color: #FFFFFF;
    }
    .follow-pill {
      display: inline-flex; align-items: center; gap: 5px;
      padding: 6px 12px; border-radius: 999px; font-size: 12px; font-weight: 600;
      background: #203457; color: #93BAFF;
    }
    .video-16x9 {
      width: 393px; height: 221px; position: relative; overflow: hidden; background: #000;
    }
    .vid-top-actions {
      position: absolute; top: 10px; right: 12px; display: flex; gap: 14px; z-index: 3;
    }
    .vid-bottom-bar {
      position: absolute; left: 0; right: 0; bottom: 0; height: 48px;
      background: linear-gradient(180deg, rgba(3,8,18,0) 0%, rgba(3,8,18,0.88) 100%);
      display: flex; align-items: center; padding: 0 12px; gap: 12px; z-index: 3;
    }
    .qual-pill {
      display: inline-flex; align-items: center; gap: 4px;
      height: 28px; padding: 0 10px; border-radius: 9px;
      background: rgba(8, 21, 36, 0.72); border: 1px solid rgba(255,255,255,0.22);
      color: #F2F4F8; font-size: 12px; font-weight: 550; white-space: nowrap;
    }
    .chat-tabs {
      height: 44px; padding: 0 16px; display: flex; align-items: center; gap: 20px;
      border-bottom: 1px solid #232836; background: #0F1116;
    }
    .chat-tab {
      font-size: 13.5px; font-weight: 600; color: #8D99AE; position: relative; height: 44px;
      display: flex; align-items: center;
    }
    .chat-tab.on { color: #93BAFF; }
    .chat-tab.on::after {
      content: ""; position: absolute; left: 0; right: 0; bottom: 0; height: 3px;
      background: #5B93F5; border-radius: 3px 3px 0 0;
    }
    .chat-body {
      flex: 1; padding: 12px 14px; display: flex; flex-direction: column; gap: 10px;
      background: #0F1116; overflow: hidden; font-size: 13px; line-height: 1.48;
    }
    .chat-lv { font-size: 11px; font-weight: 600; color: #7BA9F7; margin-right: 4px; }
    .chat-badge {
      display: inline-block; font-size: 10.5px; font-weight: 600; padding: 1px 6px;
      border-radius: 6px; margin-right: 5px;
    }
    .chat-input-bar {
      height: 60px; padding: 10px 14px; border-top: 1px solid #1E2330;
      display: flex; align-items: center; gap: 10px; background: #0F1116;
    }
    .chat-input {
      flex: 1; height: 40px; border-radius: 20px; border: 1px solid #2B303D;
      background: #161922; padding: 0 14px; display: flex; align-items: center; gap: 8px;
      color: #8D99AE; font-size: 12.5px;
    }
    .send-btn {
      width: 40px; height: 40px; border-radius: 50%; background: #235BC6;
      display: flex; align-items: center; justify-content: center; flex: none;
    }
    .danmaku-float {
      position: absolute; font-size: 13.5px; font-weight: 600; color: #FFFFFF;
      text-shadow: 0 1px 3px rgba(0,0,0,0.92), 0 0 2px #000;
      white-space: nowrap; z-index: 2;
    }
    .lock-fab {
      position: absolute; right: 14px; top: 50%; transform: translateY(-50%);
      width: 40px; height: 40px; border-radius: 50%;
      background: rgba(8, 21, 36, 0.66); border: 1px solid rgba(255,255,255,0.22);
      display: flex; align-items: center; justify-content: center; z-index: 4;
    }
    .state-card {
      background: #141824; border: 1px solid #262E40; border-radius: 14px;
      padding: 14px 16px; display: flex; flex-direction: column; gap: 10px;
    }
    .state-row {
      display: grid; grid-template-columns: 112px 1fr; gap: 12px; align-items: center;
      padding: 10px 12px; border-radius: 11px; background: #101520; border: 1px solid #22293A;
    }
    .vert-wrap {
      display: flex; align-items: flex-start; gap: 10px;
    }
    .ruler-col {
      width: 82px; height: 852px; position: relative; font-size: 10.5px;
      color: #93BAFF; font-variant-numeric: tabular-nums;
    }
    .ruler-seg {
      position: absolute; left: 0; right: 0; border-left: 2px solid #5B93F5;
      padding-left: 6px; display: flex; flex-direction: column; justify-content: center;
    }
    .ruler-seg::before, .ruler-seg::after {
      content: ""; position: absolute; left: -4px; width: 6px; height: 1px; background: #5B93F5;
    }
    .ruler-seg::before { top: 0; }
    .ruler-seg::after { bottom: 0; }
    """

    # Panel 1: Portrait Normal (393x852)
    panel1 = f'''
    <div>
      <div class="panel-caption">
        <span class="lbl">① 手机竖屏普通 · 日语游戏（定稿）</span>
        <span class="tag" style="white-space:nowrap">393×852 · 底栏 0 新增钮</span>
      </div>
      <div class="device-frame dark phone">
        {sysbar_html(True, "21:18")}
        <div class="room-top">
          {icon("back", 20, "#F2F4F8")}
          <div class="avatar" style="background:linear-gradient(135deg,#5B93F5,#8C62F5)">ミ</div>
          <div style="flex:1;min-width:0">
            <div style="font-size:13.5px;font-weight:600;color:#F2F4F8;white-space:nowrap;overflow:hidden;text-overflow:ellipsis">夜のゲーム雑談 · ランク戦</div>
            <div style="font-size:11px;color:#A6B0C3">星空ミオ · YouTube Live</div>
          </div>
          <div class="follow-pill">{icon("heartFill", 13, "#93BAFF")} 已关注</div>
          {icon("grid4", 20, "#F2F4F8")}
        </div>

        <div class="video-16x9">
          {scene_bg("jp_vtuber")}
          <div class="danmaku-float" style="top:18px;left:18px">ナイスプレイ！！</div>
          <div class="danmaku-float" style="top:42px;right:96px;color:#F8CF73">差点就翻盘了草</div>
          <div class="vid-top-actions">
            {icon("audioOnly", 19, "#FFFFFF")}
            {icon("cast", 19, "#FFFFFF")}
            {icon("pip", 19, "#FFFFFF")}
          </div>

          <!-- Committed Bilingual Caption (~72px real height, never squashed to 64px) -->
          <div style="position:absolute;left:10px;right:10px;bottom:52px;z-index:3">
            <div class="cap-overlay">
              <div class="cap-zh">这波团战打得太极限了，差点就被翻盘！</div>
              <div class="cap-src">今の集団戦めちゃくちゃギリギリだった、危なかった！</div>
            </div>
          </div>

          <!-- Bottom bar: ZERO added persistent translate button -->
          <div class="vid-bottom-bar">
            {icon("pause", 20, "#FFFFFF")}
            {icon("refresh", 20, "#FFFFFF")}
            {icon("danmakuOn", 21, "#FFFFFF")}
            {icon("danmakuSettings", 21, "#FFFFFF")}
            <div style="flex:1"></div>
            <div class="qual-pill">原画 1080P60 {icon("chevronDown", 13, "#FFFFFF")}</div>
            {icon("fullscreen", 19, "#FFFFFF")}
          </div>
        </div>

        <div class="chat-tabs">
          <div class="chat-tab on">弹幕列表</div>
          <div class="chat-tab">醒目留言</div>
          <div style="flex:1"></div>
          {icon("settings", 18, "#A6B0C3")}
        </div>

        <div class="chat-body">
          <div style="align-self:center;font-size:11px;padding:3px 10px;border-radius:999px;background:#1E2330;color:#A6B0C3">已连接弹幕服务器 · 实时翻译运行中（日→中）</div>
          <div><span class="chat-lv">Lv.28</span><span style="color:#85E0A3;font-weight:600">Haruto</span>：<span style="color:#F2F4F8">今のウルト完璧すぎた！</span></div>
          <div><span class="chat-lv">Lv.19</span><span style="color:#93BAFF;font-weight:600">夜行猫</span>：<span style="color:#F2F4F8">这大招开得太果断了</span></div>
          <div><span class="chat-badge" style="background:#203457;color:#93BAFF">星尘 14</span><span style="color:#F8CF73;font-weight:600">Yuki_09</span>：<span style="color:#F2F4F8">心臓バクバクしてるｗ</span></div>
          <div><span class="chat-lv">Lv.32</span><span style="color:#B99CFF;font-weight:600">青柠苏打</span>：<span style="color:#F2F4F8">字幕延迟好低，几乎同步了</span></div>
          <div><span class="chat-badge" style="background:#2E2142;color:#D6B4FF">常驻 9</span><span style="color:#F2F4F8;font-weight:600">Renji</span>：<span style="color:#F2F4F8">次ラストマッチかな？</span></div>
          <div><span class="chat-lv">Lv.22</span><span style="color:#7FD4E6;font-weight:600">小山羊</span>：<span style="color:#F2F4F8">明天还有歌回吗？</span></div>
          <div><span class="chat-lv">Lv.41</span><span style="color:#FFA8B0;font-weight:600">MioFan</span>：<span style="color:#F2F4F8">GG!! ナイスファイト！</span></div>
          <div style="margin-top:auto;padding:8px 10px;border-radius:10px;background:#161922;border:1px solid #262C3B;font-size:11.5px;color:#A6B0C3;display:flex;align-items:center;gap:8px">
            {icon("cc", 16, "#93BAFF", True)}
            <span>竖屏底栏 0 新增钮 · 经右上角「更多」进入实时字幕与翻译</span>
          </div>
        </div>

        <div class="chat-input-bar">
          <div class="chat-input">{icon("star", 16, "#8D99AE")} 发送本地弹幕，仅自己可见</div>
          <div class="send-btn">{icon("send", 17, "#FFFFFF")}</div>
        </div>
      </div>
    </div>
    '''

    # Panel 2 (Middle Column): Landscape Fullscreen (720x340) + 3-State Caption Progression
    panel2 = f'''
    <div style="display:flex;flex-direction:column;gap:18px">
      <div>
        <div class="panel-caption">
          <span class="lbl">② 手机横屏全屏 · 英语直播（稳定预览 + 弱化草稿尾）</span>
          <span class="tag">780×360 比例 · 单枚 CC 图标 · 避让右侧锁屏 72px</span>
        </div>
        <div class="device-frame dark" style="width:100%;height:348px;background:#000">
          {scene_bg("en_dev")}
          <!-- Top overlay bar: NO hardcoded top-left status pill -->
          <div style="position:absolute;top:0;left:0;right:0;height:52px;padding:0 16px;
               background:linear-gradient(180deg,rgba(3,8,18,0.82) 0%,rgba(3,8,18,0) 100%);
               display:flex;align-items:center;gap:12px;z-index:3">
            {icon("back", 20, "#FFFFFF")}
            <span style="font-size:14px;font-weight:600;color:#FFFFFF">Building a 60fps Engine · DevAlex</span>
            <div style="padding:3px 9px;border-radius:8px;background:rgba(8,21,36,0.68);border:1px solid rgba(255,255,255,0.16);font-size:11.5px;color:#E2E8F0" class="tnum">21:18 · 2.4 MB/s</div>
            <div style="flex:1"></div>
            <div style="display:flex;gap:16px">
              {icon("audioOnly", 20, "#FFFFFF")}
              {icon("cast", 20, "#FFFFFF")}
              {icon("pip", 20, "#FFFFFF")}
              {icon("grid4", 20, "#FFFFFF")}
            </div>
          </div>

          <div class="danmaku-float" style="top:64px;left:120px">Frame time dropped to 4ms!</div>
          <div class="danmaku-float" style="top:96px;right:110px;color:#93BAFF">这性能调优太丝滑了</div>

          <!-- Right lock button (cleared by >=72px) -->
          <div class="lock-fab">{icon("lock", 18, "#FFFFFF")}</div>

          <!-- Stabilized + Draft tail caption, safely cleared from right lock button (>=72px) -->
          <div style="position:absolute;left:56px;right:78px;bottom:62px;z-index:3">
            <div class="cap-overlay" style="max-width:560px">
              <div class="cap-zh cap-stab-zh">我们把单帧渲染耗时压到了 4 毫秒，通过将合批移到……</div>
              <div class="cap-src">We just cut frame time down to 4 milliseconds <span class="cap-draft-tail">by moving the batching...</span></div>
            </div>
          </div>

          <!-- Bottom bar: ONLY single CC icon (no redundant long mode pill!) -->
          <div style="position:absolute;left:0;right:0;bottom:0;height:54px;padding:0 16px;
               background:linear-gradient(180deg,rgba(3,8,18,0) 0%,rgba(3,8,18,0.92) 100%);
               display:flex;align-items:center;gap:14px;z-index:3">
            {icon("pause", 21, "#FFFFFF")}
            {icon("refresh", 20, "#FFFFFF")}
            {icon("danmakuOn", 22, "#FFFFFF")}
            {icon("danmakuSettings", 22, "#FFFFFF")}
            <div style="width:36px;height:36px;border-radius:10px;background:rgba(32,52,87,0.72);display:flex;align-items:center;justify-content:center;border:1px solid rgba(147,186,255,0.45)">
              {icon("cc", 22, "#93BAFF", True, "#254573")}
            </div>
            <div style="flex:1;height:34px;max-width:210px;border-radius:999px;background:rgba(18,24,36,0.72);border:1px solid rgba(255,255,255,0.2);padding:0 12px;display:flex;align-items:center;gap:7px;font-size:12px;color:#CBD5E1">
              {icon("star", 14, "#CBD5E1")}
              <span style="flex:1">发本地弹幕</span>
              {icon("send", 14, "#FFFFFF")}
            </div>
            <div style="flex:1"></div>
            {icon("volume", 20, "#FFFFFF")}
            <div class="qual-pill">原画 1080P60 · 线路 1 {icon("chevronDown", 13, "#FFFFFF")}</div>
            {icon("exitFullscreen", 20, "#FFFFFF")}
          </div>
        </div>
      </div>

      <!-- 3-State Progressive Caption Identity Card (Same Korean sentence, zero cross-utterance mixing) -->
      <div class="state-card">
        <div style="display:flex;align-items:center;justify-content:space-between">
          <div style="display:flex;align-items:center;gap:8px">
            {icon("cc", 18, "#93BAFF", True)}
            <span style="font-size:13.5px;font-weight:700;color:#F2F4F8">双语字幕三态演进（CaptionIdentity · 同句渐进防闪烁）</span>
          </div>
          <span class="badge" style="background:#203457;color:#93BAFF">每句预览修订 ≤ 2 次 · 绝不借用上句译文</span>
        </div>

        <div class="state-row">
          <div>
            <span class="badge neutral" style="background:#1E2330;color:#A6B0C3">1 · draft</span>
            <div style="font-size:11px;color:#8D99AE;margin-top:4px">草稿识别中<br/>译文位留空</div>
          </div>
          <div>
            <div class="cap-overlay" style="text-align:left;max-width:none;margin:0;padding:7px 12px">
              <div class="cap-src" style="color:rgba(212,223,238,0.68);margin:0">오늘 방송에 와 주셔서…</div>
            </div>
            <div style="font-size:11px;color:#8D99AE;margin-top:5px">新 utteranceId 进入草稿时译文位为空，不消耗预览修订预算</div>
          </div>
        </div>

        <div class="state-row">
          <div>
            <span class="badge" style="background:#203457;color:#93BAFF">2 · stabilized</span>
            <div style="font-size:11px;color:#8D99AE;margin-top:4px">稳定前缀译文<br/>柔和交叉淡入</div>
          </div>
          <div>
            <div class="cap-overlay" style="text-align:left;max-width:none;margin:0;padding:7px 12px">
              <div class="cap-zh cap-stab-zh">感谢大家来看今天的直播……</div>
              <div class="cap-src">오늘 방송에 와 주셔서 <span class="cap-draft-tail">감사…</span></div>
            </div>
            <div style="font-size:11px;color:#8D99AE;margin-top:5px">首次稳定预览计 0 次修订；前缀显著增长后再修订 ≤ 2 次（120ms 过渡）</div>
          </div>
        </div>

        <div class="state-row">
          <div>
            <span class="badge" style="background:#1E3A5F;color:#C8DEFF">3 · committed</span>
            <div style="font-size:11px;color:#8D99AE;margin-top:4px">句末定稿锁定<br/>幂等写入记录</div>
          </div>
          <div>
            <div class="cap-overlay" style="text-align:left;max-width:none;margin:0;padding:7px 12px">
              <div class="cap-zh">感谢大家来看今天的直播！</div>
              <div class="cap-src">오늘 방송에 와 주셔서 감사합니다!</div>
            </div>
            <div style="font-size:11px;color:#8D99AE;margin-top:5px">Provider 原生 final 直接定稿；无 mediaEndUs 时 4.5s 兜底淡出（暂停冻结）</div>
          </div>
        </div>

        <div style="display:flex;align-items:center;justify-content:space-between;padding:8px 10px;border-radius:10px;background:#161922;border:1px solid #262E40;font-size:11.5px;color:#BDC8DB">
          <span><strong style="color:#93BAFF">四层静音幻觉门控</strong>：能量门控 → Silero/原生 VAD → 置信度判定 → 异常重复过滤</span>
          <span class="tnum" style="color:#93BAFF;font-weight:600">30min 纯静音 0 误定稿</span>
        </div>
      </div>
    </div>
    '''

    # Panel 3: Douyin Vertical Fullscreen (393x852) + External Measured Geometry Ruler
    panel3 = f'''
    <div>
      <div class="panel-caption">
        <span class="lbl">③ 抖音竖屏全屏 · 韩语实测几何避让</span>
        <span class="tag">LiveState.vertical · bottom ≥ 152px</span>
      </div>
      <div class="vert-wrap">
        <div class="device-frame dark phone" style="background:#000">
          {scene_bg("kr_vertical")}
          <!-- Top bar (0~54px) -->
          <div style="position:absolute;top:0;left:0;right:0;height:54px;padding:0 14px;
               background:linear-gradient(180deg,rgba(3,8,18,0.78) 0%,rgba(3,8,18,0) 100%);
               display:flex;align-items:center;gap:10px;z-index:3">
            {icon("back", 20, "#FFFFFF")}
            <span style="font-size:14px;font-weight:600;color:#FFFFFF;flex:1">서울 야경 산책</span>
            <div style="display:flex;gap:14px">
              {icon("audioOnly", 19, "#FFFFFF")}
              {icon("cast", 19, "#FFFFFF")}
              {icon("pip", 19, "#FFFFFF")}
              {icon("grid4", 19, "#FFFFFF")}
            </div>
          </div>

          <!-- Floating Danmaku strictly within y=54..624 reserve -->
          <div class="danmaku-float" style="top:138px;left:98px">首尔的晚霞好治愈</div>
          <div class="danmaku-float" style="top:186px;right:48px;color:#F8CF73">남산타워 보인다!!</div>

          <!-- Subtle dashed danmaku reserve boundary indicator inside safe preview -->
          <div style="position:absolute;left:12px;right:12px;top:622px;border-top:1px dashed rgba(147,186,255,0.45);z-index:2"></div>

          <!-- Right lock button (y~430) -->
          <div class="lock-fab" style="top:446px">{icon("lock", 18, "#FFFFFF")}</div>

          <!-- LiveCaptionOverlay: y≈628..700 (height ~72px, 8px clear gap above streamer bar!) -->
          <div style="position:absolute;left:12px;right:12px;bottom:152px;z-index:4">
            <div class="cap-overlay" style="max-width:100%">
              <div class="cap-zh">感谢大家来看今天的直播！</div>
              <div class="cap-src">오늘 방송에 와 주셔서 감사합니다!</div>
            </div>
          </div>

          <!-- Bottom gradient backdrop for streamer bar & controls -->
          <div style="position:absolute;left:0;right:0;bottom:0;height:150px;
               background:linear-gradient(180deg,rgba(3,8,18,0) 0%,rgba(3,8,18,0.82) 38%,rgba(3,8,18,0.95) 100%);z-index:2"></div>

          <!-- Streamer bar (bottom: 76px, y=708..776) -->
          <div style="position:absolute;left:14px;right:14px;bottom:76px;height:68px;
               display:flex;align-items:center;gap:10px;z-index:3">
            <div class="avatar" style="width:40px;height:40px;background:linear-gradient(135deg,#F2994A,#EB5757);border:1.5px solid rgba(255,255,255,0.5)">하</div>
            <div style="flex:1;min-width:0">
              <div style="font-size:14.5px;font-weight:700;color:#FFFFFF">하루Haru</div>
              <div style="font-size:11.5px;color:#CBD5E1">서울 야경 산책 · SOOP</div>
            </div>
            <div style="height:36px;padding:0 16px;border-radius:12px;background:#235BC6;color:#FFFFFF;font-size:13px;font-weight:600;display:flex;align-items:center;gap:6px">
              {icon("heart", 15, "#FFFFFF")} 关注
            </div>
          </div>

          <!-- Bottom controls (y=796..852, 56px): ZERO added persistent translate button -->
          <div style="position:absolute;left:0;right:0;bottom:0;height:56px;padding:0 14px;
               display:flex;align-items:center;gap:14px;z-index:3">
            {icon("pause", 20, "#FFFFFF")}
            {icon("refresh", 20, "#FFFFFF")}
            {icon("danmakuOn", 21, "#FFFFFF")}
            {icon("danmakuSettings", 21, "#FFFFFF")}
            <div style="flex:1"></div>
            <div class="qual-pill">原画 1080P60 {icon("chevronDown", 13, "#FFFFFF")}</div>
            {icon("exitFullscreen", 20, "#FFFFFF")}
          </div>
        </div>

        <!-- Measured Geometry Ruler outside phone bezel -->
        <div class="ruler-col">
          <div class="ruler-seg" style="top:0;height:54px;border-color:#64748B;color:#94A3B8">
            <span>0–54px</span><span>顶栏区</span>
          </div>
          <div class="ruler-seg" style="top:58px;height:564px;border-color:#475569;color:#94A3B8">
            <span style="font-weight:600;color:#CBD5E1">54–624px</span>
            <span>主画面与<br/>弹幕保留区</span>
            <span style="margin-top:6px;font-size:10px;color:#93BAFF">共享禁区<br/>弹幕不越界</span>
          </div>
          <div class="ruler-seg" style="top:628px;height:72px;border-color:#5B93F5;color:#93BAFF">
            <span style="font-weight:700">628–700</span>
            <span>双语字幕<br/>~72px</span>
          </div>
          <div class="ruler-seg" style="top:700px;height:8px;border-color:#F8CF73;color:#F8CF73;padding-left:6px">
            <span style="font-size:9.5px;white-space:nowrap">8px 净空</span>
          </div>
          <div class="ruler-seg" style="top:708px;height:68px;border-color:#94A3B8;color:#CBD5E1">
            <span>708–776</span><span>主播关注条</span>
          </div>
          <div class="ruler-seg" style="top:796px;height:56px;border-color:#64748B;color:#94A3B8">
            <span>796–852</span><span>底栏 56px</span>
          </div>
        </div>
      </div>
    </div>
    '''

    body = f'''
    <div class="s1-grid">
      {panel1}
      {panel2}
      {panel3}
    </div>
    <div class="spec-footer">
      <span><strong>架构与视觉红线校验：</strong>手机竖屏与抖音竖屏底栏 0 新增常驻钮 · 横屏按宽度预算仅放单枚 CC 图标（无长模式胶囊/无左上角硬编码胶囊）· 抖音竖屏全程强制 <code class="tnum">bottomInset = max(152, measured+8)</code></span>
      <span>对齐基线：after_LivePlay--androidDark / land / vertical · AstraIcons Style A</span>
    </div>
    '''

    html = wrap_sheet(
        title="手机直播间全形态与双语字幕三态",
        subtitle="竖屏普通（日→中定稿） · 横屏全屏（英→中稳定预览） · 抖音竖屏全屏（韩→中安全区实测避让） · CaptionIdentity 三态演进",
        code="SHEET 01 / 06",
        meta_right="PureLive Studio (astra-6.3-max)<br/>v1.1 终审设计稿 · 2× HiDPI",
        body_html=body,
        dark_board=True,
        extra_css=extra_css,
    )
    render_sheet("sheet_01", html, BRAIN_DIR / "translate_sheet_01_mobile_rooms.png", 1740, 1088)


def build_sheet_02():
    extra_css = """
    .s2-grid {
      display: grid;
      grid-template-columns: repeat(3, 1fr);
      gap: 24px;
      align-items: start;
    }
    .sheet-phone {
      width: 100%; height: 826px; display: flex; flex-direction: column;
      background: #0F1116; position: relative;
    }
    .sheet-panel {
      flex: 1; background: #161922; border-radius: 24px 24px 0 0;
      border-top: 1px solid #2B303D; padding: 10px 14px 14px;
      display: flex; flex-direction: column; gap: 10px;
    }
    .drag-handle {
      width: 35px; height: 4px; border-radius: 8px; background: #363E50;
      margin: 0 auto 2px;
    }
    .stepper {
      display: inline-flex; align-items: center; gap: 6px;
    }
    .step-btn {
      height: 28px; padding: 0 9px; border-radius: 8px; background: #1E2330;
      color: #F2F4F8; font-size: 12px; font-weight: 600; display: inline-flex; align-items: center;
      border: 1px solid #2B303D;
    }
    .tr-item {
      display: grid; grid-template-columns: auto 1fr; gap: 10px; padding: 10px 12px;
      border-bottom: 1px solid #222736; align-items: start;
    }
    .tr-time {
      font-size: 11px; color: #7C8AA3; font-variant-numeric: tabular-nums;
      padding-top: 2px; white-space: nowrap;
    }
    .tr-zh { font-size: 13px; font-weight: 550; color: #F2F4F8; line-height: 1.4; }
    .tr-src { font-size: 11.5px; color: #96A3B8; line-height: 1.38; margin-top: 2px; }
    .chat-trans-note {
      margin-top: 4px; padding-left: 10px; border-left: 2px solid #2B303D;
      display: flex; align-items: baseline; gap: 6px; font-size: 12px; color: #A6B0C3; line-height: 1.42;
    }
    .trans-tag {
      font-size: 10px; font-weight: 700; padding: 0 5px; border-radius: 4px;
      background: #203457; color: #93BAFF; flex: none;
    }
    .sc-card {
      background: linear-gradient(135deg, rgba(35,91,198,0.22), rgba(32,52,87,0.42));
      border: 1px solid rgba(147,186,255,0.34); border-radius: 12px; padding: 10px 12px;
    }
    .sc-card.gold {
      background: linear-gradient(135deg, rgba(184,122,20,0.20), rgba(48,38,24,0.45));
      border-color: rgba(248,207,115,0.34);
    }
    .popover-menu {
      position: absolute; top: 82px; right: 14px; width: 248px;
      background: #1E2330; border: 1px solid #323A4D; border-radius: 13px;
      padding: 6px; box-shadow: 0 12px 28px rgba(0,0,0,0.48); z-index: 6;
    }
    .pop-item {
      padding: 8px 10px; border-radius: 8px; font-size: 12px; color: #F2F4F8;
      display: flex; align-items: center; gap: 8px;
    }
    """

    # Col 1: TranslateControlSheet (ON + OFF comparison)
    col1 = f'''
    <div>
      <div class="panel-caption">
        <span class="lbl">① 实时翻译控制抽屉（TranslateControlSheet）</span>
        <span class="tag">能力矩阵灰置 + 偏移正负契约 + 默认关对照</span>
      </div>
      <div class="device-frame dark sheet-phone">
        {sysbar_html(True, "21:20")}
        <!-- Dimmed top room strip -->
        <div style="height:52px;position:relative;overflow:hidden;opacity:0.45">
          {scene_bg("jp_vtuber")}
        </div>
        <div class="sheet-panel">
          <div class="drag-handle"></div>
          <div style="display:flex;align-items:center;gap:8px;padding:0 2px">
            <span style="font-size:15.5px;font-weight:700;color:#F2F4F8">实时字幕与翻译</span>
            <span class="badge">本机离线</span>
            <div style="flex:1"></div>
            {icon("close", 19, "#A6B0C3")}
          </div>

          <!-- Card 1: Master switch & source -->
          <div class="studio-card">
            <div class="studio-row" style="min-height:46px;padding:8px 12px">
              <div class="row-text">
                <div class="row-title">实时翻译</div>
                <div class="row-sub">会话总闸 · 关闭后零音频订阅与零外发</div>
              </div>
              <div class="sw on"></div>
            </div>
            <div class="studio-row" style="min-height:44px;padding:8px 12px">
              <div class="row-text"><div class="row-title">输入来源</div></div>
              <span style="font-size:12px;color:#93BAFF;font-weight:550">自动（优先已有字幕）</span>
              {icon("chevron", 15, "#A6B0C3")}
            </div>
            <div class="studio-row" style="min-height:44px;padding:8px 12px">
              <div class="row-text"><div class="row-title">目标语言</div></div>
              <span style="font-size:12px;color:#A6B0C3">自动检测 → 简体中文</span>
              {icon("chevron", 15, "#A6B0C3")}
            </div>
          </div>

          <!-- Card 2: Overlay & Offset -->
          <div class="studio-card" style="padding:10px 12px;display:flex;flex-direction:column;gap:9px">
            <div style="display:flex;justify-content:space-between;align-items:center">
              <span class="row-title">显示方式</span>
              <span style="font-size:10.5px;color:#8D99AE">仅原文：端到端直译源不可用</span>
            </div>
            <div class="seg">
              <div class="seg-item on">双语</div>
              <div class="seg-item">仅译文</div>
              <div class="seg-item disabled">仅原文</div>
            </div>
            <div style="border-top:1px solid #2B303D;padding-top:9px;display:flex;align-items:center;justify-content:space-between">
              <div>
                <div class="row-title">字幕偏移</div>
                <div class="row-sub" style="font-size:10.5px">+0.1s 晚显示 · 语音负偏移不早于生成时刻</div>
              </div>
              <div class="stepper">
                <span class="step-btn tnum">-0.1s</span>
                <span class="tnum" style="font-size:12.5px;font-weight:700;color:#93BAFF;min-width:48px;text-align:center">+0.0 秒</span>
                <span class="step-btn tnum">+0.1s</span>
              </div>
            </div>
            <div style="border-top:1px solid #2B303D;padding-top:8px;display:flex;align-items:center;justify-content:space-between">
              <span class="row-title">调整字幕位置</span>
              <span style="font-size:12px;color:#93BAFF;display:flex;align-items:center;gap:4px">进入调整 {icon("chevron", 15, "#93BAFF")}</span>
            </div>
          </div>

          <!-- Card 3: Chat/SC switches -->
          <div class="studio-card">
            <div class="studio-row" style="min-height:46px;padding:8px 12px">
              <div class="row-text">
                <div class="row-title">翻译醒目留言</div>
                <div class="row-sub">开启实时翻译后，优先翻译醒目留言</div>
              </div>
              <div class="sw on"></div>
            </div>
            <div class="studio-row" style="min-height:46px;padding:8px 12px">
              <div class="row-text">
                <div class="row-title">翻译普通聊天</div>
                <div class="row-sub">仅翻译聊天区可见消息，不改变飘屏弹幕</div>
              </div>
              <div class="sw"></div>
            </div>
          </div>

          <!-- Card 4: Entries + OFF state comparison strip -->
          <div class="studio-card">
            <div class="studio-row" style="min-height:42px;padding:7px 12px">
              {icon("transcript", 18, "#93BAFF")}
              <div class="row-text"><div class="row-title">字幕记录</div></div>
              <span class="tnum" style="font-size:12px;color:#A6B0C3">已记录 42 条</span>
              {icon("chevron", 15, "#A6B0C3")}
            </div>
            <div class="studio-row" style="min-height:42px;padding:7px 12px">
              {icon("glossary", 18, "#93BAFF")}
              <div class="row-text"><div class="row-title">术语表</div></div>
              <span class="tnum" style="font-size:12px;color:#A6B0C3">本房生效 12 条</span>
              {icon("chevron", 15, "#A6B0C3")}
            </div>
            <div class="studio-row" style="min-height:42px;padding:7px 12px">
              {icon("settings", 18, "#93BAFF")}
              <div class="row-text"><div class="row-title">实时字幕与翻译设置</div></div>
              {icon("chevron", 15, "#A6B0C3")}
            </div>
          </div>

          <!-- Compact OFF-state R2 callout -->
          <div style="padding:7px 10px;border-radius:10px;background:#111520;border:1px solid #262C3C;display:flex;align-items:center;justify-content:space-between;font-size:11px;color:#A6B0C3">
            <span><strong style="color:#F2F4F8">关闭态 (默认 OFF)</strong>：SC 偏好不外发 · 0 连接 · 0 ONNX</span>
            <div class="sw" style="transform:scale(0.8)"></div>
          </div>
        </div>
      </div>
    </div>
    '''

    # Col 2: Transcript Drawer
    col2 = f'''
    <div>
      <div class="panel-caption">
        <span class="lbl">② 字幕记录抽屉（Transcript）</span>
        <span class="tag">2,000 条 / 8 MiB 有界 · 精简顶栏 + 自适应时间列</span>
      </div>
      <div class="device-frame dark sheet-phone">
        {sysbar_html(True, "21:20")}
        <!-- Header: [←] 字幕记录 [🔍] [⋮] -->
        <div style="height:52px;padding:0 14px;display:flex;align-items:center;gap:12px;border-bottom:1px solid #232836;background:#161922">
          {icon("back", 20, "#F2F4F8")}
          <span style="font-size:15.5px;font-weight:700;color:#F2F4F8;flex:1">字幕记录</span>
          {icon("search", 19, "#CBD5E1")}
          <div style="width:30px;height:30px;border-radius:8px;background:#203457;display:flex;align-items:center;justify-content:center">
            {icon("more", 18, "#93BAFF")}
          </div>
        </div>

        <!-- Subtle open overflow popover demonstrating clean export naming -->
        <div class="popover-menu">
          <div class="pop-item">{icon("transcript", 16, "#93BAFF")} 导出观看字幕记录 (.txt)</div>
          <div class="pop-item" style="background:#262E40">{icon("srtExport", 16, "#93BAFF")} 导出当前观看时间轴字幕 (.srt)</div>
          <div style="padding:5px 10px 6px;font-size:10.5px;color:#96A3B8;line-height:1.45;border-top:1px solid #2C3447;margin-top:4px">
            录制成片双语字幕请前往「录制中心」生成
          </div>
        </div>

        <!-- Bounded memory notice -->
        <div style="padding:8px 14px;background:#121621;border-bottom:1px solid #222736;display:flex;align-items:center;justify-content:space-between;font-size:11.5px;color:#96A3B8">
          <span>仅保留最近 <strong class="tnum" style="color:#CBD5E1">2,000</strong> 条记录（≤ 8 MiB）</span>
          <span class="badge neutral">按房间隔离</span>
        </div>

        <div style="flex:1;overflow:hidden;background:#0F1116;position:relative">
          <div class="tr-item">
            <div class="tr-time">00:14:08</div>
            <div>
              <div class="tr-zh">大家晚上好！今晚先打两局排位，然后一起聊聊天。</div>
              <div class="tr-src">こんばんは！今夜はランク戦を2試合やってから雑談しよう。</div>
            </div>
          </div>
          <div class="tr-item">
            <div class="tr-time">00:14:26</div>
            <div>
              <div class="tr-zh">这波团战打得太极限了，差点就被翻盘！</div>
              <div class="tr-src">今の集団戦めちゃくちゃギリギリだった、危なかった！</div>
            </div>
          </div>
          <div class="tr-item">
            <div class="tr-time">00:14:43</div>
            <div>
              <div class="tr-zh">谢谢 Kenji 的醒目留言！安可曲已经加入今晚歌单啦。</div>
              <div class="tr-src">Kenjiさんスパチャありがとう！アンコール曲もう入れたよ！</div>
            </div>
          </div>
          <div class="tr-item">
            <div class="tr-time">00:15:02</div>
            <div>
              <div class="tr-zh">刚刚静音段大概三十秒，已自动跳过没有误识别。</div>
              <div class="tr-src">さっきの無音区間は自動でスキップされたね。</div>
            </div>
          </div>
          <div class="tr-item">
            <div class="tr-time">00:15:19</div>
            <div>
              <div class="tr-zh">我们把单帧渲染耗时压到了 4 毫秒，帧率非常稳。</div>
              <div class="tr-src">We just cut frame time down to 4 milliseconds, super smooth.</div>
            </div>
          </div>
          <div class="tr-item" style="background:#141A27">
            <div class="tr-time" style="color:#93BAFF">00:15:34</div>
            <div>
              <div class="tr-zh">感谢大家来看今天的直播！下一首马上开始。</div>
              <div class="tr-src">오늘 방송에 와 주셔서 감사합니다! 다음 곡 바로 시작할게요.</div>
            </div>
          </div>

          <!-- Floating "Jump to Latest" Pill -->
          <div style="position:absolute;left:50%;transform:translateX(-50%);bottom:16px;
               height:34px;padding:0 14px;border-radius:999px;background:#203457;border:1px solid #4065A3;
               color:#C8DEFF;font-size:12px;font-weight:600;display:flex;align-items:center;gap:6px;
               box-shadow:0 6px 18px rgba(0,0,0,0.45)">
            {icon("arrowDown", 14, "#93BAFF")} 回到最新 · 新增 3 条
          </div>
        </div>
      </div>
    </div>
    '''

    # Col 3: Chat & SuperChat non-intrusive bilingual sub-rows
    col3 = f'''
    <div>
      <div class="panel-caption">
        <span class="lbl">③ 聊天与醒目留言（SC）非侵入式译文附注</span>
        <span class="tag">旁路 MessageTranslationStore · 原文零变形</span>
      </div>
      <div class="device-frame dark sheet-phone">
        {sysbar_html(True, "21:20")}
        <!-- Tabs matching after_LivePlay--androidDark.png -->
        <div style="height:46px;padding:0 16px;display:flex;align-items:center;gap:20px;border-bottom:1px solid #232836;background:#0F1116">
          <span style="font-size:13.5px;font-weight:650;color:#93BAFF;height:46px;display:flex;align-items:center;border-bottom:3px solid #5B93F5">弹幕列表</span>
          <span style="font-size:13.5px;font-weight:600;color:#8D99AE">醒目留言</span>
          <div style="flex:1"></div>
          <span class="badge">SC 优先 · 可见区微批</span>
          {icon("settings", 18, "#A6B0C3")}
        </div>

        <div style="flex:1;padding:12px 14px;display:flex;flex-direction:column;gap:11px;overflow:hidden;font-size:13px;line-height:1.48">
          <!-- SuperChat 1 (Japanese) -->
          <div class="sc-card">
            <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:4px">
              <div style="display:flex;align-items:center;gap:6px">
                <span style="font-size:11px;font-weight:700;padding:1px 7px;border-radius:6px;background:#235BC6;color:#FFFFFF">SC · ¥50</span>
                <span style="font-weight:650;color:#DCE8FF">Kenji_JP</span>
              </div>
              <span class="tnum" style="font-size:11px;color:#93BAFF">置顶 1:45</span>
            </div>
            <div style="color:#F2F4F8">今日の歌枠最高でした！アンコールお願いします！</div>
            <div class="chat-trans-note" style="border-left-color:#5B93F5">
              <span class="trans-tag">译</span>
              <span style="color:#D4E2FA">今天的歌回太棒了！求安可！</span>
            </div>
          </div>

          <!-- SuperChat 2 (English) -->
          <div class="sc-card gold">
            <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:4px">
              <div style="display:flex;align-items:center;gap:6px">
                <span style="font-size:11px;font-weight:700;padding:1px 7px;border-radius:6px;background:#8A5A00;color:#FFF5D6">SC · $10</span>
                <span style="font-weight:650;color:#FFE4A3">Chris_Dev</span>
              </div>
              <span class="tnum" style="font-size:11px;color:#F8CF73">高优先直译</span>
            </div>
            <div style="color:#F2F4F8">Congrats on 100k subs! Love the acoustic arrangement tonight.</div>
            <div class="chat-trans-note" style="border-left-color:#F8CF73">
              <span class="trans-tag" style="background:rgba(248,207,115,0.18);color:#F8CF73">译</span>
              <span style="color:#EFE3C2">恭喜达成十万订阅！超喜欢今晚的原声编曲。</span>
            </div>
          </div>

          <!-- Regular chat 1 (Japanese with sub-row) -->
          <div>
            <div><span style="font-size:11px;font-weight:600;color:#7BA9F7;margin-right:4px">Lv.26</span><span style="color:#85E0A3;font-weight:600">Sora</span>：<span style="color:#F2F4F8">今のサビ鳥肌立った…！</span></div>
            <div class="chat-trans-note">
              <span class="trans-tag">译</span>
              <span>刚刚那段副歌听得鸡皮疙瘩都起来了……！</span>
            </div>
          </div>

          <!-- Regular chat 2 (Native Chinese - untouched, zero noise) -->
          <div>
            <span style="font-size:11px;font-weight:600;color:#7BA9F7;margin-right:4px">Lv.31</span><span style="color:#93BAFF;font-weight:600">山野阿澈</span>：<span style="color:#F2F4F8">中文原评论保持原样，不产生多余译文行</span>
          </div>

          <!-- Regular chat 3 (English with sub-row) -->
          <div>
            <div><span style="font-size:10.5px;font-weight:600;padding:1px 6px;border-radius:6px;background:#203457;color:#93BAFF;margin-right:5px">星尘 18</span><span style="color:#B99CFF;font-weight:600">Mika</span>：<span style="color:#F2F4F8">What condenser mic are you using tonight?</span></div>
            <div class="chat-trans-note">
              <span class="trans-tag">译</span>
              <span>今晚你用的是哪款电容麦克风？</span>
            </div>
          </div>

          <!-- Regular chat 4 (Korean with sub-row) -->
          <div>
            <div><span style="font-size:11px;font-weight:600;color:#7BA9F7;margin-right:4px">Lv.14</span><span style="color:#FFA8B0;font-weight:600">하늘</span>：<span style="color:#F2F4F8">오늘 코디 너무 예뻐요! 한국에서도 응원해요</span></div>
            <div class="chat-trans-note">
              <span class="trans-tag">译</span>
              <span>今天的穿搭好好看！在韩国也在为你加油</span>
            </div>
          </div>

          <!-- Guardrail note -->
          <div style="margin-top:auto;padding:8px 10px;border-radius:10px;background:#161922;border:1px solid #262C3C;font-size:11px;color:#A6B0C3;line-height:1.45">
            可见区微批 + LRU (1,000–3,000 条)：滚出视区的未完成普通聊天任务自动取消；严禁修改原 LiveMessage 或改变飘屏弹幕宽度。
          </div>
        </div>

        <div style="height:56px;padding:8px 14px;border-top:1px solid #1E2330;display:flex;align-items:center;gap:10px;background:#0F1116">
          <div style="flex:1;height:38px;border-radius:19px;border:1px solid #2B303D;background:#161922;padding:0 14px;display:flex;align-items:center;gap:8px;color:#8D99AE;font-size:12.5px">
            {icon("star", 15, "#8D99AE")} 发送本地弹幕，仅自己可见
          </div>
          <div style="width:38px;height:38px;border-radius:50%;background:#235BC6;display:flex;align-items:center;justify-content:center">
            {icon("send", 16, "#FFFFFF")}
          </div>
        </div>
      </div>
    </div>
    '''

    body = f'''
    <div class="s2-grid">
      {col1}
      {col2}
      {col3}
    </div>
    <div class="spec-footer">
      <span><strong>交互与状态红线：</strong>全局授权关闭时 SC 绝不外发 · 字幕记录左时间列随 TextScaler 自适应宽度 · 顶栏收纳导出至「⋮」并明确区分观看字幕与录播成片双语 SRT</span>
      <span>对齐基线：after_LivePlay--androidDark / after_Backup--androidDark</span>
    </div>
    '''

    html = wrap_sheet(
        title="实时翻译控制抽屉 · 字幕记录（Transcript）· 聊天/SC 译文附注",
        subtitle="会话总控与能力矩阵灰置 · 2,000 条有界字幕记录与导出分流 · 旁路非侵入式双行译文附注",
        code="SHEET 02 / 06",
        meta_right="PureLive Studio (astra-6.3-max)<br/>v1.1 终审设计稿 · 2× HiDPI",
        body_html=body,
        dark_board=True,
        extra_css=extra_css,
    )
    render_sheet("sheet_02", html, BRAIN_DIR / "translate_sheet_02_drawers_chat.png", 1640, 1020)


def build_sheet_03():
    extra_css = """
    .s3-top {
      display: grid;
      grid-template-columns: 1fr 1.12fr;
      gap: 22px;
      margin-bottom: 18px;
    }
    .ipad-room {
      height: 510px; display: flex; flex-direction: column;
      background: #FFFFFF; color: #11141C;
    }
    .win-room {
      height: 510px; display: flex; flex-direction: column;
      background: #0F1116; color: #F2F4F8;
    }
    .mv-tablet {
      width: 100%; height: 556px; display: flex; flex-direction: column;
      background: #FFFFFF; color: #11141C;
    }
    .mv-cell {
      position: relative; overflow: hidden; border-radius: 6px; background: #0A0D14;
      border: 2px solid transparent;
    }
    .mv-cell.focus-ring {
      border: 2.5px solid #235FD0;
      box-shadow: inset 0 0 0 1px rgba(255,255,255,0.22);
    }
    .mv-num {
      position: absolute; top: 8px; left: 8px; height: 22px; min-width: 22px;
      padding: 0 7px; border-radius: 7px; font-size: 11.5px; font-weight: 700;
      display: inline-flex; align-items: center; gap: 5px; z-index: 3;
    }
    .mv-spk {
      position: absolute; right: 8px; bottom: 8px; width: 28px; height: 28px;
      border-radius: 50%; display: flex; align-items: center; justify-content: center; z-index: 3;
    }
    .mv-name {
      position: absolute; left: 10px; bottom: 8px; font-size: 12px; font-weight: 600;
      color: #FFFFFF; text-shadow: 0 1px 3px rgba(0,0,0,0.85); z-index: 3;
    }
    .tooltip-box {
      position: absolute; bottom: 52px; left: 118px;
      background: #1E2330; border: 1px solid #354057; border-radius: 9px;
      padding: 6px 10px; font-size: 11px; color: #F2F4F8; white-space: nowrap;
      box-shadow: 0 8px 20px rgba(0,0,0,0.45); z-index: 5;
    }
    """

    # Top-Left: iPad Light Split Room
    ipad_split = f'''
    <div>
      <div class="panel-caption">
        <span class="lbl">① iPad 浅色分栏直播间 · RoomSidePane 无损切回</span>
        <span class="tag">1100×820 比例 · 底栏仅单枚 CC 图标</span>
      </div>
      <div class="device-tablet ipad-room">
        {sysbar_html(False, "12:28")}
        <div style="height:48px;padding:0 14px;display:flex;align-items:center;gap:10px;border-bottom:1px solid #DFE4EC;background:#FFFFFF">
          {icon("back", 18, "#11141C")}
          <div style="width:30px;height:30px;border-radius:50%;background:linear-gradient(135deg,#235BC6,#7456D1);color:#fff;display:flex;align-items:center;justify-content:center;font-weight:700;font-size:12px">ミ</div>
          <div style="flex:1;min-width:0">
            <div style="font-size:13px;font-weight:650;color:#11141C">夜のゲーム雑談 · ランク戦</div>
            <div style="font-size:11px;color:#536179">星空ミオ · YouTube Live</div>
          </div>
          <div class="btn plain" style="height:30px;font-size:12px">{icon("film", 15, "#235BC6")} 查看回放</div>
          <div class="btn soft" style="height:30px;border-radius:999px;font-size:12px">{icon("heartFill", 13, "#235BC6")} 已关注</div>
          {icon("grid4", 18, "#11141C")}
        </div>

        <div style="flex:1;display:grid;grid-template-columns:1fr 252px;min-height:0">
          <!-- Video stage with letterbox -->
          <div style="background:#05070B;position:relative;display:flex;flex-direction:column;justify-content:center">
            <div style="position:absolute;top:10px;right:12px;display:flex;gap:12px;z-index:3">
              {icon("audioOnly", 17, "#FFFFFF")}
              {icon("cast", 17, "#FFFFFF")}
              {icon("pip", 17, "#FFFFFF")}
            </div>
            <div style="width:100%;height:262px;position:relative;overflow:hidden">
              {scene_bg("jp_vtuber")}
              <div style="position:absolute;top:24px;left:36px;font-size:12.5px;font-weight:600;color:#fff;text-shadow:0 1px 3px #000">ナイス！太极限了</div>
            </div>
            <!-- Bilingual subtitle in bottom letterbox / lower safe area -->
            <div style="position:absolute;left:16px;right:16px;bottom:52px;z-index:3">
              <div class="cap-overlay" style="max-width:440px">
                <div class="cap-zh" style="font-size:13.5px">这波团战打得太极限了，差点就被翻盘！</div>
                <div class="cap-src" style="font-size:11px">今の集団戦めちゃくちゃギリギリだった、危なかった！</div>
              </div>
            </div>
            <!-- Bottom control bar: ONLY single CC icon -->
            <div style="position:absolute;left:0;right:0;bottom:0;height:44px;padding:0 12px;display:flex;align-items:center;gap:12px;background:rgba(5,7,11,0.92)">
              {icon("pause", 18, "#FFFFFF")}
              {icon("refresh", 17, "#FFFFFF")}
              {icon("danmakuOn", 18, "#FFFFFF")}
              {icon("danmakuSettings", 18, "#FFFFFF")}
              <div style="width:30px;height:30px;border-radius:8px;background:#203457;display:flex;align-items:center;justify-content:center">
                {icon("cc", 18, "#93BAFF", True, "#254573")}
              </div>
              <div style="flex:1"></div>
              {icon("volume", 17, "#FFFFFF")}
              <div style="height:26px;padding:0 9px;border-radius:8px;background:#161B26;border:1px solid #30394B;color:#F2F4F8;font-size:11px;display:flex;align-items:center;gap:4px">原画 1080P60 · 线路 1 {icon("chevronDown", 11, "#fff")}</div>
              {icon("fullscreen", 17, "#FFFFFF")}
            </div>
          </div>

          <!-- Right Light Pane: RoomSidePane.transcript with lossless return context -->
          <div style="border-left:1px solid #DFE4EC;background:#FFFFFF;display:flex;flex-direction:column">
            <div style="height:42px;padding:0 10px;border-bottom:1px solid #DFE4EC;display:flex;align-items:center;gap:8px">
              {icon("back", 16, "#235BC6")}
              <span style="font-size:13px;font-weight:650;color:#11141C;flex:1">字幕记录</span>
              {icon("search", 15, "#536179")}
              {icon("more", 15, "#536179")}
            </div>
            <div style="padding:6px 10px;background:#F4F6FA;border-bottom:1px solid #DFE4EC;font-size:10.5px;color:#235BC6;display:flex;align-items:center;justify-content:space-between">
              <span>返回恢复：醒目留言 Tab</span>
              <span class="tnum" style="color:#536179">42 / 2000</span>
            </div>
            <div style="flex:1;padding:8px 10px;display:flex;flex-direction:column;gap:10px;font-size:11.5px;overflow:hidden">
              <div style="border-bottom:1px solid #EDF1F7;padding-bottom:8px">
                <div class="tnum" style="font-size:10px;color:#536179">00:14:26</div>
                <div style="font-weight:600;color:#11141C;margin-top:1px">这波团战打得太极限了，差点就被翻盘！</div>
                <div style="color:#536179;font-size:10.5px;margin-top:2px">今の集団戦めちゃくちゃギリギリだった！</div>
              </div>
              <div style="border-bottom:1px solid #EDF1F7;padding-bottom:8px">
                <div class="tnum" style="font-size:10px;color:#536179">00:14:43</div>
                <div style="font-weight:600;color:#11141C;margin-top:1px">谢谢 Kenji 的醒目留言！安可曲已加单。</div>
                <div style="color:#536179;font-size:10.5px;margin-top:2px">Kenjiさんスパチャありがとう！</div>
              </div>
              <div style="border-bottom:1px solid #EDF1F7;padding-bottom:8px">
                <div class="tnum" style="font-size:10px;color:#536179">00:15:11</div>
                <div style="font-weight:600;color:#11141C;margin-top:1px">优先放下方黑边区 · 零遮挡主画面。</div>
                <div style="color:#536179;font-size:10.5px;margin-top:2px">レターボックス優先表示がオンです。</div>
              </div>
              <div style="margin-top:auto;padding:7px 9px;border-radius:9px;background:#F4F6FA;color:#536179;font-size:10.5px;line-height:1.4">
                点击左上角「←」精确恢复切入前 Tab、滚动位置与搜索词
              </div>
            </div>
          </div>
        </div>
      </div>
    </div>
    '''

    # Top-Right: Windows Dark Desktop Theater
    win_theater = f'''
    <div>
      <div class="panel-caption">
        <span class="lbl">② Windows 深色桌面影院 · 单枚 CC + 快捷键 Tooltip</span>
        <span class="tag">1366×820 比例 · T / Shift+T / Alt+T / [ ]</span>
      </div>
      <div class="device-tablet dark win-room">
        <!-- Windows title bar -->
        <div style="height:30px;padding:0 12px;background:#0B0D12;display:flex;align-items:center;justify-content:space-between;font-size:11.5px;color:#CBD5E1;border-bottom:1px solid #1C212E">
          <div style="display:flex;align-items:center;gap:7px">{icon("brand", 16)} <span style="font-weight:600">纯粹直播</span></div>
          <div style="display:flex;align-items:center;gap:14px">
            {icon("pin", 13, "#94A3B8")} {icon("minus", 13, "#94A3B8")} {icon("square", 12, "#94A3B8")} {icon("close", 13, "#94A3B8")}
          </div>
        </div>
        <!-- Room header -->
        <div style="height:46px;padding:0 14px;display:flex;align-items:center;gap:10px;background:#0F1116;border-bottom:1px solid #1F2533">
          {icon("back", 18, "#F2F4F8")}
          <div style="width:28px;height:28px;border-radius:50%;background:linear-gradient(135deg,#0EA5E9,#2563EB);color:#fff;display:flex;align-items:center;justify-content:center;font-weight:700;font-size:11.5px">DA</div>
          <div style="flex:1;min-width:0">
            <div style="font-size:13px;font-weight:650;color:#F2F4F8">Building a 60fps Engine · Live Coding</div>
            <div style="font-size:11px;color:#A6B0C3">DevAlex · Twitch</div>
          </div>
          <span style="font-size:11.5px;color:#93BAFF;display:flex;align-items:center;gap:5px">{icon("film", 14, "#93BAFF")} 查看回放</span>
          <span class="badge" style="border-radius:999px;padding:4px 10px">{icon("heartFill", 12, "#93BAFF")} 已关注</span>
          {icon("grid4", 18, "#F2F4F8")}
        </div>

        <div style="flex:1;display:grid;grid-template-columns:1fr 250px;min-height:0">
          <!-- Video stage -->
          <div style="background:#04060A;position:relative;display:flex;flex-direction:column;justify-content:center">
            <div style="width:100%;height:305px;position:relative;overflow:hidden">
              {scene_bg("en_dev")}
            </div>
            <!-- Bilingual subtitle -->
            <div style="position:absolute;left:18px;right:18px;bottom:84px;z-index:3">
              <div class="cap-overlay" style="max-width:500px">
                <div class="cap-zh" style="font-size:14px">我们把单帧渲染耗时压到了 4 毫秒，现在可以稳定跑满 60 帧。</div>
                <div class="cap-src" style="font-size:11px">We cut frame time down to 4 milliseconds, locked at 60fps now.</div>
              </div>
            </div>
            <!-- Hover Tooltip on single CC button -->
            <div class="tooltip-box">
              字幕翻译 · 本机离线 · 英→中 <span style="color:#93BAFF;font-weight:700">(T)</span> · <span style="color:#A6B0C3">Alt+T 字幕记录</span>
            </div>
            <!-- Bottom bar: ONLY single CC button (zero duplicate long pill!) -->
            <div style="position:absolute;left:0;right:0;bottom:0;height:46px;padding:0 14px;display:flex;align-items:center;gap:14px;background:#080B10;border-top:1px solid #181D29">
              {icon("pause", 18, "#FFFFFF")}
              {icon("refresh", 17, "#FFFFFF")}
              {icon("danmakuOn", 18, "#FFFFFF")}
              {icon("danmakuSettings", 18, "#FFFFFF")}
              <div style="width:32px;height:32px;border-radius:8px;background:#203457;border:1px solid rgba(147,186,255,0.55);display:flex;align-items:center;justify-content:center">
                {icon("cc", 18, "#93BAFF", True, "#254573")}
              </div>
              <div style="flex:1"></div>
              {icon("volume", 17, "#FFFFFF")}
              <div style="height:26px;padding:0 10px;border-radius:8px;background:#161B26;border:1px solid #30394B;color:#F2F4F8;font-size:11px;display:flex;align-items:center;gap:4px">原画 1080P60 · 线路 1 {icon("chevronDown", 11, "#fff")}</div>
              {icon("fullscreen", 17, "#FFFFFF")}
            </div>
          </div>

          <!-- Right Dark Chat Pane -->
          <div style="border-left:1px solid #1F2533;background:#0F1116;display:flex;flex-direction:column">
            <div style="height:40px;padding:0 12px;border-bottom:1px solid #1F2533;display:flex;align-items:center;gap:14px;font-size:12.5px">
              <span style="color:#93BAFF;font-weight:650;height:40px;display:flex;align-items:center;border-bottom:2.5px solid #5B93F5">弹幕列表</span>
              <span style="color:#8D99AE">醒目留言</span>
              <div style="flex:1"></div>
              {icon("settings", 16, "#A6B0C3")}
            </div>
            <div style="flex:1;padding:10px 12px;display:flex;flex-direction:column;gap:9px;font-size:11.5px;line-height:1.45">
              <div><span style="color:#85E0A3;font-weight:600">Liam</span>: Are you using instanced rendering?
                <div style="margin-top:2px;padding-left:8px;border-left:2px solid #2B303D;color:#A6B0C3"><span style="font-size:9.5px;background:#203457;color:#93BAFF;padding:0 4px;border-radius:3px;margin-right:4px">译</span>你在用实例化渲染吗？</div>
              </div>
              <div><span style="color:#93BAFF;font-weight:600">阿澈</span>: 桌面影院底栏非常干净！</div>
              <div><span style="color:#F8CF73;font-weight:600">Elena</span>: 4ms frame time is insane!
                <div style="margin-top:2px;padding-left:8px;border-left:2px solid #2B303D;color:#A6B0C3"><span style="font-size:9.5px;background:#203457;color:#93BAFF;padding:0 4px;border-radius:3px;margin-right:4px">译</span>4 毫秒帧耗时太强了！</div>
              </div>
              <!-- Capability boundary note (standalone mpv / DLNA) -->
              <div style="margin-top:auto;padding:8px 10px;border-radius:10px;background:#161922;border:1px solid #262E40;font-size:10.5px;color:#A6B0C3;line-height:1.45">
                <div style="color:#93BAFF;font-weight:600;margin-bottom:2px">特殊播放边界保护</div>
                独立 mpv / 投屏无法获取同步音频时立即暂停语音与计费，已生成字幕仍可查看。
              </div>
            </div>
            <div style="height:46px;padding:6px 10px;border-top:1px solid #1E2330;display:flex;align-items:center;gap:8px">
              <div style="flex:1;height:32px;border-radius:16px;background:#161922;border:1px solid #2B303D;padding:0 10px;display:flex;align-items:center;font-size:11px;color:#8D99AE">发送本地弹幕，仅自己可见</div>
              <div style="width:32px;height:32px;border-radius:50%;background:#235BC6;display:flex;align-items:center;justify-content:center">{icon("send", 14, "#fff")}</div>
            </div>
          </div>
        </div>
      </div>
    </div>
    '''

    # Bottom Full-Width: MultiView 4-Pane (Focus Cell 2 ≠ Sound & CC Active Lease Cell 1!)
    multiview = f'''
    <div>
      <div class="panel-caption">
        <span class="lbl">③ MultiView 四宫格多画面 · 视觉三要素严格解耦（蓝焦点框 ≠ 蓝喇叭声音源 ≠ CC 活跃语音租约）</span>
        <span class="tag">activeSpeechLeaseCount = 1 · 焦点在 2 号，声音与译文租约稳守 1 号</span>
      </div>
      <div class="device-tablet mv-tablet">
        {sysbar_html(False, "12:28")}
        <!-- Top bar matching after_Multiview--ipad.png -->
        <div style="height:48px;padding:0 16px;display:flex;align-items:center;gap:12px;background:#F4F6FA">
          {icon("back", 19, "#11141C")}
          <span style="font-size:15.5px;font-weight:700;color:#11141C;flex:1">多画面</span>
          {icon("more", 18, "#11141C")}
          {icon("sliders", 18, "#11141C")}
          {icon("fullscreen", 18, "#11141C")}
        </div>
        <!-- Layout pills bar -->
        <div style="height:44px;padding:0 16px 8px;display:flex;align-items:center;gap:8px;background:#F4F6FA;border-bottom:1px solid #DFE4EC">
          <div class="btn" style="height:30px;background:#E9EEF7;color:#3F4859;font-size:12px">单画面</div>
          <div class="btn" style="height:30px;background:#E9EEF7;color:#3F4859;font-size:12px">左右双画面</div>
          <div class="btn soft" style="height:30px;font-size:12px">四宫格</div>
          <div class="btn" style="height:30px;background:#E9EEF7;color:#3F4859;font-size:12px">主辅叠加</div>
          <div style="flex:1"></div>
          <span class="badge">单语音租约：1 号格（切换声音 300ms 防抖）</span>
          {icon("volume", 18, "#11141C")}
          {icon("layers", 18, "#11141C")}
        </div>

        <div style="flex:1;display:grid;grid-template-columns:1fr 340px;min-height:0">
          <!-- 2x2 Grid -->
          <div style="background:#090C12;padding:6px;display:grid;grid-template-columns:1fr 1fr;grid-template-rows:1fr 1fr;gap:6px">
            <!-- CELL 1: SOUND + ACTIVE CC LEASE (NO blue focus border!) -->
            <div class="mv-cell">
              {scene_bg("jp_vtuber")}
              <div class="mv-num" style="background:#235BC6;color:#FFFFFF">1</div>
              <div class="mv-num" style="left:36px;background:rgba(32,52,87,0.92);border:1px solid rgba(147,186,255,0.65);color:#DCEBFF">
                {icon("cc", 13, "#93BAFF", True, "#254573")} <span>活跃译文 · 日→中</span>
              </div>
              <!-- ONLY Bilingual Subtitle in entire MultiView -->
              <div style="position:absolute;left:10px;right:42px;bottom:34px;z-index:3">
                <div class="cap-overlay" style="max-width:none;padding:5px 10px">
                  <div class="cap-zh" style="font-size:12.5px">刚刚那波配合太默契了！</div>
                  <div class="cap-src" style="font-size:10.5px">今の連携めちゃくちゃ息ぴったりだった！</div>
                </div>
              </div>
              <div class="mv-name">星空ミオ · YouTube</div>
              <div class="mv-spk" style="background:#235BC6">{icon("volume", 15, "#FFFFFF")}</div>
            </div>

            <!-- CELL 2: BLUE FOCUS RING (Selected for room swap), MUTED, NO CC -->
            <div class="mv-cell focus-ring">
              {scene_bg("en_dev")}
              <div class="mv-num" style="background:#235FD0;color:#FFFFFF">2 · 焦点格</div>
              <div class="mv-name">DevAlex · Twitch</div>
              <div class="mv-spk" style="background:rgba(15,17,22,0.72)">{icon("mute", 14, "#CBD5E1")}</div>
            </div>

            <!-- CELL 3: Muted, no CC -->
            <div class="mv-cell">
              {scene_bg("mv_cooking")}
              <div class="mv-num" style="background:rgba(15,17,22,0.76);color:#E2E8F0">3</div>
              <div class="mv-name">소울키친 · SOOP</div>
              <div class="mv-spk" style="background:rgba(15,17,22,0.72)">{icon("mute", 14, "#CBD5E1")}</div>
            </div>

            <!-- CELL 4: Muted, no CC -->
            <div class="mv-cell">
              {scene_bg("mountain")}
              <div class="mv-num" style="background:rgba(15,17,22,0.76);color:#E2E8F0">4</div>
              <div class="mv-name">山野阿澈 · 哔哩哔哩</div>
              <div class="mv-spk" style="background:rgba(15,17,22,0.72)">{icon("mute", 14, "#CBD5E1")}</div>
            </div>
          </div>

          <!-- Right Panel matching after_Multiview--ipad.png -->
          <div style="background:#FFFFFF;border-left:1px solid #DFE4EC;padding:12px 14px;display:flex;flex-direction:column;gap:10px">
            <div style="display:flex;align-items:center;justify-content:space-between">
              <span style="font-size:14.5px;font-weight:700;color:#11141C">更换第 2 格</span>
              <div style="display:flex;gap:6px">
                <span class="badge" style="font-size:11px">声音 · 1 号</span>
                <span class="badge" style="font-size:11px;background:#235BC6;color:#FFFFFF">译 · 1 号</span>
              </div>
            </div>

            <div style="height:36px;border-radius:18px;background:#E9EEF7;border:1px solid #DFE4EC;padding:0 12px;display:flex;align-items:center;gap:8px;font-size:12px;color:#536179">
              {icon("search", 15, "#536179")} 主播、标题或房间号
            </div>

            <div style="display:flex;gap:6px">
              <span class="badge" style="padding:4px 10px">关注</span>
              <span class="badge neutral" style="padding:4px 10px">历史记录</span>
              <span class="badge neutral" style="padding:4px 10px">热门</span>
            </div>

            <!-- Room List showing Cell 1 (Sound+CC) & Cell 2 (Current Focus) -->
            <div style="display:flex;flex-direction:column;gap:6px;flex:1">
              <div style="display:flex;align-items:center;gap:10px;padding:8px 10px;border-radius:11px;background:#F4F6FA;border:1px solid #E5EAF2">
                <div style="width:52px;height:32px;border-radius:6px;overflow:hidden;position:relative;flex:none">{scene_bg("jp_vtuber")}</div>
                <div style="flex:1;min-width:0">
                  <div style="font-size:12.5px;font-weight:600;color:#11141C;white-space:nowrap;overflow:hidden;text-overflow:ellipsis">夜のゲーム雑談 · 星空ミオ</div>
                  <div style="font-size:11px;color:#235BC6">第 1 格 · 声音与译文活跃</div>
                </div>
                {icon("cc", 17, "#235BC6", True, "#DCEBFF")}
              </div>

              <div style="display:flex;align-items:center;gap:10px;padding:8px 10px;border-radius:11px;background:#E2ECFF;border:1px solid #B7D1FF">
                <div style="width:52px;height:32px;border-radius:6px;overflow:hidden;position:relative;flex:none">{scene_bg("en_dev")}</div>
                <div style="flex:1;min-width:0">
                  <div style="font-size:12.5px;font-weight:650;color:#235BC6;white-space:nowrap;overflow:hidden;text-overflow:ellipsis">Building a 60fps Engine</div>
                  <div style="font-size:11px;color:#3F4859">第 2 格（当前焦点格）· 静音</div>
                </div>
                {icon("checkCircle", 17, "#235BC6", True, "#DCEBFF")}
              </div>

              <div style="display:flex;align-items:center;gap:10px;padding:8px 10px;border-radius:11px">
                <div style="width:52px;height:32px;border-radius:6px;overflow:hidden;position:relative;flex:none">{scene_bg("mv_cooking")}</div>
                <div style="flex:1;min-width:0">
                  <div style="font-size:12.5px;font-weight:550;color:#11141C">소울키친 · 심야 요리</div>
                  <div style="font-size:11px;color:#536179">第 3 格 · 静音</div>
                </div>
                {icon("refresh", 15, "#536179")}
              </div>

              <div style="display:flex;align-items:center;gap:10px;padding:8px 10px;border-radius:11px">
                <div style="width:52px;height:32px;border-radius:6px;overflow:hidden;position:relative;flex:none">{scene_bg("mountain")}</div>
                <div style="flex:1;min-width:0">
                  <div style="font-size:12.5px;font-weight:550;color:#11141C">雪山之巅，徒步大本营</div>
                  <div style="font-size:11px;color:#536179">第 4 格 · 静音</div>
                </div>
                {icon("refresh", 15, "#536179")}
              </div>

              <div style="margin-top:auto;padding:8px 10px;border-radius:10px;background:#F4F6FA;border:1px solid #DFE4EC;font-size:11px;color:#3F4859;line-height:1.45">
                <strong style="color:#235BC6">单租约不变量</strong>：焦点切至 2 号不重建 1 号语音租约；声音切换时旧租约立即撤、新租约 300ms 防抖；混音须显式指定单格。
              </div>
            </div>
          </div>
        </div>
      </div>
    </div>
    '''

    body = f'''
    <div class="s3-top">
      {ipad_split}
      {win_theater}
    </div>
    {multiview}
    '''

    html = wrap_sheet(
        title="iPad 分栏直播间 · 桌面影院 · MultiView 四宫格单活跃租约",
        subtitle="极简底栏单枚 CC 图标 · RoomSidePane 无损切回 · MultiView 蓝焦点框 / 蓝喇叭 / CC 活跃语音租约三要素严格解耦",
        code="SHEET 03 / 06",
        meta_right="PureLive Studio (astra-6.3-max)<br/>v1.1 终审设计稿 · 2× HiDPI",
        body_html=body,
        dark_board=False,
        extra_css=extra_css,
    )
    render_sheet("sheet_03", html, BRAIN_DIR / "translate_sheet_03_ipad_desktop_multiview.png", 1740, 1295)


if __name__ == "__main__":
    build_sheet_01()
    build_sheet_02()
    build_sheet_03()

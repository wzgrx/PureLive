part of '../astra_presentation.dart';

/// A single policy controls the list at render time and flying messages at
/// delivery time. Turning off the list must not turn off video overlays.
final class _GiftDisplay {
  _GiftDisplay(Library store)
      : list=store.preference('showChatGifts')!=false,
        valuable=store.preference('chatGiftsAboveTier')==true,
        yuan=store.preference('giftValueInYuan')==true,
        fly=store.preference('danmakuShowGifts')==true;
  final bool list,valuable,yuan,fly;

  bool visible(ChatEvent event) {
    if (event.kind!=ChatKind.gift) return true;
    return list && (!valuable || (event.gift?.tier??GiftTier.regular)!=GiftTier.regular);
  }
}

List<Widget> _giftRows(BuildContext context,Library store,VoidCallback changed,{bool tv=false}) {
  final values=_GiftDisplay(store);
  Widget toggle(String key,String label,bool value,IconData icon,
      {String? note,bool enabled=true}) {
    void apply(bool next) {
      if (!enabled) return;
      try {
        store.setPreference(key,next);
      } catch (_) {
        notice(context,ClientWords.of(context,'保存失败'));
        return;
      }
      changed();
    }
    if (tv) {
      return _TvRow(ClientWords.of(context,label),()=>apply(!value),
        icon:icon,toggled:value);
    }
    return SwitchListTile(
      title:AstraText(label),secondary:Icon(icon),
      subtitle:!enabled?const AstraText('请先开启聊天列表礼物'):note==null?null:AstraText(note),
      value:value,onChanged:enabled?apply:null,
    );
  }
  return [
    toggle('showChatGifts','在聊天列表显示礼物',values.list,Icons.card_giftcard_outlined),
    if (!tv || values.list) ...[
      toggle('chatGiftsAboveTier','只显示高价值礼物',values.valuable,Icons.filter_alt_outlined,
        enabled:values.list,note:'按连击总值筛选，低于门槛或价格未知的礼物不显示'),
      toggle('giftValueInYuan','用人民币估算礼物价值',values.yuan,Icons.currency_yuan,
        enabled:values.list,note:'按平台固定比例估算，海外礼物保留原单位'),
    ],
    toggle('danmakuShowGifts','飞行弹幕显示礼物',values.fly,Icons.subtitles_outlined,
      note:'高价值礼物飞过画面，连击合并显示，每秒最多三条'),
  ];
}

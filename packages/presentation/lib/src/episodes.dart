part of '../astra_presentation.dart';

class _EpisodeMenu extends StatefulWidget {
  const _EpisodeMenu(this.store,this.rooms,this.current);
  final Library store;
  final List<Room> rooms;
  final RoomId current;
  @override
  State<_EpisodeMenu> createState() => _EpisodeMenuState();
}

class _EpisodeMenuState extends State<_EpisodeMenu> {
  late bool autoplay = widget.store.preference('replayAutoNext') != false;
  @override
  Widget build(BuildContext context) {
    final start = widget.rooms.indexWhere((item) => item.id == widget.current);
    final offset = start < 0 ? 0 : start;
    final list = [...widget.rooms.skip(offset),...widget.rooms.take(offset)];
    return SafeArea(child:ListView.builder(
      padding:const EdgeInsets.fromLTRB(14,10,14,22),
      itemCount:list.length + 2,itemBuilder:(ctx,index) {
        if (index == 0) return ListTile(
          title:Text('分集 · ' + widget.rooms.length.toString(),style:Theme.of(ctx).textTheme.titleLarge),
          trailing:IconButton(tooltip:'关闭',onPressed:() => Navigator.pop(ctx),icon:const Icon(Icons.close)),
        );
        if (index == 1) return SwitchListTile(
          title:const Text('连续播放下一集'),value:autoplay,
          onChanged:(v) {
            widget.store.setPreference('replayAutoNext',v);
            setState(() => autoplay = v);
          },
        );
        final item = list[index-2];
        final number = (offset + index - 2) % list.length + 1;
        final active = widget.current == item.id;
        final progress = widget.store.preference('resume.' + item.id.key);
        final description = [
          if (active) '正在播放',
          if (item.group.isNotEmpty) item.group,
          if (progress is int && progress > 0) '上次看到 ' + _duration(Duration(milliseconds:progress)),
        ];
        return ListTile(
          autofocus:active,selected:active,leading:Text(number.toString().padLeft(2,'0')),
          title:Text(item.title,maxLines:2,overflow:TextOverflow.ellipsis),
          subtitle:description.isEmpty ? null : Text(description.join(' · ')),
          trailing:active ? const Icon(Icons.equalizer) : const Icon(Icons.play_circle_outline),
          onTap:() => Navigator.pop(ctx,item),
        );
      }));
  }
}

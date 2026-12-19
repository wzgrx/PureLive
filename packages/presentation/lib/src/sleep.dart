part of '../astra_presentation.dart';

Future<int?> _tvSleepDuration(BuildContext context,Services s,int initial,DateTime? running) async {
  const choices=[15,30,45,60,90,120,240,480];
  final end=running==null?'':'当前将在 '+_clockText(running.hour*60+running.minute)+' 暂停。';
  final choice=await _systemChoice(context,true,ClientWords.of(context,'定时关闭'),[
    running==null?'未开启':'取消本次定时',
    for (final minutes in choices) '$minutes 分钟',
    '自定义时长',
  ],info:end+'到点暂停播放，提前 30 秒提醒，保留独立录制。',
      selected:running==null?0:choices.contains(initial)?choices.indexOf(initial)+1:choices.length+1);
  if (!context.mounted || choice==null) return null;
  if (choice==0) return running==null?null:0;
  if (choice<=choices.length) return choices[choice-1];
  return _tvNumberEntry(context,s,'定时关闭',initial:initial,min:1,max:525600,
      hint:'输入 1 至 525600 分钟');
}

Future<int?> _durationPicker(BuildContext context,{required String title,required int initial,
    DateTime? running,bool sleep = false}) async {
  return showModalBottomSheet<int>(
    context:context,useSafeArea:true,isScrollControlled:true,
    constraints:const BoxConstraints(maxWidth:560),
    builder:(_) => _MinutePanel(title,initial,running,sleep),
  );
}

class _MinutePanel extends StatefulWidget {
  const _MinutePanel(this.title,this.initial,this.running,this.sleep);
  final String title;
  final int initial;
  final DateTime? running;
  final bool sleep;
  @override
  State<_MinutePanel> createState() => _MinutePanelState();
}

class _MinutePanelState extends State<_MinutePanel> {
  late final text = TextEditingController(text:(
      widget.initial < 1 || widget.initial > 525600 ? 30 : widget.initial).toString());
  late bool enabled = !widget.sleep || widget.running != null;
  bool edited = false;
  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext ctx) {
      final title = widget.title, running = widget.running, sleep = widget.sleep;
      final minutes = int.tryParse(text.text);
      final valid = minutes != null && minutes >= 1 && minutes <= 525600;
      return SafeArea(child:Padding(padding:EdgeInsets.only(bottom:MediaQuery.viewInsetsOf(ctx).bottom),
        child:Column(mainAxisSize:MainAxisSize.min,children:[
        Flexible(child:SingleChildScrollView(padding:const EdgeInsets.fromLTRB(20,12,20,0),child:Column(
        mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,
        children:[
          Row(children:[
            Expanded(child:Text(title,style:Theme.of(ctx).textTheme.titleLarge)),
            if (sleep) Switch(value:enabled,onChanged:(v) => setState(() => enabled = v)),
            IconButton(tooltip:'关闭',onPressed:() => Navigator.pop(ctx),icon:const Icon(Icons.close)),
          ]),
          if (running != null) Text('预计 ' + _clockText(running.hour * 60 + running.minute) + ' 暂停播放'),
          if (sleep) const Text('结束前 30 秒提醒。到点暂停播放，保留独立录制。'),
          const SizedBox(height:12),
          LayoutBuilder(builder:(context,box) {
            final columns = (box.maxWidth / (70 * MediaQuery.textScalerOf(ctx).scale(1))).floor().clamp(1,4);
            return Wrap(spacing:8,runSpacing:8,children:[
              for (final m in const [15,30,45,60,90,120,240,480])
                SizedBox(width:(box.maxWidth - (columns-1)*8) / columns,
                  child:FilledButton.tonal(
                    autofocus:m == 15,
                    style:FilledButton.styleFrom(padding:const EdgeInsets.symmetric(horizontal:2),
                      minimumSize:const Size(48,42),
                      backgroundColor:enabled && minutes == m ? Theme.of(ctx).colorScheme.primary : null,
                      foregroundColor:enabled && minutes == m ? Theme.of(ctx).colorScheme.onPrimary : null),
                    onPressed:() => setState(() {
                      enabled = true;
                      edited = true;
                      text.text = m.toString();
                    }),child:Text(m.toString()+' 分钟',textAlign:TextAlign.center))),
            ]);
          }),
          const SizedBox(height:14),
          TextField(controller:text,keyboardType:TextInputType.number,
            inputFormatters:[FilteringTextInputFormatter.digitsOnly,LengthLimitingTextInputFormatter(6)],
            onChanged:(_) => setState(() { enabled = true; edited = true; }),
            decoration:InputDecoration(labelText:'自定义时长',suffixText:'分钟',helperText:'1 至 525600 分钟',
              errorText:enabled && !valid ? '请输入 1 至 525600 的整数' : null)),
          const SizedBox(height:12),
        ]))),
        const Divider(height:1),
        Padding(padding:const EdgeInsets.fromLTRB(20,10,20,12),child:OverflowBar(spacing:12,alignment:MainAxisAlignment.end,children:[
            TextButton(onPressed:() => Navigator.pop(ctx),child:const AstraText('取消')),
            FilledButton(onPressed:enabled && !valid ? null : () =>
              Navigator.pop(ctx,!enabled ? 0 : running != null && !edited ? null : minutes),
              child:Text(enabled ? '确认' : '关闭定时')),
          ])),
        ],
      )));
  }
}

class _SleepWarning extends StatefulWidget {
  const _SleepWarning(this.end);
  final DateTime end;
  @override
  State<_SleepWarning> createState() => _SleepWarningState();
}

class _SleepWarningState extends State<_SleepWarning> {
  Timer? ticker;
  @override
  void initState() {
    super.initState();
    ticker = Timer.periodic(const Duration(milliseconds:500),(_) {
      if (mounted) setState(() {});
    });
  }
  @override
  void dispose() {
    ticker?.cancel();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final left = (widget.end.difference(DateTime.now()).inMilliseconds / 1000).ceil().clamp(0,30);
    return AlertDialog(
      scrollable:true,
      icon:const Icon(Icons.bedtime_outlined),
      title:const Text('即将暂停播放'),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        Text(left.toString() + ' 秒',style:Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height:12),
        LinearProgressIndicator(value:left / 30),
      ]),
      actions:[
        TextButton(onPressed:() => Navigator.pop(context,0),child:const Text('取消定时')),
        FilledButton(autofocus:true,onPressed:() => Navigator.pop(context,15),child:const Text('延长 15 分钟')),
      ],
    );
  }
}

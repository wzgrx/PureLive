part of 'main.dart';

/// The phrase is never prefilled from a server password or retained by the
/// form. A cancelled operation releases an unclaimed scheduling key.
class _BackupPhrase<T> extends StatefulWidget {
  const _BackupPhrase({required this.create,required this.apply,required this.current});
  final bool create;
  final Future<T> Function(String) apply;
  final bool Function() current;
  @override
  State<_BackupPhrase<T>> createState()=>_BackupPhraseState<T>();
}

class _BackupPhraseState<T> extends State<_BackupPhrase<T>> {
  final first=TextEditingController(),repeat=TextEditingController();
  bool busy=false;
  String? error;

  @override
  void dispose() {
    first.dispose();
    repeat.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy) return;
    if (!widget.current()) { Navigator.pop(context); return; }
    final value=first.text;
    try {
      BackupLock.validate(value);
      if (widget.create && value!=repeat.text) {
        setState(()=>error='两次输入的口令不同');
        return;
      }
    } on FormatException catch (e) {
      setState(()=>error=e.message);
      return;
    }
    setState(() {busy=true;error=null;});
    first.clear();
    repeat.clear();
    try {
      final result=await widget.apply(value);
      if (!mounted || !widget.current() || ModalRoute.of(context)?.isCurrent!=true) {
        if (result is BackupLock) result.dispose();
        if (mounted) setState(() {busy=false;error='备份位置变化或页面不可用，请返回后重试';});
        return;
      }
      Navigator.pop<T>(context,result);
    } catch (e) {
      if (mounted) setState(() {busy=false;error=_cloudError(e);});
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget field(TextEditingController controller,String label,bool last)=>TextField(
      controller:controller,obscureText:true,autocorrect:false,enableSuggestions:false,
      autofillHints:null,enableIMEPersonalizedLearning:false,
      enabled:!busy,autofocus:identical(controller,first),maxLength:256,
      textInputAction:last?TextInputAction.done:TextInputAction.next,
      onSubmitted:last?(_)=>unawaited(submit()):null,
      decoration:InputDecoration(labelText:label,counterText:'',border:const OutlineInputBorder()));
    return AlertDialog(scrollable:true,
      title:Text(widget.create?'设置备份口令':'打开加密备份'),
      content:SizedBox(width:420,child:Column(mainAxisSize:MainAxisSize.min,
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(widget.create
              ?'请使用与云盘密码不同的独立口令，至少 12 个字符。请妥善保存，恢复这个文件需要原口令。'
              :'请输入创建文件时的备份口令。验证成功后可预览内容。'),
          const SizedBox(height:16),
          field(first,'备份口令',!widget.create),
          if (widget.create) ...[const SizedBox(height:12),field(repeat,'再输入一次',true)],
          if (busy) ...[const SizedBox(height:12),const LinearProgressIndicator()],
          if (error!=null) Semantics(liveRegion:true,child:Text(error!,
              style:TextStyle(color:Theme.of(context).colorScheme.error))),
        ])),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(context),child:const AstraText('取消')),
        FilledButton(onPressed:busy?null:submit,child:Text(widget.create?'确认口令':'验证口令')),
      ]);
  }
}

Future<BackupLock?> _newBackupLock(BuildContext context,bool Function() current) =>
    showDialog<BackupLock>(context:context,barrierDismissible:false,
      builder:(_)=>_BackupPhrase<BackupLock>(create:true,current:current,apply:BackupLock.create));

class _AccountAttachment extends StatelessWidget {
  const _AccountAttachment(this.enabled,this.choose,{this.automatic=false});
  final bool enabled,automatic;
  final ValueChanged<bool>? choose;
  @override
  Widget build(BuildContext context)=>SwitchListTile(
    contentPadding:EdgeInsets.zero,
    title:const Text('加密备份并包含平台账号'),
    subtitle:Text(choose==null?'请先使用 HTTPS 并选择应用资料。':
      '整个备份使用独立口令加密。平台登录记录另受原设备密钥保护，换机请重新登录。'
      '不含云盘密码。'+(automatic?'本机会保存加密的计划密钥。':'')),
    value:enabled,onChanged:choose);
}

extension _OpenBackupFile on Host {
  Future<TransferPlan?> _decodeBackup(BuildContext ctx,Uint8List data,String name,
      {bool Function()? valid}) async {
    bool current()=>ctx.mounted && (valid?.call()??true);
    if (!current()) return null;
    if (!BackupLock.protected(data)) {
      if (name.toLowerCase().endsWith('.plb')) throw const Failure(Problem.malformed,'加密文件格式或版本不受支持');
      return store.readBackup(data);
    }
    if (mirror.occupied) throw const Failure(Problem.cancelled,'请结束屏幕共享后打开加密备份');
    bool allowed()=>current() && !mirror.occupied;
    final opened=await showDialog<OpenedBackup>(context:ctx,barrierDismissible:false,builder:(_)=>
      _BackupPhrase<OpenedBackup>(create:false,current:allowed,apply:(value)=>BackupLock.open(data,value)));
    if (opened==null || !allowed()) return null;
    final plan=await store.readOpenedBackup(opened);
    final hasProfile=plan.hasFollows || plan.hasOtherData;
    if (!allowed()) return null;
    if (opened.sites.isEmpty) return plan;
    final review=await opened.review(accounts);
    if (!allowed()) return null;
    final picked=<String>{};
    SignInSite? login;
    final result=await showDialog<bool>(context:ctx,builder:(dialog)=>StatefulBuilder(
      builder:(c,draw)=>AlertDialog(scrollable:true,title:const Text('加密备份已打开'),
        content:SizedBox(width:440,child:Column(mainAxisSize:MainAxisSize.min,
          crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Text(hasProfile?'应用资料包含 '+plan.favorites.length.toString()+' 个关注、'+plan.history.length.toString()+' 条历史。':'这份备份只有平台账号。'),
            const SizedBox(height:14),
            const Text('平台账号单独恢复。仅原设备密钥仍有效且本机没有该平台账号时可选。已有账号不会被替换。'),
            for (final site in opened.sites)
              if (!review.existing.contains(site.id) && !review.available.contains(site.id))
                ListTile(contentPadding:EdgeInsets.zero,title:Text(site.title),
                  subtitle:const Text('原设备密钥不可用，点此重新登录'),
                  trailing:const Icon(Icons.chevron_right),
                  onTap:(){login=site;Navigator.pop(c);})
              else CheckboxListTile(contentPadding:EdgeInsets.zero,title:Text(site.title),
                value:picked.contains(site.id),
                subtitle:Text(review.existing.contains(site.id)?'本机已有，保留原账号':
                    '原设备记录 · 恢复后可能需要重新登录'),
                onChanged:!review.available.contains(site.id)?null:(v)=>draw((){
                  if (v==true) { picked.add(site.id); } else { picked.remove(site.id); }
                })),
          ])),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(c),child:const AstraText('取消')),
          if (picked.isNotEmpty)
            FilledButton(onPressed:()=>Navigator.pop(c,true),child:Text('仅恢复所选账号（'+picked.length.toString()+'）'))
          else if (hasProfile)
            FilledButton(autofocus:true,onPressed:()=>Navigator.pop(c,false),child:const Text('预览应用资料')),
        ])));
    if (!allowed()) return null;
    if (login case final site?) {
      await Navigator.push<void>(ctx,MaterialPageRoute(builder:(_)=>_AccountEditor(this,site)));
      return null;
    }
    if (result==null) return null;
    if (!result) return plan;
    if (!await confirm(ctx,'恢复所选平台账号？','将添加原设备保存的登录记录。应用资料和已有账号保持不变。') ||
        !allowed()) return null;
    final restored=await review.restoreConfirmed(picked,current:allowed);
    if (current()) notice(ctx,'已恢复 '+restored.toString()+' 个平台的本机记录，请在平台账号页核对');
    return null;
  }
}

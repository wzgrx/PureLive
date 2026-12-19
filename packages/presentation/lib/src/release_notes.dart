part of '../astra_presentation.dart';

/// Display release text without rendering HTML, executing markup or loading
/// remote artwork. Links remain readable when the platform lacks a browser.
class _ReleaseNotes extends StatelessWidget {
  const _ReleaseNotes(this.source,{required this.television});
  final String source;
  final bool television;

  static final _marker=RegExp(r'^(#{1,6})\s+(.+)$');
  static final _point=RegExp(r'^[-*+]\s+');
  static final _inline=RegExp(r'\*\*([^*\n]{1,1024})\*\*|`([^`\n]{1,1024})`|\[([^\]\n]{1,256})\]\((https?://[^\s)]+)\)');
  static final _bar=RegExp(r'^:?-{2,}:?$');

  static String summary(String input) {
    final text=input.length>1200 ? input.substring(0,1200):input;
    return text.split('\n').map((s)=>s.trim()).where((s)=>s.isNotEmpty &&
        !_marker.hasMatch(s) && !s.startsWith('|')).take(3)
        .map((s)=>s.replaceFirst(_point,'').replaceAllMapped(_inline,
            (m)=>m[1]??m[2]??m[3]??'')).join(' ');
  }

  Widget _text(BuildContext context,String text,{int heading=0,bool bold=false}) {
    final colors=Theme.of(context).colorScheme;
    final base=television?18.0:15.0;
    final style=TextStyle(height:1.55,
        fontSize:base+(heading==0?0:heading==1?6:heading==2?4:2),
        fontWeight:bold || heading>0 ? FontWeight.w600:FontWeight.w400,
        color:television?_tvInk:colors.onSurface);
    final spans=<InlineSpan>[];
    var pos=0;
    for (final match in _inline.allMatches(text)) {
      if (pos<match.start) spans.add(TextSpan(text:text.substring(pos,match.start)));
      if (match[1]!=null) {
        spans.add(TextSpan(text:match[1],style:const TextStyle(fontWeight:FontWeight.w700)));
      } else if (match[2]!=null) {
        spans.add(TextSpan(text:match[2],style:TextStyle(fontFamily:'monospace',
          backgroundColor:television?_tvPanel:colors.surfaceContainerHighest)));
      } else {
        spans.add(TextSpan(text:match[3],style:const TextStyle(fontWeight:FontWeight.w600)));
        spans.add(TextSpan(text:' ('+match[4]!+')',style:TextStyle(
          fontSize:base-1,color:television?_tvSoft:colors.onSurfaceVariant)));
      }
      pos=match.end;
    }
    if (pos<text.length) spans.add(TextSpan(text:text.substring(pos)));
    final result=Text.rich(TextSpan(children:spans),style:style);
    return heading==0 ? result : Semantics(header:true,child:result);
  }

  List<String> _cells(String row) => row.trim().replaceFirst(RegExp(r'^\|'),'')
      .replaceFirst(RegExp(r'\|$'),'').split('|').map((s)=>s.trim()).toList();

  Widget _table(BuildContext context,List<String> labels,List<List<String>> rows) {
    final border=BorderSide(color:television?_tvSoft.withValues(alpha:.35):
        Theme.of(context).colorScheme.outlineVariant);
    return LayoutBuilder(builder:(ctx,box) {
      final min=MediaQuery.textScalerOf(ctx).scale(television?18:15)*7;
      if (box.maxWidth<labels.length*min) {
        return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          for (final cells in rows)
            Container(padding:const EdgeInsets.symmetric(vertical:9),
              decoration:BoxDecoration(border:Border(bottom:border)),
              child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                for (final (n,value) in cells.indexed) ...[
                  _text(ctx,labels[n],bold:true),_text(ctx,value),
                ],
              ])),
        ]);
      }
      return Table(border:TableBorder(horizontalInside:border,bottom:border),children:[
        for (final cells in [labels,...rows])
          TableRow(children:[
            for (final cell in cells) Padding(padding:const EdgeInsets.all(8),
                child:_text(ctx,cell,bold:identical(cells,labels))),
          ]),
      ]);
    });
  }

  @override
  Widget build(BuildContext context) {
    // Extremely large or unstructured logs stay selectable as plain text.
    final lines=source.split('\n');
    if (source.length>100000 || lines.length>1200) return Text(source,
        style:TextStyle(height:1.5,color:television?_tvInk:null));
    final content=<Widget>[];
    bool code=false;
    for (int i=0;i<lines.length;i++) {
      final line=lines[i].trim();
      if (line.startsWith('```')) {code=!code;continue;}
      if (line.isEmpty) continue;
      Widget item;
      final header=_marker.firstMatch(line);
      if (code) {
        item=Text(lines[i],style:TextStyle(fontFamily:'monospace',color:television?_tvSoft:null));
      } else if (header!=null) {
        item=_text(context,header[2]!,heading:header[1]!.length);
      } else if (line.contains('|') && i+2<lines.length && lines[i+1].contains('|')) {
        final head=_cells(line), divider=_cells(lines[i+1]);
        final rows=<List<String>>[];
        if (head.length>=2 && head.length<=12 && head.length==divider.length &&
            divider.every(_bar.hasMatch)) {
          for (int n=i+2;n<lines.length;n++) {
            if (!lines[n].contains('|')) break;
            final cells=_cells(lines[n]);
            if (cells.length!=head.length) break;
            rows.add(cells);
          }
        }
        if (rows.isEmpty) {item=_text(context,line);}
        else {i+=rows.length+1;item=_table(context,head,rows);}
      } else if (_point.hasMatch(line)) {
        item=Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
          _text(context,'•  ',bold:true),
          Expanded(child:_text(context,line.replaceFirst(_point,''))),
        ]);
      } else if (line=='---' || line=='***') {
        item=const Divider();
      } else {
        item=_text(context,line);
      }
      content.add(Padding(padding:EdgeInsets.only(
        top:header!=null && content.isNotEmpty ? 10:0,bottom:10),child:item));
    }
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:content);
  }
}

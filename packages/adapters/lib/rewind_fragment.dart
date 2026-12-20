part of 'playlist_relay.dart';

typedef _Atom = ({int type,int start,int end});

/// Check framing before an object becomes addressable on a longer timeline.
/// Playback and the media decoder still receive the original network response.
final class _FragmentShape {
  _FragmentShape(Uint8List source):data=ByteData.sublistView(source);
  final ByteData data;
  int _remaining=4096;

  Iterable<_Atom> _boxes(int from,int to) sync* {
    int pos=from;
    while(pos<to) {
      if (to-pos<8 || --_remaining<0) throw const FormatException();
      var length=data.getUint32(pos);
      final kind=data.getUint32(pos+4);
      var header=8;
      if (length==1) {
        if (to-pos<16) throw const FormatException();
        length=data.getUint64(pos+8);
        header=16;
      } else if (length==0) {
        length=to-pos;
      }
      if (length<header || length>to-pos) throw const FormatException();
      yield (type:kind,start:pos+header,end:pos+length);
      pos+=length;
    }
  }

  bool valid({required bool initialization, bool requireAudio = false}) {
    try {
      var brand=false,index=false,media=false,waiting=false;
      for(final box in _boxes(0,data.lengthInBytes)) {
        switch (box.type) {
          case 0x66747970: // ftyp
            if(!initialization || brand || box.end-box.start<8) return false;
            brand=true;
          case 0x6d6f6f76: // moov
            if(!initialization || !brand || index || !_movie(box, requireAudio)) return false;
            index=true;
          case 0x6d6f6f66: // moof
            if(initialization || waiting || !_fragment(box)) return false;
            waiting=true;
          case 0x6d646174: // mdat
            if(initialization || !waiting || box.end==box.start) return false;
            media=true;
            waiting=false;
          case 0x66726565: // free
          case 0x73747970: // styp
          case 0x73696478: // sidx
          case 0x70726674: // prft
          case 0x656d7367: // emsg
            break;
          default:
            return false;
        }
      }
      return initialization?brand && index:media && !waiting;
    } on FormatException {
      return false;
    }
  }

  bool _movie(_Atom moov, bool requireAudio) {
    var extendsMovie=false,video=false,audio=false;
    for (final box in _boxes(moov.start,moov.end)) {
      if (box.type==0x70737368) return false; // protected content
      if (box.type==0x6d766578) extendsMovie=box.start<box.end; // mvex
      if (box.type!=0x7472616b) continue;
      for(final child in _boxes(box.start,box.end)) {
        if(child.type!=0x6d646961) continue;
        for(final entry in _boxes(child.start,child.end)) {
          if(entry.type==0x68646c72 && entry.end-entry.start>=12) {
            final handler=data.getUint32(entry.start+8);
            if(handler==0x76696465) video=true; // vide
            if(handler==0x736f756e) audio=true; // soun
          }
          if(entry.type!=0x6d696e66) continue;
          for(final table in _boxes(entry.start,entry.end)) {
            if(table.type!=0x7374626c) continue;
            for(final row in _boxes(table.start,table.end)) {
              if(row.type!=0x73747364) continue;
              if(row.end-row.start<8) return false;
              for(final sample in _boxes(row.start+8,row.end)) {
                if(sample.type==0x656e6376 || sample.type==0x656e6361) return false;
              }
            }
          }
        }
      }
    }
    return extendsMovie && (requireAudio ? audio : video);
  }

  bool _fragment(_Atom moof) {
    var track=false,sequence=false;
    for(final box in _boxes(moof.start,moof.end)) {
      if(box.type==0x6d666864) sequence=box.end-box.start>=8;
      if(box.type!=0x74726166) continue;
      var header=false,time=false,run=false;
      for(final child in _boxes(box.start,box.end)) {
        final length=child.end-child.start;
        switch(child.type) {
          case 0x74666864: // tfhd
            if(length<8 || data.getUint32(child.start).isOdd) return false;
            header=true;
          case 0x74666474: // tfdt
            if(length<8 || data.getUint8(child.start)>1 ||
                data.getUint8(child.start)==1 && length<12) return false;
            time=true;
          case 0x7472756e: // trun
            if(length<8) return false;
            final flags=data.getUint32(child.start);
            final count=data.getUint32(child.start+4);
            int words=2+(flags&1)+(flags>>2&1);
            for(var n=8;n<=11;n++) {
              if((flags&(1<<n))!=0) words+=count;
            }
            if(count==0 || words*4>length) return false;
            run=true;
          case 0x73656e63: // senc
            return false;
        }
      }
      if(!header || !time || !run) return false;
      track=true;
    }
    return track && sequence;
  }
}

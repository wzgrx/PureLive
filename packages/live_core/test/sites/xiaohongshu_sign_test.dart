// Golden vectors produced by Catbus's own `static/xhs/xhs_core/js/sign.js`
// for the same a1, cookies, time, version and device material. A byte-level
// change to the port must fail here before it reaches a real room.
import 'package:live_core/src/sites/xiaohongshu/xiaohongshu_sign.dart';
import 'package:test/test.dart';

void main() {
  const cookies = {
    'a1': '1a2320fa4390oajt41mqrf0u7vq5g6rwx2vqml2qy50000812979',
    'webBuild': '6.57.6',
    'loadts': '1796136215748',
    'ets': '1796136215609',
    'xsecappid': 'xhs-pc-web',
    'webId': '1eff141c0e09a48ede696db645f8d99c',
  };

  test('mns0101 activation signature matches the upstream signer', () {
    final signature = xiaohongshuSignature(
      method: 'POST',
      uri: '/api/sns/web/v1/login/activate',
      cookies: cookies,
      data: {'client_public_key_base64': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA='},
      tier: '0101',
      seq: 1,
      envConst: 1335,
      envFpTail: const [249, 82, 103, 103, 201, 181, 131, 99, 94, 7, 68, 250, 132, 21],
      dslPair: 'null;123456',
      b1: '',
      xt: 1796136215801,
      version: 123456789,
      now: DateTime.fromMillisecondsSinceEpoch(1796136215800),
    );
    expect(signature.x3, _activationX3);
    expect(signature.xs, _activationXs);
    expect(signature.xsCommon, _activationCommon);
  });

  test('mns0301 room signature matches the upstream signer', () {
    final signature = xiaohongshuSignature(
      method: 'GET',
      uri: '/api/sns/red/live/web/v1/room/current_room_info',
      queryString: 'room_id=570565926808591739&request_user_id=6b0ebab10000000005039c04&source=web_live&client_type=1',
      cookies: cookies,
      seq: 2,
      envConst: 1352,
      envFpTail: const [249, 65, 103, 103, 201, 181, 131, 99, 94, 7, 68, 250, 132, 21],
      dslPair: 'null;123456',
      b1: '',
      xt: 1796136215901,
      version: 123456789,
      now: DateTime.fromMillisecondsSinceEpoch(1796136215900),
    );
    expect(signature.x3, _roomX3);
    expect(signature.xs, _roomXs);
  });
}

const _activationX3 =
    'mns0101_W9Qe4d4mYWmDEMETYkQ26fpWPTN9NYDKZXYWw3DNnuBDHjXZtS5TuRQ2WuWfNaezE2D1bbkyzyDzYmYFBFHgz1Odf6GQ9t9yxFT9IgMFjOIoLJS1LtvTatpS3P3jlKzvZiXyWKTd8eHPuJ0i82OCHQeuocmBE2C2DEMh/6hMnY3hJWH0wn5fcZg5B06utFJikcuDO';
const _activationXs =
    'XYS_2UQhPsHCH0c1+shAHjIj2erjwjQhyoPTqBPT49pjHjIj2eHjwjQgynEDJ74AHjIj2ePjwjQTJdPIP/ZlgMqELnLF8ezTnp4Tzrp+zpz8yMrU+f8IpMmL/0SwnLzNnSY8p7qAzrE14LQraBkGndz/+pzMLSrUp7pg8DEY8gkbPDclGfQ32gkEzok8JpSBcD8H87il/9zf+D4zwgcE2gYBpeSQ8FMByDRQJFltLAbP4o8LGgzILA+cP9kVa7k9nfSG2p4NpBch8LYc4LiIy/WU/F+HLnpMJ9+TcDLUcAQrzLMiNA8i/nE8P9YtpFWI49hM8f+y8ApsPe8M4r8tynT04LzOHjIj2ecjwjQ6GfkSG7cjNsQh+aHCH0z0G0HF+fQY8B+0G/P9+0PFGApDGnP7+0ZU+0rhP/ZEHdF=';
const _activationCommon =
    '2UQAPsHC+aIjqArjwjHjNsQhPsHCH0rjNsQhPaHCH0c1+shAHjIj2eHjwjQgynEDJ74AHjIj2ePjwjQhyoPTqBPT49pjHjIj2ecjwjH9N0L7N0GjNsQh+aHCH0bYP0PUPB8Y+ePEPBRYydcFPnMlqfGI4/49q/pd+dQ72eQ9qnMVPdbE+/ZIPeZhP/HE+ADjNsQh+jHCHjHVHdW7H0ijHjIj2eWjwfEMJBIVHdWEH0iTw/Plw/LFwePANsQhP/Zjw0ZVHdWlPaHCHfE6qfMYJsHVHdWlPjHCHfEMJBIvP/HA+eL9HdF=';
const _roomX3 =
    'mns0301_gRaKqbzDEfXfFdmlvD0id5w2taShR85V1gjxYGkI2j0Q7I4d7PmiS6GiXHXQyY5OuXfibmNo1Vi3u3hZNJs7PHQd1hljOsm7ViH0+DnFzKUDTdVT+AjA0JHKXS3XLGSm5+MCnpsRzRJPUaT3lBFKSndVZlciE0JRIk0OHNRRTMcBpC++PrGwvXEOaDMSMmqm';
const _roomXs =
    'XYS_2UQhPsHCH0c1+shAHjIj2erjwjQhyoPTqBPT49pjHjIj2eHjwjQgynEDJ74AHjIj2ePjwjQTJdPIPAZlg94aGLTlGdkrzn8G8D8DJnl9zemk8ep7PdzYL9YawepnPn4x2bSoyFDUy0mz+FDF8e4cJnS/+D4knrYGLgS8+LRMnB8kGfMwJAbny/+MP9Yy/DkA+MmHLnclyBlx/7+T+M8kaeZ3zBEB2DTpzbzDpSc3cnkmPrkHaMY/PMYPzM+T+aT+c9EIqMQCLDkcpnbLP9lszDT/Jfznnfl0yLLIaSQQyAmOarEaLSz+GFQIcUV3LoQo478GzLRYzrM//nMlJaHVHdWFH0ijHjIj2eLjwjQSGf+DG9PF+B+YGADAG/DAweYDP0WEG9p0+nH7GALl8sQR';

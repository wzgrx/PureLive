# Bundled chat emoticons — provenance

The JSON tables and the images under `images/<site>/` are the sites' own
chat emoticons, kept so chat lines and flying danmaku can show the picture
the platform shows. They are collected from each site for interoperability;
copyright stays with the site and the streamer who published them. Nothing
here grants a licence to the artwork, and the repository's AGPL-3.0
`LICENSE` covers the application code, not these images.

| Directory | Source |
| --- | --- |
| `bilibili/` | Bilibili live room emoji panel (`api.live.bilibili.com/xlive/web-ucenter/v2/emoticon/GetEmoticons`) |
| `douyin/` | Douyin live chat emoji list |
| `douyu/` | Douyu live room emoticon list |
| `huya/` | Huya live room emoji list |
| `kuaishou/` | Kuaishou live chat emoji list |
| `soop/` | SOOP `signature_emoticon_api.php` (`work=list`, `v=tier`); per-room pictures under the answer's `img_path` (usually `https://static.file.sooplive.com/signature_emoticon/<roomId>/`) |

The SOOP table is not a global set: the room's signature emoticons are
room-scoped. Static SOOP images under `images/soop/` are the app's bundled
fallback set; live room pictures are addressed by URL from the room's own
answer (`LiveMessage.emotes`) and are not downloaded into this directory.

If a rights holder wants a picture removed, open an issue in the repository
and the file and its table entry will be dropped.

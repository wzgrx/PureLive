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
| `soop/` | SOOP `https://st.sooplive.com/api/emoticons.php` (`default` and `subscribe` groups). Entries flagged `isDeprecated` are left out; pictures are the answer's `small_url` + `fileName` |
| `xiaohongshu/` | Xiaohongshu's own emoji detail (`https://edith.xiaohongshu.com/api/im/redmoji/detail`), keyed by the `image_name` code the chat writes; file names are the CDN basenames, extension included |

SOOP `fileName`s are flattened with `/` → `_` (`starcollege/star207.png`
becomes `starcollege_star207.png`). PNG and JPEG downloads are encoded as
WebP in place, keeping the original file name, so a `.png` file here holds
WebP bytes. Xiaohongshu files go through `tools/emoji/xhs` with sharp and are never
renamed: PNG/JPEG are encoded as WebP bytes but keep the `.png`/`.jpg` name.
A GIF keeps its original bytes under `tools/emoji/xhs/sources/`; the app copy
with the same `.gif` name is animated WebP only when its frame count equals the
source, otherwise it stays the original GIF. Deprecated entries are not
downloaded, and their old local files are removed when the table is regenerated. Room signature emoticons are
separate and room-scoped; they are addressed by URL from the room's own
answer (`LiveMessage.emotes`) and are not stored here.

If a rights holder wants a picture removed, open an issue in the repository
and the file and its table entry will be dropped.

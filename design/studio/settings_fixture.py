"""Rebuild the platform-neutral Flutter settings test input from the Studio catalogue."""
import json
from pathlib import Path
folder=Path(__file__).resolve().parent
catalog=json.loads((folder/'inventory.json').read_text('utf8'))
path=folder.parents[1]/'native/astra_ui/test/options_catalog.json'
rows=[]
for x in catalog['surfaces']+catalog['searchOnly']:
 if not x['id'].startswith(('setting.','search.','category.')):continue
 category=x['id'].startswith('category.')
 name=('小窗弹幕' if x.get('section')=='小窗弹幕' else '弹幕与屏蔽' if x['categoryKey']=='danmaku' else x.get('subpage') or x.get('category') or x.get('section') or '其他设置')
 appearance=not category and x['categoryKey']=='appearance' and not x.get('subpageKey') and x['id'].startswith('setting.')
 detail=[x.get(k)for k in ('category','subpage','cluster')]
 hint=' › '.join(dict.fromkeys(a for a in detail if a and a!=name))
 rows.append(dict(id=x['id'],title=x['title'],section=x['navGroup'] if category else x['cluster'] if appearance else name,
   appearance=appearance,availability=x.get('availability') or '通用',hint=hint or x.get('section') or ''))
assert len(rows)==len({r['id'] for r in rows})
path.write_text(json.dumps(rows,ensure_ascii=False,indent=1)+'\n','utf8')
print(len(rows),'settings entries including categories')

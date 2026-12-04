// Offline assertions execute the fixed production operation; no website or account access.
const assert = require('node:assert/strict');
const fs = require('node:fs'), vm = require('node:vm'), path = require('node:path');
const root = path.resolve(__dirname, '../..');
const file = root + '/packages/live_vod/lib/src/catalog/instagram.dart';
const source = fs.readFileSync(file, 'utf8');
const prefix = "const _operation = r'''";
assert.ok(source.includes(prefix), 'Missing fixed Instagram operation');
const operation = source.slice(source.indexOf(prefix) + prefix.length, source.lastIndexOf("''';"));
const origin = 'https://www.instagram.com';
const pk = '1234567890123456789', id = 'POLARIS_' + pk, shortcode = 'Generated_1';
const node = { code: shortcode, pk, id, caption: { text: 'Generated title' }, display_uri: 'https://scontent-test.cdninstagram.com/generated.jpg', user: { full_name: 'Generated author' }, video_versions: [{ url: 'https://scontent-test.cdninstagram.com/generated.mp4?synthetic=1' }] };
const wrapped = data => ({ require: [['ScheduledServerJS', 'handle', null, [{ __bbox: { require: [['RelayPrefetchedStreamCache', 'add', null, ['generated', { __bbox: { result: { data } } }]]] } }]]] });
const home = { popular_search_home_sections: [{ entries_connection: { edges: [{ node: { keyword: { keyword_text: 'generated game', page_url: origin + '/popular/generated%20game/?utm_source=public', featured_reel_media: node } } }] } }] };
const page = { xig_logged_out_popular_search_media_info: { edges: [{ node }], page_info: { has_next_page: true } } };
async function run(options, data, { canonical = options.page, password = false, relay = true } = {}) {
  let clock = 0;
  const url = new URL(options.page);
  const context = { URL, Promise, Date: { now: () => clock += 12000 }, setTimeout: fn => queueMicrotask(fn), location: { origin: url.origin, pathname: url.pathname }, document: { querySelector: selector => selector.includes('canonical') ? { href: canonical } : password ? {} : null, querySelectorAll: () => [{ textContent: JSON.stringify(relay ? wrapped(data) : { untrusted: { __bbox: { result: { data } } } }) }] } };
  return await vm.runInNewContext('(async()=>{' + operation.replace('__PURELIVE_INSTAGRAM_OPTIONS__', JSON.stringify(options)) + '})()', context, { timeout: 2000 });
}
(async () => {
  const results = [];
  async function test(name, body) { try { if (!await body()) throw Error('contract assertion'); results.push({ name, passed: true }); } catch (error) { results.push({ name, passed: false, error_type: error.name }); } }
  await test('typed Relay categories preserve keyword and strip only marketing query', async () => { const x = await run({ mode: 'categories', page: origin + '/explore/' }, home, { canonical: origin + '/popular/' }); return x.kind === 'categories' && x.categories[0].keyword === 'generated game' && x.categories[0].path === '/popular/generated%20game/'; });
  await test('current category reports finite batch and real server-more separately', async () => { const x = await run({ mode: 'page', page: origin + '/popular/generated%20game/', keyword: 'generated game' }, page); return x.kind === 'catalog' && x.items[0].pk === pk && x.items[0].id === id && x.serverHasMore === true && x.finiteSnapshot === true && x.items[0].cover.endsWith('.jpg'); });
  await test('discovery caps the current snapshot at twelve', async () => { const data = { xig_logged_out_popular_search_media_info: { edges: Array.from({ length: 14 }, () => ({ node })), page_info: { has_next_page: true } } }; const x = await run({ mode: 'page', page: origin + '/popular/generated/', keyword: 'generated' }, data); return x.kind === 'catalog' && x.items.length === 12; });
  await test('optional login input does not override exact public detail', async () => { const x = await run({ mode: 'detail', page: origin + '/reel/' + shortcode + '/', shortcode, pk, id }, { xig_polaris_media: { if_not_gated_logged_out: node } }, { password: true }); return x.kind === 'detail' && x.pk === pk && x.variants.length === 1; });
  await test('gated selected detail is terminal login without media', async () => { const x = await run({ mode: 'detail', page: origin + '/reel/' + shortcode + '/', shortcode, pk, id }, { xig_polaris_media: { if_not_gated_logged_out: null } }); return x.kind === 'login' && !x.variants; });
  await test('a different shortcode never contributes its media', async () => { const x = await run({ mode: 'detail', page: origin + '/reel/' + shortcode + '/', shortcode, pk, id }, { xig_polaris_media: { if_not_gated_logged_out: { ...node, code: 'Other_1' } } }); return x.kind === 'unavailable' && !x.variants; });
  await test('SPA old home canonical cannot stand in for the new category', async () => { const x = await run({ mode: 'page', page: origin + '/popular/generated/', keyword: 'generated' }, page, { canonical: origin + '/popular/' }); return x.kind === 'uninitialized' && !x.items; });
  await test('JSON outside typed RelayPrefetchedStreamCache is not accepted', async () => { const x = await run({ mode: 'page', page: origin + '/popular/generated/', keyword: 'generated' }, page, { relay: false }); return x.kind === 'uninitialized'; });
  await test('rounded numeric pk cannot become an empty valid feed', async () => { const data = { xig_logged_out_popular_search_media_info: { edges: [{ node: { ...node, pk: 1234567890123456789 } }], page_info: { has_next_page: false } } }; const x = await run({ mode: 'page', page: origin + '/popular/generated/', keyword: 'generated' }, data); return x.kind === 'uninitialized'; });
  await test('encoded slash in a public category is rejected', async () => { const data = { popular_search_home_sections: [{ entries_connection: { edges: [{ node: { keyword: { keyword_text: 'generated', page_url: origin + '/popular/a%2Fb/' } } }] } }] }; const x = await run({ mode: 'categories', page: origin + '/explore/' }, data, { canonical: origin + '/popular/' }); return x.kind === 'uninitialized'; });
  for (const slug of ['spotifywrapped', 'fitness', 'examples']) await test('production popular accepts ordinary slug ' + slug, async () => { const data = { popular_search_home_sections: [{ entries_connection: { edges: [{ node: { keyword: { keyword_text: slug, page_url: origin + '/popular/' + slug + '/' } } }] } }] }; const x = await run({ mode: 'categories', page: origin + '/explore/' }, data, { canonical: origin + '/popular/' }); return x.kind === 'categories'; });
  for (const number of [0, 31, 127, 0xfeff]) await test('production popular rejects control U+' + number.toString(16), async () => { const data = { popular_search_home_sections: [{ entries_connection: { edges: [{ node: { keyword: { keyword_text: 'generated', page_url: origin + '/popular/a' + String.fromCharCode(number) + 'b/' } } }] } }] }; const x = await run({ mode: 'categories', page: origin + '/explore/' }, data, { canonical: origin + '/popular/' }); return x.kind === 'uninitialized'; });
  assert.equal(results.every(result => result.passed), true, results.filter(result => !result.passed).map(result => result.name).join('; '));
  console.log('Instagram public contracts passed: ' + results.length + ' offline production-script cases');
})().catch(error => { console.error(error); process.exitCode = 1; });

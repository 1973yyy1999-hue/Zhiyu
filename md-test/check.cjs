const assert = require('node:assert/strict');
global.window = {};
require('../ui/markdown.js');
const md = window.renderMarkdown;
assert.equal(md('## 标题\nHello, **world**!\n*here*'),'<h2>标题</h2><p>Hello, <strong>world</strong>!<br><em>here</em></p>');
assert.match(md('---\n> **A**\n>\n> 1. Start\n>    - child\n>    - next\n> 2. Done'), /<blockquote><p><strong>A<\/strong><\/p><ol start="1"><li><p>Start<\/p><ul><li><p>child<\/p><\/li><li><p>next<\/p><\/li><\/ul><\/li><li><p>Done<\/p><\/li><\/ol><\/blockquote>/);
assert.match(md('~~x~~ `foo` _bar_'), /<del>x<\/del> <code>foo<\/code> <em>bar<\/em>/);
assert.match(md('~~~js\nconst value = "<script>"\n~~~'), /data-copy-code>复制代码<\/button><pre><code>const value = &quot;&lt;script&gt;&quot;<\/code>/);
assert.match(md('| A | B |\n| -- | :--: |\n| x | **y** |'),/<td>x<\/td><td class="md-center"><strong>y<\/strong><\/td>/);
assert.match(md('[网页](https://example.com/test(a)?s=1&a=2)'), /<a href="https:\/\/example.com\/test\(a\)\?s=1&amp;a=2"/);
for (const input of [
  '<img src="http://evil.org"/>', '![alt](https://example.com)', '<iframe srcdoc="...">',
  '[a](javascript:alert(1))', '[a](javascri&#112;t:alert(1))', '[a](data:text/html,hi)',
  '~~~"><script>\n</code><svg>\n~~~', '\\<script>alert(1)', '<https://bad\"onerror=alert(1)>',
  '[a](file:///private/etc/hosts)', '[a](https://evil.com\\foo)', '[a](https://example.com@evil.org)'
]) assert.doesNotMatch(md(input), /<\/?(?:iframe|svg|img|script|a)\b/);
const alphabet = '\n#-*~_`> <>()![]123+.|\\';
for (let i=0;i<5000;i++) {
  const s = Array.from({length:250}, () => alphabet[Math.floor(Math.random()*alphabet.length)]).join('');
  assert.equal(typeof md(s), 'string');
}
console.log('passed');

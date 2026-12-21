/* Small chat-oriented Markdown renderer. Raw HTML, embeds and remote media are inert.
   User-supplied values are always escaped at the point where they enter the markup. */
(() => {
  'use strict';
  const entities = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' };
  const escape = value => value.replace(/[&<>"']/g, ch => entities[ch]);
  const special = /[\\`*~_[!<\n]/g;
  const word = c => !!c && /[a-zA-Z0-9]/.test(c);
  const url = s => {
    if (!/^https?:\/\//i.test(s) || /[\u0000-\u0020<>"\\]/.test(s)) return '';
    try {
      const value = new URL(s);
      return value.hostname && !value.username && !value.password ? value.href : '';
    } catch (_) { return ''; }
  };
  const link = (href, label) => '<a href="' + escape(href) +
    '" target="_blank" rel="noreferrer noopener">' + label + '</a>';

  function inline(s, allowLinks = true) {
    const out = [], open = [];
    let pos = 0, noMoreLabels = false, noMoreAngles = false;
    while (pos < s.length) {
      special.lastIndex = pos;
      const match = special.exec(s);
      if (!match) { out.push(escape(s.slice(pos))); break; }
      const i = match.index, ch = s[i];
      out.push(escape(s.slice(pos, i)));
      pos = i + 1;
      if (ch === '\n') { out.push('<br>'); continue; }
      if (ch === '\\' && /[!-/:-@[-`{-~]/.test(s[pos] || '')) {
        out.push(escape(s[pos++])); continue;
      }
      if (ch === '`') {
        while (s[pos] === '`') pos++;
        const mark = s.slice(i, pos), end = s.indexOf(mark, pos);
        if (end < 0) { out.push(mark); continue; }
        let code = s.slice(pos, end).replace(/\n/g, ' ');
        if (code.startsWith(' ') && code.endsWith(' ') && code.trim()) code = code.slice(1, -1);
        out.push('<code>' + escape(code) + '</code>');
        pos = end + mark.length;
        continue;
      }
      if (ch === '<' && allowLinks && !noMoreAngles && /^https?:\/\//i.test(s.slice(pos, pos + 8))) {
        const end = s.indexOf('>', pos);
        noMoreAngles = end < 0;
        const display = end > pos && s.slice(pos, end), href = display && url(display);
        if (href) { out.push(link(href, escape(display))); pos = end + 1; continue; }
      }
      const image = ch === '!' && s[pos] === '[';
      if ((image || ch === '[') && allowLinks && !noMoreLabels) {
        const start = image ? pos + 1 : pos;
        const end = s.indexOf(']', start);
        noMoreLabels = end < 0;
        if (end >= start && s[end + 1] === '(' && !s.slice(start, end).includes('[')) {
          let j = end + 2, level = 1;
          for (; j < s.length && s[j] !== '\n'; j++) {
            if (s[j] === '(') level++;
            if (s[j] === ')' && --level === 0) break;
          }
          if (!level) {
            const label = s.slice(start, end), href = url(s.slice(end + 2, j).trim());
            out.push(!image && href ? link(href, inline(label || href, false)) : escape(label));
            pos = j + 1;
            continue;
          }
        }
      }
      if (ch === '*' || ch === '_' || ch === '~') {
        while (s[pos] === ch) pos++;
        const run = pos - i;
        if (run > 3 || (ch === '~' && run !== 2) ||
            (ch === '_' && word(s[i - 1]) && word(s[pos]))) {
          out.push(s.slice(i, pos)); continue;
        }
        let count = run;
        while (count) {
          const prev = open[open.length - 1];
          if (prev && prev.char === ch && prev.n <= count && !/\s/.test(s[i - 1])) {
            open.pop();
            out[prev.index] = '<' + prev.tag + '>';
            out.push('</' + prev.tag + '>');
            count -= prev.n;
          } else if (!s[pos] || /\s/.test(s[pos]) || open.length >= 32) {
            out.push(ch.repeat(count)); break;
          } else {
            const n = Math.min(count, 2);
            const tag = ch === '~' ? 'del' : n === 2 ? 'strong' : 'em';
            open.push({char: ch, n, tag, index: out.length});
            out.push(ch.repeat(n));
            count -= n;
          }
        }
        continue;
      }
      out.push(escape(ch));
    }
    return out.join('');
  }

  const list = /^( *)([-+*]|\d{1,9}[.)])( +)(.*)$/;
  const fence = /^ {0,3}(`{3,}|~{3,})(.*)$/;
  const quote = /^ {0,3}> ?/;
  const heading = /^ {0,3}(#{1,6}) +(.+)$/;
  const rule = /^ {0,3}(?:(?:- *){3,}|(?:_ *){3,}|(?:\* *){3,})$/;
  const isNumbered = marker => /\d/.test(marker);
  const cells = s => s.trim().replace(/^\||(?<!\\)\|$/g, '').split(/(?<!\\)\|/).map(c => c.trim());

  function tableHeader(lines, i) {
    if (!lines[i].includes('|') || !lines[i+1] || !lines[i+1].includes('|')) return null;
    const row = cells(lines[i+1]);
    if (row.length > 64 || row.length !== cells(lines[i]).length || !row.every(s => /^:?-+:?$/.test(s))) return null;
    return row.map(s => s.endsWith(':') ? s.startsWith(':') ? 'md-center' : 'md-right' : '');
  }

  function blocks(lines, depth) {
    if (depth > 18) return '<p>' + escape(lines.join('\n')).replace(/\n/g, '<br>') + '</p>';
    const out = [];
    let i = 0;
    while (i < lines.length) {
      const line = lines[i];
      let m;
      if (!line.trim()) { i++; continue; }
      if ((m = line.match(fence))) {
        const lang = m[2].trim().split(/\s+/)[0].slice(0, 40);
        const close = new RegExp('^ {0,3}' + m[1][0] + '{' + m[1].length + ',} *$');
        const start = ++i;
        while (i < lines.length && !close.test(lines[i])) i++;
        out.push('<div class="md-fence"><span class="md-lang">' + escape(lang || '代码') +
          '</span><button type="button" data-copy-code>复制代码</button><pre><code>' +
          escape(lines.slice(start, i).join('\n')) + '</code></pre></div>');
        i++; continue;
      }
      if ((m = line.match(heading))) {
        const tag = 'h' + m[1].length;
        out.push('<' + tag + '>' + inline(m[2].replace(/ +#+ *$/, '')) + '</' + tag + '>');
        i++; continue;
      }
      if (rule.test(line)) { out.push('<hr>'); i++; continue; }
      if (quote.test(line)) {
        const content = [];
        while (i < lines.length && quote.test(lines[i])) content.push(lines[i++].replace(quote, ''));
        out.push('<blockquote>' + blocks(content, depth + 1) + '</blockquote>');
        continue;
      }
      if ((m = line.match(list))) {
        const ordered = isNumbered(m[2]), indent = m[1].length, tag = ordered ? 'ol' : 'ul';
        out.push('<' + tag + (ordered ? ' start="' + parseInt(m[2], 10) + '"' : '') + '>');
        while (i < lines.length && (m = lines[i].match(list)) &&
               m[1].length === indent && isNumbered(m[2]) === ordered && !rule.test(lines[i])) {
          const content = [m[4]];
          const width = indent + m[2].length + m[3].length;
          i++;
          while (i < lines.length) {
            const item = lines[i];
            if (!item.trim()) { content.push(''); i++; continue; }
            const spaces = item.match(/^ */)[0].length;
            if (spaces <= indent) break;
            content.push(item.slice(Math.min(width, spaces)));
            i++;
          }
          out.push('<li>' + blocks(content, depth + 1) + '</li>');
        }
        out.push('</' + tag + '>'); continue;
      }
      const align = tableHeader(lines, i);
      if (align) {
        const row = (s, tag) => {
          const columns = cells(s);
          return '<tr>' + columns.map((value, n) => {
            const cls = align[n];
            return '<' + tag + (cls ? ' class="' + cls + '"' : '') +
              '>' + inline(value) + '</' + tag + '>';
          }).join('') + '</tr>';
        };
        out.push('<div class="md-table"><table><thead>' + row(line, 'th') + '</thead><tbody>');
        i += 2;
        while (i < lines.length && lines[i].includes('|') && !fence.test(lines[i])) {
          out.push(row(lines[i++], 'td'));
        }
        out.push('</tbody></table></div>'); continue;
      }
      const start = i++;
      while (i < lines.length && lines[i].trim() && !fence.test(lines[i]) &&
             !heading.test(lines[i]) && !quote.test(lines[i]) && !rule.test(lines[i]) &&
             !list.test(lines[i]) && !tableHeader(lines, i)) i++;
      out.push('<p>' + inline(lines.slice(start, i).join('\n')) + '</p>');
    }
    return out.join('');
  }

  window.renderMarkdown = text => blocks(String(text ?? '').replace(/\r\n?/g, '\n')
    .replace(/\0/g, '\uFFFD').split('\n'), 0);
})();

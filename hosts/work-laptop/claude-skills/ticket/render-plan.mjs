// Renders a ticket plan (Markdown) into the HTML page that is published as an
// Artifact. Usage (from the repo, so `marked` resolves):
//   direnv exec . node /home/maudi/.claude/skills/ticket/render-plan.mjs <plan.md> <plan.html> <KEY> <branch> <status line> <page name>
import { readFileSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { join } from 'node:path';

const [, , source, target, key, branch, status, pageName] = process.argv;
const require = createRequire(join(process.cwd(), 'package.json'));
const { marked } = require('marked');

const escapeHtml = (text) =>
  text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');

const markdown = readFileSync(source, 'utf8');
const lines = markdown.split('\n');

// The page has its own header: take the title out of the body, and drop the
// link to the page itself.
const titleLine = lines.find((line) => line.startsWith('# ')) ?? `# ${key}`;
const title = titleLine.replace(/^# /, '').replace(new RegExp(`^${key}:\\s*`), '');
const body = lines
  .filter(
    (line) =>
      line !== titleLine &&
      !line.startsWith('Plan page:') &&
      !line.startsWith('Status:'),
  )
  .join('\n');

const slug = (text) =>
  text
    .toLowerCase()
    .replace(/<[^>]+>/g, '')
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '');

const sections = [];
let html = marked.parse(body, { gfm: true });

html = html.replace(/<h2>(.*?)<\/h2>/g, (_, heading) => {
  const id = slug(heading);
  sections.push({ id, heading });
  return `<h2 id="${id}">${heading}</h2>`;
});
// Open questions and review findings start with a bold label: make it scannable.
html = html.replace(
  /<p><strong>(Q\d+)\.\s*(.*?)<\/strong>/g,
  (_, number, label) =>
    `<p class="question" id="${number.toLowerCase()}"><span class="tag">${number}</span><strong>${label}</strong>`,
);
html = html.replace(/<pre>/g, '<pre tabindex="0">');
html = html.replace(/<table>/g, '<div class="table"><table>').replace(/<\/table>/g, '</table></div>');

const toc = sections
  .map(({ id, heading }) => `<li><a href="#${id}">${heading}</a></li>`)
  .join('\n        ');

const page = `<title>${escapeHtml(key)} ${escapeHtml(pageName)}</title>
<meta name="claude:viewport-fit-sides" content="cover">
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600&family=Space+Grotesk:wght@500;600&family=JetBrains+Mono:wght@400;500&display=swap">
<style>
  /* Layout: one reading column for a working document; the header names the
     ticket, a short contents list jumps to the sections, questions carry a tag. */
  :root {
    --bg: #f7f9f8;
    --surface: #ffffff;
    --fg: #17201c;
    --muted: #5b6963;
    --line: #dbe3df;
    --accent: #0b6e4f;
    --accent-soft: #e2f1eb;
    --attention: #a3195b;
    --attention-soft: #fbe6ef;
    --code-bg: #eef3f1;
    --font-text: 'Inter', system-ui, -apple-system, 'Segoe UI', sans-serif;
    --font-display: 'Space Grotesk', 'Inter', system-ui, sans-serif;
    --font-mono: 'JetBrains Mono', ui-monospace, 'SFMono-Regular', Menlo, Consolas, monospace;
  }
  @media (prefers-color-scheme: dark) {
    :root:not([data-theme="light"]) {
      --bg: #111715;
      --surface: #18201d;
      --fg: #e6edea;
      --muted: #9aaaa3;
      --line: #2b3632;
      --accent: #5fd0a6;
      --accent-soft: #17322a;
      --attention: #f38bb8;
      --attention-soft: #3a1a29;
      --code-bg: #1d2623;
      color-scheme: dark;
    }
  }
  :root[data-theme="dark"] {
    --bg: #111715;
    --surface: #18201d;
    --fg: #e6edea;
    --muted: #9aaaa3;
    --line: #2b3632;
    --accent: #5fd0a6;
    --accent-soft: #17322a;
    --attention: #f38bb8;
    --attention-soft: #3a1a29;
    --code-bg: #1d2623;
    color-scheme: dark;
  }

  body {
    background: var(--bg);
    color: var(--fg);
    font-family: var(--font-text);
    font-size: 1rem;
    line-height: 1.6;
    padding-block: 2.5rem 4rem;
    padding-left: max(16px, env(safe-area-inset-left, 0px));
    padding-right: max(16px, env(safe-area-inset-right, 0px));
  }
  .page {
    max-width: 46rem;
    margin-inline: auto;
    display: flex;
    flex-direction: column;
    gap: 2rem;
    min-width: 0;
  }

  header {
    display: flex;
    flex-direction: column;
    gap: 0.75rem;
    padding-bottom: 1.5rem;
    border-bottom: 1px solid var(--line);
  }
  .eyebrow {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 0.5rem 0.75rem;
    font-size: 0.8125rem;
    color: var(--muted);
  }
  .key {
    font-family: var(--font-mono);
    font-weight: 500;
    color: var(--accent);
    background: var(--accent-soft);
    padding: 0.125rem 0.5rem;
    border-radius: 4px;
    text-decoration: none;
  }
  .key:hover { text-decoration: underline; }
  h1 {
    font-family: var(--font-display);
    font-size: clamp(1.625rem, 4vw, 2.125rem);
    font-weight: 600;
    line-height: 1.2;
    letter-spacing: -0.01em;
    margin: 0;
    text-wrap: balance;
  }
  .status { margin: 0; color: var(--muted); font-size: 0.9375rem; }
  .status code { font-size: 0.8125rem; }

  nav ul {
    list-style: none;
    margin: 0;
    padding: 0;
    display: flex;
    flex-wrap: wrap;
    gap: 0.375rem 1.25rem;
    font-size: 0.875rem;
  }
  nav a { color: var(--muted); text-decoration: none; }
  nav a:hover, nav a:focus-visible { color: var(--accent); text-decoration: underline; }

  main { min-width: 0; }
  main > :first-child { margin-top: 0; }
  h2 {
    font-family: var(--font-display);
    font-size: 1.375rem;
    font-weight: 600;
    line-height: 1.25;
    margin: 2.75rem 0 0.75rem;
    padding-top: 1.5rem;
    border-top: 1px solid var(--line);
    text-wrap: balance;
  }
  main > h2:first-child { border-top: 0; padding-top: 0; }
  h3 {
    font-family: var(--font-display);
    font-size: 1.0625rem;
    font-weight: 600;
    margin: 1.75rem 0 0.5rem;
  }
  p { margin: 0.75rem 0; }
  ul, ol { margin: 0.75rem 0; padding-left: 1.375rem; }
  li { margin: 0.3125rem 0; }
  li > ul, li > ol { margin: 0.25rem 0; }
  a { color: var(--accent); }
  a:focus-visible, pre:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  strong { font-weight: 600; }
  em { color: var(--muted); }

  code {
    font-family: var(--font-mono);
    font-size: 0.875em;
    background: var(--code-bg);
    padding: 0.0625rem 0.3125rem;
    border-radius: 4px;
    overflow-wrap: anywhere;
  }
  pre {
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: 6px;
    padding: 0.875rem 1rem;
    overflow-x: auto;
    font-size: 0.8125rem;
    line-height: 1.55;
    margin: 1rem 0;
  }
  pre code { background: none; padding: 0; font-size: inherit; overflow-wrap: normal; white-space: pre; }

  .question { margin-top: 1.25rem; }
  .tag {
    display: inline-block;
    font-family: var(--font-mono);
    font-size: 0.75rem;
    font-weight: 500;
    color: var(--attention);
    background: var(--attention-soft);
    padding: 0.0625rem 0.4375rem;
    border-radius: 4px;
    margin-right: 0.5rem;
    vertical-align: 0.0625rem;
  }

  .table { overflow-x: auto; margin: 1rem 0; }
  table { border-collapse: collapse; font-size: 0.9375rem; font-variant-numeric: tabular-nums; }
  th, td { text-align: left; padding: 0.4375rem 0.875rem 0.4375rem 0; border-bottom: 1px solid var(--line); vertical-align: top; }
  th { font-weight: 600; color: var(--muted); font-size: 0.8125rem; }

  footer {
    border-top: 1px solid var(--line);
    padding-top: 1rem;
    color: var(--muted);
    font-size: 0.8125rem;
  }
</style>

<div class="page">
  <header>
    <div class="eyebrow">
      <a class="key" href="https://medicalvalues.atlassian.net/browse/${escapeHtml(key)}">${escapeHtml(key)}</a>
      <span>Implementation plan</span>
    </div>
    <h1>${escapeHtml(title)}</h1>
    <p class="status">${status} Branch <code>${escapeHtml(branch)}</code>.</p>
    <nav aria-label="Sections">
      <ul>
        ${toc}
      </ul>
    </nav>
  </header>
  <main>
${html}
  </main>
  <footer>Source of truth: <code>~/tickets/${escapeHtml(key)}-plan.md</code>. Answer the open questions in the session (<code>t attach ${escapeHtml(key)}</code>), for example “Q2: …”.</footer>
</div>
`;

writeFileSync(target, page);
console.log(`wrote ${target} (${page.length} bytes, ${sections.length} sections)`);

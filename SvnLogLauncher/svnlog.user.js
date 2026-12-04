// ==UserScript==
// @name         Jira to SVN log
// @namespace    svnlog-launcher
// @version      1.13
// @description  Jira Cloud issue pages: "SVN log" (TortoiseSVN log filtered by the ticket key), "Commit" (TortoiseSVN commit dialog prefilled with "#KEY" + ticket title) for the working copy picked in a drop-down, and "Copy" (ticket key to the clipboard); the box can be dragged by the strip on its left and the working copy list is edited with the "..." button; updates come from GitHub (an "Update" link appears when a newer version exists); needs the svnlog: protocol from install.ps1
// @match        https://vismahorizon.atlassian.net/*
// @homepageURL  https://github.com/AndrejsStrumfs/JiraHelpers
// @downloadURL  https://raw.githubusercontent.com/AndrejsStrumfs/JiraHelpers/main/SvnLogLauncher/svnlog.user.js
// @updateURL    https://raw.githubusercontent.com/AndrejsStrumfs/JiraHelpers/main/SvnLogLauncher/svnlog.user.js
// @grant        GM_xmlhttpRequest
// @connect      raw.githubusercontent.com
// @run-at       document-idle
// ==/UserScript==

(function () {
  'use strict';

  // ---- Settings -------------------------------------------------------------------------------------
  // STARTING list of local working copies for the drop-down below the buttons (the first one is selected first).
  // It is only used until you save your own list with the "..." button in the box; that list is kept in the
  // browser, wins over this one and is not touched when this script is updated.
  // `path` must be a folder on a local drive inside an SVN working copy (a sub-folder is fine too);
  // remember the doubled backslashes. `label` is only what the drop-down shows.
  // `version` is the release number of a branch working copy (685), the word 'trunk' for the trunk working copy,
  // or '' for folders that are not merge targets or sources (upgrade, tools).
  const WORKING_COPIES = [
    { label: 'Source (trunk)', path: 'C:\\Projects\\FTG_SQL\\Source',     version: 'trunk' },
    { label: 'Source_690',     path: 'C:\\Projects\\FTG_SQL\\Source_690', version: '690' },
    { label: 'Source_685',     path: 'C:\\Projects\\FTG_SQL\\Source_685', version: '685' },
    { label: 'upgrade',        path: 'C:\\Projects\\FTG_SQL\\upgrade',    version: '' },
    { label: 'tools',          path: 'C:\\Projects\\FTG_SQL\\tools',      version: '' },
  ];
  // ---------------------------------------------------------------------------------------------------

  const KEY_RE = /^[A-Z][A-Z0-9]+-\d+$/i;
  const STORE_KEY = 'svnlog.workingCopy';
  const POS_KEY = 'svnlog.position';
  const LIST_KEY = 'svnlog.workingCopyList';
  // Launcher version this script needs (svnlog.ps1 has $LauncherVersion). It is sent with every link; a launcher
  // that is older offers its user an update. Raise it together with $LauncherVersion when the launcher files change.
  const NEEDS_LAUNCHER = 2;

  // Issue key of the issue that is currently open: full issue page, or a board/backlog side panel.
  // Jira Cloud URL forms: /browse/HOR-1, /jira/software/c/projects/HOR/issues/HOR-1, ...?selectedIssue=HOR-1
  function currentIssueKey() {
    const url = new URL(location.href);

    const m = url.pathname.match(/\/(?:browse|issues)\/([A-Z][A-Z0-9]+-\d+)/i);
    if (m) return m[1].toUpperCase();

    for (const name of ['selectedIssue', 'issueKey', 'issue']) {
      const v = url.searchParams.get(name);
      if (v && KEY_RE.test(v)) return v.toUpperCase();
    }

    const meta = document.querySelector('meta[name="ajs-issue-key"]');
    if (meta && meta.content && KEY_RE.test(meta.content)) return meta.content.toUpperCase();

    return null;
  }

  // Ticket title: asked from Jira's REST API with the page's own login (no token needed),
  // falling back to the heading shown on the page.
  async function ticketTitle(key) {
    try {
      const r = await fetch('/rest/api/2/issue/' + encodeURIComponent(key) + '?fields=summary',
        { credentials: 'same-origin', headers: { Accept: 'application/json' } });
      if (r.ok) {
        const j = await r.json();
        if (j && j.fields && j.fields.summary) return String(j.fields.summary).trim();
      }
    } catch (e) {
      console.warn('svnlog: could not read the ticket title from the REST API', e);
    }
    const h = document.querySelector('h1[data-testid$="summary.heading"], #summary-val');
    return h ? h.textContent.trim() : '';
  }

  // The working copy list: the one saved with the "..." button (kept in this browser's localStorage for the Jira site),
  // otherwise the starting list at the top of the script.
  // `version` stays undefined for entries saved before the field existed; the editor then suggests it from the folder name.
  const VERSION_RE = /^(?:\d{2,5}|trunk)$/;
  function listEntry(w) {
    const e = { label: w.label, path: w.path };
    if (typeof w.version === 'string' && (w.version === '' || VERSION_RE.test(w.version))) e.version = w.version;
    return e;
  }

  function loadList() {
    try {
      const raw = localStorage.getItem(LIST_KEY);
      if (raw !== null) {
        const a = JSON.parse(raw);
        if (Array.isArray(a) && a.every((w) => w && typeof w.label === 'string' && typeof w.path === 'string' && w.path)) {
          return a.map(listEntry);
        }
      }
    } catch (e) { /* storage blocked or unreadable: use the starting list */ }
    return WORKING_COPIES.map(listEntry);
  }

  function saveList(list) {
    try { localStorage.setItem(LIST_KEY, JSON.stringify(list)); } catch (e) { /* ignore */ }
  }

  let workingCopies = loadList();

  // The remembered choice lives in this browser's localStorage for the Jira site; anything unknown falls back to the first entry.
  function loadSelectedPath() {
    try {
      const v = localStorage.getItem(STORE_KEY);
      if (workingCopies.some((w) => w.path === v)) return v;
    } catch (e) { /* storage blocked: just use the default */ }
    return workingCopies.length ? workingCopies[0].path : '';
  }

  function saveSelectedPath(p) {
    try { localStorage.setItem(STORE_KEY, p); } catch (e) { /* ignore */ }
  }

  // Where the box was dragged to ({x, y} in window pixels); null = the default place, the bottom-left corner.
  function loadPos() {
    try {
      const p = JSON.parse(localStorage.getItem(POS_KEY));
      if (p && Number.isFinite(p.x) && Number.isFinite(p.y)) return { x: p.x, y: p.y };
    } catch (e) { /* storage blocked or unreadable: use the default place */ }
    return null;
  }

  function savePos(p) {
    try {
      if (p) localStorage.setItem(POS_KEY, JSON.stringify(p)); else localStorage.removeItem(POS_KEY);
    } catch (e) { /* ignore */ }
  }

  // ---- UI -------------------------------------------------------------------------------------------
  const BUTTON_CSS =
    'flex:1;padding:7px 10px;color:#0052cc;text-decoration:none;cursor:pointer;text-align:center;white-space:nowrap;';

  const box = document.createElement('div');
  box.style.cssText =
    'position:fixed;left:12px;bottom:12px;z-index:2147483000;display:none;' +
    'font:12px/1 -apple-system,Segoe UI,Arial,sans-serif;background:#fff;color:#172b4d;' +
    'border:1px solid #c1c7d0;border-radius:4px;box-shadow:0 1px 4px rgba(9,30,66,.25);overflow:hidden;';

  // Grip strip on the left edge: drag it to move the whole box, double-click it to put the box back in the corner.
  const grip = document.createElement('div');
  grip.title = 'Drag to move, double-click to reset the position';
  grip.style.cssText =
    'flex:none;width:12px;cursor:grab;touch-action:none;user-select:none;' +
    'background-color:#f4f5f7;border-right:1px solid #c1c7d0;' +
    'background-image:radial-gradient(#97a0af 1px,transparent 1.5px);background-size:4px 4px;background-position:center;';
  box.appendChild(grip);

  const body = document.createElement('div');
  body.style.cssText = 'flex:1;min-width:0;';
  box.appendChild(body);

  const buttons = document.createElement('div');
  buttons.style.cssText = 'display:flex;';
  body.appendChild(buttons);

  function hover(el) {
    el.onmouseenter = () => { el.style.background = '#ebecf0'; };
    el.onmouseleave = () => { el.style.background = ''; };
  }

  // "SVN log": a real link, its href is kept up to date by refresh().
  const logLink = document.createElement('a');
  logLink.textContent = 'SVN log';
  logLink.title = 'TortoiseSVN log of the selected working copy, filtered by this ticket';
  logLink.style.cssText = BUTTON_CSS + 'font-weight:600;';
  hover(logLink);
  // With an empty working copy list there is nothing to open: show the editor instead.
  logLink.onclick = (e) => { if (!select.value) { e.preventDefault(); openEditor(); } };
  buttons.appendChild(logLink);

  // "Commit": TortoiseSVN commit dialog with the message  "#KEY" + new line + ticket title.
  const commitBtn = document.createElement('a');
  commitBtn.textContent = 'Commit';
  commitBtn.title = 'Open the TortoiseSVN commit dialog of the selected working copy with the message "#KEY" and the ticket title';
  commitBtn.style.cssText = BUTTON_CSS + 'border-left:1px solid #c1c7d0;font-weight:600;';
  hover(commitBtn);
  commitBtn.onclick = async () => {
    const key = currentIssueKey();
    if (!key) return;
    if (!select.value) { openEditor(); return; }
    commitBtn.textContent = 'Commit...';
    let title = '';
    try { title = await ticketTitle(key); } finally { commitBtn.textContent = 'Commit'; }
    location.href = launchUrl(key, { action: 'commit', title: title });
  };
  buttons.appendChild(commitBtn);

  // Ticket data for the merge, read from Jira with the page's own login: title, status and the release numbers of the
  // Fix versions (a Fix version like 685_name means release 685; the lowest number wins when there are several).
  async function ticketMergeInfo(key) {
    const r = await fetch('/rest/api/2/issue/' + encodeURIComponent(key) + '?fields=summary,status,fixVersions',
      { credentials: 'same-origin', headers: { Accept: 'application/json' } });
    if (!r.ok) throw new Error('Jira answered ' + r.status);
    const j = await r.json();
    const f = (j && j.fields) || {};
    const names = (f.fixVersions || []).map((v) => String((v && v.name) || '').trim()).filter(Boolean);
    const numbers = names.map((n) => /^(\d{2,5})/.exec(n)).filter(Boolean).map((m) => parseInt(m[1], 10));
    return {
      title: f.summary ? String(f.summary).trim() : '',
      status: f.status && f.status.name ? String(f.status.name) : '',
      fix: names.join(', '),
      from: numbers.length ? Math.min.apply(null, numbers) : 0,
    };
  }

  // "Merge": merges this ticket's trunk commits into the branch working copies from the release of the Fix version upwards.
  // The launcher opens a window that shows the plan and asks before it changes anything; it never commits.
  const mergeBtn = document.createElement('a');
  mergeBtn.textContent = 'Merge';
  mergeBtn.title = 'Merge this ticket from trunk into the release branches, from the release named in its Fix version upwards (a window shows the plan and asks first; nothing is committed)';
  mergeBtn.style.cssText = BUTTON_CSS + 'border-left:1px solid #c1c7d0;font-weight:600;';
  hover(mergeBtn);
  mergeBtn.onclick = async () => {
    const key = currentIssueKey();
    if (!key) return;
    const isBranch = (w) => /^\d+$/.test(w.version || '');
    if (!workingCopies.some((w) => w.version === 'trunk') || !workingCopies.some(isBranch)) {
      showMessage('Merge needs working copies with versions: one with the version trunk and the branches (like 685). Set them with the "..." button.');
      openEditor();
      return;
    }
    mergeBtn.textContent = 'Merge...';
    let info = null;
    try { info = await ticketMergeInfo(key); } catch (e) { console.warn('svnlog: could not read the ticket from Jira', e); }
    mergeBtn.textContent = 'Merge';
    let from = info ? info.from : 0;
    if (!from) {
      const why = info ? 'No release number found in the Fix versions' + (info.fix ? ' (' + info.fix + ')' : '') : 'Could not read the ticket from Jira';
      const answer = window.prompt(why + '.\nMerge from which release (like 685) upwards? Leave empty to cancel.', '');
      if (!answer || !answer.trim()) return;
      if (!/^\d{2,5}$/.test(answer.trim())) { showMessage('Not a release number: ' + answer.trim()); return; }
      from = parseInt(answer.trim(), 10);
    }
    if (!workingCopies.some((w) => isBranch(w) && parseInt(w.version, 10) >= from)) {
      showMessage('No working copy with version ' + from + ' or higher. Set the versions with the "..." button.');
      return;
    }
    const wcs = workingCopies.filter((w) => w.version).map((w) => w.version + '=' + w.path).join('|');
    const parts = ['action=merge', 'from=' + from, 'wcs=' + encodeURIComponent(wcs)];
    if (info) {
      parts.push('status=' + encodeURIComponent(info.status), 'fix=' + encodeURIComponent(info.fix), 'title=' + encodeURIComponent(info.title));
    }
    parts.push('lv=' + NEEDS_LAUNCHER);
    location.href = 'svnlog:' + key + '?' + parts.join('&');
  };
  buttons.appendChild(mergeBtn);

  // "Copy": puts the ticket key (e.g. HOR-181966) on the clipboard.
  const copyBtn = document.createElement('a');
  copyBtn.textContent = 'Copy';
  copyBtn.title = 'Copy the ticket number to the clipboard';
  copyBtn.style.cssText = BUTTON_CSS + 'border-left:1px solid #c1c7d0;font-weight:600;';
  hover(copyBtn);
  copyBtn.onclick = async () => {
    const key = currentIssueKey();
    if (!key) return;
    let ok = false;
    try {
      await navigator.clipboard.writeText(key);
      ok = true;
    } catch (e) {
      // Clipboard API refused (permissions policy, old browser): fall back to a hidden text field.
      try {
        const ta = document.createElement('textarea');
        ta.value = key;
        ta.style.cssText = 'position:fixed;left:-1000px;top:0;opacity:0;';
        document.body.appendChild(ta);
        ta.select();
        ok = document.execCommand('copy');
        ta.remove();
      } catch (e2) { console.warn('svnlog: could not copy to the clipboard', e2); }
    }
    copyBtn.textContent = ok ? 'Copied' : 'Failed';
    setTimeout(() => { copyBtn.textContent = 'Copy'; }, 1200);
  };
  buttons.appendChild(copyBtn);

  // A short message line under the buttons (e.g. "Merge needs ..."); it hides itself after a while.
  const msgRow = document.createElement('div');
  msgRow.style.cssText =
    'display:none;width:0;min-width:100%;box-sizing:border-box;padding:5px 8px;border-top:1px solid #c1c7d0;' +
    'font-size:11px;line-height:1.35;color:#bf2600;background:#ffebe6;';
  body.appendChild(msgRow);
  let msgTimer = 0;
  function showMessage(text) {
    msgRow.textContent = text;
    msgRow.style.display = 'block';
    clearTimeout(msgTimer);
    msgTimer = setTimeout(() => { msgRow.style.display = 'none'; }, 12000);
  }

  // Working copy drop-down (with the "..." button that edits the list), below the buttons.
  const select = document.createElement('select');
  select.style.cssText =
    'display:block;flex:1;min-width:0;box-sizing:border-box;padding:3px 4px;cursor:pointer;' +
    'font:12px -apple-system,Segoe UI,Arial,sans-serif;color:#172b4d;background:#fff;' +
    'border:1px solid #c1c7d0;border-radius:3px;';

  // (Re)builds the options from the current list; an empty list shows a hint instead.
  function fillSelect() {
    select.textContent = '';
    if (!workingCopies.length) {
      const o = document.createElement('option');
      o.value = '';
      o.textContent = '(no working copies)';
      select.appendChild(o);
      return;
    }
    for (const w of workingCopies) {
      const o = document.createElement('option');
      o.value = w.path;
      o.textContent = w.label;
      o.title = w.path;
      select.appendChild(o);
    }
  }
  fillSelect();
  select.value = loadSelectedPath();
  select.onchange = () => { saveSelectedPath(select.value); refresh(); };

  const wcBtn = document.createElement('button');
  wcBtn.type = 'button';
  wcBtn.textContent = '...';
  wcBtn.title = 'Add, edit or remove the working copies in the drop-down';
  wcBtn.style.cssText =
    'flex:none;padding:3px 8px;cursor:pointer;font:600 12px -apple-system,Segoe UI,Arial,sans-serif;' +
    'color:#0052cc;background:#fff;border:1px solid #c1c7d0;border-radius:3px;';
  wcBtn.onmouseenter = () => { wcBtn.style.background = '#ebecf0'; };
  wcBtn.onmouseleave = () => { wcBtn.style.background = '#fff'; };
  wcBtn.onclick = () => openEditor();

  const selectRow = document.createElement('div');
  selectRow.style.cssText = 'display:flex;gap:4px;padding:5px 6px 6px;border-top:1px solid #c1c7d0;';
  selectRow.appendChild(select);
  selectRow.appendChild(wcBtn);
  body.appendChild(selectRow);

  // Link to the launcher: the given parameters plus the chosen working copy (path=, left out only when the list is empty:
  // the buttons then open the editor instead) and the launcher version this script needs (lv=).
  function launchUrl(key, params) {
    const parts = [];
    for (const k of Object.keys(params)) parts.push(k + '=' + encodeURIComponent(params[k]));
    if (select.value) parts.push('path=' + encodeURIComponent(select.value));
    parts.push('lv=' + NEEDS_LAUNCHER);
    return 'svnlog:' + key + '?' + parts.join('&');
  }

  // ---- Working copy editor --------------------------------------------------------------------------
  // The "..." button opens a dialog to add, edit and remove entries. Saving stores the list in this browser
  // (localStorage), so it survives updates of this script. Cancel or Esc discards the changes.
  const PATH_RE = /^[A-Za-z]:\\[^"<>|*?\x00-\x1f]+$/;   // same rule as the launcher: a folder on a local drive
  const FONT = '-apple-system,Segoe UI,Arial,sans-serif';
  const INPUT_CSS =
    'box-sizing:border-box;padding:4px 6px;font:12px ' + FONT + ';color:#172b4d;background:#fff;' +
    'border:1px solid #c1c7d0;border-radius:3px;';

  function editorButton(text, primary) {
    const b = document.createElement('button');
    b.type = 'button';
    b.textContent = text;
    b.style.cssText =
      'padding:5px 12px;cursor:pointer;font:600 12px ' + FONT + ';border-radius:3px;' +
      (primary ? 'color:#fff;background:#0052cc;border:1px solid #0052cc;'
               : 'color:#172b4d;background:#f4f5f7;border:1px solid #c1c7d0;');
    return b;
  }

  function openEditor() {
    if (document.getElementById('svnlog-editor')) return;

    // A modal <dialog> (top layer) instead of a plain div: Jira's own modal windows (an issue opened from a board)
    // lock the keyboard focus inside themselves and pull it back from anything outside, which made the inputs
    // here impossible to type into. showModal() makes the rest of the page inert, so nothing can steal the focus.
    const dlg = document.createElement('dialog');
    dlg.id = 'svnlog-editor';
    dlg.style.cssText =
      'box-sizing:border-box;width:min(680px,94vw);max-height:90vh;overflow:auto;margin:auto;padding:16px;border:0;' +
      'background:#fff;color:#172b4d;font:12px/1.4 ' + FONT + ';border-radius:4px;box-shadow:0 8px 24px rgba(9,30,66,.4);';
    const backdropCss = document.createElement('style');
    backdropCss.textContent = '#svnlog-editor::backdrop{background:rgba(9,30,66,.45);}';
    dlg.appendChild(backdropCss);

    const head = document.createElement('div');
    head.textContent = 'Working copies';
    head.style.cssText = 'font-size:14px;font-weight:600;margin-bottom:4px;';
    const hint = document.createElement('div');
    hint.textContent = 'A name (shown in the drop-down) and the folder of an SVN working copy on a local drive, e.g. D:\\Work\\Source. Kept in this browser.';
    hint.style.cssText = 'color:#5e6c84;margin-bottom:4px;';
    const hint2 = document.createElement('div');
    hint2.textContent = 'Version: the release number of a branch (like 685), or the word trunk for the trunk working copy; leave it empty for folders that are not branches (upgrade, tools). It is suggested from a folder named Source_<number>, you can change it.';
    hint2.style.cssText = 'color:#5e6c84;margin-bottom:10px;';

    // Release number suggested from a folder named Source_<number>; '' when the name does not tell.
    function suggestVersion(path) {
      const m = /(?:^|[\\/])Source_(\d+)(?:[\\/]|$)/i.exec(path.trim());
      return m ? m[1] : '';
    }

    const rowsEl = document.createElement('div');
    // `version` undefined = not set yet: suggested from the folder name, and kept in step while the folder is typed
    // until the version field has been touched. A saved value (even '') is left alone.
    function addRow(label, path, version) {
      const row = document.createElement('div');
      row.style.cssText = 'display:flex;gap:6px;align-items:center;margin-bottom:6px;';
      const l = document.createElement('input');
      l.type = 'text';
      l.placeholder = 'Name';
      l.value = label;
      l.style.cssText = INPUT_CSS + 'flex:none;width:150px;';
      const p = document.createElement('input');
      p.type = 'text';
      p.placeholder = 'D:\\Work\\Source';
      p.value = path;
      p.style.cssText = INPUT_CSS + 'flex:1;min-width:0;';
      const v = document.createElement('input');
      v.type = 'text';
      v.placeholder = 'Version';
      v.maxLength = 5;
      v.title = 'Release number of the branch (like 685), the word trunk for the trunk, or empty';
      v.style.cssText = INPUT_CSS + 'flex:none;width:66px;';
      let auto = typeof version !== 'string';
      v.value = auto ? suggestVersion(path) : version;
      v.oninput = () => { auto = false; };
      p.oninput = () => { if (auto) v.value = suggestVersion(p.value); };
      const x = editorButton('\u00d7', false);
      x.title = 'Remove this working copy';
      x.style.padding = '4px 9px';
      x.onclick = () => { row.remove(); };
      row.appendChild(l);
      row.appendChild(p);
      row.appendChild(v);
      row.appendChild(x);
      rowsEl.appendChild(row);
      return l;
    }
    function fillRows(list) {
      rowsEl.textContent = '';
      for (const w of list) addRow(w.label, w.path, w.version);
    }

    const error = document.createElement('div');
    error.style.cssText = 'color:#bf2600;min-height:16px;margin:2px 0 8px;';

    const bar = document.createElement('div');
    bar.style.cssText = 'display:flex;gap:6px;align-items:center;';
    const addBtn = editorButton('+ Add', false);
    addBtn.onclick = () => { addRow('', '', undefined).focus(); };
    const resetBtn = editorButton('Reset to starting list', false);
    resetBtn.title = 'Fill the rows with the starting list from the script (applied when you press Save)';
    resetBtn.onclick = () => { error.textContent = ''; fillRows(WORKING_COPIES); };
    const spacer = document.createElement('div');
    spacer.style.cssText = 'flex:1;';
    const cancelBtn = editorButton('Cancel', false);
    const saveBtn = editorButton('Save', true);
    bar.appendChild(addBtn);
    bar.appendChild(resetBtn);
    bar.appendChild(spacer);
    bar.appendChild(cancelBtn);
    bar.appendChild(saveBtn);

    function close() { dlg.close(); dlg.remove(); }

    function save() {
      const list = [];
      const seen = new Set();
      const seenVersions = new Set();
      for (const row of rowsEl.children) {
        const inputs = row.querySelectorAll('input');
        const path = inputs[1].value.trim().replace(/\//g, '\\').replace(/\\+$/, '');
        let label = inputs[0].value.trim();
        if (!path && !label) continue;   // a blank row is just ignored
        if (!PATH_RE.test(path)) {
          error.textContent = 'Not a folder on a local drive (like D:\\Work\\Source): ' + (path || '(empty)');
          inputs[1].focus();
          return;
        }
        if (seen.has(path.toLowerCase())) {
          error.textContent = 'Listed twice: ' + path;
          inputs[1].focus();
          return;
        }
        seen.add(path.toLowerCase());
        const version = inputs[2].value.trim().toLowerCase();
        if (version && !VERSION_RE.test(version)) {
          error.textContent = 'Version must be a release number like 685, the word trunk, or empty: ' + version;
          inputs[2].focus();
          return;
        }
        if (version && seenVersions.has(version)) {
          error.textContent = 'Version ' + version + ' is given to two working copies; clear it on one of them.';
          inputs[2].focus();
          return;
        }
        if (version) seenVersions.add(version);
        if (!label) label = path.split('\\').pop();
        list.push({ label: label, path: path, version: version });
      }
      workingCopies = list;
      saveList(list);
      const keep = select.value;
      fillSelect();
      select.value = list.some((w) => w.path === keep) ? keep : (list.length ? list[0].path : '');
      if (select.value) saveSelectedPath(select.value);
      refresh();
      close();
    }
    cancelBtn.onclick = close;
    saveBtn.onclick = save;

    dlg.addEventListener('keydown', (e) => {
      e.stopPropagation();   // keep Jira's keyboard shortcuts away from the editor
      if (e.key === 'Escape') close();
      else if (e.key === 'Enter' && e.target.tagName === 'INPUT') save();
    });
    dlg.addEventListener('cancel', (e) => { e.preventDefault(); close(); });
    dlg.addEventListener('keyup', (e) => e.stopPropagation());
    dlg.addEventListener('keypress', (e) => e.stopPropagation());

    dlg.appendChild(head);
    dlg.appendChild(hint);
    dlg.appendChild(hint2);
    dlg.appendChild(rowsEl);
    dlg.appendChild(error);
    dlg.appendChild(bar);

    fillRows(workingCopies);
    if (!rowsEl.children.length) addRow('', '', undefined);
    document.body.appendChild(dlg);
    dlg.showModal();
    const first = rowsEl.querySelector('input');
    if (first) first.focus();
  }

  // ---- Update check ---------------------------------------------------------------------------------
  // Tampermonkey also updates the script by itself (see @updateURL above). This adds a visible hint: once in a while
  // the @version line of the file on GitHub is read, and when it is newer than this script an "Update" link appears
  // at the bottom of the box. The link opens the raw file; Tampermonkey then shows its install page (press Update there).
  const UPDATE_URL = 'https://raw.githubusercontent.com/AndrejsStrumfs/JiraHelpers/main/SvnLogLauncher/svnlog.user.js';
  const UPDATE_KEY = 'svnlog.updateCheck';
  const UPDATE_EVERY_MS = 6 * 60 * 60 * 1000;
  const OWN_VERSION = (typeof GM_info !== 'undefined' && GM_info.script && GM_info.script.version) || '';

  // Small line under the drop-down: the installed version and a link that asks GitHub right now (no 6-hour wait).
  const verRow = document.createElement('div');
  verRow.style.cssText =
    'display:none;justify-content:space-between;align-items:center;gap:10px;padding:4px 8px 5px;' +
    'border-top:1px solid #c1c7d0;font-size:11px;color:#5e6c84;';
  const verText = document.createElement('span');
  verText.textContent = 'v' + OWN_VERSION;
  const checkBtn = document.createElement('button');
  checkBtn.type = 'button';
  checkBtn.style.cssText =
    'padding:0;border:0;background:none;cursor:pointer;font:inherit;color:#0052cc;text-decoration:underline;';
  verRow.appendChild(verText);
  verRow.appendChild(checkBtn);
  body.appendChild(verRow);
  if (OWN_VERSION && typeof GM_xmlhttpRequest === 'function') verRow.style.display = 'flex';

  const CHECK_TEXT = 'Check for update';
  checkBtn.textContent = CHECK_TEXT;
  checkBtn.title = 'Ask GitHub now whether a newer version of this script exists';
  let checking = false;
  checkBtn.onclick = () => {
    if (checking) return;
    checking = true;
    checkBtn.textContent = 'Checking...';
    fetchRemoteVersion((v) => {
      let msg;
      if (!v) {
        msg = 'Check failed, try again';
      } else {
        try { localStorage.setItem(UPDATE_KEY, JSON.stringify({ t: Date.now(), v: v })); } catch (e) { /* ignore */ }
        showUpdate(v);
        msg = isNewer(v, OWN_VERSION) ? 'Newer version found' : 'Up to date';
      }
      checkBtn.textContent = msg;
      setTimeout(() => { checkBtn.textContent = CHECK_TEXT; checking = false; }, 3000);
    });
  };

  const updateLink = document.createElement('a');
  updateLink.href = UPDATE_URL;
  updateLink.target = '_blank';
  updateLink.rel = 'noopener';
  // A solid green button inside a pale green strip, so it reads as something to press.
  updateLink.style.cssText =
    'display:block;padding:7px 10px;border-radius:3px;text-align:center;font-weight:600;white-space:nowrap;' +
    'color:#fff;background:#00875a;text-decoration:none;cursor:pointer;';
  updateLink.onmouseenter = () => { updateLink.style.background = '#006644'; };
  updateLink.onmouseleave = () => { updateLink.style.background = '#00875a'; };
  const updateRow = document.createElement('div');
  updateRow.style.cssText = 'display:none;padding:6px;border-top:1px solid #c1c7d0;background:#e3fcef;';
  const updateHint = document.createElement('div');
  updateHint.textContent = 'Press Update in the new tab, then reload this page.';
  updateHint.style.cssText = 'display:none;margin-top:5px;font-size:11px;line-height:1.3;color:#006644;text-align:center;';
  updateRow.appendChild(updateLink);
  updateRow.appendChild(updateHint);
  body.appendChild(updateRow);

  // The page keeps running the old script until it is reloaded, and this script cannot see when Tampermonkey has
  // installed the new one. So the first click opens the install page (default action of the link) and turns the button
  // into "Reload page"; the second click reloads once the user has pressed Update there.
  let awaitingReload = false;
  updateLink.onclick = (e) => {
    if (awaitingReload) { e.preventDefault(); location.reload(); return; }
    awaitingReload = true;
    updateLink.textContent = 'Reload page';
    updateLink.title = 'Click after you pressed Update in the Tampermonkey tab: reloads this page so the new version runs.';
    updateHint.style.display = 'block';
  };

  function isNewer(remote, own) {
    const a = remote.split('.').map(Number);
    const b = own.split('.').map(Number);
    for (let i = 0; i < Math.max(a.length, b.length); i++) {
      const x = a[i] || 0;
      const y = b[i] || 0;
      if (x !== y) return x > y;
    }
    return false;
  }

  function showUpdate(remote) {
    if (remote && OWN_VERSION && isNewer(remote, OWN_VERSION)) {
      if (!awaitingReload) {   // after the click the button stays "Reload page"
        updateLink.textContent = 'Update to v' + remote;
        updateLink.title = 'A newer version is on GitHub (this one is v' + OWN_VERSION + '). Opens the install page of Tampermonkey; press Update there.';
      }
      updateRow.style.display = 'block';
    } else {
      updateRow.style.display = 'none';
    }
  }

  function fetchRemoteVersion(done) {
    if (typeof GM_xmlhttpRequest !== 'function') { done(null); return; }
    GM_xmlhttpRequest({
      method: 'GET',
      url: UPDATE_URL,
      timeout: 10000,
      onload: (r) => {
        const m = r.status === 200 && /@version\s+([0-9]+(?:\.[0-9]+)*)/.exec(String(r.responseText).slice(0, 4000));
        done(m ? m[1] : null);
      },
      onerror: () => done(null),
      ontimeout: () => done(null),
    });
  }

  // At most one request every few hours; in between the remembered answer is used.
  function checkForUpdate() {
    if (!OWN_VERSION) return;
    let cached = null;
    try { cached = JSON.parse(localStorage.getItem(UPDATE_KEY)); } catch (e) { /* ignore */ }
    if (cached && typeof cached.v === 'string' && Date.now() - cached.t < UPDATE_EVERY_MS) { showUpdate(cached.v); return; }
    fetchRemoteVersion((v) => {
      if (!v) return;
      try { localStorage.setItem(UPDATE_KEY, JSON.stringify({ t: Date.now(), v: v })); } catch (e) { /* ignore */ }
      showUpdate(v);
    });
  }

  // ---- Moving the box -------------------------------------------------------------------------------
  // Dragging the grip strip moves the whole box; the position is remembered in this browser. Until it has been
  // moved the box stays in the bottom-left corner. The position shown is always kept inside the window.
  let pos = loadPos();
  let drag = null;

  function clamp(p) {
    const maxX = Math.max(0, document.documentElement.clientWidth - box.offsetWidth);
    const maxY = Math.max(0, document.documentElement.clientHeight - box.offsetHeight);
    return { x: Math.min(Math.max(0, p.x), maxX), y: Math.min(Math.max(0, p.y), maxY) };
  }

  function place() {
    if (!pos) {
      box.style.left = '12px';
      box.style.top = 'auto';
      box.style.bottom = '12px';
      return;
    }
    const p = clamp(pos);
    box.style.left = p.x + 'px';
    box.style.top = p.y + 'px';
    box.style.bottom = 'auto';
  }

  grip.onpointerdown = (e) => {
    if (e.button !== 0) return;
    const r = box.getBoundingClientRect();
    drag = { sx: e.clientX, sy: e.clientY, bx: r.left, by: r.top, moved: false };
    try { grip.setPointerCapture(e.pointerId); } catch (err) { /* ignore */ }
    e.preventDefault();
  };
  grip.onpointermove = (e) => {
    if (!drag) return;
    const dx = e.clientX - drag.sx;
    const dy = e.clientY - drag.sy;
    if (!drag.moved && Math.hypot(dx, dy) < 3) return;   // a plain click or double-click is not a move
    if (!drag.moved) { drag.moved = true; grip.style.cursor = 'grabbing'; }
    pos = clamp({ x: drag.bx + dx, y: drag.by + dy });
    place();
  };
  const endDrag = () => {
    if (!drag) return;
    if (drag.moved) savePos(pos);
    drag = null;
    grip.style.cursor = 'grab';
  };
  grip.onpointerup = endDrag;
  grip.onpointercancel = endDrag;
  grip.ondblclick = () => { pos = null; savePos(null); place(); };
  window.addEventListener('resize', place);

  function refresh() {
    const key = currentIssueKey();
    if (!key) { box.style.display = 'none'; return; }
    logLink.href = launchUrl(key, {});
    select.title = 'Working copy used by the buttons: ' + select.value;
    box.style.display = 'flex';
    place();
  }

  document.body.appendChild(box);
  refresh();
  // Jira boards change the open issue without a page load, so just re-check periodically.
  setInterval(refresh, 800);
  checkForUpdate();
  setInterval(checkForUpdate, 30 * 60 * 1000);
})();

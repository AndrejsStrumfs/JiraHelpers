# SvnLogLauncher

From a Jira ticket page, open
- TortoiseSVN's **log** window filtered by the ticket key, or
- TortoiseSVN's **commit** window with the message already filled in:

  ```
  #HOR-181966
  <ticket title>
  ```

```
Jira page --(link svnlog:HOR-181966)--> Windows --> svnlog.ps1 --> TortoiseProc /command:log /findstring:...
                                                                      TortoiseProc /command:commit /logmsgfile:...
```

## Files

| File | Purpose |
|---|---|
| `svnlog.ps1` | Handler for the `svnlog:` protocol. Validates the link, then starts TortoiseProc. `-DryRun` prints the command instead. |
| `install.ps1` / `uninstall.ps1` | Register / remove the `svnlog:` protocol for the current user (HKCU, no admin). |
| `setup.cmd` / `setup.ps1` | One-time setup: checks TortoiseSVN, copies the launcher to `%LOCALAPPDATA%\SvnLogLauncher\app`, runs `install.ps1`, opens the userscript's install address in Chrome. |
| `pack.ps1` | Optional: zips the files into `dist\SvnLogLauncher.zip` for handing over without GitHub. |
| `svnlog.user.js` | Userscript: adds a small box (bottom-left) on Jira issue pages and boards with three buttons, "SVN log", "Commit" and "Copy" (puts the ticket key, e.g. `HOR-181966`, on the clipboard; no launcher involved), and a drop-down below them to pick the local working copy the first two act on. The box can be moved by dragging the dotted strip on its left edge (double-click the strip to put it back in the bottom-left corner); the position is remembered in the browser. The small "wc" button next to the drop-down opens an editor to add, edit and remove working copies; that list is kept in the browser (`WORKING_COPIES` in the script is only the starting list). A green "Update" link appears at the bottom of the box when a newer version is on GitHub. The launcher has no list or settings file of its own. |

## Install

1. Get the files from GitHub: <https://github.com/AndrejsStrumfs/JiraHelpers> (Code > Download ZIP, or `git clone`). The launcher is in the `SvnLogLauncher` folder.
   You need TortoiseSVN and Chrome with the Tampermonkey extension (switch on "Allow user scripts" in the extension's details page).
2. Double-click `setup.cmd` (or run `.\setup.ps1` in PowerShell). It:
   - checks that TortoiseSVN is installed,
   - copies the launcher to `%LOCALAPPDATA%\SvnLogLauncher\app` (so the downloaded folder can be deleted),
   - registers the `svnlog:` protocol for your Windows user (no admin rights),
   - opens the userscript's address (`https://raw.githubusercontent.com/AndrejsStrumfs/JiraHelpers/main/SvnLogLauncher/svnlog.user.js`) in Chrome, where Tampermonkey shows an install page. `-NoBrowser` only prints the address.
3. Press Install on that page, open a ticket on `https://vismahorizon.atlassian.net` and click "SVN log".
   The first time, Chrome asks whether to open the app: tick "Always allow" (IT can pre-approve it with the `AutoLaunchProtocolsFromOrigins` policy).
4. Click the small `wc` button next to the drop-down and enter your own working copy folders. They are kept in your browser. Until then the drop-down offers the starting list from the script.

By hand instead of `setup.cmd`: `.\install.ps1` registers the protocol (re-run it if the folder is moved); the userscript can also be created by pasting `svnlog.user.js` into a new Tampermonkey script.
The script is set up for `https://vismahorizon.atlassian.net`; edit the `@match` line if the Jira address changes.

## Updates

- **Userscript:** Tampermonkey checks the GitHub address by itself (`@updateURL`; once a day by default, and the Tampermonkey dashboard has "Check for userscript updates"). In addition the box shows a green "Update to vX" link when the version on GitHub is newer.
  The link opens the file, Tampermonkey's install page appears, press Update. The check reads only the `@version` line, at most every 6 hours, through Tampermonkey (`GM_xmlhttpRequest`, `@connect raw.githubusercontent.com`; Tampermonkey asks once to allow the connection).
  A newer version is only recognised when `@version` in the script is higher.
- **Launcher files** (`svnlog.ps1`, `install.ps1`, ...): not updated automatically. Get the new files from GitHub and run `setup.cmd` again.
- **Publishing a change:** edit the script, raise its `@version`, commit and push to the `main` branch of the repository.

## Sharing with colleagues

Send them the repository address and follow "Install" above. Everybody sets their own working copies with the `wc` button, and script updates never touch them.
Remove: `%LOCALAPPDATA%\SvnLogLauncher\app\uninstall.ps1`, delete that folder, delete the script in Tampermonkey.

Fixed for everybody, change in the repository if needed: the Jira address (`@match` in the userscript) and the commit message format (`#KEY` + new line + title, in `svnlog.ps1`).
Without GitHub, `.\pack.ps1` makes `dist\SvnLogLauncher.zip`; unzip it and run `setup.cmd` (the userscript is then opened from its GitHub address anyway, or pasted from `svnlog.user.js`).

## Link format

- `svnlog:HOR-181966?path=<url-encoded folder>` opens the log of that folder. This is what the userscript sends. The folder must be on a
  local drive and inside an SVN working copy (this folder or one of its parents contains `.svn`); UNC paths and anything else are refused.
- `svnlog:HOR-181966?action=commit&path=<url-encoded folder>&title=<url-encoded title>` opens the commit window of that folder.
- A link without `path=` is refused with an error message.

The key must match `[A-Za-z][A-Za-z0-9]{1,9}-[0-9]{1,9}`; anything else is rejected, so a crafted link cannot
inject arguments into the TortoiseProc command line.

## How the filter works

`TortoiseProc.exe /command:log /path:"<wc>" /findstring:"\bHOR-181966\b" /findregex /findtype:1`

- `/findtype:1` filters on commit messages only (not paths or authors).
- Regex with `\b` word boundaries, so `HOR-18196` does not also match `HOR-181960`..`HOR-181969`.
- The log window's filter box shows the regex (`\bHOR-181966\b`), not just the key.
  For a plain-text filter instead, edit `svnlog.ps1`: replace `/findregex` with `/findtext` and use the plain key as the filter (prefix matches then).

## How the commit message is made

`TortoiseProc.exe /command:commit /path:"<wc>" /logmsgfile:"%LOCALAPPDATA%\SvnLogLauncher\commitmsg-<KEY>-<time>.txt"`

- The message is `#KEY`, a new line, then the ticket title. It is not changed afterwards, you can edit it in the commit window.
- The title comes from Jira's REST API, called by the button with your own Jira login in the browser (no API token needed).
  If that fails, the button falls back to the heading shown on the page; if that is not found either, only `#KEY` is filled in.
- The title travels in the link, is written to the message file (UTF-8 with BOM, so Latvian letters survive) and never reaches a command line.
  Message files older than a day are deleted on the next commit-button use.
- The commit window lists the changed files of the whole working copy; you still pick the files and press OK yourself.

## Troubleshooting

- Nothing happens: look at `%LOCALAPPDATA%\SvnLogLauncher\svnlog.log` (every call is logged, errors also show a message box).
- Test without the browser: `Start-Process 'svnlog:HOR-181966?path=C%3A%5CProjects%5CFTG_SQL%5CSource'` or the same link with `.\svnlog.ps1 "<link>" -DryRun`.
- TortoiseProc.exe is found through the registry (`HKLM:\SOFTWARE\TortoiseSVN`, `ProcPath`), else in `%ProgramFiles%\TortoiseSVN\bin`.
- The log is slow to appear on first use: TortoiseSVN fills its log cache, later opens are fast.
- Remove everything: run `uninstall.ps1` and delete this folder.

## Not verified

None of this has been run against the live Jira Cloud page (it is blocked in the built-in browser where this was written), and the newer parts have not been run at all:

- The userscript detects the ticket from the URL only (`/browse/KEY`, `/issues/KEY`, `selectedIssue=KEY`), so it does not depend on Jira's page layout.
  (The old Jira Server page had an `ajs-issue-key` meta tag; Jira Cloud does not, the userscript still checks it as a harmless fallback.)
- The commit button and the `action=commit` handling have not been run, not even as a dry run, and the title lookup via
  `/rest/api/2/issue/<KEY>?fields=summary` has not been tried against Jira Cloud. `.\svnlog.ps1 "svnlog:HOR-181966?action=commit&path=C%3A%5CProjects%5CFTG_SQL%5CSource&title=Test%20title" -DryRun` shows the command and message without opening anything.
- The handler has not been run since `config.json` and `wc=` were removed (`path=` is now required); `.\svnlog.ps1 "svnlog:HOR-181966?path=C%3A%5CProjects%5CFTG_SQL%5CSource_690" -DryRun` shows what it would open.
- The "Copy" button, the drag strip (the box starts at the bottom-left corner; drag it away if it covers something in the Jira Cloud layout) and the "wc" editor have not been run.
- The update check and the switch of the script from `@grant none` to `GM_xmlhttpRequest` (the script now runs in Tampermonkey's sandbox) have not been run. The Update link, the GitHub address and `setup.ps1` opening it are untested; the raw address does not exist until the files are pushed to the repository.
- `setup.ps1` and `setup.cmd` have never been run (running setup on the author's machine would re-register the protocol of the working install).

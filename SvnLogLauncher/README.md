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
| `svnlog.ps1` | Handler for the `svnlog:` protocol. Validates the link, then starts TortoiseProc (log, commit) or the merge window (merge). `-DryRun` prints the command instead (for merge: runs the read-only part and stops before any change). |
| `install.ps1` / `uninstall.ps1` | Register / remove the `svnlog:` protocol for the current user (HKCU, no admin). |
| `setup.cmd` / `setup.ps1` | One-time setup: checks TortoiseSVN, copies the launcher to `%LOCALAPPDATA%\SvnLogLauncher\app`, runs `install.ps1`, opens the userscript's install address in Chrome. |
| `update.cmd` | Launcher update: runs `setup.ps1 -FromGitHub`, which downloads the newest launcher files from GitHub into the same folder and registers the protocol again. Started automatically when the Jira script needs a newer launcher (silently from launcher version 5, with a question before that). |
| `pack.ps1` | Optional: zips the files into `dist\SvnLogLauncher.zip` for handing over without GitHub. |
| `svnlog.user.js` | Userscript: adds a small box (bottom-left) on Jira issue pages and boards with four buttons, "SVN log", "Commit", "Merge" (see "Merging a ticket") and "Copy" (puts the ticket key, e.g. `HOR-181966`, on the clipboard; no launcher involved), and a drop-down below them to pick the local working copy the first two act on. The box can be moved by dragging the dotted strip on its left edge (double-click the strip to put it back in the bottom-left corner); the position is remembered in the browser. The small "..." button next to the drop-down opens an editor to add, edit and remove working copies (name, folder and a Version: the release number of a branch such as 685, the word `trunk` for a trunk working copy (any number of folders may have it), the word `upgrade` for the upgrade scripts working copy, or empty; it is suggested from a folder named `Source_<number>` or `upgrade` and can be changed; each release number and `upgrade` can be given to one folder only; the "Merge" button uses it, see "Merging a ticket"); that list is kept in the browser (`WORKING_COPIES` in the script is only the starting list). A small line under the drop-down shows the installed version and a "Check for update" link that asks GitHub at once; a green "Update to vX" button takes the place of that link when a newer version is on GitHub. The box never changes size: a button that waits for something (Jira, GitHub) keeps its label and pulses light blue, a click result flashes the button green or red, and messages and results appear in a small window above the box (click it to dismiss). The launcher has no list or settings file of its own. |

## Install

A step-by-step guide in Latvian, with screenshots: <https://github.com/AndrejsStrumfs/JiraHelpers/blob/main/SvnLogLauncher/INSTALL.lv.md>

1. Download the first-install package from GitHub: <https://github.com/AndrejsStrumfs/JiraHelpers/releases/latest/download/SvnLogLauncher.zip> and extract it; `setup.cmd` is in the extracted folder. If Windows shows a SmartScreen warning for `setup.cmd`, choose More info > Run anyway, or right-click the zip > Properties > Unblock before extracting.
   Instead of the package you can take the whole repository, <https://github.com/AndrejsStrumfs/JiraHelpers> (Code > Download ZIP, or `git clone`); the launcher is then in its `SvnLogLauncher` folder.
   You need TortoiseSVN and Chrome with the Tampermonkey extension (switch on "Allow user scripts" in the extension's details page).
2. Double-click `setup.cmd` (or run `.\setup.ps1` in PowerShell). It:
   - checks that TortoiseSVN is installed,
   - copies the launcher to `%LOCALAPPDATA%\SvnLogLauncher\app` (so the downloaded folder can be deleted),
   - registers the `svnlog:` protocol for your Windows user (no admin rights),
   - opens the userscript's address (`https://raw.githubusercontent.com/AndrejsStrumfs/JiraHelpers/main/SvnLogLauncher/svnlog.user.js`) in Chrome, where Tampermonkey shows an install page. `-NoBrowser` only prints the address.
3. Press Install on that page, open a ticket on `https://vismahorizon.atlassian.net` and click "SVN log".
   The first time, Chrome asks whether to open the app: tick "Always allow" (IT can pre-approve it with the `AutoLaunchProtocolsFromOrigins` policy).
4. Click the small `...` button next to the drop-down and enter your own working copy folders. They are kept in your browser. Until then the drop-down offers the starting list from the script.

By hand instead of `setup.cmd`: `.\install.ps1` registers the protocol (re-run it if the folder is moved); the userscript can also be created by pasting `svnlog.user.js` into a new Tampermonkey script.
The script is set up for `https://vismahorizon.atlassian.net`; edit the `@match` line if the Jira address changes.

## Updates

- **Userscript:** Tampermonkey checks the GitHub address by itself (`@updateURL`; once a day by default, and the Tampermonkey dashboard has "Check for userscript updates"). In addition the version line of the box shows a green "Update to vX" button (in place of "Check for update") when the version on GitHub is newer.
  The button opens the file, Tampermonkey's install page appears in a new tab, press Update there. The button then changes to "Reload page": click it to reload the Jira page, because the open page keeps running the old script until it is reloaded (the script cannot see when Tampermonkey has finished, so the reload is yours to trigger). Every page that loads records the version it runs in the browser's storage for the site, so a tab that still runs an older version notices when another tab already runs the new one: its button turns into "Reload page" by itself and a click only reloads, instead of opening the install page again (this works between tabs that run version 1.15 or newer). The check reads only the `@version` line, at most every 6 hours, through Tampermonkey (`GM_xmlhttpRequest`; `@connect raw.githubusercontent.com` should keep Tampermonkey from asking, allow the connection if it does).
  A newer version is only recognised when `@version` in the script is higher.
  The "Check for update" link on the small version line under the drop-down skips the 6-hour wait and asks GitHub right away. GitHub itself serves the raw file from a cache for a few minutes after a push, so a brand-new version can take that long to show.
- **Launcher files** (`svnlog.ps1`, `install.ps1`, ...): every link the userscript sends carries `lv=<n>`, the launcher version it needs, and `svnlog.ps1` knows its own (`$LauncherVersion`).
  When the script needs a newer one, an installed launcher (version 5 or newer, running from `%LOCALAPPDATA%\SvnLogLauncher\app`) updates itself without asking: it runs `setup.ps1 -FromGitHub` hidden (downloads the new files from GitHub, registers the protocol again) and then starts the new `svnlog.ps1` with the same link, so the click that asked for the update is carried out as usual, only a few seconds slower once. If the update fails (for example offline), the reason goes to the log, the click is handled by the current launcher and the next attempt waits an hour (`update-failed.txt`).
  A launcher older than version 5 still asks "Update now?" on the first click after the script needs a newer one: Yes opens a window that runs `update.cmd`, click the button in Jira again when it has finished; No carries on with the current launcher and asks again after a day. That question is a one-time step on the way to version 5. A copy that does not run from the app folder (a development folder) also asks.
  You can also run `%LOCALAPPDATA%\SvnLogLauncher\app\update.cmd` yourself at any time.
  `update.cmd` only downloads the fixed file list from the fixed GitHub address, and copies nothing unless every file arrived and each `.ps1` file parses as PowerShell.
  It does run downloaded code on the PC, so whoever can push to the repository controls what colleagues run: keep that GitHub account protected (two-factor sign-in).
- **Publishing a change:** edit the files, raise `@version` of the script, commit and push to the `main` branch of the repository.
  If the launcher files changed in a way colleagues must get, also raise `$LauncherVersion` in `svnlog.ps1` and `NEEDS_LAUNCHER` in the script to the same new number.
  Launchers installed before this mechanism existed ignore `lv=` and are never asked; they need one manual `setup.cmd` run.

## Sharing with colleagues

Send them the repository address and follow "Install" above. Everybody sets their own working copies with the `...` button, and script updates never touch them.
Remove: `%LOCALAPPDATA%\SvnLogLauncher\app\uninstall.ps1`, delete that folder, delete the script in Tampermonkey.

Fixed for everybody, change in the repository if needed: the Jira address (`@match` in the userscript) and the commit message format (`#KEY` + new line + title, in `svnlog.ps1`).
Without GitHub, `.\pack.ps1` makes `dist\SvnLogLauncher.zip`; unzip it and run `setup.cmd` (the userscript is then opened from its GitHub address anyway, or pasted from `svnlog.user.js`).

## Link format

- `svnlog:HOR-181966?path=<url-encoded folder>` opens the log of that folder. This is what the userscript sends. The folder must be on a
  local drive and inside an SVN working copy (this folder or one of its parents contains `.svn`); UNC paths and anything else are refused.
- `svnlog:HOR-181966?action=commit&path=<url-encoded folder>&title=<url-encoded title>` opens the commit window of that folder.
- `svnlog:HOR-181966?action=merge&from=685&wcs=<url-encoded 685=C:\...\Source_685|690=...|trunk=C:\...\Source|upgrade=C:\...\upgrade>&status=..&fix=..&title=..` opens the merge window (no `path=`);
  `from` is the lowest release to merge into, `wcs` lists the working copies with their versions (`trunk` may appear several times, the first usable one is the source; `upgrade` at most once), `status`, `fix` and `title` are only shown in the window.
- A link without `path=` is refused with an error message.
- `&lv=<n>` (any order) is the launcher version the script needs; see "Updates".

The key must match `[A-Za-z][A-Za-z0-9]{1,9}-[0-9]{1,9}`; anything else is rejected, so a crafted link cannot
inject arguments into the TortoiseProc command line.

## Merging a ticket

The "Merge" button merges a finished ticket from trunk into the release branches: from the release named in the ticket's Fix version upwards (a Fix version like `685_name` means 685 and every newer branch you have, 690 and so on).

Set up once, in the editor behind the `...` button: a trunk working copy gets the version `trunk` (you can keep several; the one chosen in the drop-down is used if it is marked trunk, otherwise the first usable one in the list, and only its address matters), each branch working copy its release number (`Source_685` suggests `685`), the upgrade scripts working copy the version `upgrade` (a folder named `upgrade` suggests it), the rest stay empty.

What happens on a click:
1. The script reads the ticket's status and Fix versions from Jira with your browser login (the lowest release number wins when there are several). If no number is found it asks you for one.
2. A console window opens and prints the plan: the ticket's commits on trunk (commit messages that name the key, whole word), and for each target branch which of them are still to merge (`svn mergeinfo --show-revs eligible`, so commits that are already merged or older than the branch are left out).
   It warns when the Jira status is not "Waiting to Merge", and skips a branch whose folder is not the root of a working copy, belongs to another repository, or whose address says a different release than the list.
3. You confirm. Local changes in a branch working copy are only warned about (in the plan and again before that branch is merged); they stay as they are and show up in the commit dialog next to the merge, so pick the files to commit with care. For each branch it then runs `svn update`, and `svn merge -c <revisions> <trunk address> <working copy>` (conflicts are postponed, not resolved).
4. Without conflicts the TortoiseSVN commit dialog opens with the same message TortoiseSVN's own merge writes (taken from the real merge commits in the branches): `Merged revision(s) 264443, 264518 from Apvarsnis/trunk:`, then the original commit message of each merged revision (oldest first), each followed by a line of dots (`........`). With conflicts the "Check for modifications" window opens instead (right click > Edit conflicts) and the message is printed.

### Upgrade scripts

When a working copy is marked `upgrade`, the same window also handles the ticket's upgrade steps. In the upgrade repository all releases are folders inside one working copy (`Ver685`, `Ver690`, `Ver695`, ...), so the targets come from that directory structure; only plain `VerNNN` folders count (`Ver686_LVM`, `VerAhead...` and the like are left out). There is no `svn merge` here: the steps are copied.
- Its commits (messages that name the key) are searched in the upgrade repository, and each is assigned to the `VerNNN` folder it changed, the source release (for example `Ver695`). Commits whose message starts with `Merged revision` are older merge commits copying the original message; they are not used as a source. Commits that changed no plain `VerNNN` folder are listed and left alone.
- The step folders (`Solis-NNN...`) whose files those commits changed are the steps to copy; only the files the commits touched, and only those that still exist, are taken. Files outside the step folders (`Atskaites`, `data_add`, ...) are listed and not copied.
- The target is the next older release folder (`Ver690` for a source of `Ver695`), provided it is not older than the release of the Fix version.
- For each source step the target gets a new step folder: the number is the highest `Solis-NNN` already in the target plus one (read from the repository and the working copy, three digits like `Solis-008`), followed by whatever came after the number in the source step's name (`-HOR-181209-Desc`). The files are exported from the repository as they are now (exact content, no history link) and added with `svn add`.
- The TortoiseSVN commit dialog opens on that `VerNNN` folder only, with the original commit messages of the ticket's commits (each once, oldest first) as the message.
- A release folder that already has a commit of the ticket (the original one, an older merge, or an earlier run of this) is not touched again, so running it twice does not add the steps twice. The plan says so.
- Adding steps further back (`Ver685` for a source of `Ver695`) is strongly discouraged, so it is not part of the normal plan: it is only done if you type the release number when asked, a plain Y is not enough. Press Enter to skip it.
- A ticket that only has upgrade steps works too: when trunk has no commit of the key but an upgrade working copy is set, only the upgrade folders are handled. A ticket without upgrade commits just prints that none were found.

It never commits and never changes anything in Jira: you review and commit in TortoiseSVN, and move the ticket on yourself.
The trunk log is searched in the last 40000 revisions first; if nothing is found it asks whether to search the whole history.
Commits of the ticket that do not carry the key in their message are not found; merge those by hand.
It needs `svn.exe` (the command-line client from TortoiseSVN; found on the PATH or next to `TortoiseProc.exe`).
Dry run without any change: `.\svnlog.ps1 "svnlog:HOR-181966?action=merge&from=685&wcs=trunk%3DC%3A%5CProjects%5CFTG_SQL%5CSource%7C685%3DC%3A%5CProjects%5CFTG_SQL%5CSource_685%7C690%3DC%3A%5CProjects%5CFTG_SQL%5CSource_690" -DryRun`.

## How the filter works

`TortoiseProc.exe /command:log /path:"<wc>" /findstring:"\bHOR-181966\b" /findregex /findtype:1 /limit:1000`

- `/limit:1000` makes the window fetch 1000 messages at once instead of TortoiseSVN's default of 100. The filter only looks at the messages that have been fetched, so with the default an older commit showed an empty list until "Next 100" had been pressed several times. On the Apvarsnis trunk 1000 messages reach back about five months (100 reach about two weeks). The number is `$LogLimit` at the top of `svnlog.ps1`; a ticket older than that still needs "Next" (or "Show All"). TortoiseSVN caches fetched messages, so a bigger number costs little. The other log windows keep TortoiseSVN's own setting.
- `/findtype:1` filters on commit messages only (not paths or authors).
- Regex with `\b` word boundaries, so `HOR-18196` does not also match `HOR-181960`..`HOR-181969`.
- The log window's filter box shows the regex (`\bHOR-181966\b`), not just the key.
  For a plain-text filter instead, edit `svnlog.ps1`: replace `/findregex` with `/findtext` and use the plain key as the filter (prefix matches then).

## How the commit message is made

`TortoiseProc.exe /command:commit /path:"<wc>" /logmsgfile:"%LOCALAPPDATA%\SvnLogLauncher\commitmsg-<KEY>-<time>.txt"`

- The message is `#KEY`, a new line, then the ticket title. It is not changed afterwards, you can edit it in the commit window.
- The title comes from Jira's REST API, called by the button with your own Jira login in the browser (no API token needed).
  If that fails, the button falls back to the heading shown on the page; if that is not found either, only `#KEY` is filled in.
- The title travels in the link, is written to the message file (UTF-8 without BOM: TortoiseSVN reads the file as UTF-8 so Latvian letters survive, but keeps a BOM as an invisible character at the start of the message; one real commit message carried it) and never reaches a command line.
  Message files older than a day are deleted on the next commit-button use.
- The commit window lists the changed files of the whole working copy; you still check the list and press OK yourself.
- Build output and files that Delphi rewrites are listed but unchecked. Before the window opens, the launcher puts the changed (modified) files that match these rules into TortoiseSVN's reserved changelist `ignore-on-commit`, which the commit dialog leaves unchecked (you can still tick one by hand): any `.dproj`; `.res`, `.bpl`, `.dll` and `.groupproj` below a `_Build` folder; `FTG20DB.ini`. Every other changed file keeps TortoiseSVN's default and stays checked, so `.pas`, `.dfm`, `.dpr`, `.dpk`, `.ms` and the like need no list of their own. The rules are the `$CommitNoiseRules` list in `svnlog.ps1`.
  Only a changelist (metadata in the working copy) is set, no file is changed; a file leaves the changelist when it is committed or reverted. Files already in a changelist are left alone. If `svn.exe` cannot be found or fails, the window opens as before (the reason is in the log).
  New files that are not in SVN yet are still unchecked, as TortoiseSVN always does; they are not added automatically, because folders also hold scratch files.
  `-DryRun` on a commit link lists the files it would mark without changing anything.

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
- The "Copy" button, the drag strip (the box starts at the bottom-left corner; drag it away if it covers something in the Jira Cloud layout) and the "..." editor have not been run.
- The update check and the switch of the script from `@grant none` to `GM_xmlhttpRequest` (the script now runs in Tampermonkey's sandbox) have not been run. The Update link, the GitHub address and `setup.ps1` opening it are untested; the raw address does not exist until the files are pushed to the repository.
- The launcher update (the `lv=` check and "Update now?" dialog in `svnlog.ps1`, `update.cmd`, `setup.ps1 -FromGitHub`) has not been run. Unknown until tried: whether the update window is visible when started from the hidden handler, and whether `setup.ps1` can replace itself while running. `.\svnlog.ps1 "svnlog:HOR-181966?path=C%3A%5CProjects%5CFTG_SQL%5CSource&lv=9" -DryRun` shows the offer without any dialog.
  The silent update (userscript 1.18, launcher 5: `Update-LauncherSilently`) has not been run either. Unknown until tried: whether the hidden `powershell.exe -WindowStyle Hidden` child shows a window, whether its exit code is passed back, and whether `setup.ps1` can overwrite the installed `svnlog.ps1` while that is still running. Its log lines start with "Silent launcher update" in `svnlog.log`.
- The merge (the "Merge" button, `action=merge` in `svnlog.ps1`, the Version field of the `...` editor) has not been run at all, not even as a dry run, and no `svn` command of it has been tried: neither `svn log --search`, `svn mergeinfo --show-revs eligible -r`, `svn merge -c r1,r2` (comma list of revisions) nor the XML status parsing. Unknown until tried: whether the merge window is visible when started from the hidden handler, and whether the Jira REST call returns the Fix versions as described.
  A launcher older than version 2 refuses the link with "Unknown action"; the next click on "SVN log" or "Commit" offers the update (the script now asks for launcher version 6).
- The upgrade part of the merge and the several-trunks rule (userscript 1.16, launcher 3) have not been run either. Unknown until tried: whether `svn log -v --search` returns the changed paths (with their `kind`) as the parsing expects, whether `svn list --xml -R` and `svn export --force <file address> <local file>` behave as assumed, and whether `svn add` on the new step folder gives the commit dialog the folder and its files.
  A launcher older than version 3 refuses a link that contains an `upgrade` entry ("Not a valid version in the link").
- The `ignore-on-commit` marking of the commit button (userscript 1.17, launcher 4) has not been run. Unknown until tried: whether the XML of `svn status --xml -q` and `svn changelist ... --targets` behave as the code assumes, and how long the status of a large working copy takes before the window opens (it runs first). `.\svnlog.ps1 "svnlog:HOR-181966?action=commit&path=C%3A%5CProjects%5CFTG_SQL%5CSource&title=Test" -DryRun` lists the files it would mark.
- The `/limit:1000` of the SVN log button (userscript 1.19, launcher 6) has not been run. The TortoiseSVN manual lists `/limit:xxx` as "limits the amount of fetched messages"; unknown until tried: whether the window then fetches 1000 messages at once and shows the filtered matches without pressing "Next". `.\svnlog.ps1 "svnlog:HOR-181966?path=C%3A%5CProjects%5CFTG_SQL%5CSource" -DryRun` shows the command line.
- `setup.ps1` and `setup.cmd` have never been run (running setup on the author's machine would re-register the protocol of the working install).

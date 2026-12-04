# SvnLogLauncher uzstādīšana

SvnLogLauncher Jira pieteikuma lapā pievieno nelielu rūtiņu ar pogām:

- **SVN log** atver TortoiseSVN žurnālu, kurā jau ir atlasītas šī pieteikuma izmaiņas;
- **Commit** atver commit logu ar ziņojumu `#HOR-xxxxxx` un pieteikuma nosaukumu;
- **Merge** pārnes pieteikuma izmaiņas no trunk uz zariem un upgrade mapēm;
- **Copy** nokopē pieteikuma numuru.

## Pirms sākuma

- Jābūt uzstādītam Chrome pārlūkam.
- Jābūt uzstādītam TortoiseSVN. Lai darbotos poga **Merge**, TortoiseSVN jābūt uzstādītam kopā ar komandrindas rīkiem (*command line client tools*).

## Uzstādīšana

1. Jāaiziet uz <https://www.tampermonkey.net/> un jānospiež **Get from Store** pie **Tampermonkey** (nevis pie Tampermonkey BETA).

   <img src="docs/install-1-get-from-store.png" width="640" alt="Tampermonkey mājaslapa ar pogu Get from Store">

2. Chrome Web Store lapā jānospiež **Add to Chrome** un jāapstiprina ar **Add extension**.

3. Ar labo peles pogu jānospiež uz Tampermonkey ikonas <img src="docs/install-3-tampermonkey-icon.png" height="22" alt="Tampermonkey ikona">, jāizvēlas **Manage extension** un jāpārliecinās, ka slēdzis **Allow User Scripts** ir ieslēgts.

   <img src="docs/install-3-allow-user-scripts.png" width="640" alt="Tampermonkey paplašinājuma lapa ar ieslēgtu slēdzi Allow User Scripts">

   Ja Tampermonkey ikonas rīkjoslā nav redzamas, tā ir zem puzles gabaliņa ikonas (*Extensions*); tur ikonu var arī piespraust.

4. Jālejupielādē [SvnLogLauncher.zip](https://github.com/AndrejsStrumfs/JiraHelpers/releases/latest/download/SvnLogLauncher.zip) un jāatarhivē jebkurā mapē.

   Ja Windows pie `setup.cmd` rāda brīdinājumu (*Windows protected your PC*), jānospiež **More info** un **Run anyway**. Var arī pirms atarhivēšanas ar labo peles pogu nospiest uz zip faila, izvēlēties **Properties** un atzīmēt **Unblock**.

5. Jāpalaiž `setup.cmd` (dubultklikšķis). Tas pārbauda TortoiseSVN, uzstāda palaidēju lietotāja mapē un atver skripta pievienošanas lapu Chrome.

6. Chrome atvērsies skripta pievienošanas logs, kur jānospiež **Install**.

   <img src="docs/install-6-install-button.png" width="640" alt="Tampermonkey skripta pievienošanas lapa ar pogu Install">

7. Jāatver Jira pieteikums, jānospiež poga **...** un jānorāda Horizon un Upgrade darba kopiju mapju ceļi. Horizon darba kopijām jānorāda arī, kuras versijas tā ir, lai **Merge** darbotos pareizi.

   <img src="docs/install-7-working-copies.png" width="640" alt="Darba kopiju logs: nosaukums, mape un versija">

   Katrai darba kopijai ir nosaukums (to rāda nolaižamajā sarakstā), mape un versija:

   | Darba kopija | Versija |
   |---|---|
   | Horizon trunk, piemēram, `C:\Projects\FTG_SQL\Source` | `trunk` |
   | Horizon zars, piemēram, `C:\Projects\FTG_SQL\Source_685` | `685` (to var ielikt pats no mapes nosaukuma `Source_685`) |
   | Upgrade, piemēram, `C:\Projects\FTG_SQL\upgrade` | `upgrade` |
   | Jebkas cits, piemēram, `tools` | atstāj tukšu |

   Svarīgi:
   - mapei jābūt lokālajā diskā (piemēram, `C:\...`);
   - zaru un upgrade darba kopijai jānorāda pati darba kopijas saknes mape (tā, kurā ir `.svn`);
   - versiju `trunk` var norādīt vairākām darba kopijām; **Merge** izmanto to, kas izvēlēta nolaižamajā sarakstā, citādi pirmo derīgo;
   - katru versijas numuru un `upgrade` var norādīt tikai vienai darba kopijai.

8. Pirmo reizi nospiežot pogu, Chrome vaicās, vai atvērt lietotni. Jāatzīmē **Always allow** un jāapstiprina; pēc tam logs vairs neparādīsies.

## Atjaunināšana

Skripts un palaidējs atjauninās paši, zip vairs nav jālejupielādē. Kad ir jauna versija, rūtiņā parādās zaļa poga **Update to ...**: jānospiež tā, Tampermonkey lapā jānospiež **Update**, un pēc tam rūtiņā jānospiež **Reload page**. Ja palaidējam vajadzīgs jauns fails, pēc pogas nospiešanas parādīsies jautājums **Update now?**; jāatbild **Yes**.

## Ja kaut kas nedarbojas

Palaidēja žurnāls ir failā `%LOCALAPPDATA%\SvnLogLauncher\svnlog.log`. Papildu ziņas ir [README](https://github.com/AndrejsStrumfs/JiraHelpers/blob/main/SvnLogLauncher/README.md) (angliski).

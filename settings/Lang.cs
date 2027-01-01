using System;
using System.Collections.Generic;
using System.Globalization;

namespace JtcOs
{
    // Texts are written in English in the code and looked up here. A language or text that is missing shows English.
    // New language: add a dictionary and list it in All.
    static class Lang
    {
        static Dictionary<string, string> cur;
        public static void Use(string code) { All.TryGetValue(code ?? CultureInfo.CurrentUICulture.TwoLetterISOLanguageName, out cur); }
        public static string T(string en) { string v; return en != null && cur != null && cur.TryGetValue(en, out v) ? v : en; }
        public static string T(string en, params object[] a) { return string.Format(T(en), a); }
        public static IEnumerable<string> Missing(IEnumerable<string> texts, string code) { foreach (var t in texts) if (t != null && !All[code].ContainsKey(t)) yield return t; }

        static readonly Dictionary<string, string> De = new Dictionary<string, string> {
            {"JTC OS Settings","JTC OS Einstellungen"},{"Find a setting","Einstellung suchen"},{"Dismiss","Schließen"},{"On","Ein"},{"Off","Aus"},
            {"Home","Startseite"},{"System","System"},{"Personalization","Personalisierung"},{"Built-in apps","Integrierte Apps"},{"Gaming","Spiele"},
            {"Privacy and suggestions","Datenschutz und Vorschläge"},{"Windows Update","Windows Update"},
            {"Startup, sign-in and status messages","Start, Anmeldung und Statusmeldungen"},{"Taskbar, clock and File Explorer","Taskleiste, Uhr und Explorer"},
            {"Uninstall apps that came with Windows or your PC","Apps deinstallieren, die mit Windows oder dem PC kamen"},{"Game Mode, graphics and mouse","Spielmodus, Grafik und Maus"},
            {"Ads, tips, web results and diagnostic data","Werbung, Tipps, Webergebnisse und Diagnosedaten"},{"When and how updates arrive","Wann und wie Updates kommen"},
            {"Based on {0}  \u00B7  Build {1}","Basiert auf {0}  \u00B7  Build {1}"},{"Search results","Suchergebnisse"},{"No settings match \u201C{0}\u201D","Keine Einstellungen für \u201E{0}\u201C gefunden"},
            {"Related settings","Verwandte Einstellungen"},{"Power","Netzbetrieb"},{"Startup apps","Autostart-Apps"},{"Storage","Speicher"},{"Default apps","Standard-Apps"},
            {"Colors and themes","Farben und Designs"},{"Taskbar","Taskleiste"},{"Check for updates or pause them","Nach Updates suchen oder Updates aussetzen"},{"Graphics settings","Grafikeinstellungen"},
            {"Language and region","Sprache und Region"},
            {"Reset","Zurücksetzen"},{"Yes, reset","Ja, zurücksetzen"},{"Go back to Windows defaults","Windows-Standard wiederherstellen"},
            {"Resets every switch in JTC OS Settings. Uninstalled apps stay uninstalled.","Setzt alle Schalter in den JTC OS Einstellungen zurück. Deinstallierte Apps bleiben deinstalliert."},
            {"Everything is back to Windows defaults. Restart your PC to finish.","Alles ist wieder auf Windows-Standard. Starte den PC neu, um den Vorgang abzuschließen."},
            {"{0} settings could not be reset.","{0} Einstellungen konnten nicht zurückgesetzt werden."},
            {"Windows didn\u2019t allow this change.","Windows hat diese Änderung nicht zugelassen."},{"Windows didn\u2019t keep this change.","Windows hat diese Änderung nicht übernommen."},
            {"Restart File Explorer to see this change. Open folders will close.","Starte den Explorer neu, damit die Änderung sichtbar wird. Offene Ordner werden geschlossen."},{"Restart Explorer","Explorer neu starten"},
            {"Sign out and back in to finish this change.","Melde dich ab und wieder an, um die Änderung abzuschließen."},{"Restart your PC to finish this change.","Starte den PC neu, um die Änderung abzuschließen."},
            {"These are all the apps Windows sets up for every account. Uninstalling removes an app for everyone on this PC, and new accounts won\u2019t get it either. You can get most apps back from Microsoft Store.","Das sind alle Apps, die Windows für jedes Konto einrichtet. Beim Deinstallieren wird eine App für alle auf diesem PC entfernt, und auch neue Konten bekommen sie nicht mehr. Die meisten Apps kannst du über den Microsoft Store zurückholen."},
            {"These are all the apps Windows sets up for every account. Uninstalling removes an app for your account only. To remove it for everyone, sign in as an administrator. You can get most apps back from Microsoft Store.","Das sind alle Apps, die Windows für jedes Konto einrichtet. Beim Deinstallieren wird eine App nur für dein Konto entfernt. Um sie für alle zu entfernen, melde dich als Administrator an. Die meisten Apps kannst du über den Microsoft Store zurückholen."},
            {"Windows didn\u2019t return the list of apps. Open this page again to retry.","Windows hat die Liste der Apps nicht geliefert. Öffne diese Seite noch einmal, um es erneut zu versuchen."},
            {"Components","Komponenten"},{"Windows and other apps may need these, for example to open photos and videos, to install apps or to sign in to games. Only uninstall them if you know what they do.","Windows und andere Apps brauchen diese vielleicht, zum Beispiel um Fotos und Videos zu öffnen, Apps zu installieren oder sich in Spielen anzumelden. Deinstalliere sie nur, wenn du weißt, was sie tun."},
            {"Windows doesn\u2019t allow uninstalling this","Windows lässt das Deinstallieren nicht zu"},{"Without it you can\u2019t get apps back","Ohne ihn kannst du keine Apps zurückholen"},{"Is only uninstalled for your account","Wird nur für dein Konto deinstalliert"},
            {"Not installed for you, but new accounts get it","Für dich nicht installiert, aber neue Konten bekommen sie"},{"Not installed for you. Only an administrator can remove it for new accounts.","Für dich nicht installiert. Nur ein Administrator kann sie für neue Konten entfernen."},
            {"Photos","Fotos"},{"Calculator","Rechner"},{"Notepad","Editor"},{"Clock","Uhr"},{"Camera","Kamera"},{"Sound Recorder","Audiorekorder"},{"Media Player","Medienwiedergabe"},{"Weather","Wetter"},{"Windows Security","Windows-Sicherheit"},
            {"Looking for apps\u2026","Apps werden gesucht\u2026"},{"None of the usual built-in apps are installed.","Keine der üblichen mitgelieferten Apps ist installiert."},
            {"From your PC maker and drivers","Vom PC-Hersteller und von Treibern"},{"The drivers themselves stay. Without its app you may not be able to change some settings, for example for sound, graphics or the touchpad.","Die Treiber selbst bleiben. Ohne die App lassen sich manche Einstellungen vielleicht nicht mehr ändern, zum Beispiel für Ton, Grafik oder Touchpad."},
            {"Get apps from Microsoft Store","Apps aus dem Microsoft Store holen"},{"All installed apps","Alle installierten Apps"},
            {"Uninstall","Deinstallieren"},{"Uninstall {0}","{0} deinstallieren"},{"Confirm uninstall","Wirklich deinstallieren"},{"Uninstalling\u2026","Wird deinstalliert\u2026"},{"{0} could not be uninstalled.","{0} konnte nicht deinstalliert werden."},

            {"Windows Update changed something","Windows Update hat etwas geändert"},{"Some of your settings or apps are different now. Click to check them.","Einige deiner Einstellungen oder Apps sind jetzt anders. Klicke hier, um sie zu prüfen."},
            {"{0} is on again","{0}: wieder eingeschaltet"},{"{0} is off again","{0}: wieder ausgeschaltet"},{"{0} was installed again","{0} wurde wieder installiert"},
            {"Restore","Wiederherstellen"},{"Keep","So lassen"},{"Some apps could not be uninstalled.","Einige Apps konnten nicht deinstalliert werden."},

            {"Left-aligned taskbar","Taskleiste linksbündig"},{"Move Start and the app icons to the left corner","Start und die App-Symbole in die linke Ecke verschieben"},
            {"Seconds in the clock","Sekunden in der Uhr"},{"Show seconds in the taskbar clock","Sekunden in der Uhr der Taskleiste anzeigen"},
            {"End task from the taskbar","Task über die Taskleiste beenden"},{"Right-click a frozen app in the taskbar to close it","Eingefrorene Apps per Rechtsklick in der Taskleiste schließen"},
            {"File name extensions","Dateinamenerweiterungen"},{"Show endings such as .exe and .txt in File Explorer","Endungen wie .exe und .txt im Explorer anzeigen"},
            {"Hidden files","Versteckte Dateien"},{"Show hidden files and folders","Versteckte Dateien und Ordner anzeigen"},
            {"Open File Explorer to This PC","Explorer mit \u201EDieser PC\u201C öffnen"},{"Start with your drives instead of Home","Mit den Laufwerken statt der Startseite beginnen"},
            {"Item check boxes","Kontrollkästchen an Dateien"},{"Show a check box when you point at a file","Kontrollkästchen anzeigen, wenn du auf eine Datei zeigst"},
            {"Classic right-click menu","Klassisches Rechtsklickmenü"},{"Show all options straight away","Alle Optionen sofort anzeigen"},
            {"Recommendations in Start","Empfehlungen im Startmenü"},{"Tips, app promotions and account notices in the Start menu","Tipps, App-Werbung und Kontohinweise im Startmenü"},
            {"Automatic app suggestions","Automatische App-Vorschläge"},{"Let Windows install suggested apps by itself","Windows darf vorgeschlagene Apps selbst installieren"},
            {"Suggested content in Windows Settings","Vorgeschlagene Inhalte in den Windows-Einstellungen"},{"Tips and tricks notifications","Benachrichtigungen mit Tipps und Tricks"},
            {"Reminders to finish setting up your device","Erinnerungen, die Einrichtung des Geräts abzuschließen"},{"Promotions in File Explorer","Werbung im Explorer"},{"Offers such as OneDrive storage","Angebote wie OneDrive-Speicher"},
            {"Web results in Search","Webergebnisse in der Suche"},{"Show Bing results when you search from the taskbar","Bing-Ergebnisse bei der Suche über die Taskleiste anzeigen"},
            {"Advertising ID","Werbe-ID"},{"Let apps show personalized ads","Apps dürfen personalisierte Werbung anzeigen"},{"Recall snapshots","Recall-Momentaufnahmen"},{"Only on PCs that support Recall","Nur auf PCs, die Recall unterstützen"},
            {"Optional diagnostic data","Optionale Diagnosedaten"},{"Off sends only the data Windows requires","Aus: Es werden nur die erforderlichen Daten gesendet"},{"Activity history","Aktivitätsverlauf"},
            {"Feedback requests","Feedbackanfragen"},{"Let Windows ask for your feedback","Windows darf nach deinem Feedback fragen"},
            {"Game Mode","Spielmodus"},{"Give games priority over background work","Spiele haben Vorrang vor Hintergrundaufgaben"},{"Background recording","Hintergrundaufzeichnung"},{"Off can improve performance on slower PCs","Aus kann die Leistung auf langsameren PCs verbessern"},
            {"Hardware-accelerated GPU scheduling","Hardwarebeschleunigte GPU-Planung"},{"Needs a supported graphics card and driver","Benötigt eine unterstützte Grafikkarte und einen passenden Treiber"},
            {"Mouse acceleration","Mausbeschleunigung"},{"Windows also calls this Enhance pointer precision","In Windows heißt das auch Zeigerbeschleunigung verbessern"},
            {"Sticky Keys shortcut","Tastenkombination für Einrastfunktion"},{"Ask to turn on Sticky Keys when Shift is pressed five times","Bei fünfmaligem Drücken der Umschalttaste nach der Einrastfunktion fragen"},
            {"Ask before downloading updates","Vor dem Herunterladen von Updates fragen"},{"Windows tells you about updates and waits for you. Install them regularly to stay protected.","Windows meldet Updates und wartet auf dich. Installiere sie regelmäßig, um geschützt zu bleiben."},
            {"Restart notifications","Neustart-Benachrichtigungen"},{"Tell me when an update needs a restart","Benachrichtigen, wenn ein Update einen Neustart benötigt"},
            {"Automatic updates","Automatische Updates"},{"While this is off, Windows installs nothing by itself. Check for updates yourself to get security fixes.","Solange das aus ist, installiert Windows nichts von selbst. Suche selbst nach Updates, um Sicherheitskorrekturen zu bekommen."},
            {"Optional updates and early features","Optionale Updates und frühe Funktionen"},{"Share updates with other PCs","Updates mit anderen PCs teilen"},{"Upload downloaded updates to other PCs","Heruntergeladene Updates an andere PCs hochladen"},
            {"Fast startup","Schnellstart"},{"Turn off if you use two operating systems. While it is on, JTC Updater only runs after a restart.","Ausschalten, wenn du zwei Betriebssysteme nutzt. Solange er an ist, läuft der JTC Updater nur nach einem Neustart."},{"Detailed status messages","Ausführliche Statusmeldungen"},{"Show what Windows is doing at startup, sign-in and shutdown","Anzeigen, was Windows beim Starten, Anmelden und Herunterfahren macht"},
            {"Sign in automatically after updates","Nach Updates automatisch anmelden"},{"Finish setting up and lock the PC after an update restart","Nach einem Update-Neustart die Einrichtung abschließen und den PC sperren"},
            {"Microsoft Defender Antivirus","Microsoft Defender Antivirus"},{"Protects this PC from viruses","Schützt diesen PC vor Viren"},
            {"This only turns off real-time scanning. Defender\u2019s background service (MsMpEng) keeps running and can\u2019t be fully stopped from here, because Windows protects it. To remove it completely, use a third-party tool at your own risk:","Das schaltet nur den Echtzeitschutz aus. Der Hintergrunddienst von Defender (MsMpEng) läuft weiter und kann von hier aus nicht ganz gestoppt werden, weil Windows ihn schützt. Zum vollständigen Entfernen ein Drittanbieter-Tool auf eigene Gefahr verwenden:"},
            {"Turn off virus protection? Anything harmful you open can then run without a warning.","Virenschutz ausschalten? Schädliche Programme, die du öffnest, können dann ohne Warnung laufen."},{"Turn off","Ausschalten"},
            {"Windows protects Defender from being turned off. Turn off Tamper Protection in Windows Security first, then try again here.","Windows schützt Defender vor dem Ausschalten. Schalte zuerst in der Windows-Sicherheit den Manipulationsschutz aus und versuche es dann hier noch einmal."},{"Open Windows Security","Windows-Sicherheit öffnen"},
            {"Restart your PC to turn Defender on. Then turn Tamper Protection back on in Windows Security.","Starte den PC neu, um Defender einzuschalten. Schalte danach in der Windows-Sicherheit den Manipulationsschutz wieder ein."},
        };
        static readonly Dictionary<string, Dictionary<string, string>> All = new Dictionary<string, Dictionary<string, string>> { {"de", De} };
    }
}

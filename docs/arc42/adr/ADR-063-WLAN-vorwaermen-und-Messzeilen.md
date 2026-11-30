# ADR-063: WLAN beim Betreten des Auswahlscreens vorwärmen, Messzeilen ohne Geheimnisse

## Status
✅ **Umgesetzt** (Spec 017) — `SyncService:prewarmWifi`, `runWifiPrewarm`,
`logHttp`, `finishTiming`, `maskUid`; Aufruf in `SelectionRoom:entered()`.

## Kontext
Laut SDK kann das Verbinden mit dem Access Point „upwards of 10 seconds“
dauern und fiel bisher in den ersten Request. Auf dem Gerät gab es keine
Messung je Vorgang; die bisherige HTTP-Zeile zeigte volle Pfade, andere
Zeilen die volle UID.

## Entscheidung
- **Vorwärmen**: Ist das Gerät verknüpft, merkt `SelectionRoom:entered()`
  ein Vorwärmen vor (höchstens alle 20 s); der nächste `SyncService:tick()`
  ruft `playdate.network.setEnabled(true, callback)` (aus `playdate.update`,
  nicht aus einem Eingabe-Handler). Nicht blockierend; Fehler nur im Log.
  Kein `setEnabled(false)`: das System schaltet nach 30 s Leerlauf ab.
- **Messzeilen**: `SYNC-HTTP <METHOD> <pfad> status=… <ms>ms <bytes>B
  conn=new|reused` je Request, `SYNC-TIMING <vorgang>: total=… requests=…
  connects=… login=cached|fresh|none relogin=… wifi=… ok=…` je Job (auch bei
  Absturz). Präfix ohne `[Sync] `, Filter `grep '^SYNC-'`; lange Pfad-Segmente
  gekürzt (`aaaa..0142`).
- **Geheimnisse**: PIN und Token nie, UID in Logs nur als `..` + letzte 4
  Zeichen. Das Display zeigt die UID weiter vollständig.

## Begründung
SDK (Inside Playdate 7.24, `setEnabled`): „allows a game to start connecting
to the access point sooner … If flag is true, a callback function can be
provided to check for an error“. Ein Erlaubnis-Dialog ist dort nicht
beschrieben (nur bei `http.new`/`requestAccess`). Die Zeilen sollen vom Nutzer
weitergeschickt werden und dürfen daher nichts Geheimes enthalten.

## Konsequenzen
- WLAN-Radio bis ca. 30 s nach dem Betreten an, nur bei verknüpften Geräten
  (der Abgleich nutzt es ohnehin) — R-52.
- Nutzer-Gerätezahlen werden zur Entscheidungsgrundlage für Spec 017 US2.
- Headless-Test fängt `print` über alle Sync-Pfade ab (PIN, Token, volle UID).

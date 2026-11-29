# Contract: Messausgabe in der Konsole (Spec 017)

Alle Zeilen beginnen mit `SYNC-` am Zeilenanfang (ohne `[Sync] `-Präfix), Filter: `grep '^SYNC-'`. Nur ASCII.

## ST-01 Je Request

```
SYNC-HTTP <METHOD> <pfad> status=<code|ERR> <ms>ms <bytes>B conn=<new|reused>[ err=<text>]
```

- `<pfad>`: Request-Pfad; jedes Segment mit mehr als 8 Zeichen wird zu `xxxx..yyyy` (erste und letzte 4 Zeichen), z. B. `/sync/sheet/aaaa..0142`.
- `status=ERR`: keine Antwort (Verbindungsfehler, Senden gescheitert); dann `err=` mit dem SDK-Fehlertext.
- `<ms>`: Dauer vom Senden bis zum Ende der Antwort; `<bytes>`: Größe des Antwort-Bodys.
- `conn=reused`: Request lief auf einer schon offenen Verbindung. Wird ein gescheiterter `reused`-Request auf einer neuen Verbindung wiederholt, gibt es zwei Zeilen.

Beispiel:
```
SYNC-HTTP POST /login status=200 412ms 154B conn=new
SYNC-HTTP GET /sync/images status=200 31ms 812B conn=reused
```

## ST-02 Je Vorgang

```
SYNC-TIMING <vorgang>: total=<ms>ms requests=<N> connects=<M> login=<cached|fresh|none> relogin=<0|1> wifi=<ms>ms|pending|error|off ok=<true|false>
```

- `<vorgang>`: `upload`, `list` (Kurbel rückwärts), `refresh` (Abgleich), `download`, `dev`.
- `total`: vom Job-Start bis zum Ende (inkl. Datei-Schritte beim Download).
- `connects`: neu aufgebaute Verbindungen in diesem Job (eine vom Vorgänger übernommene zählt nicht).
- `login=fresh`: mindestens ein `/login` lief in diesem Job.

Beispiel:
```
SYNC-TIMING download: total=180ms requests=2 connects=1 login=cached relogin=0 wifi=2310ms ok=true
```

## ST-03 Geheimnisse

- PIN, Session-Token: nie.
- UID: nie vollständig; wo nötig als `..` + letzte 4 Zeichen (`uid=..cdef`).
- Gilt für alle Log-Zeilen von `SyncService`, nicht für die Anzeige auf dem Display.

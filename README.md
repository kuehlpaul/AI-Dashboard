# Odo

Menüleisten-App für macOS, die die eigene Claude-Code-Nutzung zusammenfasst.

- **Menüleiste:** Anteil des 5-Stunden-Fensters, der verbraucht ist.
- **Popover:** oben immer 5-Stunden-Fenster und Wochenlimit mit Reset-Zeit; Werte, die älter als 30 Minuten sind, erscheinen grau. Darunter der Umschalter „Tag | Woche | Monat": für den gewählten Zeitraum groß der API-Gegenwert in $, darunter Tokens und Laufzeit, ein Balken pro Stunde (Tag) oder pro Tag (Woche Mo–So, Monat) mit beschriftetem Spitzenwert und die Aufteilung nach Modell; im Monat zusätzlich der Vergleich mit dem Abo-Preis. Unten stehen „Einstellungen …" und „Odo beenden" als Menüzeilen. Tastatur: ←/→ wechseln den Zeitraum, ⌘, öffnet die Einstellungen, ⌘Q beendet.
- **Einstellungen:** eigenes Fenster mit „Beim Anmelden starten" und dem Abo-Preis für den Monatsvergleich.

## Bauen und starten

Braucht nur die Command Line Tools (kein Xcode), macOS 14 oder neuer.

```sh
./scripts/bundle.sh --install   # baut, ersetzt ~/Applications/Odo.app und startet es
./scripts/test.sh               # Tests
```

`--install` beendet die laufende App zuerst. Ohne die Option bleibt das Bundle unter `build/Odo.app` liegen und wird nicht gestartet. „Beim Anmelden starten" in den Einstellungen der installierten App setzen, nicht in einer Kopie aus `build/`.

Zum Prüfen ohne Menüleiste:

```sh
~/Applications/Odo.app/Contents/MacOS/Odo --dump             # Zahlen im Terminal
~/Applications/Odo.app/Contents/MacOS/Odo --render out.png   # Popover als Bild; --period day|week|month, --scheme light|dark
~/Applications/Odo.app/Contents/MacOS/Odo --login-item status # „Beim Anmelden starten": status, on oder off
```

## Woher die Zahlen kommen

**Tokens, Spend, Runtime** stammen aus den Transkripten unter `~/.claude/projects/**/*.jsonl`. Die App liest sie lokal und schickt nichts ins Netz.

- Beim Start liest sie alle Dateien, die in den letzten 35 Tagen geändert wurden, danach nur noch, was neu angehängt wird. Bei 2 GB dauert das 5 bis 10 Sekunden im Hintergrund und braucht kurz rund 80 MB Speicher (so viel wie die längste Log-Zeile, hier 42 MB, mal zwei); danach sind es rund 23 MB. Einen Cache auf der Platte gibt es bewusst nicht: Die Logs sind die einzige Quelle, es kann nichts veralten.
- Eine Nachricht steht mehrfach im Log (eine Zeile pro Content-Block) und wird bei fortgesetzten Sessions in neue Dateien kopiert. Gezählt wird sie einmal, über `message.id` + `requestId`.
- **Spend** ist der API-Gegenwert: Tokens × Listenpreis des Modells (`Sources/OdoCore/Pricing.swift`, Stand 11/2026). Bei einem Abo ist das kein echter Geldbetrag. Neue Modelle dort nachtragen; unbekannte werden nach Modellfamilie geschätzt und mit `*` markiert.
- **Laufzeit** (Agent Runtime) wird pro Turn gemessen, von deiner Nachricht bis zum letzten Event vor der nächsten. Schreibt Claude Code für den Turn einen `turn_duration`-Eintrag, gilt dieser Wert. Das tut es nur für etwa ein Drittel der Turns (vor allem im Terminal; VS Code, SDK und abgebrochene Turns haben keinen), für den Rest zählt die gemessene Spanne. Pausen über 10 Minuten innerhalb eines Turns zählen nicht, Wartezeit auf eine Freigabe schon. Subagents laufen parallel und stehen getrennt daneben.

**5-Stunden-Fenster und Wochenlimit** stehen nicht in den Logs. Claude Code übergibt sie seinem Statusline-Befehl ([Doku](https://code.claude.com/docs/en/statusline.md)). Dafür gibt es eine kleine Brücke:

- `scripts/odo-statusline.sh` schreibt die Statusline-Daten nach `~/Library/Application Support/Odo/statusline.json` und gibt selbst nichts aus. Eingaben ohne `rate_limits` ignoriert es.
- Laufen mehrere Sessions, merkt sich die App pro Fenster den neuesten Stand: Das spätere Reset gewinnt, bei gleichem Reset der höhere Wert.

Einrichten (einmal pro Rechner):

```sh
cp scripts/odo-statusline.sh ~/.claude/odo-statusline.sh
```

Dann in `~/.claude/settings.json` eintragen. Die Statusline-Stelle gibt es nur einmal; wer dort schon einen eigenen Befehl hat, muss ihn mit diesem zusammenführen.

```json
"statusLine": {
  "type": "command",
  "command": "sh \"$HOME/.claude/odo-statusline.sh\""
}
```

Der Wert ändert sich deshalb nur, wenn Claude Code antwortet. Verbrauch über claude.ai oder ein anderes Gerät taucht erst mit der nächsten Claude-Code-Antwort auf. Ohne Brücke zeigt die Menüleiste den lokalen API-Gegenwert der letzten fünf Stunden.

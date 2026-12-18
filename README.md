# Tiki Bar – CC: Tweaked

Die Tiki Bar basiert auf dem bestehenden Payout-Shop. Ein Advanced Computer steuert vier Verkaufsseiten und ein Admin-Panel. Jede Verkaufsseite hat einen Advanced Monitor (3 Blöcke breit, 1 Block hoch), ein Disk Drive und einen eigenen Hopper als Warenausgang. Das Admin-Panel ist ein Advanced Monitor mit 3 × 3 Blöcken. Die Monitore laufen mit Textgröße 0,5.

Die Bank nutzt das **Wireless-Modem links** am Computer und die **Computer-ID 6829**. Die Artikel kommen aus einem gemeinsamen Lager. Für die eindeutige Zuordnung von Karte, Zahlung und Ausgang ist jeweils ein Einkauf gleichzeitig möglich; die anderen Seiten zeigen währenddessen eine Meldung und werfen eingelegte Karten sofort wieder aus.

## Anschließen und einrichten

1. Schließe den Admin-Monitor direkt rechts am Computer an. Verbinde die vier Verkaufsmonitore, vier Laufwerke, vier Hopper und das Lager über aktivierte Wired Modems und Netzwerkkabel mit dem Computer. Die Inventare müssen über `list`/`size` beziehungsweise beim Lager über `list`, `pushItems` und `getItemDetail` oder Plethoras `getItemMeta` erreichbar sein. Das Wireless-Modem links muss die Bank und gegebenenfalls das Leaderboard erreichen. Ein Speaker am Netzwerk ist optional.
2. Stelle jeden Hopper so auf, dass seine Ware zum passenden Kundenausgang gelangt. Nutze für jede Seite einen eigenen Hopper und halte Lager und Hardware vor Kunden geschützt. Der Hopper muss vor einem Kauf leer sein; er bietet nur fünf Inventarplätze. Stelle sicher, dass seine Ausgabe nicht blockiert ist. Die Einrichtung muss verhindern, dass andere Programme Waren im Lager oder Hopper während einer Bestellung verändern.
3. Kopiere `shop.lua`, `shop_config.lua`, `leaderboard_client.lua` und `startup.lua` in das Hauptverzeichnis des Computers. Sichere ein vorhandenes `startup.lua` vorher.
4. Öffne `edit shop_config.lua`. Ersetze `stock_inventory`, `monitor_1` bis `monitor_4`, `drive_1` bis `drive_4` und `hopper_1` bis `hopper_4` durch die tatsächlichen Peripherienamen. Die drei Namen einer Zeile gehören jeweils zur selben Barseite. Trage bei Bedarf den Speaker-Namen ein. `adminMonitor = 'right'`, `modem = 'left'` und `bank = 6829` sind bereits gesetzt. `atm = 'casino_1'` ist ein Beispiel und muss zum Bankserver passen.
5. Namen der erkannten Geräte lassen sich am Computer mit `peripherals` oder in `lua` mit `peripheral.getNames()` anzeigen. Bei Plethora muss der jeweilige Hopper auch aus Sicht des Lagerinventars in `peripheral.call('LAGERNAME', 'getTransferLocations')` auftauchen. Andernfalls wird der Kauf vor der Abbuchung abgelehnt. Manche Hopper oder Inventare sind je nach Modpack nicht als kompatible Peripherie erreichbar; dann ist ein kompatibles Ausgabeinventar pro Seite erforderlich.
6. Starte den Computer neu oder führe `shop` aus. Teste anschließend jede Seite mit einem Testkonto, geringem Betrag und einem einzelnen Artikel. Die Simulation ersetzt keinen Test im Spiel.

## Admin-Panel

Das Passwort lautet **Filipp**. Über die Bildschirmtastatur zuerst `F` wählen, dann `SHIFT` und `ilipp` eingeben, anschließend `OK` drücken. `LOCK` sperrt das Panel; nach 120 Sekunden ohne Admin-Berührung geschieht dies automatisch. Die Dauer und das Passwort stehen in `shop_config.lua`. Das Passwort schützt das Panel vor beiläufigem Zugriff; wer Zugriff auf den Computer oder seine Dateien hat, kann es lesen oder ändern. Computer und Netzwerk daher geschützt aufstellen.

Mit `SCAN` liest die Bar das Lager neu ein. Artikel antippen, Preis über die Zahlentasten eingeben und mit `OK` speichern. Preis `0` nimmt den Artikel aus dem Angebot. `COLOR` legt die Farbe fest; `NAME` erlaubt einen eigenen Anzeigenamen über die Bildschirmtastatur. Ein leerer Name setzt den Standardnamen zurück. Namen, Farben und Preise gelten für alle vier Seiten und werden dauerhaft gespeichert. Artikelvarianten mit unterschiedlicher NBT beziehungsweise Plethora-Metadaten werden getrennt verwaltet. Die Reihenfolge folgt der Farbe und dann dem Anzeigenamen.

## Einkaufen und Sounds

Karte in das Laufwerk der gewünschten Seite einlegen, den Bank-PIN am Monitor eingeben, Artikel mit `+` und `-` auswählen und über `KASSE` bestätigen. Der Warenkorb ist über `WARENKORB` einsehbar, `ENDE` meldet ab. Nach erfolgreicher Abbuchung werden die Artikel an den Hopper derselben Seite übergeben und die Sitzung beendet. Bedienung, Anmeldung, Fehler und erfolgreiche Käufe erzeugen Töne, wenn ein Speaker konfiguriert und erreichbar ist.

Der Shop meldet bestätigte Kontostände an das bestehende Leaderboard. Das verwendete Bankprotokoll `banking` bucht den Betrag ab, überweist ihn aber nicht automatisch an ein separates Verkäuferkonto. Netzwerkverkehr über Rednet ist nicht verschlüsselt oder authentifiziert.

## Unterbrochener Kauf

Vor der Abbuchung erstellt die Bar `/shop_open_purchase`. Bei unklarer Bankantwort, Unterbrechung oder unvollständiger Ausgabe bleibt sie gesperrt; sie bucht nicht automatisch erneut ab. Die Datei enthält unter anderem Konto, Betrag, Seite, Hopper und bekannten Lieferfortschritt, aber keinen PIN.

Die Journaldatei sowie vorhandene `.bak`- und `.new`-Dateien sichern, Bankprotokoll und Kontostand sowie Lager, Hopper und Kundenausgang prüfen und fehlende Waren oder eine Rückzahlung manuell klären. Nach einem Absturz während einer Übertragung kann der gespeicherte Fortschritt vom tatsächlichen Warenbestand abweichen. Erst wenn die Bestellung vollständig geklärt ist, `/shop_open_purchase` und zugehörige `.bak`- und `.new`-Dateien löschen und den Shop neu starten.

## Simulation

`tests/bar_simulation.lua` simuliert vier Monitore und Ausgänge, Passwort, Preis, Anzeigename und Farbe, konkurrierende Karten, einen Kauf, Sounds und die Bank. Mit `BAR_TIMEOUT=1` prüft derselbe Test die Sperre bei ausbleibender Bankantwort. Ein tatsächlicher Hardware- und Banktest bleibt erforderlich.

# Renewing Mist Tracker

Ein schlankes WoW-Addon für **Mistweaver-Mönche** (Retail, Patch 12.0.7), das live anzeigt, wie viele Gruppen-/Raidmitglieder deinen **Renewing Mist**-HoT (SpellID 119611) aktiv haben.

---

## Features

- **Live-Zähler** `X/Y`: Anzahl aktiver ReMs (`X`) und maximale Ziele (`Y`) je nach Gruppe/Raid.
- **Icon**: Renewing-Mist-Symbol, schwarzer Rahmen, verschiebbar (Position wird gespeichert).
- **Textfarben**:
  - 0 ReMs → Rot  
  - 1–2 ReMs → Gelb/Orange  
  - ≥3 ReMs → Grün  
- **Leuchtrahmen**: Türkiser Rahmen bei Maximum oder ab Schwellenwert (M+ bzw. Raid getrennt einstellbar).
- **Nur Mistweaver**: Das Fenster erscheint nur in der Mistweaver-Spezialisierung; als Brewmaster oder Windwalker bleibt es ausgeblendet.
- **Optionen** (Interface → AddOns → RenewingMistTracker):
  - Rahmen sperren (nicht verschiebbar)
  - Leuchten nur bei Maximum (alle haben Buff)
  - Nicht im Kampf anzeigen
  - Nicht in Instanzen anzeigen

---

## Installation

1. Ordner `RenewingMistTracker` nach  
   `World of Warcraft/_retail_/Interface/AddOns/` kopieren.
2. Addon im Charakterauswahlbildschirm aktivieren (nur für Mönche sichtbar via X-Class: MONK).
3. Ingame: Fenster nur sichtbar als **Mistweaver**; Position durch Ziehen anpassen.

---

## Technik

- **Aura-Scan**: Bei jeder relevanten Änderung werden Spieler- und Gruppen-/Raid-Einheiten mit `C_UnitAuras.GetAuraDataByIndex` durchlaufen und ReM per `spellId == 119611` + `isFromPlayerOrPlayerPet`/`sourceUnit == "player"` gezählt – lokalunabhängig, kein hartcodierter Spellname.
- **Secrecy-sicher (Patch 12.0)**: In aktiven M+/Raid/PvP-Instanzen kann Blizzard `aura.spellId` als *Secret Value* liefern; ein Vergleich darauf kann einen Lua-Fehler auslösen. Jeder Feldvergleich läuft daher in `pcall` – ein Secret kann das Addon nie zum Absturz bringen.
- **Kein Combat Log**: Blizzard hat den Combat-Log-Zugriff (`COMBAT_LOG_EVENT_UNFILTERED`) für Addons in Patch 12.0 entfernt; das Addon nutzt ihn bewusst nicht.
- **Spec-Prüfung**: Nur bei Spezialisierung Mistweaver (specID 270) wird das Fenster angezeigt. Spec-Abfrage über `PlayerUtil.GetCurrentSpecID` / `C_SpecializationInfo.GetSpecialization` (das alte `GetSpecialization` ist seit 11.2.0 veraltet) mit Fallback.
- **Events**: `ADDON_LOADED`, `PLAYER_ENTERING_WORLD`, `GROUP_ROSTER_UPDATE`, `UNIT_AURA` (gedrosselt ~0,05 s), `PLAYER_REGEN_*`, `ZONE_CHANGED_NEW_AREA`, `PLAYER_SPECIALIZATION_CHANGED`.
- **SavedVariables**: `RenewingMistTrackerDB` (Position, Optionen).

---

## Bekannte Einschränkungen

- **Aura-Secrecy in Instanzen (12.0)**: In einem Live-12.0.7-Client bestätigt – Renewing Mist (119611) steht **nicht** auf Blizzards „non-secret"-Whitelist. In aktiven M+/Raids/PvP sind die Aura-Daten geheim (`secret value`), und **kein** Addon (auch WeakAuras/Cell nicht) kann ReM dort zählen. Das Fenster zeigt in diesen Instanzen `—` statt eines irreführenden Werts. In offener Welt und nicht-eingeschränktem Content funktioniert die Zählung voll. Steuerbar über `ASSUME_REM_READABLE` in der Lua-Datei, falls ein künftiger Patch ReM freigibt.
- Funktioniert auf allen WoW-Sprachversionen (kein Spellname hartcodiert, Erkennung per SpellID).

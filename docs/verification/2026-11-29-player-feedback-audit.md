# Spielrückmeldung: Chat, Phobos, Speicher und Grafik

Die Grafik-Tabelle unten dokumentiert den Stand vor der anschließenden
[Implementierung der fehlenden Optionen](2026-11-29-graphics-options-implementation.md).

## Chat und FPS

Der Konsoleneingabepfad sendet Text ohne `/` im aktiven Spiel als Chat. Der
FPS-Befehl heißt `fps`, seine Eingabe dort ist `/fps`. Die README nennt die
richtige Eingabe jetzt ausdrücklich.

Ein Retail-QVM-Probe schickt einen echten `chat`-Serverbefehl durch Cgame und
prüft, dass er im Konsolen-Notify ankommt. Der produktive Fensterpfad zeichnet
zusätzlich bis zu vier Chatnachrichten für acht Sekunden links oben, unabhängig
von den vier kurzlebigen allgemeinen Konsolenzeilen. Der Chatpuffer ist begrenzt;
Steuerzeichen und überlange Zeilen gelangen nicht in das Overlay.

## Phobos und nächstes Level

Phobos gehört zu `q3dm2`. Im unveränderten Baseq3-UI erscheint die aktive
Schaltfläche **Next** erst nach Podium und Auszeichnungen. Nach ungefähr zehn
Sekunden kann man sie unten rechts anklicken. Alternativ wählen vom anfänglichen
Menüfokus aus zweimal Pfeil runter und Enter die nächste Arena. Ein einzelnes
Enter aktiviert im Original-UI stattdessen **Menu**; das erklärt den Eindruck,
dass der Bildschirm nicht weitergeht. Der Retail-QVM-Probe durchläuft die
Postgame-Phasen und bestätigt, dass **Next** `spmap q3dm3` auslöst und der
Desktop-Host die nächste Arena übernimmt. Der reguläre Sieg auf einer Karte
innerhalb eines Tiers startet die nächste Arena nicht selbsttätig.

## Speicherverlauf

Ein 6.000-Frame-Lauf auf `q3dm1` mit Bot und bewegtem, angreifendem Spieler
beendete sich nach etwa 63 Sekunden. Der private Prozessspeicher stieg zwischen
Sekunde 20 und 60 von 516 auf 554 MiB, während der Texturcache von 42 auf 91
Texturen anwuchs. Der nach GC lebende Heap lag am Ende bei etwa 125 MiB.

Mit dem fertig gebauten Stand wurde derselbe 6.000-Frame-Lauf wiederholt:
59 Sekunden, 515 MiB nach 20 Sekunden und 555 MiB am Ende, ebenfalls 91
Texturen. Der nach GC lebende Heap betrug am Ende etwa 125 MiB. Die neue
Chat-Historie hat eine feste Grenze von vier Zeilen. Der Verlauf ist mit dem
vorherigen Lauf vereinbar; in dieser Phase wächst noch der Texturcache.

Ein 18.000-Frame-Lauf endete nach etwa 245 Sekunden. Der private Speicher lag
ab Sekunde 100 bis zum Ende bei 557,24–557,38 MiB; committed Heap bei
384 MiB und nach GC lebender Heap am Ende bei etwa 130 MiB. In diesem
Szenario ist nach dem Cache-Aufbau kein fortlaufendes Wachstum sichtbar. Die
Arena ging vor Frame 8.000 in den Endzustand mit nur einer View über. Der
stabile späte Abschnitt ist daher eine Aussage über den Endbildschirm, kein
mehrstündiger Lecknachweis für aktives Kämpfen. Rohdaten liegen unter
`build/reference/memory_20261129*`.

Der Retail-Postgame-Probe, alle nativen Fenster- und OpenGL-Tests, der
Release-Build mit MiniLang 1.3.9 und ein produktiver 600-Frame-Render-Replay
mit Bewegung, Bot und Hardware-OpenGL bestanden. Der Replay meldete 42
Texturen, 128 unterschiedliche Positionen und 300 Angriffe. Eine menschliche
Sichtprüfung des Chat-Overlays und der Menüschaltfläche steht noch aus.

## Grafikoptionen im abgebildeten Menü

| Option | Produktiver Effekt |
| --- | --- |
| Graphics Settings: Custom | Anzeige des UI-Presets, keine eigene Renderoption. |
| GL Driver | `r_glDriver` wird gespeichert; der Desktop startet weiterhin seinen OpenGL-Treiberpfad. Der historische 3dfx-Treiber ist nicht angebunden. |
| GL Extensions | `r_allowExtensions` wird gespeichert; der Hardwarepfad verwendet benötigte Erweiterungen unabhängig davon. |
| Video Mode | `r_mode` wird beim Öffnen und bei `vid_restart` umgesetzt. |
| Color Depth | `r_colorbits`, `r_depthbits`, `r_stencilbits` werden gespeichert; der Desktop reicht sie derzeit nicht an die vorhandene native Pixel-Format-Konfiguration weiter. |
| Fullscreen | `r_fullscreen` wird umgesetzt. |
| Lighting | `r_vertexLight` wird gespeichert; der produktive Weltpfad rendert weiter mit Lightmaps. |
| Geometric Detail | `r_lodBias` beeinflusst Modell-LOD. `r_subdivisions` ändert die Patch-Tessellation derzeit nicht; sie nutzt einen festen Fehlerwert. |
| Texture Detail | `r_picmip` verkleinert Materialtexturen beim Upload. |
| Texture Quality | `r_texturebits` wird gespeichert; Texturen werden als RGBA8 hochgeladen. |
| Texture Filter | `r_textureMode` wählt den nativen Mipmap-Filter. |

Als zusätzliche sichtbare Verbesserung ist `r_anisotropy` mit Standardwert 4
im Hardware-OpenGL-Pfad implementiert. Schräg betrachtete mipmapped Texturen
bleiben damit klarer; fehlende Erweiterungsunterstützung fällt auf 1× zurück,
und die Anforderung wird auf das vom Treiber gemeldete Maximum begrenzt.
`/r_anisotropy 1; vid_restart` schaltet die Verbesserung aus.

Die alten UI-Einträge für Treiber, Erweiterungen, Farbtiefe, Vertex-Lighting,
Patch-Unterteilung und Texturbittiefe sind weiterhin irreführend. Ein
Folgeschritt sollte sie entweder wirksam verdrahten oder im UI als nicht
verfügbar kennzeichnen; dafür müsste das gebündelte Baseq3-UI angepasst werden.

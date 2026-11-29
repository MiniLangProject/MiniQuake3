# Implementierung der Grafikoptionen

Die Retail-QVM-Grafikseite schreibt ihre Werte in Cvars und startet
`vid_restart`. Der Desktop-Host erstellt dabei jetzt ein neues Win32-Fenster
und einen neuen OpenGL-Kontext. Dekodierte native Texturen bleiben erhalten und
werden im neuen Kontext bei Bedarf wieder hochgeladen. Dadurch greifen auch
Treiber- und Pixelformatänderungen während einer laufenden Menü- oder
Spielsession.

| Menüoption | Umsetzung |
| --- | --- |
| GL Driver | `opengl32` oder installierter `3dfxvgl`-Treiber wird geladen. Fehlt der historische Treiber, fällt die Anwendung auf System-OpenGL zurück und stellt die Cvar auf `opengl32`. |
| GL Extensions | `r_allowExtensions=0` deaktiviert optionale Hardwarepfade wie VBOs und anisotrope Filterung. Core-OpenGL und WGL-VSync bleiben für die Darstellung verfügbar. |
| Video Mode, Fullscreen | Fenster und Displaymodus werden neu erstellt. |
| Color Depth | `r_colorbits`, `r_depthbits`, `r_stencilbits` bestimmen die angeforderte WGL-Pixelformatwahl. Nicht angebotene Formate werden durch das tatsächlich gewählte Format in den Cvars kenntlich gemacht. |
| Lighting | `r_vertexLight=1` nutzt BSP-Vertex-Farben für reguläre Weltflächen und die üblichen Lightmap/Filter-Shaderpaare. Spezielle Shader-Effekte behalten ihre eigenen Stufen. |
| Geometric Detail | `r_subdivisions` bestimmt die Patch-Tessellation. `vid_restart` baut den sichtbarkeitsindizierten Weltcache neu auf. Modell-LOD verwendet weiterhin `r_lodBias`. |
| Texture Quality | `r_texturebits=16` verwendet RGBA4, `32` RGBA8 und `0` das Treiberformat für OpenGL-Texturen. |
| Texture Detail, Texture Filter | Die bestehenden `r_picmip`- und `r_textureMode`-Pfade bleiben wirksam. |
| Graphics Settings: Custom | Kennzeichnet weiterhin eine Einstellungskombination außerhalb der Presets. |

Der native Fenstertest prüfte Kontextneustart, Erhalt der Texturslots,
Fallback bei einem fehlenden Treiber und 16-Bit-Textur-Uploads ohne
OpenGL-Fehler. Ein Desktop-Video-Probe stellte `16/16/0` und anschließend
`32/24/8` an; der lokale Treiber wählte für die erste Anforderung tatsächlich
`32/24/0`. Der Host spiegelte diese Werte in den Cvars. Die
World-Batch-Tests prüften Lightmap- und Vertex-Modus einschließlich eines
Lightmap-zuerst-Shaderpaares; der Patch-Test bestätigte unterschiedliche
Tessellationszahlen für die Detailwerte `1` und `20`.

Ein produktiver Retail-QVM-Lauf auf `q3dm1` mit `r_vertexLight=1`,
`r_subdivisions=20`, `r_texturebits=16`, `r_allowExtensions=0`,
`r_glDriver=3dfxvgl` und Trilinear-Filter erreichte 120 präsentierte Frames
auf Hardware-OpenGL. Der Retained-World-Cache blieb aktiv, ohne Fallbacks.
Das prüft die gesamte Spielschleife für die Kombination der zuvor fehlenden
Optionen; die sichtbare Wirkung der einzelnen Einstellungen braucht einen
Vergleich im Spiel.

Ein zweiter Retail-Replay ließ nach 30 Befehlsrahmen `r_vertexLight=0`,
`r_subdivisions=4` und `vid_restart` während des laufenden Levels ausführen.
Der Host meldete den Weltcache-Neuaufbau, behielt die konfigurierte
Fenstergröße, und der Lauf erreichte ebenfalls 120 Frames ohne Render-Fallback.
Der Neustart war der langsamste Frame (210 ms); das ist ein einmaliger
Menüwechsel und keine stetige Framezeit.

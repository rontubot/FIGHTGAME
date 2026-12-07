# Audio Overrides (UGC / Modding)

Todos los sonidos del juego (lluvia, callejón, tráfico húmedo, neón LED, golpes, esquives, pisadas, respiraciones, quejas y agresividad) se sintetizan automáticamente en tiempo de ejecución desde `scripts/audio/ProceduralSoundSynth.gd`.

Si querés reemplazar cualquier sonido por una grabación real (`.wav` o `.ogg`):
1. Copiá el archivo en esta carpeta (`res://audio/`).
2. Abrí `res://data/audio/sound_bank.json` y colocá la ruta en el campo `"file"` del sonido correspondiente (por ejemplo `"file": "res://audio/mi_lluvia.ogg"`).

# THE LAST MAN STANDING — Portable Launcher

Ejecutable portable de un solo archivo (`TheLastManStanding_Launcher.exe`, ~365 KB, sin instalador y compatible con cualquier Windows 10/11).

## Cómo funciona
1. Comparte únicamente **`TheLastManStanding_Launcher.exe`**.
2. Al abrirlo, consulta automáticamente el último commit y el historial **"Qué hay de nuevo"** de `github.com/rontubot/FIGHTGAME` (`main` + release `latest`).
3. Descarga y actualiza el juego dentro de **`%APPDATA%\TheLastManStanding`** (Roaming — nunca ensucia la carpeta donde tengas el launcher).
4. Al pulsar **JUGAR**, el launcher se cierra/oculta automáticamente mientras juegas y **vuelve a abrirse solo** cuando cierras el juego.
5. Desde el panel derecho puedes elegir **Resolución**, **Modo de Pantalla**, **Calidad Gráfica** (`Rendimiento`, `Equilibrado`, `Alto`), abrir la carpeta en Roaming o pulsar **DESINSTALAR APP** para borrar completamente el juego, sus datos y el propio launcher.

## Recompilar el launcher localmente (opcional)
```powershell
powershell -ExecutionPolicy Bypass -File launcher\build_launcher.ps1
```

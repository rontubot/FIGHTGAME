# THE LAST MAN STANDING — Portable Launcher

Ejecutable portable de un solo archivo (`TheLastManStanding_Launcher.exe`, ~133 KB, sin instalador y compatible con cualquier Windows 10/11).

## Cómo compartirlo
1. Comparte únicamente **`TheLastManStanding_Launcher.exe`**.
2. Al abrirlo, el launcher comprueba automáticamente el último commit de `github.com/rontubot/FIGHTGAME` (`main` + release `latest`).
3. Si el juego no está descargado o hay una nueva versión, descarga y extrae el build portable en la carpeta `./TheLastManStanding/TheLastManStanding.exe` y lo inicia automáticamente.
4. Desde **CONFIGURACIÓN** se puede elegir **Resolución**, **Modo de Pantalla**, **Calidad Gráfica** (`Rendimiento`, `Equilibrado`, `Alto`), abrir la carpeta del juego o **Desinstalar** completamente la aplicación (juego + ajustes + launcher).

## Recompilar el launcher localmente (opcional)
```powershell
powershell -ExecutionPolicy Bypass -File launcher\build_launcher.ps1
```

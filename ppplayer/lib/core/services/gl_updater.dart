// gl_updater.dart — atualização automática de apps Flutter/Dart (desktop) por apps.gustavolara.pro.
// GERADO por apps-hub/desktop/gen-header.py; não edite à mão (edite gl-update.sh / gl-update.ps1).
//
//   import 'gl_updater.dart';
//   GlUpdater.start('meu-app', '1.2.3');   // no main(), depois do runApp; não bloqueia
//
// Windows (pasta do .exe) e Linux (pasta do executável ou $APPIMAGE, alvo <os>-<arch>-appimage):
// baixa em segundo plano, confere o SHA-256 e aplica quando o app fecha. Flatpak, macOS, Android e
// iOS: nada. GL_UPDATER=0 desliga; GL_APPS_BASE_URL troca o servidor.
import 'dart:io';

class GlUpdater {
  static const _sh = r'''
#!/bin/sh
# gl-update.sh — atualizador desktop (Linux) dos apps em apps.gustavolara.pro.
# Disparado em segundo plano pelo app ao abrir (gl_updater.h). Havendo versão nova, PERGUNTA se quer
# atualizar (kdialog, zenity ou notify-send com botões; "Agora não" adia 24 h). Aceitando, baixa, confere o
# SHA-256 e aplica: troca o AppImage (vale na próxima abertura) ou extrai o .tar.gz/.zip por cima da pasta
# quando o app fecha. Os dados do usuário (fora da pasta do app) não são tocados.
# Uso: gl-update.sh <base-url> <app-id> <versão-atual> <target> <caminho-instalado> <pid>
set -u
BASE=$1 APP=$2 CUR=$3 TARGET=$4 ROOT=$5 PID=$6
[ "${GL_UPDATER:-1}" = 0 ] && exit 0
command -v curl >/dev/null 2>&1 || exit 0
STATE="${XDG_CACHE_HOME:-$HOME/.cache}/gl-updater/$APP"
mkdir -p "$STATE" || exit 0
exec 9>"$STATE/lock"
flock -n 9 2>/dev/null || { command -v flock >/dev/null 2>&1 && exit 0; }

JSON=$(curl -fsSL --max-time 20 -H 'Cache-Control: no-cache' "$BASE/v1/$APP/desktop.json") || exit 0
VER=$(printf '%s\n' "$JSON" | sed -n 's/^  "version": *"\([^"]*\)".*/\1/p' | head -n1)
[ -n "$VER" ] || exit 0
# só segue se VER > CUR: X.Y.Z numérico, versão final > pré-release (1.0.0 > 1.0.0-beta.7), depois os números do sufixo
vkey() {
  printf '%s\n' "$1" | awk '{ v = $0; sub(/^v/, "", v); i = index(v, "-"); pre = ""; if (i) { pre = substr(v, i + 1); v = substr(v, 1, i - 1) }
    n = split(v, b, "."); out = "k"; for (j = 1; j <= 3; j++) out = out sprintf("%06d", (j <= n ? b[j] : 0))
    if (pre == "") out = out "1"; else { out = out "0"; m = split(pre, c, /[^0-9]+/); for (j = 1; j <= m; j++) if (c[j] != "") out = out sprintf("%06d", c[j]) }
    print out }'
}
awk -v a="$(vkey "$VER")" -v b="$(vkey "$CUR")" 'BEGIN { exit !(a > b) }' || exit 0

BLOCK=$(printf '%s\n' "$JSON" | awk -v t="\"$TARGET\": {" 'index($0,t){f=1;next} f&&/^    }/{exit} f{print}')
URL=$(printf '%s\n' "$BLOCK" | sed -n 's/.*"url": *"\([^"]*\)".*/\1/p' | head -n1)
SHA=$(printf '%s\n' "$BLOCK" | sed -n 's/.*"sha256": *"\([^"]*\)".*/\1/p' | head -n1)
NAME=$(printf '%s\n' "$BLOCK" | sed -n 's/.*"name": *"\([^"]*\)".*/\1/p' | head -n1)
[ -n "$URL" ] && [ -n "$SHA" ] || exit 0
[ -n "$NAME" ] || NAME=$(basename "$URL")

notify() { command -v notify-send >/dev/null 2>&1 && notify-send -a "$APP" "$1" "$2" 2>/dev/null; :; }

# "Agora não" adia esta versão por 24 h.
NOW=$(date +%s)
if [ -f "$STATE/snooze" ]; then
  read -r SV ST < "$STATE/snooze" 2>/dev/null || SV=
  [ "$SV" = "$VER" ] && [ "$NOW" -lt "${ST:-0}" ] 2>/dev/null && exit 0
fi
case "${LANG:-}" in
  pt*) T="Atualização disponível"; Q="$APP $VER está disponível (você tem $CUR). Atualizar agora? Seus dados são mantidos."; Y="Atualizar"; N="Agora não" ;;
  es*) T="Actualización disponible"; Q="$APP $VER está disponible (tienes $CUR). ¿Actualizar ahora? Tus datos se mantienen."; Y="Actualizar"; N="Ahora no" ;;
  *) T="Update available"; Q="$APP $VER is available (you have $CUR). Update now? Your data is kept."; Y="Update"; N="Not now" ;;
esac
# 0 = sim, 1 = não, 2 = sem como perguntar
ask() {
  [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] || return 2
  if command -v kdialog >/dev/null 2>&1; then
    kdialog --title "$T" --yes-label "$Y" --no-label "$N" --yesno "$Q" 2>/dev/null; [ $? = 0 ] && return 0 || return 1
  fi
  if command -v zenity >/dev/null 2>&1; then
    zenity --question --title="$T" --text="$Q" --ok-label="$Y" --cancel-label="$N" 2>/dev/null; [ $? = 0 ] && return 0 || return 1
  fi
  if command -v notify-send >/dev/null 2>&1 && notify-send --help 2>&1 | grep -q -- '--action'; then
    R=$(timeout 600 notify-send -a "$APP" -A yes="$Y" -A no="$N" --wait "$T" "$Q" 2>/dev/null)
    [ "$R" = yes ] && return 0 || return 1
  fi
  return 2
}
ask; A=$?
if [ "$A" = 1 ]; then echo "$VER $((NOW + 86400))" > "$STATE/snooze"; exit 0; fi
# Sem diálogo gráfico disponível: segue como antes (baixa e aplica ao fechar) e só avisa.
rm -f "$STATE/snooze"

FILE="$STATE/$VER-$NAME"
if [ ! -f "$FILE" ] || [ "$(sha256sum "$FILE" | cut -d' ' -f1)" != "$SHA" ]; then
  curl -fsSL --retry 3 -C - -o "$FILE.part" "$URL" || exit 0
  [ "$(sha256sum "$FILE.part" | cut -d' ' -f1)" = "$SHA" ] || { rm -f "$FILE.part"; exit 0; }
  mv -f "$FILE.part" "$FILE"
fi

case "$NAME" in
  *.AppImage)
    # O AppImage pode ser trocado com o app aberto: o processo atual segue com o arquivo antigo.
    [ -f "$ROOT" ] || exit 0
    cp -f "$FILE" "$ROOT.gl-new" && chmod +x "$ROOT.gl-new" && mv -f "$ROOT.gl-new" "$ROOT" || exit 0
    rm -f "$FILE"
    notify "Atualizado para $VER" "A nova versão abre na próxima vez."
    exit 0 ;;
  *.deb|*.rpm|*.flatpak)
    notify "Versão $VER baixada" "Instale $FILE para atualizar."
    exit 0 ;;
esac

# Arquivo compactado: extrai, espera o app fechar e copia por cima da pasta instalada.
[ -d "$ROOT" ] || exit 0
STAGE="$STATE/stage-$VER"
rm -rf "$STAGE" && mkdir -p "$STAGE" || exit 0
case "$NAME" in
  *.tar.gz|*.tgz) tar -xzf "$FILE" -C "$STAGE" || exit 0 ;;
  *.tar.xz) tar -xJf "$FILE" -C "$STAGE" || exit 0 ;;
  *.zip) command -v unzip >/dev/null 2>&1 && unzip -qo "$FILE" -d "$STAGE" || exit 0 ;;
  *) exit 0 ;;
esac
SRC="$STAGE"
# Pacote com uma pasta única na raiz: usa o conteúdo dela.
if [ "$(ls -A "$STAGE" | wc -l)" = 1 ] && [ -d "$STAGE/$(ls -A "$STAGE")" ]; then SRC="$STAGE/$(ls -A "$STAGE")"; fi
notify "Versão $VER pronta" "Ela é instalada quando você fechar o app."
while kill -0 "$PID" 2>/dev/null; do sleep 2; done
cp -a "$SRC/." "$ROOT/" && rm -rf "$STAGE" "$FILE"
''';

  static const _ps1 = r'''
# gl-update.ps1 — atualizador desktop (Windows) dos apps em apps.gustavolara.pro.
# Disparado em segundo plano pelo app ao abrir (gl_updater.h). Havendo versão nova, PERGUNTA se quer
# atualizar ("Agora não" adia 24 h). Aceitando, baixa, confere o SHA-256 e aplica quando o app fecha:
# extrai o .zip por cima da pasta ou roda o instalador em modo silencioso. Dados do usuário ficam.
# Uso: gl-update.ps1 <base-url> <app-id> <versão-atual> <target> <pasta-instalada> <pid>
param($Base, $App, $Cur, $Target, $Root, $ProcId)
$ErrorActionPreference = 'Stop'
if ($env:GL_UPDATER -eq '0') { exit 0 }
try {
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  $state = Join-Path $env:LOCALAPPDATA "gl-updater\$App"
  New-Item -ItemType Directory -Force -Path $state | Out-Null
  $mutex = New-Object Threading.Mutex($false, "Local\gl-updater-$App")
  if (-not $mutex.WaitOne(0)) { exit 0 }

  $m = Invoke-RestMethod -UseBasicParsing -TimeoutSec 20 -Headers @{ 'Cache-Control' = 'no-cache' } "$Base/v1/$App/desktop.json"
  $ver = [string]$m.version
  # X.Y.Z numérico, versão final > pré-release (1.0.0 > 1.0.0-beta.7), depois os números do sufixo
  function VKey($v) {
    $v = $v -replace '^v', ''; $i = $v.IndexOf('-'); $pre = ''
    if ($i -ge 0) { $pre = $v.Substring($i + 1); $v = $v.Substring(0, $i) }
    $b = $v.Split('.'); $k = 'k'
    for ($j = 0; $j -lt 3; $j++) { $n = 0; if ($j -lt $b.Count) { [void][int]::TryParse($b[$j], [ref]$n) }; $k += '{0:D6}' -f $n }
    if ($pre -eq '') { $k += '1' } else { $k += '0'; foreach ($d in [regex]::Matches($pre, '\d+')) { $k += '{0:D6}' -f [int]$d.Value } }
    return $k
  }
  if (-not $ver -or [string]::CompareOrdinal((VKey $ver), (VKey $Cur)) -le 0) { exit 0 }
  $f = $m.files.$Target
  if (-not $f -or -not $f.url -or -not $f.sha256) { exit 0 }
  $name = if ($f.name) { $f.name } else { Split-Path $f.url -Leaf }

  # "Agora não" adia esta versão por 24 h.
  $snooze = Join-Path $state 'snooze'
  $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
  if (Test-Path $snooze) {
    $sv = (Get-Content $snooze -Raw).Trim().Split(' ')
    if ($sv[0] -eq $ver -and $now -lt [long]$sv[1]) { exit 0 }
  }
  $lang = (Get-UICulture).TwoLetterISOLanguageName
  switch ($lang) {
    'pt' { $t = 'Atualização disponível'; $q = "$App $ver está disponível (você tem $Cur).`n`nAtualizar agora? Seus dados são mantidos." }
    'es' { $t = 'Actualización disponible'; $q = "$App $ver está disponible (tienes $Cur).`n`n¿Actualizar ahora? Tus datos se mantienen." }
    default { $t = 'Update available'; $q = "$App $ver is available (you have $Cur).`n`nUpdate now? Your data is kept." }
  }
  Add-Type -AssemblyName System.Windows.Forms
  $owner = New-Object System.Windows.Forms.Form -Property @{ TopMost = $true; ShowInTaskbar = $false }
  $r = [System.Windows.Forms.MessageBox]::Show($owner, $q, $t, 'YesNo', 'Information')
  $owner.Dispose()
  if ($r -ne 'Yes') { Set-Content -Path $snooze -Value "$ver $($now + 86400)"; exit 0 }
  if (Test-Path $snooze) { Remove-Item -Force $snooze }
  $file = Join-Path $state "$ver-$name"
  if (-not (Test-Path $file) -or (Get-FileHash $file -Algorithm SHA256).Hash.ToLower() -ne $f.sha256) {
    Invoke-WebRequest -UseBasicParsing -OutFile "$file.part" $f.url
    if ((Get-FileHash "$file.part" -Algorithm SHA256).Hash.ToLower() -ne $f.sha256) { Remove-Item "$file.part"; exit 0 }
    Move-Item -Force "$file.part" $file
  }

  function WaitApp {
    if ([int]$ProcId -gt 0) { try { Wait-Process -Id $ProcId -ErrorAction SilentlyContinue } catch {}; return }
    # Sem PID (ex.: Lua/LÖVE): espera fechar todo processo que roda de dentro da pasta do app
    $full = (Resolve-Path $Root).Path
    while (@(Get-Process | Where-Object { $_.Path -and $_.Path.StartsWith($full, [StringComparison]::OrdinalIgnoreCase) }).Count -gt 0) { Start-Sleep -Seconds 2 }
  }
  if ($name -match '\.(exe|msi)$') {
    WaitApp
    if ($name -match '\.msi$') { Start-Process msiexec -ArgumentList "/i `"$file`" /qn" -Wait }
    else { Start-Process $file -ArgumentList '/S' -Wait }
    Remove-Item -Force $file
    exit 0
  }
  if ($name -notmatch '\.zip$' -or -not (Test-Path $Root)) { exit 0 }
  $stage = Join-Path $state "stage-$ver"
  if (Test-Path $stage) { Remove-Item -Recurse -Force $stage }
  Expand-Archive -Force $file $stage
  $src = $stage
  $top = @(Get-ChildItem $stage)
  if ($top.Count -eq 1 -and $top[0].PSIsContainer) { $src = $top[0].FullName }
  WaitApp
  Start-Sleep -Seconds 1
  Copy-Item -Recurse -Force (Join-Path $src '*') $Root
  Remove-Item -Recurse -Force $stage, $file
} catch { exit 0 }
''';

  static Future<void> start(String appId, String version) async {
    try {
      final env = Platform.environment;
      if (env['GL_UPDATER'] == '0' || env.containsKey('FLATPAK_ID')) return;
      final base = (env['GL_APPS_BASE_URL'] ?? '').isNotEmpty ? env['GL_APPS_BASE_URL']! : 'https://apps.gustavolara.pro';
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      if (Platform.isWindows) {
        final script = File('${Directory.systemTemp.path}\\gl-update-$appId.ps1');
        await script.writeAsString(_ps1);
        await Process.start('powershell.exe', [
          '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden',
          '-File', script.path, base, appId, version, 'windows-x86_64', exeDir, '$pid',
        ], mode: ProcessStartMode.detached);
      } else if (Platform.isLinux) {
        final appImage = env['APPIMAGE'] ?? '';
        final arch = Platform.version.contains('arm64') ? 'linux-aarch64' : 'linux-x86_64';
        final target = appImage.isNotEmpty ? '$arch-appimage' : arch;
        final root = appImage.isNotEmpty ? appImage : exeDir;
        if (appImage.isEmpty) {
          // instalado pelo sistema (/usr, /opt sem permissão): quem atualiza é o pacote
          final probe = File('$exeDir/.gl-updater-probe');
          try { await probe.writeAsString(''); await probe.delete(); } catch (_) { return; }
        }
        final dir = env['XDG_RUNTIME_DIR'] ?? '/tmp';
        final script = File('$dir/gl-update-$appId.sh');
        await script.writeAsString(_sh);
        await Process.start('setsid', ['sh', script.path, base, appId, version, target, root, '$pid'],
            mode: ProcessStartMode.detached);
      }
    } catch (_) {
      // sem rede, sem permissão ou sem shell: tenta de novo na próxima abertura
    }
  }
}

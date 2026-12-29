# SERVIDOR DE COMBATES DE POKEMON VICIAOS
# Se abre con Abrir_servidor.bat. Solo hace de cartero: guarda los mensajes de cada
# jugador hasta que el otro los recoge. Lo abre uno solo; los demás, a su dirección.
param([int]$Puerto = 8123)
$ErrorActionPreference = "Stop"
$ascii = [Text.Encoding]::ASCII
$jug = @{}       # id -> datos
$sig = 1

function Limpiar {
  $ahora = [DateTime]::UtcNow
  foreach ($k in @($jug.Keys)) {
    $j = $jug[$k]
    $max = 25; if ($j.estado -eq "1") { $max = 900 }
    if (($ahora - $j.visto).TotalSeconds -gt $max) {
      Write-Host ("  - {0} se ha ido" -f [Uri]::UnescapeDataString($j.nombre)) -ForegroundColor DarkGray
      $jug.Remove($k)
    }
  }
}

function Responder($ruta, $q, $cuerpo) {
  Limpiar
  if ($ruta -eq "/entrar") {
    if (-not $q["n"] -or $q["n"].Length -gt 90 -or "$($q["v"])".Length -gt 60) { return "NO`tdatos" }
    # Si es uno que se quedó colgado y vuelve, fuera el viejo
    foreach ($k in @($jug.Keys)) { if ($jug[$k].nombre -eq $q["n"] -and ([DateTime]::UtcNow - $jug[$k].visto).TotalSeconds -gt 12) { $jug.Remove($k) } }
    if ($jug.Count -ge 30) { return "NO`tlleno" }
    $id = "$($script:sig)"; $script:sig++
    $jug[$id] = @{ nombre = $q["n"]; version = "$($q["v"])"; clave = [Guid]::NewGuid().ToString("N").Substring(0, 12); estado = "0"
      visto = [DateTime]::UtcNow; buzon = (New-Object Collections.ArrayList); num = 0; vistos = @{} }
    Write-Host ("  + {0} ha entrado" -f [Uri]::UnescapeDataString($q["n"])) -ForegroundColor Green
    return "OK`t$id`t$($jug[$id].clave)"
  }
  $yo = $jug["$($q["id"])"]
  if (-not $yo -or $yo.clave -ne $q["c"]) { return "FUERA" }
  $yo.visto = [DateTime]::UtcNow
  switch ($ruta) {
    "/mirar" {
      if ($q["e"]) { $yo.estado = "$($q["e"])" }
      $desde = 0; [void][int]::TryParse("$($q["d"])", [ref]$desde)
      while ($yo.buzon.Count -gt 0 -and $yo.buzon[0].n -le $desde) { $yo.buzon.RemoveAt(0) }
      $r = New-Object Text.StringBuilder; [void]$r.Append("OK")
      foreach ($k in $jug.Keys) {
        $j = $jug[$k]
        [void]$r.Append("`nJ`t$k`t$($j.nombre)`t$($j.version)`t$($j.estado)`t$([int]([DateTime]::UtcNow - $j.visto).TotalSeconds)")
      }
      foreach ($m in $yo.buzon) { [void]$r.Append("`nM`t$($m.n)`t$($m.de)`t$($m.t)") }
      return $r.ToString()
    }
    "/mandar" {
      $otro = $jug["$($q["a"])"]
      if (-not $otro) { return "NOESTA" }
      $marca = "$($q["id"])_$($q["s"])"
      if ($otro.vistos.ContainsKey($marca)) { return "OK" }    # Repetido: ya estaba
      $otro.vistos[$marca] = 1
      $otro.num++
      [void]$otro.buzon.Add(@{ n = $otro.num; de = "$($q["id"])"; t = $cuerpo })
      return "OK"
    }
    "/salir" {
      $jug.Remove("$($q["id"])")
      Write-Host ("  - {0} se ha ido" -f [Uri]::UnescapeDataString($yo.nombre)) -ForegroundColor DarkGray
      return "OK"
    }
  }
  return "NO"
}

$oido = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Any, $Puerto)
try { $oido.Start() } catch {
  Write-Host "No se puede abrir. ¿Ya hay otro servidor abierto en este PC?" -ForegroundColor Red
  Read-Host "Pulsa Enter para cerrar"; exit 1
}
Write-Host "=== SERVIDOR DE COMBATES DE POKEMON VICIAOS ===" -ForegroundColor Cyan
$dirs = @([Net.Dns]::GetHostAddresses([Net.Dns]::GetHostName()) | Where-Object { $_.AddressFamily -eq "InterNetwork" } | ForEach-Object { "$_" })
$ham = @($dirs | Where-Object { $_ -like "26.*" -or $_ -like "25.*" })
if ($ham.Count -gt 0) { Write-Host "Diles a tus colegas que pongan esta dirección:  $($ham[0])" -ForegroundColor Yellow }
else {
  Write-Host "No veo Radmin VPN encendido. Ábrelo y mira tu dirección arriba (empieza por 26)." -ForegroundColor Yellow
  if ($dirs.Count -gt 0) { Write-Host "Si estáis en la misma casa, vale esta:  $($dirs -join '  o  ')" }
}
Write-Host "Tú, en este PC, pon:  127.0.0.1"
Write-Host "No cierres esta ventana mientras jugáis."
Write-Host ""

while ($true) {
  $c = $null
  try {
    $c = $oido.AcceptTcpClient()
    $c.ReceiveTimeout = 4000; $c.SendTimeout = 4000; $c.NoDelay = $true
    $s = $c.GetStream()
    $b = New-Object byte[] 8192; $ms = New-Object IO.MemoryStream; $fin = -1; $falta = 0; $cab = ""
    while ($true) {
      $n = $s.Read($b, 0, $b.Length)
      if ($n -le 0) { break }
      $ms.Write($b, 0, $n)
      if ($ms.Length -gt 300000) { throw "demasiado grande" }
      if ($fin -lt 0) {
        $t = $ascii.GetString($ms.ToArray()); $p = $t.IndexOf("`r`n`r`n")
        if ($p -ge 0) {
          $fin = $p + 4; $cab = $t.Substring(0, $p)
          if ($cab -match '(?im)^Content-Length:\s*(\d+)') { $falta = [int]$Matches[1] }
          if ($cab -match '(?im)^Expect:\s*100-continue') { $x = $ascii.GetBytes("HTTP/1.1 100 Continue`r`n`r`n"); $s.Write($x, 0, $x.Length) }
        }
      }
      if ($fin -ge 0 -and $ms.Length -ge $fin + $falta) { break }
    }
    if ($cab -match '^(GET|POST) (/\w+)(?:\?(\S*))? HTTP') {
      $ruta = $Matches[2]; $qs = "$($Matches[3])"; $q = @{}
      foreach ($par in $qs.Split("&")) { $i = $par.IndexOf("="); if ($i -gt 0) { $q[$par.Substring(0, $i)] = $par.Substring($i + 1) } }
      $cuerpo = $ascii.GetString($ms.ToArray(), $fin, $falta)
      # Solo letras, números y poco más: así un mensaje no puede colar otro
      if ($cuerpo -match '[^A-Za-z0-9%._~|:;,=+\-]' -or $qs -match '[^A-Za-z0-9%._~|:;,=+&\-]') { $r = "NO`traro" } else { $r = Responder $ruta $q $cuerpo }
      $d = $ascii.GetBytes($r)
      $h = $ascii.GetBytes("HTTP/1.1 200 OK`r`nContent-Type: text/plain`r`nContent-Length: $($d.Length)`r`nConnection: close`r`n`r`n")
      $s.Write($h, 0, $h.Length); $s.Write($d, 0, $d.Length); $s.Flush()
    }
  } catch { if ($env:VICIAOS_VER) { Write-Host $_ } }
  finally { if ($c) { $c.Close() } }
}

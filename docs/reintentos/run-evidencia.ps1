$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $PSScriptRoot "evidencia"
New-Item -ItemType Directory -Force -Path $out | Out-Null

$pedidosUrl = "http://localhost:3000"
$inventarioUrl = "http://localhost:3001"
$sku = "SANTOS-USB"

function Esperar-Servicios {
    for ($i = 0; $i -lt 60; $i++) {
        try {
            $r = Invoke-RestMethod "$pedidosUrl/health/ready" -TimeoutSec 3
            if ($r.status -eq "listo") { return }
        } catch { }
        Start-Sleep -Seconds 2
    }
    throw "Los servicios no estan listos"
}

function Invoke-CurlJson {
    param(
        [string]$Method,
        [string]$Url,
        [string]$BodyFile,
        [string]$Key,
        [string]$OutPrefix
    )
    $headers = Join-Path $out "$OutPrefix-headers.txt"
    $body = Join-Path $out "$OutPrefix-body.json"
    $args = @("-s", "-D", $headers, "-o", $body, "-w", "%{http_code}|%{time_total}", "-X", $Method, $Url)
    if ($BodyFile) {
        $args += @("-H", "Content-Type: application/json", "--data-binary", "@$BodyFile")
    }
    if ($Key) {
        $args += @("-H", "Idempotency-Key: $Key")
    }
    $meta = & curl.exe @args
    $parts = $meta -split "\|"
    $bodyText = if (Test-Path $body) { [IO.File]::ReadAllText($body) } else { "" }
    $headerText = if (Test-Path $headers) { [IO.File]::ReadAllText($headers) } else { "" }
    return [pscustomobject]@{
        status = [int]$parts[0]
        time = [double]$parts[1]
        headers = $headerText
        body = $bodyText
        headersFile = $headers
        bodyFile = $body
    }
}

function Guardar-Paso {
    param(
        [string]$Nombre,
        [string]$Metodo,
        [string]$Url,
        [string]$Clave,
        [string]$BodyFile,
        $Resultado
    )
    $paso = [pscustomobject]@{
        paso = $Nombre
        metodo = $Metodo
        url = $Url
        idempotencyKey = $Clave
        body = if ($BodyFile) { [IO.File]::ReadAllText($BodyFile) } else { $null }
        status = $Resultado.status
        timeSeconds = $Resultado.time
        headers = $Resultado.headers
        responseBody = $Resultado.body
    }
    $paso | ConvertTo-Json -Depth 5 | Set-Content -Path (Join-Path $out "$Nombre.json") -Encoding UTF8
    Write-Host "[$Nombre] $($Resultado.status) ($($Resultado.time)s)"
    return $paso
}

function Get-Stock {
    param([string]$Sku)
    return Invoke-RestMethod "$inventarioUrl/stock/$Sku" -TimeoutSec 10
}

function Get-Pedidos {
    return Invoke-RestMethod "$pedidosUrl/pedidos" -TimeoutSec 10
}

# Cuerpos de las peticiones
$body005 = Join-Path $out "body-005.json"
$body007 = Join-Path $out "body-007.json"
$body001 = Join-Path $out "body-001.json"
Set-Content -Path $body005 -Value '{"sku":"SANTOS-USB","cantidad":5}' -Encoding ASCII
Set-Content -Path $body007 -Value '{"sku":"SANTOS-USB","cantidad":7}' -Encoding ASCII
Set-Content -Path $body001 -Value '{"sku":"SANTOS-USB","cantidad":1}' -Encoding ASCII

Esperar-Servicios
$stockInicial = (Get-Stock $sku).disponible
Write-Host "Stock inicial de $sku : $stockInicial"

$pasos = @()

# 4.1: lentas=3, pedido de 5, clave santos-001 -> 504
Invoke-RestMethod -Method Post "$inventarioUrl/caos?lentas=3" | Out-Null
$r = Invoke-CurlJson -Method POST -Url "$pedidosUrl/pedidos" -BodyFile $body005 -Key "santos-001" -OutPrefix "4.1"
$pasos += Guardar-Paso -Nombre "4.1" -Metodo "POST" -Url "$pedidosUrl/pedidos" -Clave "santos-001" -BodyFile $body005 -Resultado $r

# 4.2: sin caos, misma clave, cantidad 7 -> 422 (lo decide Inventario)
Invoke-RestMethod -Method Post "$inventarioUrl/caos?lentas=0" | Out-Null
$r = Invoke-CurlJson -Method POST -Url "$pedidosUrl/pedidos" -BodyFile $body007 -Key "santos-001" -OutPrefix "4.2"
$pasos += Guardar-Paso -Nombre "4.2" -Metodo "POST" -Url "$pedidosUrl/pedidos" -Clave "santos-001" -BodyFile $body007 -Resultado $r

# 4.3: misma clave, cantidad original 5 -> 201
$r = Invoke-CurlJson -Method POST -Url "$pedidosUrl/pedidos" -BodyFile $body005 -Key "santos-001" -OutPrefix "4.3"
$pasos += Guardar-Paso -Nombre "4.3" -Metodo "POST" -Url "$pedidosUrl/pedidos" -Clave "santos-001" -BodyFile $body005 -Resultado $r

# 4.4: otra vez lo mismo -> 201 + Idempotent-Replayed: true
$r = Invoke-CurlJson -Method POST -Url "$pedidosUrl/pedidos" -BodyFile $body005 -Key "santos-001" -OutPrefix "4.4"
$pasos += Guardar-Paso -Nombre "4.4" -Metodo "POST" -Url "$pedidosUrl/pedidos" -Clave "santos-001" -BodyFile $body005 -Resultado $r

# 4.5: misma clave, cantidad 7 -> 422 (lo decide Pedidos)
$r = Invoke-CurlJson -Method POST -Url "$pedidosUrl/pedidos" -BodyFile $body007 -Key "santos-001" -OutPrefix "4.5"
$pasos += Guardar-Paso -Nombre "4.5" -Metodo "POST" -Url "$pedidosUrl/pedidos" -Clave "santos-001" -BodyFile $body007 -Resultado $r

# 4.6: lentas=1 y dos envios seguidos con la clave santos-002
Invoke-RestMethod -Method Post "$inventarioUrl/caos?lentas=1" | Out-Null
$h1 = Join-Path $out "4.6-a-headers.txt"
$b1 = Join-Path $out "4.6-a-body.json"
$h2 = Join-Path $out "4.6-b-headers.txt"
$b2 = Join-Path $out "4.6-b-body.json"

$job1 = Start-Job -ScriptBlock {
    param($url, $body, $key, $h, $b)
    & curl.exe -s -D $h -o $b -w "%{http_code}|%{time_total}" -X POST $url -H "Content-Type: application/json" -H "Idempotency-Key: $key" --data-binary "@$body"
} -ArgumentList "$pedidosUrl/pedidos", $body001, "santos-002", $h1, $b1

Start-Sleep -Milliseconds 300

$job2 = Start-Job -ScriptBlock {
    param($url, $body, $key, $h, $b)
    & curl.exe -s -D $h -o $b -w "%{http_code}|%{time_total}" -X POST $url -H "Content-Type: application/json" -H "Idempotency-Key: $key" --data-binary "@$body"
} -ArgumentList "$pedidosUrl/pedidos", $body001, "santos-002", $h2, $b2

$m1 = Receive-Job $job1 -Wait
$m2 = Receive-Job $job2 -Wait
Remove-Job $job1, $job2

$p1 = $m1 -split "\|"
$p2 = $m2 -split "\|"
$rA = [pscustomobject]@{
    status = [int]$p1[0]; time = [double]$p1[1]
    headers = [IO.File]::ReadAllText($h1)
    body = [IO.File]::ReadAllText($b1)
}
$rB = [pscustomobject]@{
    status = [int]$p2[0]; time = [double]$p2[1]
    headers = [IO.File]::ReadAllText($h2)
    body = [IO.File]::ReadAllText($b2)
}
$pasos += Guardar-Paso -Nombre "4.6-a" -Metodo "POST" -Url "$pedidosUrl/pedidos" -Clave "santos-002" -BodyFile $body001 -Resultado $rA
$pasos += Guardar-Paso -Nombre "4.6-b" -Metodo "POST" -Url "$pedidosUrl/pedidos" -Clave "santos-002" -BodyFile $body001 -Resultado $rB

Start-Sleep -Seconds 1
$stockFinal4 = (Get-Stock $sku).disponible
$pedidos4 = Get-Pedidos
$pedidosSku = @($pedidos4 | Where-Object { $_.sku -eq $sku })
$unidadesPedidos = ($pedidosSku | ForEach-Object { [int]$_.cantidad } | Measure-Object -Sum).Sum
if ($null -eq $unidadesPedidos) { $unidadesPedidos = 0 }
$fantasma = $stockInicial - $stockFinal4 - $unidadesPedidos

$cuadre = [pscustomobject]@{
    sku = $sku
    stockInicial = $stockInicial
    stockActual = $stockFinal4
    pedidos = $pedidosSku
    unidadesEnPedidos = $unidadesPedidos
    unidadesFantasma = $fantasma
}
$cuadre | ConvertTo-Json -Depth 6 | Set-Content -Path (Join-Path $out "4.7-cuadre.json") -Encoding UTF8

# Logs de la secuencia 4
docker compose logs --no-color --timestamps inventario | Set-Content -Path (Join-Path $out "4.8-logs-inventario.txt") -Encoding UTF8
docker compose logs --no-color --timestamps pedidos | Set-Content -Path (Join-Path $out "4.8-logs-pedidos.txt") -Encoding UTF8

# 5. Docker: pedido normal, pausa, pedido con clave nueva, espera, unpause
$body002 = Join-Path $out "body-002.json"
Set-Content -Path $body002 -Value '{"sku":"SANTOS-USB","cantidad":2}' -Encoding ASCII

$r = Invoke-CurlJson -Method POST -Url "$pedidosUrl/pedidos" -BodyFile $body001 -Key "santos-normal" -OutPrefix "5.0-normal"
$pasos += Guardar-Paso -Nombre "5.0-normal" -Metodo "POST" -Url "$pedidosUrl/pedidos" -Clave "santos-normal" -BodyFile $body001 -Resultado $r

docker compose pause inventario | Out-Null
$h5 = Join-Path $out "5.1-pausa-headers.txt"
$b5 = Join-Path $out "5.1-pausa-body.json"
$job5 = Start-Job -ScriptBlock {
    param($url, $body, $key, $h, $b)
    & curl.exe -s -D $h -o $b -w "%{http_code}|%{time_total}" -X POST $url -H "Content-Type: application/json" -H "Idempotency-Key: $key" --data-binary "@$body"
} -ArgumentList "$pedidosUrl/pedidos", $body002, "santos-003", $h5, $b5

Start-Sleep -Seconds 5
docker compose unpause inventario | Out-Null
$m5 = Receive-Job $job5 -Wait
Remove-Job $job5
$p5 = $m5 -split "\|"
$r5 = [pscustomobject]@{
    status = [int]$p5[0]; time = [double]$p5[1]
    headers = [IO.File]::ReadAllText($h5)
    body = [IO.File]::ReadAllText($b5)
}
$pasos += Guardar-Paso -Nombre "5.1-pausa" -Metodo "POST" -Url "$pedidosUrl/pedidos" -Clave "santos-003" -BodyFile $body002 -Resultado $r5

# Si la peticion pausada fallo, reenviar con la misma clave.
if ($r5.status -ne 201) {
    $r = Invoke-CurlJson -Method POST -Url "$pedidosUrl/pedidos" -BodyFile $body002 -Key "santos-003" -OutPrefix "5.2-reenvio"
    $pasos += Guardar-Paso -Nombre "5.2-reenvio" -Metodo "POST" -Url "$pedidosUrl/pedidos" -Clave "santos-003" -BodyFile $body002 -Resultado $r
} else {
    $r = Invoke-CurlJson -Method POST -Url "$pedidosUrl/pedidos" -BodyFile $body002 -Key "santos-003" -OutPrefix "5.2-replay"
    $pasos += Guardar-Paso -Nombre "5.2-replay" -Metodo "POST" -Url "$pedidosUrl/pedidos" -Clave "santos-003" -BodyFile $body002 -Resultado $r
}

Start-Sleep -Seconds 1
$stockFinal5 = (Get-Stock $sku).disponible
$pedidos5 = Get-Pedidos
$pedidosSku5 = @($pedidos5 | Where-Object { $_.sku -eq $sku })
$unidadesPedidos5 = ($pedidosSku5 | ForEach-Object { [int]$_.cantidad } | Measure-Object -Sum).Sum
if ($null -eq $unidadesPedidos5) { $unidadesPedidos5 = 0 }
$fantasma5 = $stockInicial - $stockFinal5 - $unidadesPedidos5

$cuadre5 = [pscustomobject]@{
    sku = $sku
    stockInicial = $stockInicial
    stockActual = $stockFinal5
    pedidos = $pedidosSku5
    unidadesEnPedidos = $unidadesPedidos5
    unidadesFantasma = $fantasma5
}
$cuadre5 | ConvertTo-Json -Depth 6 | Set-Content -Path (Join-Path $out "5.3-cuadre.json") -Encoding UTF8

docker compose logs --no-color --timestamps inventario | Set-Content -Path (Join-Path $out "5.4-logs-inventario.txt") -Encoding UTF8
docker compose logs --no-color --timestamps pedidos | Set-Content -Path (Join-Path $out "5.4-logs-pedidos.txt") -Encoding UTF8

$pasos | ConvertTo-Json -Depth 8 | Set-Content -Path (Join-Path $out "resultados.json") -Encoding UTF8
Write-Host "Evidencia generada en $out"

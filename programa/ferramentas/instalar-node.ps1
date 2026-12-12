# Baixa o Node.js portatil (versao LTS oficial) para a pasta runtime\node.
# Nao precisa de administrador e nao mexe no resto do computador.
# Confere a assinatura SHA-256 oficial antes de extrair.
# Tres jeitos de rodar:
#  - sem nada: primeira vez neste computador (o INICIAR espera).
#  - -Preparar (TTCG-25): o Node.js do programa recebe as correcoes de
#    seguranca. Roda escondido, no maximo uma vez por semana, enquanto o
#    programa esta aberto: se ha versao mais nova da MESMA versao principal da
#    instalada (22.x fica em 22.x: correcoes, nunca mudanca grande), baixa,
#    confere e deixa pronta em runtime\node-nova. Nada muda no que esta rodando.
#    Apaga a runtime\node-anterior da troca passada (ja rodou uma semana).
#  - -Trocar: o INICIAR chama ao abrir, antes do painel, quando ha uma
#    runtime\node-nova pronta. Troca as pastas e guarda a atual em
#    runtime\node-anterior ate a proxima preparacao; se nao der (arquivo em
#    uso), fica tudo como estava e tenta na proxima abertura.
# Codigos de saida: 0 = pronto (ou nada a fazer); 1 = erro.
param([switch]$Preparar, [switch]$Trocar)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try {
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch {}

function Ler-Texto($resposta) {
  $c = $resposta.Content
  if ($c -is [byte[]]) { $c = [System.Text.Encoding]::UTF8.GetString($c) }
  return [string]$c
}

# Versao de um node.exe ("v22.11.0" vira 22.11.0), ou $null.
function Versao-Do-Node($exe) {
  try {
    $v = [string](& $exe --version 2>$null)
    if ($v -match '^v(\d+\.\d+\.\d+)') { return [version]$Matches[1] }
  } catch {}
  return $null
}

$raiz = Split-Path -Parent $PSScriptRoot
$topo = Split-Path -Parent $raiz
$runtime = Join-Path $raiz 'runtime'
$destino = Join-Path $runtime 'node'
$nova = Join-Path $runtime 'node-nova'
$preparando = Join-Path $runtime 'node-preparando'
$anterior = Join-Path $runtime 'node-anterior'
$marca = Join-Path $raiz 'dados\node-conferido.txt'
$dist = 'https://nodejs.org/dist'
# So nos testes automaticos (construcao de teste, com segredos-teste.json na
# pasta de cima): baixa de um servidor local.
if ($env:TTCG_NODE_DIST_TESTE -and (Test-Path -LiteralPath (Join-Path $topo 'segredos-teste.json'))) {
  $dist = $env:TTCG_NODE_DIST_TESTE.TrimEnd('/')
}
$arq = 'x64'
if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { $arq = 'arm64' }

if ($Trocar) {
  # So troca o que ficou pronto de verdade (a pasta so ganha o nome
  # node-nova no fim do -Preparar).
  if (-not (Test-Path -LiteralPath (Join-Path $nova 'node.exe'))) { exit 0 }
  $velha = Join-Path $runtime ('node-velha-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
  # A anterior da troca passada sai (se nao der, fica para a proxima).
  if (Test-Path -LiteralPath $anterior) {
    try { Remove-Item -LiteralPath $anterior -Recurse -Force -ErrorAction Stop } catch { exit 0 }
  }
  try {
    if (Test-Path -LiteralPath $destino) { Rename-Item -LiteralPath $destino -NewName (Split-Path -Leaf $velha) }
    try {
      Rename-Item -LiteralPath $nova -NewName 'node'
    } catch {
      if (Test-Path -LiteralPath $velha) { Rename-Item -LiteralPath $velha -NewName 'node' }
      throw
    }
  } catch {
    Write-Host ('  Nao consegui trocar o Node.js agora: ' + $_.Exception.Message)
    exit 0
  }
  # A antiga fica guardada como node-anterior ate a proxima preparacao.
  try { Rename-Item -LiteralPath $velha -NewName 'node-anterior' } catch {}
  Write-Host '  Node.js atualizado.'
  exit 0
}

try {
  if ($Preparar) {
    $instalada = Versao-Do-Node (Join-Path $destino 'node.exe')
    # Sem o Node.js do programa (usa o do computador): nada a fazer aqui.
    if (-not $instalada) { exit 0 }
    # Restos de uma preparacao interrompida (computador desligado no meio) e a
    # anterior da troca passada, que ja rodou uma semana.
    foreach ($p in @($preparando, $anterior)) {
      if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue }
    }
    Get-ChildItem -LiteralPath $runtime -Directory -Filter 'node-velha-*' -ErrorAction SilentlyContinue | ForEach-Object {
      try { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction Stop } catch {}
    }
  } else {
    Write-Host '  Consultando a versao estavel mais nova do Node.js...'
  }
  $indice = Invoke-RestMethod -Uri "$dist/index.json" -UseBasicParsing
  # A primeira vez: a LTS mais nova. Depois (-Preparar): a mais nova da mesma
  # versao principal da instalada (a lista vem da mais nova para a mais velha).
  $principal = $null
  if ($Preparar) { $principal = 'v' + $instalada.Major + '.' }
  $rel = $null
  foreach ($r in $indice) {
    if (-not ($r.files -contains "win-$arq-zip")) { continue }
    if ($principal) {
      if (([string]$r.version).StartsWith($principal)) { $rel = $r; break }
    } elseif ($r.lts) { $rel = $r; break }
  }
  if (-not $rel) { throw 'Nenhuma versao LTS encontrada para este Windows.' }
  $ver = $rel.version
  $nome = "node-$ver-win-$arq"

  if ($Preparar) {
    $maisNova = $null
    if ($ver -match '^v(\d+\.\d+\.\d+)$') { $maisNova = [version]$Matches[1] }
    $jaPronta = Versao-Do-Node (Join-Path $nova 'node.exe')
    if (-not $maisNova -or $maisNova -le $instalada -or ($jaPronta -and $jaPronta -ge $maisNova)) {
      New-Item -ItemType Directory -Path (Split-Path -Parent $marca) -Force | Out-Null
      Set-Content -LiteralPath $marca -Value ((Get-Date -Format s) + ' instalada ' + $instalada + ', mais nova ' + $ver)
      exit 0
    }
  }

  $zip = Join-Path $env:TEMP ("$nome-" + [guid]::NewGuid().ToString('N').Substring(0, 8) + '.zip')
  if (-not $Preparar) { Write-Host "  Baixando Node.js $ver ..." }
  Invoke-WebRequest -Uri "$dist/$ver/$nome.zip" -OutFile $zip -UseBasicParsing

  if (-not $Preparar) { Write-Host '  Conferindo a assinatura do arquivo...' }
  $somas = Ler-Texto (Invoke-WebRequest -Uri "$dist/$ver/SHASUMS256.txt" -UseBasicParsing)
  $linha = ($somas -split "`n") | Where-Object { $_ -match [regex]::Escape("$nome.zip") } | Select-Object -First 1
  if (-not $linha) { throw 'Nao encontrei a assinatura oficial do arquivo.' }
  $esperado = ($linha.Trim() -split '\s+')[0].ToLower()
  $obtido = (Get-FileHash -Algorithm SHA256 -Path $zip).Hash.ToLower()
  if ($esperado -ne $obtido) {
    Remove-Item $zip -Force -ErrorAction SilentlyContinue
    throw 'O arquivo baixado nao confere com a assinatura oficial.'
  }

  if ($Preparar) {
    # Extrai ao lado e so no fim ganha o nome node-nova: o -Trocar nunca pega
    # uma pasta pela metade.
    New-Item -ItemType Directory -Path $preparando -Force | Out-Null
    Expand-Archive -Path $zip -DestinationPath $preparando -Force
    Remove-Item $zip -Force
    if (-not (Versao-Do-Node (Join-Path $preparando "$nome\node.exe"))) { throw 'O Node.js baixado nao abriu.' }
    if (Test-Path -LiteralPath $nova) { Remove-Item -LiteralPath $nova -Recurse -Force }
    Move-Item -LiteralPath (Join-Path $preparando $nome) -Destination $nova
    Remove-Item -LiteralPath $preparando -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Path (Split-Path -Parent $marca) -Force | Out-Null
    Set-Content -LiteralPath $marca -Value ((Get-Date -Format s) + ' preparada ' + $ver + ' (instalada ' + $instalada + ')')
    exit 0
  }

  Write-Host '  Extraindo...'
  if (Test-Path $destino) { Remove-Item $destino -Recurse -Force }
  New-Item -ItemType Directory -Path $runtime -Force | Out-Null
  Expand-Archive -Path $zip -DestinationPath $runtime -Force
  Rename-Item -Path (Join-Path $runtime $nome) -NewName 'node'
  Remove-Item $zip -Force
  Write-Host '  Pronto.'
  exit 0
} catch {
  if ($Preparar -and (Test-Path -LiteralPath $preparando)) { Remove-Item -LiteralPath $preparando -Recurse -Force -ErrorAction SilentlyContinue }
  Write-Host ('  Erro: ' + $_.Exception.Message)
  exit 1
}

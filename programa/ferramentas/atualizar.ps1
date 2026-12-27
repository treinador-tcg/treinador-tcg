# Atualiza o Treinador TCG a partir do GitHub.
# Roda sozinho toda vez que o programa abre (iniciar.ps1 chama com
# -Automatico); sem -Automatico, e o modo manual, com mais mensagens.
# Troca so o atalho INICIAR e a pasta programa. Nunca mexe em programa\dados
# (partidas, senhas, chave), programa\runtime (Node baixado) nem no convite.
# Guarda a versao atual em programa\versao-anterior e volta para ela se a
# copia der errado no meio.
# Antes de instalar, o painel instalado confere o pacote baixado: o
# MANIFESTO.json dele tem de ser o que o servidor de licencas confirma para
# aquela versao (resposta assinada), e cada arquivo tem de bater com o
# manifesto. Pacote que nao e oficial ou veio alterado nao entra. -Reparar baixa de novo a versao publicada mesmo se for a mesma
# (arquivos alterados ou danificados). Nada do pacote baixado roda antes de
# ele passar na conferencia (TTCG-25): se o painel instalado nao consegue
# conferir no reparo, este script confere sozinho (Conferir-Sem-Rodar).
# Codigos de saida: 10 = instalou (so no -Automatico);
# 0 = nada a fazer ou sem internet; 1 = erro (so no modo manual).
param([switch]$Automatico, [switch]$Reparar)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try {
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch {}

$app = Split-Path -Parent $PSScriptRoot
$topo = Split-Path -Parent $app
$preservar = @('dados', 'runtime', 'versao-anterior', 'convite.json', 'licenca.txt', 'testes', 'node_modules', '.git')
$atalhos = @('INICIAR TREINADOR TCG.bat')
$INSTALOU = 10

function Ler-Texto($resposta) {
  $c = $resposta.Content
  if ($c -is [byte[]]) { $c = [System.Text.Encoding]::UTF8.GetString($c) }
  return ([string]$c).Trim([char]0xFEFF).Trim()
}

function Copiar-Arvore($de, $para) {
  Get-ChildItem -LiteralPath $de -Recurse -File -Force | ForEach-Object {
    $rel = $_.FullName.Substring($de.Length).TrimStart('\', '/')
    $primeiro = ($rel -split '[\\/]')[0]
    if ($preservar -contains $primeiro) { return }
    if ($rel -like '*.antigo') { return }
    $alvo = Join-Path $para $rel
    $pasta = Split-Path -Parent $alvo
    if (-not (Test-Path -LiteralPath $pasta)) { New-Item -ItemType Directory -Path $pasta -Force | Out-Null }
    Copiar-Arquivo $_.FullName $alvo
  }
}

# Um .exe em uso (o atalho "Treinador TCG.exe" fica aberto enquanto o
# programa roda) nao pode ser sobrescrito, mas pode ser renomeado: o antigo
# vira "*.antigo" (o iniciar.ps1 apaga na proxima abertura) e o novo entra.
function Copiar-Arquivo($origem, $alvo) {
  # Igual ao que ja esta aqui: nao mexe (um arquivo em uso igual nao trava nada).
  try { if (Iguais $origem $alvo) { return } } catch {}
  try {
    Copy-Item -LiteralPath $origem -Destination $alvo -Force -ErrorAction Stop
  } catch {
    if (-not ($alvo -like '*.exe') -or -not (Test-Path -LiteralPath $alvo)) { throw }
    $velho = $alvo + '.' + [guid]::NewGuid().ToString('N') + '.antigo'
    Move-Item -LiteralPath $alvo -Destination $velho -Force -ErrorAction Stop
    Copy-Item -LiteralPath $origem -Destination $alvo -Force -ErrorAction Stop
  }
}

# A versao $a e mais nova que a $b? (1.10.0 e mais nova que 1.9.3)
function Mais-Nova($a, $b) {
  try { return ([version]$a) -gt ([version]$b) } catch { return ($a -ne $b) }
}

# Mesmo conteudo? (o atalho so e trocado se mudou)
function Iguais($x, $y) {
  if (-not (Test-Path -LiteralPath $y)) { return $false }
  $bx = [System.IO.File]::ReadAllBytes($x)
  $by = [System.IO.File]::ReadAllBytes($y)
  if ($bx.Length -ne $by.Length) { return $false }
  for ($i = 0; $i -lt $bx.Length; $i++) { if ($bx[$i] -ne $by[$i]) { return $false } }
  return $true
}

# Node para a conferencia: o baixado pelo INICIAR ou o do computador.
function Achar-Node {
  $n = Join-Path $app 'runtime\node\node.exe'
  if (Test-Path -LiteralPath $n) { return $n }
  $s = Get-Command node.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($s) { return $s.Path }
  return $null
}

# Roda "painel.mjs --verificar-pacote <pasta>" com o painel indicado e devolve
# o codigo: 0 = oficial e inteiro; 3 = recusado; 4 = sem conexao com o
# servidor de licencas; outro = nao conseguiu conferir.
function Conferir-Pacote($painel, $pastaNova) {
  $node = Achar-Node
  if (-not $node -or -not (Test-Path -LiteralPath $painel)) { return -1 }
  foreach ($v in @('NODE_OPTIONS', 'NODE_EXTRA_CA_CERTS', 'NODE_TLS_REJECT_UNAUTHORIZED', 'NODE_DEBUG', 'NODE_V8_COVERAGE')) {
    Remove-Item -Path ('Env:' + $v) -ErrorAction SilentlyContinue
  }
  $argumentos = '"' + $painel + '" --verificar-pacote "' + $pastaNova + '"'
  try {
    $p = Start-Process -FilePath $node -ArgumentList $argumentos -NoNewWindow -PassThru
    $null = $p.Handle
    if (-not $p.WaitForExit(120000)) {
      try { $p.Kill() } catch {}
      return -1
    }
    return [int]$p.ExitCode
  } catch {
    return -1
  }
}

# Servidor de licencas e chave publica oficiais: os mesmos de
# src/licenca.mjs (um teste confere que andam juntos).
$SERVIDOR_LICENCAS = 'https://script.google.com/macros/s/AKfycbz4u5mG0xMKg36fSJa3QmYoOJmTnP3qGjpXQmYNkVTCuLXe-WHv9kbRK6OuIb08pT0/exec'
$CHAVE_PUBLICA = @'
-----BEGIN PUBLIC KEY-----
MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAqwn94cPGQsQzSMsR8eas
C+duApjiuNrbJTqz7xHfeXG5YkE9ftlqiChbyZf4+GqjlAZQD+B9LHQ/Jpie1XOM
GTDjmc35kIsTBi4P/zeDazYmJbqcxYEkW7wCEXvg+pWyGqHnqqqqX4xrbcfvsXuA
KHcG+r7gakKYFVVHkMtDA/ndKmf9Z2xrgTlqjw5RRPothHa0oPPkWKsi1Ypjluwl
W3pLnUbnMCgpIb/qszkdT3NKB/yS6+DrhH+RZxJnjyxtNmKO0m+PMbTOS5x24MF8
rC2OcW52F+dNfpAxeAdhfa8HrneVOzZOnVDg68CT1NMahJ0BAOXVL/n55Yoatvyd
sQIDAQAB
-----END PUBLIC KEY-----
'@

# Um elemento DER (tag, onde comeca o conteudo, tamanho).
function Ler-Der([byte[]]$b, [int]$i, [int]$tagEsperada) {
  if ($b[$i] -ne $tagEsperada) { throw 'chave publica em formato desconhecido' }
  $i++
  $t = [int]$b[$i]
  $i++
  if ($t -band 0x80) {
    $n = $t -band 0x7F
    $t = 0
    for ($k = 0; $k -lt $n; $k++) { $t = ($t * 256) + [int]$b[$i]; $i++ }
  }
  return @($i, $t)
}

function Pedaco([byte[]]$b, [int]$inicio, [int]$tamanho) {
  $r = New-Object byte[] $tamanho
  [Array]::Copy($b, $inicio, $r, 0, $tamanho)
  return ,$r
}

# Chave RSA a partir do PEM (SubjectPublicKeyInfo), sem depender da versao do
# .NET: SEQUENCE { SEQUENCE algoritmo, BIT STRING { SEQUENCE { n, e } } }.
function Chave-Rsa([string]$pem) {
  $der = [Convert]::FromBase64String(($pem -replace '-----[^-]+-----', '' -replace '\s', ''))
  $spki = Ler-Der $der 0 0x30
  $alg = Ler-Der $der $spki[0] 0x30
  $bits = Ler-Der $der ($alg[0] + $alg[1]) 0x03
  $seq = Ler-Der $der ($bits[0] + 1) 0x30
  $n = Ler-Der $der $seq[0] 0x02
  $e = Ler-Der $der ($n[0] + $n[1]) 0x02
  $inicio = $n[0]
  $tamanho = $n[1]
  while ($tamanho -gt 1 -and $der[$inicio] -eq 0) { $inicio++; $tamanho-- }
  $p = New-Object System.Security.Cryptography.RSAParameters
  $p.Modulus = Pedaco $der $inicio $tamanho
  $p.Exponent = Pedaco $der $e[0] $e[1]
  $rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider
  $rsa.ImportParameters($p)
  return $rsa
}

function Assinatura-Confere($texto, $assinatura, $pem) {
  try {
    $rsa = Chave-Rsa $pem
    $dados = [System.Text.Encoding]::UTF8.GetBytes([string]$texto)
    $sig = [Convert]::FromBase64String([string]$assinatura)
    try {
      return $rsa.VerifyData($dados, $sig, [System.Security.Cryptography.HashAlgorithmName]::SHA256, [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
    } catch {
      return $rsa.VerifyData($dados, 'SHA256', $sig)
    }
  } catch {
    return $false
  }
}

function Sha256-Arquivo($arquivo) {
  return (Get-FileHash -Algorithm SHA256 -LiteralPath $arquivo).Hash.ToLower()
}

# Confere o pacote baixado sem rodar nada dele (TTCG-25): pergunta ao
# servidor de licencas o manifesto oficial da versao (resposta assinada),
# confere a assinatura com a chave publica e compara o SHA-256 de cada
# arquivo, como o painel faz. Devolve 0 = oficial e inteiro; 3 = recusado;
# 4 = sem conexao com o servidor de licencas.
function Conferir-Sem-Rodar($pastaNova) {
  $servidor = $SERVIDOR_LICENCAS
  $chave = $CHAVE_PUBLICA
  # So numa construcao de teste (segredos-teste.json na pasta de cima), como
  # a origem de teste: o servidor e a chave dos testes automaticos.
  if (Test-Path -LiteralPath (Join-Path $topo 'segredos-teste.json')) {
    if ($env:TTCG_LICENCA_URL) { $servidor = $env:TTCG_LICENCA_URL }
    if ($env:TTCG_LICENCA_CHAVE) { $chave = $env:TTCG_LICENCA_CHAVE }
  }
  $arqVersaoNova = Join-Path $pastaNova 'VERSAO.txt'
  if (-not (Test-Path -LiteralPath $arqVersaoNova)) { return 3 }
  $versaoNova = (Get-Content -LiteralPath $arqVersaoNova -Raw).Trim([char]0xFEFF).Trim()
  $nonce = [guid]::NewGuid().ToString('N')
  $junta = '?'
  if ($servidor.Contains('?')) { $junta = '&' }
  $url = $servidor + $junta + 'acao=versao&licenca=&maquina=&versao=' + [uri]::EscapeDataString($local) + '&nonce=' + $nonce + '&alvo=' + [uri]::EscapeDataString($versaoNova)
  try {
    $corpo = (Ler-Texto (Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 30)) | ConvertFrom-Json
  } catch {
    return 4
  }
  if (-not $corpo -or -not ($corpo.texto -is [string]) -or -not ($corpo.assinatura -is [string])) { return 4 }
  if (-not (Assinatura-Confere $corpo.texto $corpo.assinatura $chave)) { return 4 }
  try { $d = $corpo.texto | ConvertFrom-Json } catch { return 4 }
  if ($d.acao -ne 'versao' -or $d.nonce -ne $nonce) { return 4 }
  if ($d.ok -ne $true -or $d.alvo -ne $versaoNova -or -not ([string]$d.manifesto -match '^[0-9a-f]{64}$')) {
    Write-Host '  O servidor de licencas nao confirma esta versao.'
    return 3
  }
  $arqManifesto = Join-Path $pastaNova 'MANIFESTO.json'
  if (-not (Test-Path -LiteralPath $arqManifesto)) { return 3 }
  if ((Sha256-Arquivo $arqManifesto) -ne $d.manifesto) {
    Write-Host '  O manifesto nao e o oficial desta versao.'
    return 3
  }
  try {
    $m = ([System.Text.Encoding]::UTF8.GetString([System.IO.File]::ReadAllBytes($arqManifesto))).Trim([char]0xFEFF) | ConvertFrom-Json
  } catch {
    return 3
  }
  if ($m.formato -ne 1 -or $m.produto -ne 'treinador-tcg' -or $m.versao -ne $versaoNova -or -not $m.arquivos) { return 3 }
  $alterados = 0
  foreach ($a in $m.arquivos.PSObject.Properties) {
    $rel = [string]$a.Name
    $partes = $rel -split '/'
    if (-not $rel -or $rel -match '[\\:]' -or $rel.StartsWith('/') -or ($partes | Where-Object { $_ -eq '' -or $_ -eq '.' -or $_ -eq '..' })) { return 3 }
    $arq = Join-Path $pastaNova ($partes -join '\')
    if (-not (Test-Path -LiteralPath $arq) -or (Sha256-Arquivo $arq) -ne ([string]$a.Value).ToLower()) { $alterados++ }
  }
  foreach ($a in $m.raiz.PSObject.Properties) {
    if ($atalhos -notcontains $a.Name) { return 3 }
    $arq = Join-Path (Split-Path -Parent $pastaNova) $a.Name
    if (-not (Test-Path -LiteralPath $arq) -or (Sha256-Arquivo $arq) -ne ([string]$a.Value).ToLower()) { $alterados++ }
  }
  if ($alterados -gt 0) {
    Write-Host ('  Pacote recusado: ' + $alterados + ' arquivo(s) diferente(s) do oficial.')
    return 3
  }
  Write-Host "  Pacote oficial conferido (versao $versaoNova)."
  return 0
}

function Sair-Sem-Mudar($texto) {
  if ($texto) { Write-Host $texto }
  if ($Automatico) { exit 0 }
  Write-Host '  Seus dados nao foram alterados.'
  exit 1
}

if ((Test-Path -LiteralPath (Join-Path $topo '.git')) -or (Test-Path -LiteralPath (Join-Path $app '.git'))) {
  Write-Host '  Copia de desenvolvimento (com .git): nada a atualizar.'
  exit 0
}

$repo = (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'repositorio.txt') -Raw).Trim([char]0xFEFF).Trim()
# Canal de atualizacao (E5 do TTCG-29): licenca de administrador (os PCs da
# casa) recebe cada versao primeiro, pelo ramo "casa"; os clientes, pelo
# "main", em ate 4 horas. Quem grava o canal e o painel, pela licenca.
$ramo = 'main'
$arqCanal = Join-Path $app 'dados\canal.txt'
if (Test-Path -LiteralPath $arqCanal) {
  try {
    if ((Get-Content -LiteralPath $arqCanal -Raw).Trim([char]0xFEFF).Trim() -eq 'casa') { $ramo = 'casa' }
  } catch {}
}
# So nos testes automaticos (TTCG-17): baixa de um servidor local em vez do
# GitHub, com os mesmos ramos. Vale apenas numa construcao de teste, que deixa
# segredos-teste.json na pasta de cima; o pacote publicado nunca tem esse
# arquivo. Mesmo assim o pacote baixado passa pela conferencia de sempre
# (servidor de licencas).
$origemTeste = $null
if ($env:TTCG_ORIGEM_TESTE -and (Test-Path -LiteralPath (Join-Path $topo 'segredos-teste.json'))) {
  $origemTeste = $env:TTCG_ORIGEM_TESTE.TrimEnd('/')
}
function Usar-Ramo($r) {
  $script:ramo = $r
  if ($script:origemTeste) {
    $script:urlVersao = "$script:origemTeste/$r/programa/VERSAO.txt"
    $script:urlPacote = "$script:origemTeste/$r.zip"
  } else {
    $script:urlVersao = "https://raw.githubusercontent.com/$repo/$r/programa/VERSAO.txt"
    $script:urlPacote = "https://github.com/$repo/archive/refs/heads/$r.zip"
  }
}
Usar-Ramo $ramo
$canalTeste = $null
$local = '0'
$arqVersao = Join-Path $app 'VERSAO.txt'
if (Test-Path -LiteralPath $arqVersao) { $local = (Get-Content -LiteralPath $arqVersao -Raw).Trim([char]0xFEFF).Trim() }

# Com o painel aberto, os arquivos estao em uso.
$aberto = $false
try {
  $c = New-Object System.Net.Sockets.TcpClient
  $c.Connect('127.0.0.1', 4610)
  $aberto = $c.Connected
  $c.Close()
} catch {}
if ($aberto) {
  if ($Automatico) { exit 0 }
  Write-Host '  O Treinador esta aberto. Feche a janela preta dele e rode de novo.'
  exit 1
}

Write-Host '  Procurando versao nova...'
try {
  $espera = 30
  if ($Automatico) { $espera = 10 }
  try {
    if ($canalTeste) {
      $remota = Pedir-Pacote-Teste 'versao' $null
    } else {
      $remota = Ler-Texto (Invoke-WebRequest -Uri $urlVersao -UseBasicParsing -TimeoutSec $espera -Headers @{ 'Cache-Control' = 'no-cache' })
    }
  } catch {
    if ($canalTeste -or $ramo -eq 'main' -or $_.Exception.Message -notmatch '404') { throw }
    # O ramo da casa ainda nao existe: segue pelo dos clientes.
    Usar-Ramo 'main'
    $remota = Ler-Texto (Invoke-WebRequest -Uri $urlVersao -UseBasicParsing -TimeoutSec $espera -Headers @{ 'Cache-Control' = 'no-cache' })
  }
} catch {
  if ($canalTeste) { Sair-Sem-Mudar ('  Nao consegui procurar a versao nova no servidor de testes: ' + $_.Exception.Message) }
  if ($_.Exception.Message -match '404') { Sair-Sem-Mudar "  Ainda nao ha versao publicada em github.com/$repo." }
  if ($Automatico) { Sair-Sem-Mudar "  Sem conexao com a internet agora: abrindo a versao $local, que ja esta aqui." }
  Sair-Sem-Mudar ('  Nao consegui procurar a versao nova (sem internet?): ' + $_.Exception.Message)
}
if ($Reparar) {
  if (Mais-Nova $local $remota) { Sair-Sem-Mudar "  A versao publicada ($remota) e mais velha que a instalada ($local); nada foi mexido." }
  Write-Host "  Baixando de novo a versao oficial $remota para reparar os arquivos..."
} else {
  if (-not (Mais-Nova $remota $local)) {
    Write-Host "  Voce ja esta na versao mais nova ($local)."
    exit 0
  }
  Write-Host "  Versao nova encontrada: $remota. Atualizando (leva poucos segundos)..."
}
$tmp = Join-Path $env:TEMP ('ttcg-' + [guid]::NewGuid().ToString('N'))
try {
  New-Item -ItemType Directory -Path $tmp | Out-Null
  $zip = Join-Path $tmp 'novo.zip'
  if ($canalTeste) {
    Pedir-Pacote-Teste 'baixar' $zip | Out-Null
  } else {
    Invoke-WebRequest -Uri $urlPacote -OutFile $zip -UseBasicParsing -TimeoutSec 300
  }
  $extraido = Join-Path $tmp 'x'
  Expand-Archive -Path $zip -DestinationPath $extraido -Force
  $novo = Get-ChildItem -LiteralPath $extraido -Directory | Select-Object -First 1
  $novoApp = $null
  if ($novo) { $novoApp = Join-Path $novo.FullName 'programa' }
  if (-not $novoApp -or -not (Test-Path -LiteralPath (Join-Path $novoApp 'painel.mjs')) -or -not (Test-Path -LiteralPath (Join-Path $novoApp 'VERSAO.txt'))) {
    throw 'o pacote baixado veio incompleto'
  }
  $baixada = (Get-Content -LiteralPath (Join-Path $novoApp 'VERSAO.txt') -Raw).Trim([char]0xFEFF).Trim()
  if (-not $Reparar -and -not (Mais-Nova $baixada $local)) {
    # O GitHub ainda estava entregando o pacote anterior; fica para a proxima.
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host "  Voce ja esta na versao mais nova ($local)."
    exit 0
  }

  # So entra pacote oficial e inteiro. Quem confere e o painel instalado
  # (perguntando ao servidor de licencas). No reparo, se o painel instalado
  # nao consegue conferir (danificado, sem o Node.js), este script confere
  # sozinho, sem rodar nada do pacote baixado (TTCG-25; ate a 2.6.38 quem
  # conferia era o painel do proprio pacote baixado). Sem conexao com o
  # servidor de licencas (4), nao instala.
  $conferencia = Conferir-Pacote (Join-Path $app 'painel.mjs') $novoApp
  if ($Reparar -and $conferencia -ne 0 -and $conferencia -ne 3 -and $conferencia -ne 4) {
    $conferencia = Conferir-Sem-Rodar $novoApp
  }
  if ($conferencia -ne 0) {
    if ($conferencia -eq 4) { throw 'sem conexao com o servidor de licencas para conferir o pacote' }
    throw 'o pacote baixado nao passou na conferencia (nao e o oficial ou veio danificado)'
  }

  $backup = Join-Path $app 'versao-anterior'
  if (Test-Path -LiteralPath $backup) { Remove-Item -LiteralPath $backup -Recurse -Force }
  New-Item -ItemType Directory -Path $backup | Out-Null
  Copiar-Arvore $app $backup
  try {
    Copiar-Arvore $novoApp $app
  } catch {
    $motivo = $_.Exception.Message
    try { Copiar-Arvore $backup $app } catch {}
    throw ('nao consegui copiar os arquivos novos (' + $motivo + ')')
  }
  foreach ($a in $atalhos) {
    $origem = Join-Path $novo.FullName $a
    $destino = Join-Path $topo $a
    if ((Test-Path -LiteralPath $origem) -and -not (Iguais $origem $destino)) {
      try { Copy-Item -LiteralPath $origem -Destination $destino -Force } catch {}
    }
  }
  Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
} catch {
  Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
  if ($Automatico) {
    Sair-Sem-Mudar ('  Nao consegui atualizar agora (' + $_.Exception.Message + '). Abrindo a versao ' + $local + '; tento de novo na proxima vez.')
  }
  Sair-Sem-Mudar ('  Nao consegui atualizar: ' + $_.Exception.Message)
}

try { (Get-Item -LiteralPath $app -Force).Attributes = 'Directory, Hidden' } catch {}

Write-Host "  Pronto! Versao $baixada instalada. Partidas, senhas e licenca continuam iguais."
if ($Automatico) { exit $INSTALOU }
Write-Host '  Agora abra de novo pelo INICIAR TREINADOR TCG.'
exit 0

# Guarda e abre a conta do jogador com a protecao de dados do Windows (DPAPI),
# presa ao usuario deste computador (TTCG-151). A chave desta maquina entra como
# entropia: assim a pasta copiada nao abre a conta nem no mesmo usuario, se for
# outro computador. A sessao nunca vai na linha de comando, so pela entrada
# padrao, e volta por [Console]::Out.Write, que a transcricao nao captura.
# Ao guardar, confere aqui mesmo que o valor abre de volta: e uma chamada so,
# porque cada chamada ao PowerShell para o programa inteiro por centenas de ms.
# Sem acentos de proposito: o Windows PowerShell 5.1 le errado sem BOM
# (testes/lint-windows.test.mjs).
param(
  [Parameter(Mandatory = $true)][ValidateSet("proteger", "abrir")][string]$Acao,
  [Parameter(Mandatory = $true)][string]$Entropia
)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Security
$entrada = [Console]::In.ReadToEnd()
$extra = [Convert]::FromBase64String($Entropia)
if ($Acao -eq "proteger") {
  $bytes = [Text.Encoding]::UTF8.GetBytes($entrada)
  $guardado = [Convert]::ToBase64String([Security.Cryptography.ProtectedData]::Protect($bytes, $extra, "CurrentUser"))
  $volta = [Text.Encoding]::UTF8.GetString([Security.Cryptography.ProtectedData]::Unprotect([Convert]::FromBase64String($guardado), $extra, "CurrentUser"))
  if ($volta -ne $entrada) { throw "o valor guardado nao abriu de volta" }
  [Console]::Out.Write($guardado)
} else {
  $bytes = [Convert]::FromBase64String($entrada.Trim())
  $saida = [Security.Cryptography.ProtectedData]::Unprotect($bytes, $extra, "CurrentUser")
  [Console]::Out.Write([Text.Encoding]::UTF8.GetString($saida))
}

$ErrorActionPreference = 'Stop'
Push-Location -LiteralPath $PSScriptRoot
try {
    $compiler = Join-Path $env:SystemRoot 'Microsoft.NET\Framework\v4.0.30319\csc.exe'
    $game = Get-Content -LiteralPath 'game.sha256'
    if ($game.Count -ne 86 -or $game[10] -notmatch '/UIDungeonMain\.luac$' -or
        $game[79] -notmatch '/UIDungeonShop\.luac$' -or $game[85] -notmatch '/buy_goods\.luac$') {
        throw 'Unexpected baseline. Review dependency groups in Storage.cs.'
    }
    $files = @('game/ui/form/dungeon/UIDungeonMain')
    foreach ($name in 'AutoEquipmentSwap','GASConfig','GASDetail','GASEditor','GASList','GASLoadout','GASMenu','GASPanel','GASTitle','GASShop') {
        $files += "gl05/A/$name"
    }
    $rows = foreach ($f in $files) {
        (Get-FileHash -LiteralPath "entry/$f.lua" -Algorithm SHA256).Hash + "  $f.lua"
    }
    Set-Content -LiteralPath 'modules.sha256' -Encoding ASCII -Value $rows
    & $compiler /nologo /codepage:65001 /target:winexe /platform:x86 /optimize+ /out:Loader.exe /resource:modules.sha256,Modules /resource:game.sha256,Game /reference:System.Windows.Forms.dll /reference:System.Drawing.dll src\*.cs
    if ($LASTEXITCODE) { throw 'Build failed' }
} finally { Pop-Location }

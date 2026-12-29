# Run from a source checkout. Explicit inclusion lists keep saves and local test runs private.
param([string]$OutputFolder=(Join-Path $PSScriptRoot 'dist'))
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.IO.Compression,System.IO.Compression.FileSystem
& node (Join-Path $PSScriptRoot 'build.cjs')
if($LASTEXITCODE -ne 0){throw 'Build failed'}
$null=[IO.Directory]::CreateDirectory($OutputFolder)
$base=Join-Path $PSScriptRoot 'package'
$meta=Get-Content -LiteralPath (Join-Path $base 'RMSKIN.ini') -Raw -Encoding Unicode
if($meta -notmatch '(?m)^Version=(\d+\.\d+(?:\.\d+)?)\s*$'){throw 'Missing version'}
$version=$Matches[1]
$prefix=Join-Path $OutputFolder "EndfieldStock-$version"
$count=([IO.File]::ReadAllLines((Join-Path $PSScriptRoot 'Items.tsv'))).Length

# Never archive the entire project or a live skin folder.
function Write-StockArchive([string]$Path,[hashtable]$Entries,[bool]$Installer){
    $stream=[IO.File]::Open($Path,[IO.FileMode]::CreateNew)
    try {
        $zip=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Create,$true,[Text.Encoding]::UTF8)
        try {
            foreach($name in ($Entries.Keys|Sort-Object)){
                $null=[IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,$Entries[$name],$name,[IO.Compression.CompressionLevel]::Optimal)
            }
        } finally { $zip.Dispose() }
        if($Installer){
            # Rainmeter reads the ZIP length, a flags byte, and a null-terminated signature.
            $writer=[IO.BinaryWriter]::new($stream,[Text.Encoding]::UTF8,$true)
            try{
                $writer.Write([int64]$stream.Length)
                $writer.Write([byte]0)
                $writer.Write([Text.Encoding]::ASCII.GetBytes('RMSKIN'))
                $writer.Write([byte]0)
            } finally { $writer.Dispose() }
        }
    } finally { $stream.Dispose() }
    $check=[IO.Compression.ZipFile]::OpenRead($Path)
    try {
        if($check.Entries.Count -ne $Entries.Count){throw 'Incomplete archive'}
        foreach($entry in $check.Entries){
            $s=$entry.Open()
            try{$s.CopyTo([IO.Stream]::Null)}finally{$s.Dispose()}
        }
    } finally { $check.Dispose() }
    Write-Output $Path
}

$skin='EndfieldStock/'
$res=$skin+'@Resources/'
$zipFiles=@{}
$srcFiles=@{}
foreach($item in @('build.cjs','verify.cjs','release.ps1','Stock.lua','Records.lua','Scan.lua','Panels.lua','Notify.lua','guide.txt','README.md','NOTICE.txt','Items.tsv','Prices.tsv','Clipboard.ps1','Notify.ps1','RowScan.cs')){
    $srcFiles['EndfieldStock-source/'+$item]=Join-Path $PSScriptRoot $item
}
$zipFiles[$skin+'Stock.ini']=Join-Path $base ('Skins/'+$skin+'Stock.ini')
foreach($item in @('Stock.lua','Items.tsv','Prices.tsv','Clipboard.ps1','Notify.ps1','RowScan.cs','NOTICE.txt','使用说明.txt')){
    $zipFiles[$res+$item]=Join-Path $base ('Skins/'+$res+$item)
}
for($i=0;$i -le $count;$i++){
    $image=if($i -eq 0){'0.png'}else{"$i.webp"}
    $path=$res+'Items/'+$image
    $zipFiles[$path]=Join-Path $base ('Skins/'+$path)
    $srcFiles['EndfieldStock-source/art/'+$image]=Join-Path $PSScriptRoot ('art/'+$image)
}
$installer=@{'RMSKIN.ini'=(Join-Path $base 'RMSKIN.ini')}
foreach($name in $zipFiles.Keys){$installer['Skins/'+$name]=$zipFiles[$name]}
Write-StockArchive "$prefix.rmskin" $installer $true
Write-StockArchive "$prefix.zip" $zipFiles $false
Write-StockArchive "$prefix-source.zip" $srcFiles $false

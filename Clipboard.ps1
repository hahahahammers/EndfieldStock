# 接收期间由 Rainmeter 在隐藏窗口中运行。仅使用 Windows 本地简体中文 OCR。
param([string]$Session='0',[switch]$Current,[string]$TestImage='')
$ErrorActionPreference='Stop'
if ($Session -notmatch '^[0-9]+$'){exit 2}
$script:folder=Split-Path -Parent $PSScriptRoot
$script:dataPath=Join-Path $script:folder 'StockPreview.tmp'
$script:sequence=0
$script:catalog=@{}
$script:containers=@{}
$script:pending=[ordered]@{}
$script:encoding=[Text.UTF8Encoding]::new($true)
function Report-Status([string]$State){
    $script:sequence++
    $lines=@("$Session|$script:sequence|$State")
    $lines+=$script:pending.Values
    if($TestImage){Write-Output ($lines -join [Environment]::NewLine);return}
    # 仅传递校对所需的数字及名称，绝不写入原图或未筛选的识别文本。
    $lines+='END'
    for($k=0;$k -lt 4;$k++){
        try{[IO.File]::WriteAllLines($script:dataPath,[string[]]$lines,$script:encoding);return}
        catch [IO.IOException]{Start-Sleep -Milliseconds 50}
    }
}
function Wait-Operation($Operation,[type]$Type){
    $task=$script:asTask.MakeGenericMethod($Type).Invoke($null,@($Operation))
    return $task.GetAwaiter().GetResult()
}
function Start-Engine {
    Add-Type -AssemblyName System.Runtime.WindowsRuntime,System.Drawing,System.Windows.Forms
    Add-Type -TypeDefinition ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'RowScan.cs'))) -ReferencedAssemblies @('System.Drawing.dll','System.Windows.Forms.dll') -Language CSharp
    $null=[Windows.Media.Ocr.OcrEngine,Windows.Foundation,ContentType=WindowsRuntime]
    $null=[Windows.Globalization.Language,Windows.Globalization,ContentType=WindowsRuntime]
    $null=[Windows.Graphics.Imaging.BitmapDecoder,Windows.Graphics,ContentType=WindowsRuntime]
    $null=[Windows.Storage.Streams.InMemoryRandomAccessStream,Windows.Storage.Streams,ContentType=WindowsRuntime]
    $script:asTask=[System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {$_.Name -eq 'AsTask' -and $_.IsGenericMethod -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'} | Select-Object -First 1
    $script:engine=[Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage([Windows.Globalization.Language]::new('zh-Hans-CN'))
    $script:english=[Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage([Windows.Globalization.Language]::new('en-US'))
    if(!$script:engine){Report-Status 'language';exit 1}
    foreach($line in [IO.File]::ReadAllLines((Join-Path $PSScriptRoot 'Items.tsv'))){
        $fields=$line.Split([char]9)
        $key=$fields[0];$script:catalog[$key]=$key
        # 从灌装品名称推导容器，物资表增删时不用另改脚本。
        if($fields[1] -eq '灌装品' -and $key -match '^(.+?)（.+）$'){
            $script:containers[$Matches[1]]=$true
        }
    }
}
function Read-Sheet($sheet,$recognizer){
    $stream=[Windows.Storage.Streams.InMemoryRandomAccessStream]::new()
    try{
        $writer=[IO.WindowsRuntimeStreamExtensions]::AsStreamForWrite($stream)
        $sheet.Save($writer,[Drawing.Imaging.ImageFormat]::Png)
        $writer.Flush();$stream.Seek(0)
        $decoder=Wait-Operation ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
        $bitmap=Wait-Operation ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
        try{ return Wait-Operation ($recognizer.RecognizeAsync($bitmap)) ([Windows.Media.Ocr.OcrResult]) }
        finally{$bitmap.Dispose()}
    }finally{$stream.Dispose()}
}
# 数字必须来自对应的文字区域。保留空值，避免把识别失败当作零。
function Get-Amount([string]$s,[bool]$Stock){
    $s=$s -replace '[\s,，]',''
    if($Stock){$s=$s -replace '^.*?[\u4e00-\u9fff](?=[^一-龥]*$)',''}
    else{$s=($s -split '[/／分每]')[0]}
    $s=$s -replace '[oO〇○]','0' -replace '[Il丨]','1'
    if($s -match '^\d{1,8}$'){return [string][int]$s}
    return ''
}
function Get-ItemName([string]$Raw){
    $clean=$Raw -replace '[^一-龥a-zA-Z0-9·（）“”]',''
    if($script:catalog.ContainsKey($clean)){return $clean}
    # 辅助文字前面可能还有被误读的行号。以标记为界，不按末尾模糊匹配，
    # 否则会把“重息壤”“衡息壤”等真实名称误合并为“息壤”。
    $mark=$clean.LastIndexOf('物资',[StringComparison]::Ordinal)
    if($mark -ge 0){$clean=$clean.Substring($mark+2)}
    if($script:catalog.ContainsKey($clean)){return $clean}
    # 孤立的 0 偶尔会被 OCR 排到后面。只有完整匹配目录时才去除它。
    $candidate=$clean -replace '^[0O〇]+|[0O〇]+$',''
    if($script:catalog.ContainsKey($candidate)){return $candidate}
    return $clean
}
function Read-Inventory($image,[long]$time){
    $sheet=[RowScan]::Sheet($image)
    if(!$sheet){Report-Status 'layout';return}
    try {
        if($TestImage){$sheet.Save($TestImage+'.sheet.png')}
        $ocr=Read-Sheet $sheet $script:engine
        $numbers=@{};$rates=@{}
        if($script:english){
            $digitSheet=[RowScan]::Numbers($sheet)
            try{$eng=Read-Sheet $digitSheet $script:english}
            finally{$digitSheet.Dispose()}
            if($TestImage){Write-Output ('数字复核 '+$eng.Text)}
            foreach($line in $eng.Lines){
                foreach($word in $line.Words){
                    $b=$word.BoundingRect
                    $j=[int][Math]::Floor(($b.Y+$b.Height/2)/100)
                    if($b.X -ge 690){
                        $rates[$j]+=$word.Text
                    }elseif($b.X -lt 680 -and $j%2 -eq 1 -and $word.Text -match '^[0-9,]+$'){
                        $numbers[$j]+=$word.Text
                    }
                }
            }
        }
        $slots=@{}
        foreach($line in $ocr.Lines){
            foreach($word in $line.Words){
                $b=$word.BoundingRect
                $bucket=[Math]::Floor(($b.Y+$b.Height/2)/100)*2+[int](($b.X+$b.Width/2) -gt 690)
                $key=[int]$bucket
                $slots[$key]+=$word.Text
            }
        }
        $count=0
        for($i=0;$i -lt $sheet.Height/200;$i++){
            $n=4*$i
            $s=Get-ItemName $slots[$n]
            $stock=Get-Amount $slots[($n+2)] $true
            $other=Get-Amount $numbers[($i*2+1)] $true
            $diff=($other -and $stock -and $other -ne $stock)
            if($other -and $other.Length -ge $stock.Length){$stock=$other}
            $prod=Get-Amount $slots[($n+1)] $false
            $use=Get-Amount $slots[($n+3)] $false
            $prod2=Get-Amount $rates[($i*2)] $false
            $use2=Get-Amount $rates[($i*2+1)] $false
            $rateDiff=($prod2 -and $prod -and $prod2 -ne $prod) -or ($use2 -and $use -and $use2 -ne $use)
            if($prod2 -and $prod2.Length -ge $prod.Length){$prod=$prod2}
            if($use2 -and $use2.Length -ge $use.Length){$use=$use2}
            if($TestImage){Write-Output ('RAW '+($slots[$n],$slots[($n+2)],$slots[($n+1)],$slots[($n+3)] -join ' / '))}
            if(!$stock -and !$prod -and !$use){continue}
            $flag=if($rateDiff){'rate'}elseif($diff){'digits'}else{'exact'}
            if($script:catalog.ContainsKey($s)){$s=$script:catalog[$s]}
            else{
                # 仅在名称长度相同且只有一个一字之差的候选时提出修正，仍需手动确认。
                $flag='unknown';$matches2=@()
                if($s.Length -ge 3){
                    foreach($label in $script:catalog.Keys){
                        if($label.Length -ne $s.Length){continue}
                        $err=0
                        for($j=0;$j -lt $s.Length;$j++){if($s[$j] -ne $label[$j]){$err++}}
                        if($err -eq 1){$matches2+=$label}
                    }
                }
                if($matches2.Count -eq 1){$s=$matches2[0];$flag='guess'}
            }
            if(!$s){$s='待确认'+($i+1)}
            $s=$s.Substring(0,[Math]::Min(36,$s.Length))
            # 游戏用同一名称显示不同内容物，不能只按容器名覆盖前一行。
            $rowKey=$s
            if($script:containers.ContainsKey($s)){
                $rowKey='container|'+$script:pending.Count
                $flag='container'
            }
            $script:pending[$rowKey]="$s|$stock|$prod|$use|$time|$flag"
            $count++
        }
        if($count){Report-Status 'rows'}else{Report-Status 'layout'}
    } finally{$sheet.Dispose()}
}
try{
    Report-Status 'boot'
    Start-Engine
    if($TestImage){
        $sample=[Drawing.Bitmap]::new($TestImage)
        try{Read-Inventory $sample ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())}finally{$sample.Dispose()}
        exit 0
    }
    $last=[RowScan]::GetClipboardSequenceNumber()
    $control=Join-Path $script:folder 'StockControl.tmp'
    $lastRequest=''
    $stop=[DateTime]::UtcNow.AddMinutes(3)
    Report-Status 'ready'
    while([DateTime]::UtcNow -lt $stop){
        if([IO.File]::Exists($control)){
            try{$request=[IO.File]::ReadAllText($control).Trim()}catch{Start-Sleep -Milliseconds 100;continue}
            if(!$request.StartsWith($Session+'|')){break}
            if($request -ne $lastRequest -and $request -ne "$Session|0"){$Current=$true}
            $lastRequest=$request
        }else{break}
        $seq=[RowScan]::GetClipboardSequenceNumber()
        if($Current -or $seq -ne $last){
            $last=$seq;$Current=$false
            $when=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
            Start-Sleep -Milliseconds 160
            $img=[RowScan]::ReadImage()
            if($img){
                try{Report-Status 'busy'; Read-Inventory $img $when}
                catch{Report-Status 'fail'}
                finally{$img.Dispose()}
            }else{Report-Status 'empty'}
        }
        Start-Sleep -Milliseconds 300
    }
    Report-Status 'ended'
}catch{
    if($TestImage){throw}
    Report-Status 'fail';exit 1
}

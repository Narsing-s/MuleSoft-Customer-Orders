param(
    [switch]$Install,
    [switch]$Run
)

$ErrorActionPreference = 'Stop'
$taskName = 'MuleSoftCustomerOrdersCloudSync'
$inputFolder = 'C:\MuleData\input'
$outputFolder = 'C:\MuleData\output'
$repoRoot = if ($env:MULE_CUSTOMER_ORDERS_REPO) { $env:MULE_CUSTOMER_ORDERS_REPO } else { Join-Path $env:USERPROFILE 'Desktop\MuleSoft-Customer-Orders-Live' }
$mirrorFolder = Join-Path $repoRoot 'generated-files\pending'
$logFolder = Join-Path $env:LOCALAPPDATA 'MuleSoftCustomerOrders'
$logFile = Join-Path $logFolder 'cloud-sync.log'
$apiUrl = 'https://api.github.com/repos/Narsing-s/MuleSoft-Customer-Orders/contents/generated-files/pending?ref=main&per_page=1000'

@(
    $inputFolder,
    (Join-Path $inputFolder 'archive'),
    (Join-Path $inputFolder 'pending'),
    $outputFolder,
    (Join-Path $outputFolder 'processed'),
    (Join-Path $outputFolder 'failed'),
    $mirrorFolder,
    $logFolder
) | ForEach-Object { New-Item -ItemType Directory -Path $_ -Force | Out-Null }

function Write-Log([string]$Message) {
    "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] $Message" | Out-File -FilePath $logFile -Append -Encoding utf8
}

function Test-Xlsx([string]$Path) {
    $stream = [System.IO.File]::OpenRead($Path)
    try {
        $signature = New-Object byte[] 2
        [void]$stream.Read($signature, 0, 2)
        return ($signature[0] -eq 0x50 -and $signature[1] -eq 0x4B)
    } finally { $stream.Dispose() }
}

function Test-Xml([string]$Path) {
    [xml]$document = Get-Content -LiteralPath $Path -Raw
    return ($document.DocumentElement.LocalName -eq 'CustomerOrders')
}

function Test-ValidGeneratedFile([string]$Path) {
    $extension = [System.IO.Path]::GetExtension($Path).ToLowerInvariant()
    if ($extension -eq '.xlsx') { return (Test-Xlsx $Path) }
    if ($extension -eq '.xml') { return (Test-Xml $Path) }
    return $false
}

function Copy-WithoutOverwrite([string]$Source, [string]$Destination) {
    if (Test-Path -LiteralPath $Destination) { return $false }
    try {
        [System.IO.File]::Copy($Source, $Destination, $false)
        return $true
    } catch [System.IO.IOException] {
        if (Test-Path -LiteralPath $Destination) { return $false }
        throw
    }
}

function Invoke-DownloadWithRetry([string]$Uri, [string]$OutFile, [int]$MaxAttempts = 4) {
    $delays = @(5, 10, 20, 30)
    for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
        try {
            if (Test-Path -LiteralPath $OutFile) { Remove-Item -LiteralPath $OutFile -Force }
            Invoke-WebRequest -Uri $Uri -OutFile $OutFile -UseBasicParsing -TimeoutSec 45 -ErrorAction Stop
            if (-not (Test-Path -LiteralPath $OutFile) -or (Get-Item -LiteralPath $OutFile).Length -lt 20) {
                throw "Download was empty or incomplete: $Uri"
            }
            return
        } catch {
            $message = $_.Exception.Message
            if (Test-Path -LiteralPath $OutFile) { Remove-Item -LiteralPath $OutFile -Force -ErrorAction SilentlyContinue }
            if ($attempt -ge $MaxAttempts) { throw "Download failed after $MaxAttempts attempts: $Uri. Last error: $message" }
            $delay = $delays[$attempt - 1]
            Write-Log "Download attempt $attempt/$MaxAttempts failed for $($Uri): $message. Retrying in $delay seconds."
            Start-Sleep -Seconds $delay
        }
    }
}

function Test-AlreadyProcessed([string]$FileName) {
    return (
        (Test-Path -LiteralPath (Join-Path (Join-Path $inputFolder 'archive') $FileName)) -or
        (Test-Path -LiteralPath (Join-Path (Join-Path $inputFolder 'pending') $FileName))
    )
}

if ($Install) {
    if (-not $PSCommandPath) { throw 'Could not determine the installed sync script path.' }
    $powerShellExe = Join-Path $PSHOME 'powershell.exe'
    $taskCommand = '"' + $powerShellExe + '" -NoProfile -ExecutionPolicy Bypass -File "' + $PSCommandPath + '" -Run'
    & "$env:WINDIR\System32\schtasks.exe" /Create /SC MINUTE /MO 5 /TN $taskName /TR $taskCommand /F
    if ($LASTEXITCODE -ne 0) { throw 'Could not register the five-minute Windows scheduled task.' }
    Write-Log "Installed five-minute dual-folder sync. Input: $inputFolder; repository mirror: $mirrorFolder"
    & $powerShellExe -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath -Run
    if ($LASTEXITCODE -ne 0) { throw 'Initial sync failed. See cloud-sync.log.' }
    Write-Host "Automatic sync installed. Mule input: $inputFolder"
    Write-Host "Repository mirror: $mirrorFolder"
    Write-Host 'Existing files are never overwritten or deleted.'
    exit 0
}

$syncMutex = New-Object System.Threading.Mutex($false, 'Local\MuleSoftCustomerOrdersCloudSync')
$ownsMutex = $false
$temporaryFiles = New-Object System.Collections.Generic.List[string]

try {
    $ownsMutex = $syncMutex.WaitOne(0)
    if (-not $ownsMutex) {
        Write-Log 'Another synchronization is already running. This scheduled instance was skipped safely.'
        exit 0
    }

    if (-not (Test-Path -LiteralPath (Join-Path $repoRoot '.git'))) {
        throw "Git clone not found at '$repoRoot'. Clone the repository there or set MULE_CUSTOMER_ORDERS_REPO."
    }

    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $headers = @{
        Accept = 'application/vnd.github+json'
        'User-Agent' = 'MuleSoftCustomerOrdersLocalSync'
        'X-GitHub-Api-Version' = '2022-11-28'
    }
    $listing = Invoke-RestMethod -Uri $apiUrl -Headers $headers -TimeoutSec 45 -ErrorAction Stop
    $files = @($listing | Where-Object {
        $_.type -eq 'file' -and $_.name -match '^customers_orders_.+\.(xlsx|xml)$' -and $_.download_url
    })

    if ($files.Count -eq 0) {
        Write-Log 'No timestamped XLSX/XML files were found in GitHub generated-files/pending.'
        Write-Host 'No pending generated files found on GitHub.'
        exit 0
    }

    $groups = @{}
    foreach ($item in $files) {
        $baseName = [System.IO.Path]::GetFileNameWithoutExtension($item.name)
        if (-not $groups.ContainsKey($baseName)) { $groups[$baseName] = @{} }
        $groups[$baseName][[System.IO.Path]::GetExtension($item.name).ToLowerInvariant()] = $item
    }

    $copiedToInput = 0
    $mirroredToRepo = 0
    $skippedExisting = 0
    $skippedIncomplete = 0

    foreach ($baseName in ($groups.Keys | Sort-Object)) {
        $pair = $groups[$baseName]
        if (-not $pair.ContainsKey('.xlsx') -or -not $pair.ContainsKey('.xml')) {
            Write-Log "Skipped incomplete remote pair: $baseName"
            $skippedIncomplete++
            continue
        }

        foreach ($extension in @('.xlsx', '.xml')) {
            $item = $pair[$extension]
            $fileName = $item.name
            $mirrorPath = Join-Path $mirrorFolder $fileName
            $inputPath = Join-Path $inputFolder $fileName
            $sourcePath = $null

            if (Test-Path -LiteralPath $mirrorPath) {
                if (Test-ValidGeneratedFile $mirrorPath) {
                    $sourcePath = $mirrorPath
                } else {
                    Write-Log "Existing repository mirror is invalid and was not overwritten: $mirrorPath"
                    $skippedExisting++
                    continue
                }
            } else {
                $tempPath = Join-Path $logFolder ($fileName + '.download')
                $temporaryFiles.Add($tempPath)
                Invoke-DownloadWithRetry -Uri $item.download_url -OutFile $tempPath
                if (-not (Test-ValidGeneratedFile $tempPath)) { throw "Downloaded generated file failed validation: $fileName" }
                if (Copy-WithoutOverwrite -Source $tempPath -Destination $mirrorPath) { $mirroredToRepo++ }
                if (Test-Path -LiteralPath $mirrorPath) {
                    if (Test-ValidGeneratedFile $mirrorPath) { $sourcePath = $mirrorPath }
                    else { throw "Repository mirror exists but is invalid; refusing to overwrite: $mirrorPath" }
                }
                Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
            }

            $archivePath = Join-Path (Join-Path $inputFolder 'archive') $fileName
            $failedPath = Join-Path (Join-Path $inputFolder 'pending') $fileName
            if ((Test-Path -LiteralPath $inputPath) -or (Test-Path -LiteralPath $archivePath) -or (Test-Path -LiteralPath $failedPath)) {
                $skippedExisting++
                continue
            }

            if ($sourcePath -and (Copy-WithoutOverwrite -Source $sourcePath -Destination $inputPath)) {
                $copiedToInput++
                Write-Log "SUCCESS: synchronized $fileName to both destinations."
            } else {
                $skippedExisting++
            }
        }
    }

    Write-Log "Sync complete. New files copied to Mule input: $copiedToInput; new repository mirrors: $mirroredToRepo; existing files preserved: $skippedExisting; incomplete pairs skipped: $skippedIncomplete."
    Write-Host "Sync complete. New files in $inputFolder : $copiedToInput"
    Write-Host "New files mirrored in $mirrorFolder : $mirroredToRepo"
    Write-Host "Existing files preserved: $skippedExisting"
    Write-Host "Incomplete pairs skipped: $skippedIncomplete"
} catch {
    Write-Log "ERROR: $($_.Exception.Message)"
    foreach ($path in $temporaryFiles) {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue }
    }
    throw
} finally {
    if ($ownsMutex) { try { $syncMutex.ReleaseMutex() } catch {} }
    if ($syncMutex) { $syncMutex.Dispose() }
}

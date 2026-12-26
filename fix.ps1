# Service Restorer 1.1.0
# Включает службы Windows, отключённые твикерами.
# https://github.com/slurov/service-restorer, лицензия MIT
#
# Файл хранится в UTF-8 без BOM. С BOM ломается запуск через Invoke-RestMethod.

$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'

# С версии 2.0 строгий режим ругается на необязательные ключи в $SERVICES.
Set-StrictMode -Version 1.0

$REPO_URL       = 'https://github.com/slurov/service-restorer'
$SCRIPT_VERSION = 'v1.1.0'
$SCRIPT_URL     = "https://raw.githubusercontent.com/slurov/service-restorer/$SCRIPT_VERSION/fix.ps1"

$TEMP_DIR_PATTERN = 'restorer-[0-9a-f]{32}$'

# Службы с отложенным запуском стартуют минуты через две после загрузки.
$BOOT_GRACE_MINUTES = 5

$REPAIR_TIMEOUT_SECONDS = 90

# Полный путь, чтобы не подхватить чужой sc.exe из PATH.
function Get-SystemExe {
    param([string]$Name, [string]$SubPath = 'System32')
    $full = Join-Path (Join-Path $env:SystemRoot $SubPath) $Name
    if (Test-Path -LiteralPath $full -PathType Leaf) { return $full }
    return $Name
}

$SC_EXE         = Get-SystemExe 'sc.exe'
$SHUTDOWN_EXE   = Get-SystemExe 'shutdown.exe'
$POWERSHELL_EXE = Get-SystemExe 'powershell.exe' 'System32\WindowsPowerShell\v1.0'

$CLR = @{
    Bg         = '#18191C'
    Panel      = '#202226'
    PanelHead  = '#1C1E21'
    Chrome     = '#131417'
    Border     = '#2C2F34'
    Border2    = '#26282D'
    Line       = '#292B30'
    Text       = '#F1F2F4'
    Text2      = '#D9DBDF'
    Text3      = '#B4B8BF'
    Muted      = '#979CA5'
    Muted2     = '#7D828B'
    Muted3     = '#8B9099'
    Head       = '#8B9099'
    Accent     = '#3B6FD4'
    AccentFg   = '#F1F5FE'
    Green      = '#3BA55D'
    Red        = '#ED4245'
    Amber      = '#E8A33D'
    GreenText  = '#79C48F'
    RedText    = '#E8747A'
    AmberText  = '#D9A86A'
    Btn        = '#2A2D32'
    BtnBorder  = '#373A40'
    BtnHover   = '#33363C'
    BtnOffBg   = '#222428'
    BtnOffFg   = '#6B7079'
    BtnOffBd   = '#2C2F34'
    BoxBorder  = '#6B7079'
    BoxBorder2 = '#34373D'
    RowProblem = '#2B2225'
    RowWarn    = '#2A2620'
    RowMissing = '#1C1E21'
    ModalBd    = '#34373D'
    WindowBd   = '#0A0B0C'
    TitleBar   = '#131417'
    TitleLine  = '#0E0F11'
    TitleText  = '#B5BAC1'
    TitleHover = '#35373C'
    CloseHover = '#C02C3C'
    MaxOff     = '#55585E'
    AccentHov  = '#4A7DE0'
    AccentDown = '#2F5CB8'
    AccentLine = '#4A7DE0'
    BtnDown    = '#3C4047'
    Spinner    = '#5B8DEF'
    Lock       = '#E0797B'
    ModalText  = '#A8ADB4'
    StatusRight= '#7D828B'
    Thumb      = '#3A3D44'
}

# Target - заводской тип запуска. Critical - только показываем, не меняем.
$SERVICES = @(
    @{ Key='SysMain'; AltNames=@('SuperFetch'); DisplayName='SysMain'
       Target='Automatic'; Kind='Service'; Critical=$false
       Description='Ускоряет запуск программ и ведёт учёт их использования' }

    # В Windows 10 заводское значение другое: «Вручную».
    @{ Key='PcaSvc'; AltNames=@(); DisplayName='Помощник совместимости'
       Target='AutomaticDelayed'; TargetWin10='Manual'; Kind='Service'; Critical=$false
       Description='Записывает, какие программы запускались на компьютере' }

    @{ Key='DPS'; AltNames=@(); DisplayName='Политика диагностики'
       Target='Automatic'; Kind='Service'; Critical=$false
       Description='Диагностика Windows, нужна для работы других журналов' }

    @{ Key='EventLog'; AltNames=@(); DisplayName='Журнал событий Windows'
       Target='Automatic'; Kind='Service'; Critical=$false
       Description='Журнал событий Windows - главный источник истории системы' }

    @{ Key='Schedule'; AltNames=@(); DisplayName='Планировщик заданий'
       Target='Automatic'; Kind='Service'; Critical=$false
       Description='Планировщик заданий Windows' }

    @{ Key='WSearch'; AltNames=@(); DisplayName='Поиск Windows'
       Target='AutomaticDelayed'; Kind='Service'; Critical=$false
       Description='Поиск Windows, ведёт индекс файлов на диске' }

    @{ Key='Appinfo'; AltNames=@(); DisplayName='Сведения о приложении'
       Target='Manual'; Kind='Service'; Critical=$false
       Description='Отвечает за запуск программ от имени администратора' }

    @{ Key='SSDPSRV'; AltNames=@(); DisplayName='Обнаружение SSDP'
       Target='Manual'; Kind='Service'; Critical=$false
       Description='Обнаружение устройств в локальной сети' }

    @{ Key='CDPSvc'; AltNames=@(); DisplayName='Подключённые устройства'
       Target='AutomaticDelayed'; Kind='Service'; Critical=$false
       Description='Платформа подключённых устройств' }

    @{ Key='DiagTrack'; AltNames=@(); DisplayName='Телеметрия и диагностика'
       Target='Automatic'; Kind='Service'; Critical=$false
       Description='Телеметрия и диагностика Windows' }

    @{ Key='WdiServiceHost'; AltNames=@(); DisplayName='Узел службы диагностики'
       Target='Manual'; Kind='Service'; Critical=$false
       Description='Диагностический узел службы' }

    @{ Key='WdiSystemHost'; AltNames=@(); DisplayName='Узел системы диагностики'
       Target='Manual'; Kind='Service'; Critical=$false
       Description='Диагностический узел системы' }

    @{ Key='DcomLaunch'; AltNames=@(); DisplayName='Модуль запуска DCOM'
       Target='Automatic'; Kind='Service'; Critical=$true
       Description='Критическая системная служба, менять нельзя' }

    @{ Key='PlugPlay'; AltNames=@(); DisplayName='Plug and Play'
       Target='Manual'; Kind='Service'; Critical=$true
       Description='Критическая системная служба, менять нельзя' }

    # Драйверы. Get-Service и Set-Service с ними не работают.
    @{ Key='bam'; AltNames=@(); DisplayName='Активность приложений'
       Target='System'; Kind='Driver'; Critical=$false
       Description='Записывает, когда и какие программы запускались' }

    @{ Key='dam'; AltNames=@(); DisplayName='Активность рабочего стола'
       Target='System'; Kind='Driver'; Critical=$false
       Description='Следит за активностью программ в спящем режиме' }
)

$App = @{
    States     = @()
    Baseline   = @{}
    Running    = $false
    Fixed      = 0
    Failed     = 0
    Errors     = @()
    Notes      = @()
    NeedReboot = $false
    Progress   = @{ Index = 0; Total = 0; Line = '' }
    Populating = $false
    UI         = @{}
}

function Test-Admin {
    $identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Текст скрипта кладёт в переменную команда запуска: из-под Invoke-Expression
# свой исходник иначе не достать.
function Get-OwnSource {
    $source = Get-Variable -Name 'restorer' -ValueOnly -ErrorAction SilentlyContinue
    if ($source -isnot [string] -or $source -notlike '# Service Restorer*') { return $null }

    $errors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseInput($source, [ref]$null, [ref]$errors)
    if ($errors.Count -gt 0) { return $null }
    return $source
}

function Get-Sha256Hex {
    param([byte[]]$Bytes)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-', '') }
    finally { $sha.Dispose() }
}

function Protect-TempDirectory {
    param([string]$Path)
    $acl = Get-Acl -LiteralPath $Path
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($rule in @($acl.Access | Where-Object { -not $_.IsInherited })) { $null = $acl.RemoveAccessRule($rule) }

    $rights  = [System.Security.AccessControl.FileSystemRights]::FullControl
    $inherit = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit'
    $prop    = [System.Security.AccessControl.PropagationFlags]::None
    $allow   = [System.Security.AccessControl.AccessControlType]::Allow
    $who     = @(
        ([Security.Principal.WindowsIdentity]::GetCurrent()).User
        (New-Object Security.Principal.SecurityIdentifier([Security.Principal.WellKnownSidType]::BuiltinAdministratorsSid, $null))
        (New-Object Security.Principal.SecurityIdentifier([Security.Principal.WellKnownSidType]::LocalSystemSid, $null))
    )
    foreach ($sid in $who) {
        $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($sid, $rights, $inherit, $prop, $allow)))
    }
    Set-Acl -LiteralPath $Path -AclObject $acl -ErrorAction Stop
}

function Remove-TempDirectory {
    param([string]$Path)
    if ($Path -notmatch $TEMP_DIR_PATTERN) { return }
    try { Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction Stop } catch { }
}

function Get-LaunchCommand {
    return ('powershell -NoProfile -ExecutionPolicy Bypass -Command "Set-Variable restorer (Invoke-RestMethod {0}); Invoke-Expression (Get-Variable restorer -ValueOnly)"' -f $SCRIPT_URL)
}

# Перезапуск с правами администратора. Исходник целиком в командную строку
# не влезает, поэтому идёт через временный файл, а его SHA256 передаётся
# в самой команде: подменённый файл не запустится.
# Возвращает started, denied (отказ в UAC) или temp (не вышло записать файл).
function Invoke-Elevate {
    param([Parameter(Mandatory = $true)][string]$Source)

    $dir     = Join-Path $env:TEMP ('restorer-' + [Guid]::NewGuid().ToString('N'))
    $file    = Join-Path $dir 'fix.ps1'
    $created = $false

    try {
        $null = New-Item -ItemType Directory -Path $dir -ErrorAction Stop
        $created = $true
        try { Protect-TempDirectory -Path $dir } catch { }

        $bytes  = [Text.Encoding]::UTF8.GetBytes($Source)
        $stream = [IO.File]::Open($file, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
        $hash = Get-Sha256Hex -Bytes $bytes

        $fileLit = $file.Replace("'", "''")
        $dirLit  = $dir.Replace("'", "''")

        $command = @"
`$ErrorActionPreference = 'Stop'
try { Set-Location -LiteralPath `$env:SystemRoot } catch { }
`$restorerFile = '$fileLit'
`$restorerDir  = '$dirLit'
`$restorerHash = '$hash'
`$restorerSrc  = `$null
try {
    `$bytes = [IO.File]::ReadAllBytes(`$restorerFile)
    `$sha = [Security.Cryptography.SHA256]::Create()
    try { `$got = [BitConverter]::ToString(`$sha.ComputeHash(`$bytes)).Replace('-', '') } finally { `$sha.Dispose() }
    if (`$got -ne `$restorerHash) { throw 'Код утилиты изменился между запуском и выдачей прав администратора. Ничего не выполнено, система не тронута. Запустите команду заново.' }
    `$restorerSrc = [Text.Encoding]::UTF8.GetString(`$bytes)
}
catch {
    Add-Type -AssemblyName System.Windows.Forms
    [System.Windows.Forms.MessageBox]::Show(`$_.Exception.Message, 'Service Restorer') | Out-Null
}
finally {
    if (`$restorerDir -match '$TEMP_DIR_PATTERN') { try { Remove-Item -LiteralPath `$restorerDir -Recurse -Force } catch { } }
}
if (`$restorerSrc) {
    Set-Variable -Name restorer -Value `$restorerSrc -Scope Global
    Invoke-Expression `$restorerSrc
}
"@
        $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
    }
    catch {
        if ($created) { Remove-TempDirectory -Path $dir }
        return 'temp'
    }

    try {
        Start-Process -FilePath $POWERSHELL_EXE -Verb RunAs -ArgumentList @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', $encoded
        ) | Out-Null
        return 'started'
    }
    catch {
        Remove-TempDirectory -Path $dir
        return 'denied'
    }
}

function Get-Color {
    param($Value)
    if ($Value -is [System.Drawing.Color]) { return $Value }
    return [System.Drawing.ColorTranslator]::FromHtml([string]$Value)
}

function ConvertTo-StartupName {
    param([int]$Start)
    switch ($Start) {
        0 { 'Boot' }
        1 { 'System' }
        2 { 'Automatic' }
        3 { 'Manual' }
        4 { 'Disabled' }
        default { 'Unknown' }
    }
}

function ConvertFrom-StartupName {
    param([string]$Name)
    switch ($Name) {
        'System'           { 1 }
        'Automatic'        { 2 }
        'AutomaticDelayed' { 2 }
        'Manual'           { 3 }
        default            { -1 }
    }
}

function ConvertTo-ScStartValue {
    param([string]$Name)
    switch ($Name) {
        'System'           { 'system' }
        'Automatic'        { 'auto' }
        'AutomaticDelayed' { 'delayed-auto' }
        'Manual'           { 'demand' }
        default            { '' }
    }
}

function Get-StartupRu {
    param([string]$Name)
    switch ($Name) {
        'Boot'             { 'Загрузочный' }
        'System'           { 'Системный' }
        'Automatic'        { 'Автоматически' }
        'AutomaticDelayed' { 'Авто (отлож.)' }
        'Manual'           { 'Вручную' }
        'Disabled'         { 'Отключён' }
        'None'             { '—' }
        default            { 'Неизвестно' }
    }
}

function Get-PropertyValue {
    param($Object, [string]$Name)
    if ($null -eq $Object) { return $null }
    $prop = $Object.PSObject.Properties[$Name]
    if ($null -eq $prop) { return $null }
    return $prop.Value
}

function Get-ShortError {
    param($Value, [int]$Limit = 160)

    if ($Value -is [System.Management.Automation.ErrorRecord]) { $text = [string]$Value.Exception.Message }
    elseif ($Value -is [Exception]) { $text = [string]$Value.Message }
    else { $text = [string]$Value }

    $text = $text -replace '[A-Za-z]:\\[^\s''"]+', '<путь>'
    $text = $text -replace '\\\\[^\s''"]+', '<путь>'
    $text = ($text -replace '\s+', ' ').Trim()
    if ($text.Length -gt $Limit) { $text = $text.Substring(0, $Limit - 1).TrimEnd() + '…' }
    if ([string]::IsNullOrWhiteSpace($text)) { $text = 'неизвестная ошибка' }
    return $text
}

function Get-StatusRu {
    param([string]$Status)
    switch ($Status) {
        'Running'  { 'Работает' }
        'Stopped'  { 'Остановлена' }
        'Start Pending' { 'Запускается' }
        'StartPending'  { 'Запускается' }
        'None'     { '—' }
        default    { $Status }
    }
}

function Test-Windows11 {
    try {
        $cv    = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop
        $build = Get-PropertyValue $cv 'CurrentBuildNumber'
        if ($build) { return ([int]$build -ge 22000) }
    }
    catch { }
    return ([Environment]::OSVersion.Version.Build -ge 22000)
}

function Get-WindowsInfo {
    try {
        $os      = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        $display = ''
        try {
            $cv      = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop
            $version = Get-PropertyValue $cv 'DisplayVersion'
            if (-not $version) { $version = Get-PropertyValue $cv 'ReleaseId' }
            if ($version) { $display = " $version" }
        } catch { }
        return "$($os.Caption)$display (сборка $($os.BuildNumber))"
    }
    catch {
        return [Environment]::OSVersion.VersionString
    }
}

function Get-UptimeMinutes {
    try {
        $os      = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        $minutes = ($os.LocalDateTime - $os.LastBootUpTime).TotalMinutes
        if ($minutes -ge 0) { return [double]$minutes }
    }
    catch { }
    return [double]::MaxValue
}

function Get-ServiceState {
    param(
        [Parameter(Mandatory = $true)][hashtable]$Definition,
        [hashtable]$CimIndex    = @{},
        [hashtable]$DriverIndex = @{},
        [double]$UptimeMinutes  = [double]::MaxValue
    )

    $target = $Definition.Target
    if ($Definition.ContainsKey('TargetWin10') -and -not (Test-Windows11)) {
        $target = $Definition.TargetWin10
    }

    $state = [PSCustomObject]@{
        Key            = $Definition.Key
        Name           = $Definition.Key
        DisplayName    = $Definition.DisplayName
        Description    = $Definition.Description
        Kind           = $Definition.Kind
        Critical       = [bool]$Definition.Critical
        Target         = $target
        Exists         = $false
        CurrentStatus  = 'None'
        CurrentStartup = 'None'
        IsProblem      = $false
        ProblemKind    = 'None'
        Starting       = $false
        PendingReboot  = $false
        CanFix         = $false
        CheckDefault   = $false
        Hint           = ''
    }

    $found = $null
    $names = @($Definition.Key)
    if ($Definition.ContainsKey('AltNames')) { $names += @($Definition.AltNames) }
    foreach ($name in $names) {
        if ([string]::IsNullOrWhiteSpace($name)) { continue }
        if (Test-Path -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\$name") { $found = $name; break }
    }
    if (-not $found) { return $state }

    $state.Name   = $found
    $state.Exists = $true
    $regPath      = "HKLM:\SYSTEM\CurrentControlSet\Services\$found"

    $startValue = -1
    $delayed    = $false
    try {
        $reg      = Get-ItemProperty -LiteralPath $regPath -ErrorAction Stop
        $rawStart = Get-PropertyValue $reg 'Start'
        if ($null -ne $rawStart) { $startValue = [int]$rawStart }
        if ((Get-PropertyValue $reg 'DelayedAutostart') -eq 1) { $delayed = $true }
    }
    catch { }

    if ($Definition.Kind -eq 'Driver') {
        $state.CurrentStartup = ConvertTo-StartupName $startValue
        $drv = $null
        if ($DriverIndex.ContainsKey($found.ToLower())) { $drv = $DriverIndex[$found.ToLower()] }
        if ($drv) {
            if ($drv.State -eq 'Running') { $state.CurrentStatus = 'Running' }
            elseif ($drv.State -eq 'Stopped') { $state.CurrentStatus = 'Stopped' }
            else { $state.CurrentStatus = [string]$drv.State }
        }
    }
    else {
        # Диспетчер служб читает реестр только при загрузке, поэтому его данные
        # могут отставать. После перезагрузки будет то, что в реестре.
        $fromReg = ConvertTo-StartupName $startValue
        if ($fromReg -eq 'Automatic' -and $delayed) { $fromReg = 'AutomaticDelayed' }
        $cim = $null
        if ($CimIndex.ContainsKey($found.ToLower())) { $cim = $CimIndex[$found.ToLower()] }
        if ($cim) {
            if ($fromReg -ne 'Unknown') { $state.CurrentStartup = $fromReg }
            else {
                $state.CurrentStartup = switch ([string]$cim.StartMode) {
                    'Auto'     { if ($delayed) { 'AutomaticDelayed' } else { 'Automatic' } }
                    'Manual'   { 'Manual' }
                    'Disabled' { 'Disabled' }
                    'Boot'     { 'Boot' }
                    'System'   { 'System' }
                    default    { 'Unknown' }
                }
            }
            if ([string]$cim.StartMode -eq 'Disabled' -and $state.CurrentStartup -notin @('Disabled', 'Unknown')) {
                $state.PendingReboot = $true
            }
            if ($cim.State -eq 'Running') { $state.CurrentStatus = 'Running' }
            elseif ($cim.State -eq 'Stopped') { $state.CurrentStatus = 'Stopped' }
            else { $state.CurrentStatus = [string]$cim.State }
        }
        else {
            $state.CurrentStartup = $fromReg
            try { $state.CurrentStatus = [string](Get-Service -Name $found -ErrorAction Stop).Status }
            catch { $state.CurrentStatus = 'None' }
        }
    }

    $autoKinds = @('Automatic', 'AutomaticDelayed')
    if ($state.CurrentStartup -eq 'Disabled') {
        $state.ProblemKind = 'Startup'
    }
    elseif ($Definition.Kind -eq 'Driver') {
        if ($state.CurrentStartup -notin @('Boot', 'System', 'Automatic')) { $state.ProblemKind = 'Startup' }
    }
    elseif ($target -in $autoKinds) {
        if ($state.CurrentStartup -notin $autoKinds) { $state.ProblemKind = 'Startup' }
        elseif ($state.CurrentStatus -ne 'Running' -and -not $state.PendingReboot) {
            if ($state.CurrentStatus -in @('Start Pending', 'StartPending')) { $state.Starting = $true }
            elseif ($state.CurrentStartup -eq 'AutomaticDelayed' -and $UptimeMinutes -lt $BOOT_GRACE_MINUTES) { $state.Starting = $true }
            else { $state.ProblemKind = 'Stopped' }
        }
    }
    $state.IsProblem = ($state.ProblemKind -ne 'None')

    $state.CanFix       = ($state.IsProblem -and (-not $Definition.Critical))
    $state.CheckDefault = $state.CanFix

    if ($state.CanFix -and $Definition.Kind -eq 'Driver' -and $state.CurrentStartup -ne 'Disabled') {
        $state.CheckDefault = $false
        $state.Hint = 'Тип запуска не заводской, но драйвер не отключён. Отметьте галочку сами, если уверены'
    }

    if ($state.Starting)          { $state.Hint = 'Ещё запускается. Подождите пару минут и нажмите «Обновить»' }
    elseif ($state.PendingReboot -and -not $state.IsProblem) { $state.Hint = 'Уже включена, заработает после перезагрузки' }

    if ($state.IsProblem -and (-not $state.CanFix)) {
        $state.Hint = 'Критическая служба, утилита её не меняет. Включите вручную через services.msc'
    }

    return $state
}

function Get-AllServiceStates {
    $svcIndex = @{}
    try {
        foreach ($s in (Get-CimInstance -ClassName Win32_Service -ErrorAction Stop)) {
            $svcIndex[$s.Name.ToLower()] = $s
        }
    }
    catch { }

    $drvIndex = @{}
    try {
        foreach ($d in (Get-CimInstance -ClassName Win32_SystemDriver -ErrorAction Stop)) {
            $drvIndex[$d.Name.ToLower()] = $d
        }
    }
    catch { }

    $uptime = Get-UptimeMinutes
    $result = @()
    foreach ($def in $SERVICES) {
        $result += Get-ServiceState -Definition $def -CimIndex $svcIndex -DriverIndex $drvIndex -UptimeMinutes $uptime
    }
    if (@($result | Where-Object { $_.PendingReboot }).Count -gt 0) { $App.NeedReboot = $true }

    foreach ($s in $result) {
        if (-not $App.Baseline.ContainsKey($s.Key)) {
            $App.Baseline[$s.Key] = [PSCustomObject]@{
                Exists    = $s.Exists
                Status    = $s.CurrentStatus
                Startup   = $s.CurrentStartup
                IsProblem = $s.IsProblem
            }
        }
    }

    return $result
}

function Repair-Service {
    param([Parameter(Mandatory = $true)]$State)
    Set-StrictMode -Version 1.0

    $result = [PSCustomObject]@{
        Key         = $State.Key
        DisplayName = $State.DisplayName
        Success     = $true
        NeedReboot  = $false
        Errors      = @()
        Notes       = @()
    }

    if (-not $State.Exists) {
        $result.Success = $false
        $result.Errors += 'служба отсутствует в этой сборке Windows'
        return $result
    }

    if ($State.Target -notin @('Automatic', 'AutomaticDelayed', 'Manual', 'System')) {
        $result.Success = $false
        $result.Errors += "отказано: недопустимый целевой тип запуска «$($State.Target)»"
        return $result
    }
    if ($State.Name -notmatch '^[A-Za-z0-9_]{1,64}$') {
        $result.Success = $false
        $result.Errors += "отказано: недопустимое имя службы «$($State.Name)»"
        return $result
    }

    $regPath = "HKLM:\SYSTEM\CurrentControlSet\Services\$($State.Name)"

    $viaRegistry = $false
    if ((-not $State.Critical) -and $State.ProblemKind -eq 'Startup') {
        $value   = ConvertFrom-StartupName $State.Target
        $problem = ''
        try {
            if ($State.Kind -eq 'Driver' -or $State.Target -eq 'AutomaticDelayed') {
                $scValue = ConvertTo-ScStartValue $State.Target
                if ([string]::IsNullOrEmpty($scValue)) { throw "не удалось перевести тип запуска «$($State.Target)»" }
                & $SC_EXE config $State.Name start= $scValue | Out-Null
                if ($LASTEXITCODE -ne 0) { throw "sc.exe config вернул код $LASTEXITCODE" }
            }
            else {
                Set-Service -Name $State.Name -StartupType $State.Target -ErrorAction Stop
            }
            $written = Get-PropertyValue (Get-ItemProperty -LiteralPath $regPath -ErrorAction Stop) 'Start'
            if ($written -ne $value) { throw 'Windows приняла команду, но тип запуска не изменился' }
        }
        catch { $problem = $_.Exception.Message }

        # Настройки Планировщика заданий может менять только SYSTEM, а его ключ
        # в реестре администратору открыт. Подействует после перезагрузки.
        if ($problem) {
            try {
                if (-not (Test-Path -LiteralPath $regPath)) { throw 'ключ службы не найден в реестре' }
                Set-ItemProperty -LiteralPath $regPath -Name 'Start' -Value $value -Type DWord -ErrorAction Stop
                $viaRegistry = $true
                $problem     = ''
            }
            catch { $problem = "$problem; запись в реестр: $($_.Exception.Message)" }
        }

        if ($problem) {
            $result.Success = $false
            $result.Errors += "тип запуска: $problem"
        }
        else { $result.NeedReboot = $true }
    }

    if ((-not $State.Critical) -and $State.Kind -eq 'Service' -and $State.CurrentStatus -ne 'Running') {
        try {
            Start-Service -Name $State.Name -ErrorAction Stop
        }
        catch {
            if ($viaRegistry) {
                $result.Notes += "тип запуска исправлен через реестр, служба запустится после перезагрузки: $($_.Exception.Message)"
            }
            # Такие службы Windows запускает сама, когда они нужны.
            elseif ($State.Target -eq 'Manual') {
                $result.Notes += "служба не запустилась вручную (для типа «Вручную» это нормально): $($_.Exception.Message)"
            }
            else {
                $result.Success = $false
                $result.Errors += "запуск: $($_.Exception.Message)"
            }
        }
    }

    return $result
}

# Служба может стартовать десятки секунд, в потоке интерфейса окно бы зависло.
function Invoke-RepairInBackground {
    param([Parameter(Mandatory = $true)]$State)

    $failed = [PSCustomObject]@{
        Key         = $State.Key
        DisplayName = $State.DisplayName
        Success     = $false
        NeedReboot  = $false
        Errors      = @()
        Notes       = @()
    }
    $runspace = $null
    $shell    = $null
    $timedOut = $false
    try {
        $session = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
        foreach ($name in @('Repair-Service', 'ConvertFrom-StartupName', 'ConvertTo-ScStartValue', 'Get-PropertyValue')) {
            $body = (Get-Command -Name $name -CommandType Function -ErrorAction Stop).Definition
            $session.Commands.Add((New-Object System.Management.Automation.Runspaces.SessionStateFunctionEntry($name, $body)))
        }
        $session.Variables.Add((New-Object System.Management.Automation.Runspaces.SessionStateVariableEntry('SC_EXE', $SC_EXE, '')))
        $session.Variables.Add((New-Object System.Management.Automation.Runspaces.SessionStateVariableEntry('ErrorActionPreference', 'Stop', '')))

        $runspace = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace($session)
        $runspace.Open()
        $shell = [System.Management.Automation.PowerShell]::Create()
        $shell.Runspace = $runspace
        $null  = $shell.AddCommand('Repair-Service').AddParameter('State', $State)

        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        $async = $shell.BeginInvoke()
        while (-not $async.AsyncWaitHandle.WaitOne(30)) {
            [System.Windows.Forms.Application]::DoEvents()
            if ($watch.Elapsed.TotalSeconds -ge $REPAIR_TIMEOUT_SECONDS) { $timedOut = $true; break }
        }

        if ($timedOut) {
            $null = $shell.BeginStop($null, $null)
            $failed.Errors     += "служба не ответила за $REPAIR_TIMEOUT_SECONDS секунд"
            $failed.NeedReboot  = ($State.ProblemKind -eq 'Startup')
            return $failed
        }

        $output = @($shell.EndInvoke($async))
        if ($output.Count -eq 0) { throw 'починка не вернула результат' }
        return $output[$output.Count - 1]
    }
    catch {
        $failed.Errors += $_.Exception.Message
        return $failed
    }
    finally {
        # После таймаута Dispose сам бы завис в ожидании потока.
        if (-not $timedOut) {
            if ($shell)    { $shell.Dispose() }
            if ($runspace) { $runspace.Dispose() }
        }
    }
}

function Format-StateText {
    param([bool]$Exists, [string]$Startup, [string]$Status)
    if (-not $Exists) { return 'Не найдена' }
    return ('{0} / {1}' -f (Get-StartupRu $Startup), (Get-StatusRu $Status))
}

function Export-Report {
    $folder = @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('MyDocuments'), $env:USERPROFILE) |
        Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
    if (-not $folder) { throw 'не нашлось папки, в которую можно сохранить отчёт' }

    $name = 'ServiceRestorer_{0}' -f (Get-Date -Format 'yyyy-MM-dd_HH-mm-ss')
    $path = Join-Path $folder "$name.txt"
    for ($i = 2; Test-Path -LiteralPath $path; $i++) { $path = Join-Path $folder "${name}_$i.txt" }

    $wasProblems = @($App.Baseline.Values | Where-Object { $_.IsProblem }).Count
    $nowProblems = @($App.States | Where-Object { $_.IsProblem }).Count
    $missing     = @($App.States | Where-Object { -not $_.Exists }).Count
    $reboot      = if ($App.NeedReboot) { 'да' } else { 'нет' }

    $lines = @(
        "Service Restorer $SCRIPT_VERSION"
        ''
        "Дата:         $(Get-Date -Format 'dd.MM.yyyy HH:mm:ss')"
        "Компьютер:    $env:COMPUTERNAME"
        "Пользователь: $env:USERDOMAIN\$env:USERNAME"
        "Windows:      $(Get-WindowsInfo)"
        ''
        ('  {0,-44}{1,-28}{2}' -f 'СЛУЖБА', 'БЫЛО', 'СТАЛО')
    )
    foreach ($s in $App.States) {
        $b    = $App.Baseline[$s.Key]
        $was  = Format-StateText -Exists $b.Exists -Startup $b.Startup -Status $b.Status
        $now  = Format-StateText -Exists $s.Exists -Startup $s.CurrentStartup -Status $s.CurrentStatus
        $mark = if ($s.IsProblem) { '!' } else { ' ' }
        $lines += '{0} {1,-44}{2,-28}{3}' -f $mark, "$($s.DisplayName) ($($s.Key))", $was, $now
    }
    $lines += @(
        ''
        "Проверено:             $($App.States.Count)"
        "Нет в этой Windows:    $missing"
        "Было с проблемами:     $wasProblems"
        "Исправлено:            $($App.Fixed)"
        "Не удалось исправить:  $($App.Failed)"
        "Осталось с проблемами: $nowProblems"
        "Нужна перезагрузка:    $reboot"
    )
    if ($App.Errors.Count -gt 0) { $lines += @('', 'Ошибки:') + $App.Errors }
    if ($App.Notes.Count -gt 0)  { $lines += @('', 'Замечания:') + $App.Notes }

    Set-Content -LiteralPath $path -Value $lines -Encoding UTF8 -ErrorAction Stop
    return $path
}

function New-UiFont {
    param([double]$Px, [switch]$Semibold, [switch]$Mono)
    $family = 'Segoe UI'
    if ($Mono) { $family = 'Consolas' } elseif ($Semibold) { $family = 'Segoe UI Semibold' }
    $font = New-Object System.Drawing.Font($family, [single]$Px, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
    if ($Semibold -and $font.Name -ne 'Segoe UI Semibold') {
        $font.Dispose()
        $font = New-Object System.Drawing.Font('Segoe UI', [single]$Px, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
    }
    return $font
}

function New-AppFonts {
    return @{
        Base         = New-UiFont 12
        TitleBar     = New-UiFont 12
        Header       = New-UiFont 15.5 -Semibold
        Link         = New-UiFont 12
        SummaryTitle = New-UiFont 18 -Semibold
        SummaryText  = New-UiFont 12.5
        SummaryHint  = New-UiFont 11.5
        ProgressTop  = New-UiFont 14 -Semibold
        Counter      = New-UiFont 12
        MonoLine     = New-UiFont 12 -Mono
        Section      = New-UiFont 11
        Hint         = New-UiFont 11.5
        GridHead     = New-UiFont 11
        RowTitle     = New-UiFont 13 -Semibold
        RowId        = New-UiFont 11 -Mono
        RowText      = New-UiFont 12
        SelectAll    = New-UiFont 12.5
        Button       = New-UiFont 12.5
        ButtonMain   = New-UiFont 13 -Semibold
        ModalBtnMain = New-UiFont 12.5 -Semibold
        Status       = New-UiFont 11.5
        ModalTitle   = New-UiFont 15.5 -Semibold
        ModalText    = New-UiFont 13
        ModalNote    = New-UiFont 12
        NoAdminTitle = New-UiFont 19 -Semibold
        Code         = New-UiFont 11.5 -Mono
    }
}

# Логотип: значок питания на скруглённой плитке.
function New-LogoImage {
    param([int]$Size)
    $bitmap = New-Object System.Drawing.Bitmap($Size, $Size)
    $g      = [System.Drawing.Graphics]::FromImage($bitmap)
    $pen    = New-Object System.Drawing.Pen((Get-Color $CLR.AccentFg), [single][Math]::Max(1.6, $Size * 0.085))
    try {
        Invoke-FillRounded -Graphics $g -X 0 -Y 0 -W $Size -H $Size -R ($Size * 0.2) -Fill $CLR.Accent
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $pen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
        $pen.EndCap   = [System.Drawing.Drawing2D.LineCap]::Round
        $left = [single]($Size * 0.27)
        $side = [single]($Size * 0.46)
        $mid  = [single]($Size / 2)
        $g.DrawArc($pen, $left, [single]($Size * 0.3), $side, $side, [single]-50, [single]280)
        $g.DrawLine($pen, $mid, [single]($Size * 0.21), $mid, [single]($Size * 0.48))
    }
    finally { $pen.Dispose(); $g.Dispose() }
    return $bitmap
}

function New-AppImages {
    return @{ Logo36 = New-LogoImage 36; Logo16 = New-LogoImage 16 }
}

function Remove-AppResources {
    foreach ($key in @('Fonts', 'Images')) {
        $set = $App.UI[$key]
        if ($set) { foreach ($item in $set.Values) { try { $item.Dispose() } catch { } } }
        $App.UI[$key] = $null
    }
}

function Enable-DoubleBuffer {
    param($Control)
    try {
        $property = [System.Windows.Forms.Control].GetProperty('DoubleBuffered', [System.Reflection.BindingFlags]'Instance,NonPublic')
        $property.SetValue($Control, $true, $null)
    }
    catch { }
}

function Get-Blend {
    param($Fore, $Back, [double]$Alpha)
    $f = Get-Color $Fore; $b = Get-Color $Back
    return [System.Drawing.Color]::FromArgb(
        [int]($b.R + ($f.R - $b.R) * $Alpha), [int]($b.G + ($f.G - $b.G) * $Alpha), [int]($b.B + ($f.B - $b.B) * $Alpha))
}

function Get-TextWidth {
    param([string]$Text, $Font)
    if ([string]::IsNullOrEmpty($Text)) { return 0 }
    return [System.Windows.Forms.TextRenderer]::MeasureText($Text, $Font, [System.Drawing.Size]::Empty,
        [System.Windows.Forms.TextFormatFlags]'NoPadding,NoPrefix,SingleLine').Width
}

function Get-GlyphHeight {
    param($Font)
    return [System.Windows.Forms.TextRenderer]::MeasureText('Ay', $Font, [System.Drawing.Size]::Empty,
        [System.Windows.Forms.TextFormatFlags]'NoPadding,NoPrefix,SingleLine').Height
}

function Invoke-DrawLine {
    param($Graphics, [string]$Text, $Font, $Color, [double]$X, [double]$Top, [double]$LineHeight = 0,
          [string]$Align = 'Left', [int]$MaxWidth = 0)
    if ([string]::IsNullOrEmpty($Text)) { return }
    $glyph = Get-GlyphHeight $Font
    if ($LineHeight -le 0) { $LineHeight = $glyph }
    $y = [int][Math]::Round($Top + ($LineHeight - $glyph) / 2)
    $flags = [System.Windows.Forms.TextFormatFlags]'NoPadding,NoPrefix,SingleLine'
    $width = Get-TextWidth $Text $Font
    if ($MaxWidth -gt 0 -and $width -gt $MaxWidth) {
        $rect = New-Object System.Drawing.Rectangle([int]$X, $y, $MaxWidth, $glyph)
        [System.Windows.Forms.TextRenderer]::DrawText($Graphics, $Text, $Font, $rect, (Get-Color $Color),
            ($flags -bor [System.Windows.Forms.TextFormatFlags]::EndEllipsis))
        return
    }
    $left = $X
    if ($Align -eq 'Right') { $left = $X - $width } elseif ($Align -eq 'Center') { $left = $X - $width / 2 }
    [System.Windows.Forms.TextRenderer]::DrawText($Graphics, $Text, $Font,
        (New-Object System.Drawing.Point([int][Math]::Round($left), $y)), (Get-Color $Color), $flags)
}

# Свой перенос по словам: WordBreak в GDI при системной кодировке UTF-8
# рвёт русские слова посередине.
function Split-TextLines {
    param([string]$Text, $Font, [int]$Width)
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($paragraph in ($Text -split "`r?`n")) {
        $current = ''
        foreach ($word in ($paragraph -split ' ')) {
            $candidate = if ($current) { "$current $word" } else { $word }
            if ((Get-TextWidth $candidate $Font) -le $Width) { $current = $candidate; continue }
            if ($current) { $lines.Add($current); $current = '' }
            while ($word.Length -gt 1 -and (Get-TextWidth $word $Font) -gt $Width) {
                $cut = $word.Length - 1
                while ($cut -gt 1 -and (Get-TextWidth $word.Substring(0, $cut) $Font) -gt $Width) { $cut-- }
                $lines.Add($word.Substring(0, $cut))
                $word = $word.Substring($cut)
            }
            $current = $word
        }
        $lines.Add($current)
    }
    return , $lines
}

function Invoke-DrawLines {
    param($Graphics, $Lines, $Font, $Color, [double]$X, [double]$Top, [double]$LineHeight, [string]$Align = 'Left')
    $y = $Top
    foreach ($line in $Lines) {
        Invoke-DrawLine -Graphics $Graphics -Text $line -Font $Font -Color $Color -X $X -Top $y -LineHeight $LineHeight -Align $Align
        $y += $LineHeight
    }
}

function Invoke-DrawSpaced {
    param($Graphics, [string]$Text, $Font, $Color, [double]$X, [double]$Top, [double]$LineHeight, [double]$Spacing)
    $pad        = 2 * (Get-TextWidth 'a' $Font) - (Get-TextWidth 'aa' $Font)
    $spaceWidth = (Get-TextWidth 'a a' $Font) - (Get-TextWidth 'aa' $Font)
    $wordLeft = $X
    foreach ($word in ($Text -split ' ')) {
        for ($i = 0; $i -lt $word.Length; $i++) {
            $offset = 0
            if ($i -gt 0) { $offset = (Get-TextWidth $word.Substring(0, $i) $Font) - $pad }
            Invoke-DrawLine -Graphics $Graphics -Text ([string]$word[$i]) -Font $Font -Color $Color `
                -X ($wordLeft + $offset + $i * $Spacing) -Top $Top -LineHeight $LineHeight
        }
        $wordLeft += (Get-TextWidth $word $Font) - $pad + $word.Length * $Spacing + $spaceWidth + $Spacing
    }
}

# Имена не сокращать до $r и $w: регистр в PowerShell не важен, затрут параметры.
function New-RoundedPath {
    param([double]$X, [double]$Y, [double]$W, [double]$H, [double]$R, [switch]$TopOnly)
    $path     = New-Object System.Drawing.Drawing2D.GraphicsPath
    $left     = [single]$X
    $top      = [single]$Y
    $right    = [single]($X + $W)
    $bottom   = [single]($Y + $H)
    $diameter = [single]($R * 2)
    if ($R -le 0) {
        $path.AddRectangle((New-Object System.Drawing.RectangleF($left, $top, [single]$W, [single]$H)))
        return $path
    }
    $path.AddArc($left, $top, $diameter, $diameter, [single]180, [single]90)
    $path.AddArc([single]($right - $diameter), $top, $diameter, $diameter, [single]270, [single]90)
    if ($TopOnly) {
        $path.AddLine($right, [single]($top + $R), $right, $bottom)
        $path.AddLine($right, $bottom, $left, $bottom)
    }
    else {
        $path.AddArc([single]($right - $diameter), [single]($bottom - $diameter), $diameter, $diameter, [single]0, [single]90)
        $path.AddArc($left, [single]($bottom - $diameter), $diameter, $diameter, [single]90, [single]90)
    }
    $path.CloseFigure()
    return $path
}

function Invoke-FillRounded {
    param($Graphics, [double]$X, [double]$Y, [double]$W, [double]$H, [double]$R, $Fill, $Border, [switch]$TopOnly)
    $oldMode = $Graphics.SmoothingMode
    $Graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $inset = 0
    if ($Border) { $inset = 0.5 }
    $path = New-RoundedPath -X ($X + $inset) -Y ($Y + $inset) -W ($W - 2 * $inset) -H ($H - 2 * $inset) -R $R -TopOnly:$TopOnly
    try {
        if ($Fill) { $brush = New-Object System.Drawing.SolidBrush((Get-Color $Fill)); try { $Graphics.FillPath($brush, $path) } finally { $brush.Dispose() } }
        if ($Border) { $pen = New-Object System.Drawing.Pen((Get-Color $Border)); try { $Graphics.DrawPath($pen, $path) } finally { $pen.Dispose() } }
    }
    finally { $path.Dispose(); $Graphics.SmoothingMode = $oldMode }
}

function Invoke-FillRect {
    param($Graphics, $Color, [double]$X, [double]$Y, [double]$W, [double]$H)
    $brush = New-Object System.Drawing.SolidBrush((Get-Color $Color))
    try { $Graphics.FillRectangle($brush, [single]$X, [single]$Y, [single]$W, [single]$H) } finally { $brush.Dispose() }
}

function Invoke-DrawDot {
    param($Graphics, $Color, [double]$X, [double]$Y, [double]$Size = 6)
    $brush = New-Object System.Drawing.SolidBrush((Get-Color $Color))
    $oldMode = $Graphics.SmoothingMode
    try {
        $Graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $Graphics.FillEllipse($brush, [single]$X, [single]$Y, [single]$Size, [single]$Size)
    }
    finally { $Graphics.SmoothingMode = $oldMode; $brush.Dispose() }
}

function Invoke-DrawImage {
    param($Graphics, $Image, [int]$X, [int]$Y)
    $rect = New-Object System.Drawing.Rectangle($X, $Y, $Image.Width, $Image.Height)
    $Graphics.DrawImage($Image, $rect, 0, 0, $Image.Width, $Image.Height, [System.Drawing.GraphicsUnit]::Pixel)
}

function Invoke-DrawCheckBox {
    param($Graphics, [double]$X, [double]$Y, [bool]$Checked, [bool]$Enabled, [double]$Opacity = 1, $Surface = $CLR.Panel)
    if (-not $Enabled) { $border = $CLR.BoxBorder2; $fill = $CLR.BtnOffBg }
    elseif ($Checked)  { $border = $CLR.Accent;     $fill = $CLR.Accent }
    else               { $border = $CLR.BoxBorder;  $fill = $null }
    if ($Opacity -lt 1) {
        $border = Get-Blend $border $Surface $Opacity
        if ($fill) { $fill = Get-Blend $fill $Surface $Opacity }
    }
    Invoke-FillRounded -Graphics $Graphics -X $X -Y $Y -W 15 -H 15 -R 2 -Fill $fill -Border $border
    if (-not ($Checked -and $Enabled)) { return }
    $pen = New-Object System.Drawing.Pen((Get-Color $CLR.AccentFg), 1.5)
    $oldMode = $Graphics.SmoothingMode
    try {
        $pen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
        $pen.EndCap   = [System.Drawing.Drawing2D.LineCap]::Round
        $pen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
        $Graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $Graphics.DrawLines($pen, [System.Drawing.PointF[]]@(
            (New-Object System.Drawing.PointF([single]($X + 4.6), [single]($Y + 7.7))),
            (New-Object System.Drawing.PointF([single]($X + 6.5), [single]($Y + 9.6))),
            (New-Object System.Drawing.PointF([single]($X + 10.4), [single]($Y + 5.4)))))
    }
    finally { $Graphics.SmoothingMode = $oldMode; $pen.Dispose() }
}

function New-UiButton {
    param([string]$Text, [string]$Kind = 'normal', $Font, [int]$PadX = 13, [int]$Height = 35, $Surface = $CLR.Bg)
    $button = New-Object System.Windows.Forms.Button
    $button.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $button.FlatAppearance.BorderSize = 0
    $button.UseVisualStyleBackColor = $false
    $button.BackColor = Get-Color $Surface
    $button.Font = $Font
    $button.Text = $Text
    $button.TabStop = $true
    $button.Tag = @{ Kind = $Kind; Hover = $false; Down = $false; PadX = $PadX; Surface = $Surface }
    $button.Size = New-Object System.Drawing.Size(((Get-TextWidth $Text $Font) + $PadX * 2 + 2), $Height)
    Enable-DoubleBuffer $button
    $button.Add_MouseEnter({ param($s, $e) $s.Tag.Hover = $true; $s.Invalidate() })
    $button.Add_MouseLeave({ param($s, $e) $s.Tag.Hover = $false; $s.Tag.Down = $false; $s.Invalidate() })
    $button.Add_MouseDown({ param($s, $e) $s.Tag.Down = $true; $s.Invalidate() })
    $button.Add_MouseUp({ param($s, $e) $s.Tag.Down = $false; $s.Invalidate() })
    $button.Add_Paint({ param($s, $e) Invoke-PaintButton -Button $s -Graphics $e.Graphics })
    Set-ButtonState -Button $button -Enabled $true
    return $button
}

function Set-ButtonText {
    param($Button, [string]$Text)
    $Button.Text  = $Text
    $Button.Width = (Get-TextWidth $Text $Button.Font) + $Button.Tag.PadX * 2 + 2
}

function Set-ButtonState {
    param($Button, [bool]$Enabled)
    $Button.Enabled = $Enabled
    if ($Enabled) { $Button.Cursor = [System.Windows.Forms.Cursors]::Hand } else { $Button.Cursor = [System.Windows.Forms.Cursors]::Default }
    $Button.Invalidate()
}

function Invoke-PaintButton {
    param($Button, $Graphics)
    $st = $Button.Tag
    $Graphics.Clear((Get-Color $st.Surface))
    if (-not $Button.Enabled) {
        $fill = $CLR.BtnOffBg; $line = $CLR.BtnOffBd; $fore = $CLR.BtnOffFg
    }
    elseif ($st.Kind -eq 'primary') {
        $fill = $CLR.Accent
        if ($st.Down) { $fill = $CLR.AccentDown } elseif ($st.Hover) { $fill = $CLR.AccentHov }
        $line = $CLR.AccentLine; $fore = $CLR.AccentFg
    }
    else {
        $fill = $CLR.Btn
        if ($st.Down) { $fill = $CLR.BtnDown } elseif ($st.Hover) { $fill = $CLR.BtnHover }
        $line = $CLR.BtnBorder; $fore = $CLR.Text2
    }
    Invoke-FillRounded -Graphics $Graphics -X 0 -Y 0 -W $Button.Width -H $Button.Height -R 4 -Fill $fill -Border $line
    Invoke-DrawLine -Graphics $Graphics -Text $Button.Text -Font $Button.Font -Color $fore `
        -X ($Button.Width / 2) -Top 0 -LineHeight $Button.Height -Align 'Center'
}

function New-TitleBar {
    param($Form, [int]$Width = 760)
    $bar = New-Object System.Windows.Forms.Panel
    $bar.SetBounds(1, 1, $Width, 33)
    $bar.BackColor = Get-Color $CLR.TitleBar
    Enable-DoubleBuffer $bar
    $bar.Tag = @{ Form = $Form; Width = $Width; Hover = ''; Down = ''; Drag = $false; Grip = $null }

    $bar.Add_Paint({ param($s, $e) Invoke-PaintTitleBar -Bar $s -Graphics $e.Graphics })

    $bar.Add_MouseMove({
        param($s, $e)
        $t = $s.Tag
        if ($t.Drag) {
            $f = $t.Form
            $f.Location = New-Object System.Drawing.Point(($f.Left + $e.X - $t.Grip.X), ($f.Top + $e.Y - $t.Grip.Y))
            return
        }
        $hit = Get-TitleBarButton -Bar $s -X $e.X
        if ($hit -eq 'max') { $s.Cursor = [System.Windows.Forms.Cursors]::No } else { $s.Cursor = [System.Windows.Forms.Cursors]::Default }
        if ($hit -ne $t.Hover) { $t.Hover = $hit; $s.Invalidate() }
    })

    $bar.Add_MouseLeave({ param($s, $e) if ($s.Tag.Hover) { $s.Tag.Hover = ''; $s.Invalidate() } })

    $bar.Add_MouseDown({
        param($s, $e)
        if ($e.Button -ne [System.Windows.Forms.MouseButtons]::Left) { return }
        $hit = Get-TitleBarButton -Bar $s -X $e.X
        if ($hit) { $s.Tag.Down = $hit } else { $s.Tag.Drag = $true; $s.Tag.Grip = $e.Location }
    })

    $bar.Add_MouseUp({
        param($s, $e)
        $t = $s.Tag
        $t.Drag = $false
        $hit = Get-TitleBarButton -Bar $s -X $e.X
        $inside = ($e.Y -ge 0 -and $e.Y -lt $s.Height)
        $pressed = $t.Down
        $t.Down = ''
        if (-not $inside -or $pressed -ne $hit) { return }
        if ($hit -eq 'close') { $t.Form.Close() }
        elseif ($hit -eq 'min') {
            $t.Hover = ''; $s.Invalidate()
            $t.Form.WindowState = [System.Windows.Forms.FormWindowState]::Minimized
        }
    })

    $Form.Controls.Add($bar)
    return $bar
}

function Get-TitleBarButton {
    param($Bar, [int]$X)
    $w = $Bar.Tag.Width
    if ($X -ge $w - 44)  { return 'close' }
    if ($X -ge $w - 88)  { return 'max' }
    if ($X -ge $w - 132) { return 'min' }
    return ''
}

function Invoke-PaintTitleBar {
    param($Bar, $Graphics)
    $g = $Graphics
    $w = $Bar.Tag.Width
    $hover = $Bar.Tag.Hover
    Invoke-FillRect -Graphics $g -Color $CLR.TitleLine -X 0 -Y 32 -W $w -H 1
    Invoke-DrawImage -Graphics $g -Image $App.UI.Images.Logo16 -X 10 -Y 8
    Invoke-DrawLine -Graphics $g -Text 'Service Restorer' -Font $App.UI.Fonts.TitleBar `
        -Color $CLR.TitleText -X 34 -Top 0 -LineHeight 32

    if ($hover -eq 'min')   { Invoke-FillRect -Graphics $g -Color $CLR.TitleHover -X ($w - 132) -Y 0 -W 44 -H 32 }
    if ($hover -eq 'close') { Invoke-FillRect -Graphics $g -Color $CLR.CloseHover -X ($w - 44) -Y 0 -W 44 -H 32 }

    Invoke-FillRect -Graphics $g -Color $CLR.TitleText -X ($w - 132 + 17) -Y 16 -W 10 -H 1
    $pen = New-Object System.Drawing.Pen((Get-Color $CLR.MaxOff))
    try { $g.DrawRectangle($pen, ($w - 88 + 17), 11, 9, 9) } finally { $pen.Dispose() }
    $color = $CLR.TitleText
    if ($hover -eq 'close') { $color = '#FFFFFF' }
    $x = $w - 44 + 17
    $pen = New-Object System.Drawing.Pen((Get-Color $color), 1.1)
    $oldMode = $g.SmoothingMode
    try {
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.DrawLine($pen, [single]($x + 0.5), [single]11.5, [single]($x + 9.5), [single]20.5)
        $g.DrawLine($pen, [single]($x + 9.5), [single]11.5, [single]($x + 0.5), [single]20.5)
    }
    finally { $g.SmoothingMode = $oldMode; $pen.Dispose() }
}

function New-ChromeForm {
    param([int]$Width = 760, [int]$Height = 620)
    $form = New-Object System.Windows.Forms.Form
    $form.Text            = 'Service Restorer'
    $form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
    $form.StartPosition   = [System.Windows.Forms.FormStartPosition]::CenterScreen
    $form.AutoScaleMode   = [System.Windows.Forms.AutoScaleMode]::None
    $form.ClientSize      = New-Object System.Drawing.Size(($Width + 2), ($Height + 2))
    $form.BackColor       = Get-Color $CLR.WindowBd
    $form.Font            = $App.UI.Fonts.Base
    $form.KeyPreview      = $true
    try { $form.Icon = [System.Drawing.Icon]::FromHandle($App.UI.Images.Logo36.GetHicon()) } catch { }
    return $form
}

function New-Backdrop {
    param($Owner)
    $w = $Owner.ClientSize.Width; $h = $Owner.ClientSize.Height
    $bitmap = New-Object System.Drawing.Bitmap($w, $h)
    $Owner.DrawToBitmap($bitmap, (New-Object System.Drawing.Rectangle(0, 0, $w, $h)))
    $g = [System.Drawing.Graphics]::FromImage($bitmap)
    try {
        $shade = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(179, 10, 11, 12))
        try { $g.FillRectangle($shade, 0, 0, $w, $h) } finally { $shade.Dispose() }
    }
    finally { $g.Dispose() }
    return $bitmap
}

function New-ModalHost {
    param($Owner, [string]$Title, [string]$Text, [string]$Note, [int]$Width = 420)
    $fonts = $App.UI.Fonts
    $inner = $Width - 2 - 44
    $body = 20 + (Split-TextLines $Title $fonts.ModalTitle $inner).Count * 20.6 + 9 + (Split-TextLines $Text $fonts.ModalText $inner).Count * 20.8
    if ($Note) { $body += 7 + (Split-TextLines $Note $fonts.ModalNote $inner).Count * 18 }
    $body = [int][Math]::Ceiling($body + 18)
    $height = 2 + $body + 62

    if ($Owner) { $canvas = New-Backdrop -Owner $Owner }
    else { $canvas = New-Object System.Drawing.Bitmap($Width, $height) }
    $cx = [int](($canvas.Width - $Width) / 2)
    $cy = [int](($canvas.Height - $height) / 2)

    $g = [System.Drawing.Graphics]::FromImage($canvas)
    try {
        if ($Owner) {
            for ($k = 14; $k -ge 1; $k--) {
                $spread = $k * 1.8
                $shadow = [System.Drawing.Color]::FromArgb(9, 0, 0, 0)
                Invoke-FillRounded -Graphics $g -X ($cx - $spread) -Y ($cy + 16 - $spread) -W ($Width + $spread * 2) -H ($height + $spread * 2) -R (6 + $spread) -Fill $shadow
            }
        }
        Invoke-FillRounded -Graphics $g -X $cx -Y $cy -W $Width -H $height -R 6 -Fill $CLR.Bg
        Invoke-FillRounded -Graphics $g -X $cx -Y $cy -W $Width -H (1 + $body) -R 6 -Fill $CLR.Panel -TopOnly
        Invoke-FillRect -Graphics $g -Color $CLR.Border2 -X ($cx + 1) -Y ($cy + 1 + $body) -W ($Width - 2) -H 1
        Invoke-FillRounded -Graphics $g -X $cx -Y $cy -W $Width -H $height -R 6 -Border $CLR.ModalBd
    }
    finally { $g.Dispose() }

    $form = New-Object System.Windows.Forms.Form
    $form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
    $form.ShowInTaskbar   = $false
    $form.AutoScaleMode   = [System.Windows.Forms.AutoScaleMode]::None
    $form.BackColor       = Get-Color $CLR.WindowBd
    $form.ClientSize      = New-Object System.Drawing.Size($canvas.Width, $canvas.Height)
    $form.BackgroundImage = $canvas
    $form.BackgroundImageLayout = [System.Windows.Forms.ImageLayout]::None
    $form.Font            = $fonts.Base
    Enable-DoubleBuffer $form
    if ($Owner) {
        $form.StartPosition = [System.Windows.Forms.FormStartPosition]::Manual
        $form.Location = $Owner.PointToScreen([System.Drawing.Point]::Empty)
    }
    else { $form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen }

    $content = New-Object System.Windows.Forms.Panel
    $content.SetBounds(($cx + 1), ($cy + 6), ($Width - 2), ($body - 5))
    $content.BackColor = Get-Color $CLR.Panel
    Enable-DoubleBuffer $content
    $content.Tag = @{ Title = $Title; Text = $Text; Note = $Note }
    $content.Add_Paint({
        param($s, $e)
        $t = $s.Tag; $f = $App.UI.Fonts; $g = $e.Graphics
        $w = $s.Width - 44
        $y = 15
        $lines = Split-TextLines $t.Title $f.ModalTitle $w
        Invoke-DrawLines -Graphics $g -Lines $lines -Font $f.ModalTitle -Color $CLR.Text -X 22 -Top $y -LineHeight 20.6
        $y += $lines.Count * 20.6 + 9
        $lines = Split-TextLines $t.Text $f.ModalText $w
        Invoke-DrawLines -Graphics $g -Lines $lines -Font $f.ModalText -Color $CLR.ModalText -X 22 -Top $y -LineHeight 20.8
        $y += $lines.Count * 20.8
        if ($t.Note) {
            $lines = Split-TextLines $t.Note $f.ModalNote $w
            Invoke-DrawLines -Graphics $g -Lines $lines -Font $f.ModalNote -Color $CLR.Muted2 -X 22 -Top ($y + 7) -LineHeight 18
        }
    })
    $form.Controls.Add($content)

    return @{
        Form         = $form
        Canvas       = $canvas
        Content      = $content
        ButtonsRight = $cx + $Width - 1 - 22
        ButtonsTop   = $cy + 1 + $body + 1 + 13
    }
}

function Show-DarkDialog {
    param(
        [string]$Title,
        [string]$Text,
        [string]$Note = '',
        [string]$PrimaryText = 'ОК',
        [string]$SecondaryText = '',
        $Owner = $null,
        [int]$Width = 420
    )
    $fonts  = $App.UI.Fonts
    $result = @{ Value = 'secondary' }
    $modal  = New-ModalHost -Owner $Owner -Title $Title -Text $Text -Note $Note -Width $Width
    $dialog = $modal.Form
    $right  = $modal.ButtonsRight

    $btnPrimary = New-UiButton -Text $PrimaryText -Kind 'primary' -Font $fonts.ModalBtnMain -PadX 17
    $right -= $btnPrimary.Width
    $btnPrimary.Location = New-Object System.Drawing.Point($right, $modal.ButtonsTop)
    $btnPrimary.Add_Click({ $result.Value = 'primary'; $dialog.Close() }.GetNewClosure())
    $dialog.Controls.Add($btnPrimary)
    $dialog.AcceptButton = $btnPrimary
    $dialog.CancelButton = $btnPrimary

    if (-not [string]::IsNullOrWhiteSpace($SecondaryText)) {
        $btnSecondary = New-UiButton -Text $SecondaryText -Font $fonts.Button -PadX 15
        $right -= 8 + $btnSecondary.Width
        $btnSecondary.Location = New-Object System.Drawing.Point($right, $modal.ButtonsTop)
        $btnSecondary.Add_Click({ $result.Value = 'secondary'; $dialog.Close() }.GetNewClosure())
        $dialog.Controls.Add($btnSecondary)
        $dialog.CancelButton = $btnSecondary
    }

    $dialog.Add_Shown({ $btnPrimary.Focus() | Out-Null }.GetNewClosure())
    try {
        if ($Owner) { $dialog.ShowDialog($Owner) | Out-Null } else { $dialog.ShowDialog() | Out-Null }
    }
    finally { $dialog.Dispose(); $modal.Canvas.Dispose() }

    return $result.Value
}

function Show-CountdownWindow {
    param($Owner, [int]$Seconds = 10)
    $fonts = $App.UI.Fonts
    $state = @{ Left = $Seconds; Cancelled = $false }
    $modal = New-ModalHost -Owner $Owner -Title 'Компьютер перезагрузится' `
        -Text "Перезагрузка через $Seconds сек. Сохраните всё важное." `
        -Note 'Отменить можно кнопкой ниже или командой shutdown /a.'
    $dialog  = $modal.Form
    $content = $modal.Content

    $btnCancel = New-UiButton -Text 'Отменить' -Font $fonts.Button -PadX 15
    $btnCancel.Location = New-Object System.Drawing.Point(($modal.ButtonsRight - $btnCancel.Width), $modal.ButtonsTop)
    $dialog.Controls.Add($btnCancel)
    $dialog.CancelButton = $btnCancel

    $timer = New-Object System.Windows.Forms.Timer
    $timer.Interval = 1000

    $btnCancel.Add_Click({
        try { & $SHUTDOWN_EXE /a | Out-Null } catch { }
        $state.Cancelled = $true
        $timer.Stop()
        $dialog.Close()
    }.GetNewClosure())

    $timer.Add_Tick({
        $state.Left = $state.Left - 1
        if ($state.Left -le 0) {
            $timer.Stop()
            $content.Tag.Text = 'Перезагрузка...'
            $content.Invalidate()
            $dialog.Close()
        }
        else {
            $content.Tag.Text = "Перезагрузка через $($state.Left) сек. Сохраните всё важное."
            $content.Invalidate()
        }
    }.GetNewClosure())

    $dialog.Add_Shown({ $timer.Start() }.GetNewClosure())
    $dialog.Add_FormClosed({ $timer.Stop(); $timer.Dispose() }.GetNewClosure())

    try {
        if ($Owner) { $dialog.ShowDialog($Owner) | Out-Null } else { $dialog.ShowDialog() | Out-Null }
    }
    finally { $dialog.Dispose(); $modal.Canvas.Dispose() }

    return $state.Cancelled
}

function Show-NoAdminWindow {
    param(
        [string]$Reason = 'denied',
        [string]$Source = ''
    )
    $fonts   = $App.UI.Fonts
    $form    = New-ChromeForm
    $null    = New-TitleBar -Form $form
    $command = Get-LaunchCommand

    if ($Reason -eq 'nosource') {
        $headText   = 'Запустите командой из README'
        $bodyText   = 'Скрипт запущен другим способом и не может передать себя администратору. Скопируйте команду ниже, нажмите Win+R, наберите cmd и вставьте её туда.'
        $buttonText = 'Скопировать команду'
    }
    elseif ($Reason -eq 'temp') {
        $headText   = 'Не удалось запросить права'
        $bodyText   = 'Windows не дала подготовить файл для запуска от имени администратора. Обычно мешает антивирус или переполненный диск. Попробуйте ещё раз.'
        $buttonText = 'Попробовать снова'
    }
    else {
        $headText   = 'Нужны права администратора'
        $bodyText   = 'Изменять службы Windows может только администратор. Нажмите кнопку ниже и подтвердите запрос Windows. Программа перезапустится и продолжит проверку.'
        $buttonText = 'Перезапустить от имени администратора'
    }

    $bodyLines = Split-TextLines $bodyText $fonts.ModalText 430
    $cmdLines  = @()
    if ($Reason -eq 'nosource') { $cmdLines = Split-TextLines $command $fonts.Code 690 }
    $cmdBlock  = 0
    if ($cmdLines.Count -gt 0) { $cmdBlock = [int](14 + $cmdLines.Count * 17) }

    $button = New-UiButton -Text $buttonText -Kind 'primary' -Font $fonts.ButtonMain -PadX 20 -Height 39

    $blockHeight = 30 + 16 + 25 + 9 + $bodyLines.Count * 20.8 + $cmdBlock + 22 + $button.Height + 13 + 16
    $top = [int]((587 - $blockHeight) / 2)

    $view = New-Object System.Windows.Forms.Panel
    $view.SetBounds(1, 34, 760, 587)
    $view.BackColor = Get-Color $CLR.Bg
    Enable-DoubleBuffer $view
    $view.Tag = @{
        Top          = $top
        Lines        = $bodyLines
        CmdLines     = $cmdLines
        Head         = $headText
        Reason       = $Reason
        ButtonBottom = 0
        Failed       = $false
        Copied       = 0
    }
    $form.Controls.Add($view)

    $buttonTop = [int]($top + 30 + 16 + 25 + 9 + $bodyLines.Count * 20.8 + $cmdBlock + 22)
    $button.Location = New-Object System.Drawing.Point([int](380 - $button.Width / 2), $buttonTop)
    $view.Tag.ButtonBottom = $buttonTop + $button.Height
    $view.Controls.Add($button)

    $view.Add_Paint({
        param($s, $e)
        $t = $s.Tag; $f = $App.UI.Fonts; $g = $e.Graphics
        $top = $t.Top

        $ix = 380 - 15; $iy = $top
        $pen = New-Object System.Drawing.Pen((Get-Color $CLR.Lock), 2.1)
        $oldMode = $g.SmoothingMode
        $path = New-RoundedPath -X ($ix + 5) -Y ($iy + 13.1) -W 20 -H 13.1 -R 1.9
        $shackle = New-Object System.Drawing.Drawing2D.GraphicsPath
        try {
            $pen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
            $pen.EndCap   = [System.Drawing.Drawing2D.LineCap]::Round
            $pen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
            $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
            $g.DrawPath($pen, $path)
            $shackle.AddLine([single]($ix + 10), [single]($iy + 13.1), [single]($ix + 10), [single]($iy + 9.4))
            $shackle.AddArc([single]($ix + 10), [single]($iy + 4.4), [single]10, [single]10, [single]180, [single]180)
            $shackle.AddLine([single]($ix + 20), [single]($iy + 9.4), [single]($ix + 20), [single]($iy + 13.1))
            $g.DrawPath($pen, $shackle)
        }
        finally { $g.SmoothingMode = $oldMode; $pen.Dispose(); $path.Dispose(); $shackle.Dispose() }

        $y = $top + 30 + 16
        Invoke-DrawLine -Graphics $g -Text $t.Head -Font $f.NoAdminTitle -Color $CLR.Text -X 380 -Top $y -LineHeight 25 -Align 'Center'
        $y += 25 + 9
        Invoke-DrawLines -Graphics $g -Lines $t.Lines -Font $f.ModalText -Color $CLR.ModalText -X 380 -Top $y -LineHeight 20.8 -Align 'Center'

        if ($t.CmdLines.Count -gt 0) {
            $y += [int]($t.Lines.Count * 20.8) + 14
            Invoke-DrawLines -Graphics $g -Lines $t.CmdLines -Font $f.Code -Color $CLR.Text3 -X 380 -Top $y -LineHeight 17 -Align 'Center'
        }

        $y = $t.ButtonBottom + 13
        if ($t.Failed) {
            $lines = Split-TextLines 'Windows не выдала права. Без них службы не включить: нажмите «Да» в окне контроля учётных записей.' $f.ModalNote 430
            Invoke-DrawLines -Graphics $g -Lines $lines -Font $f.ModalNote -Color $CLR.RedText -X 380 -Top $y -LineHeight 18 -Align 'Center'
        }
        elseif ($t.Copied -eq 1) {
            Invoke-DrawLine -Graphics $g -Text 'Команда скопирована, вставьте её в cmd' -Font $f.ModalNote -Color $CLR.GreenText -X 380 -Top $y -LineHeight 18 -Align 'Center'
        }
        elseif ($t.Copied -eq -1) {
            Invoke-DrawLine -Graphics $g -Text 'Буфер обмена занят другой программой, попробуйте ещё раз' -Font $f.ModalNote -Color $CLR.RedText -X 380 -Top $y -LineHeight 18 -Align 'Center'
        }
        elseif ($t.Reason -eq 'denied') {
            Invoke-DrawLine -Graphics $g -Text 'Код: ERROR_ACCESS_DENIED (5)' -Font $f.Code -Color $CLR.Muted2 -X 380 -Top $y -LineHeight 16 -Align 'Center'
        }
    })

    $button.Add_Click({
        if ($Reason -eq 'nosource') {
            try {
                [System.Windows.Forms.Clipboard]::SetText($command)
                $view.Tag.Copied = 1
            }
            catch { $view.Tag.Copied = -1 }
            $view.Invalidate()
            return
        }

        if ((Invoke-Elevate -Source $Source) -eq 'started') { $form.Close() }
        else { $view.Tag.Failed = $true; $view.Invalidate() }
    }.GetNewClosure())

    try { $form.ShowDialog() | Out-Null } finally { $form.Dispose() }
}

function Set-StatusText {
    param([string]$Text)
    if ($App.UI.StatusLeft) { $App.UI.StatusLeft.Text = $Text }
    if ($App.UI.Status) { $App.UI.Status.Refresh() }
}

function Get-ServiceWord {
    param([int]$Count)
    $tens = $Count % 100; $ones = $Count % 10
    if ($tens -ge 11 -and $tens -le 14) { return 'служб' }
    if ($ones -eq 1) { return 'служба' }
    if ($ones -ge 2 -and $ones -le 4) { return 'службы' }
    return 'служб'
}

function Update-Summary {
    $fonts    = $App.UI.Fonts
    $total    = @($App.States).Count
    $problems = @($App.States | Where-Object { $_.IsProblem })
    $disabled = @($App.States | Where-Object { $_.ProblemKind -eq 'Startup' })
    $stopped  = @($App.States | Where-Object { $_.ProblemKind -eq 'Stopped' })
    $missing  = @($App.States | Where-Object { -not $_.Exists })
    $starting = @($App.States | Where-Object { $_.Starting })
    $word     = Get-ServiceWord $total

    if ($problems.Count -eq 0 -and $App.NeedReboot) {
        $data = @{
            Color     = $CLR.Amber
            Title     = 'Нужна перезагрузка'
            Text      = 'Службы включены, но часть изменений применится только после перезагрузки компьютера.'
            Breakdown = ''
        }
        Set-StatusText "Проверено $total ${word}, нужна перезагрузка"
    }
    elseif ($problems.Count -eq 0 -and $starting.Count -gt 0) {
        $data = @{
            Color     = $CLR.Amber
            Title     = "Ещё запускаются службы: $($starting.Count)"
            Text      = 'После включения компьютера Windows запускает часть служб с задержкой, это нормально. Подождите пару минут и нажмите «Обновить».'
            Breakdown = ''
        }
        Set-StatusText "Проверено $total ${word}, ещё запускаются: $($starting.Count)"
    }
    elseif ($problems.Count -eq 0) {
        $data = @{
            Color     = $CLR.Green
            Title     = "Все службы работают: $($total - $missing.Count) из $total"
            Text      = 'Все службы из списка включены, чинить нечего.'
            Breakdown = ''
        }
        Set-StatusText "Проверено $total $word, все работают"
    }
    else {
        $color = $CLR.Amber
        if ($disabled.Count -gt 0) { $color = $CLR.Red }
        $data = @{
            Color     = $color
            Title     = "Не работает служб: $($problems.Count) из $total"
            Text      = 'Пока эти службы выключены, Windows не ведёт часть журналов, а некоторые её функции не работают. Отметьте нужные и нажмите кнопку внизу.'
            Breakdown = "С неправильным типом запуска: $($disabled.Count), сами они не запустятся. Просто остановлено: $($stopped.Count)."
        }
        Set-StatusText "Проверено $total ${word}: отключено $($disabled.Count), остановлено $($stopped.Count)"
    }

    if ($missing.Count -gt 0) {
        $tail = "Нет в этой сборке Windows: $($missing.Count), это не ошибка."
        if ($data.Breakdown) { $data.Breakdown = $data.Breakdown + ' ' + $tail } else { $data.Breakdown = $tail }
    }

    $width = 728 - 2 - 30 - 18
    $data.TextLines  = Split-TextLines $data.Text $fonts.SummaryText $width
    $data.BreakLines = $null
    if ($data.Breakdown) { $data.BreakLines = Split-TextLines $data.Breakdown $fonts.SummaryHint $width }
    $height = 1 + 13 + 24 + 6 + $data.TextLines.Count * 18.75
    if ($data.BreakLines) { $height += 5 + $data.BreakLines.Count * 16.7 }
    $data.Height = [int][Math]::Ceiling($height + 13 + 1)

    $App.UI.SummaryData = $data
    Update-Layout
    $App.UI.Summary.Invalidate()
}

function Update-Layout {
    $ui = $App.UI
    if (-not $ui.GridHost) { return }
    $summaryHeight = 118
    if ($ui.SummaryData) { $summaryHeight = $ui.SummaryData.Height }
    $cardHeight = $summaryHeight
    if ($App.Running) { $cardHeight = 88 }

    $ui.Summary.SetBounds(16, 75, 728, $summaryHeight)
    $ui.Progress.SetBounds(16, 75, 728, 88)
    $sectionTop = 75 + $cardHeight
    $ui.Section.SetBounds(0, $sectionTop, 760, 36)

    $gridTop    = $sectionTop + 36
    $gridHeight = $ui.FooterTop - $gridTop
    $ui.GridHost.SetBounds(16, $gridTop, 728, $gridHeight)
    $ui.Grid.SetBounds(1, 1, 716, ($gridHeight - 2))
    $ui.Scroll.SetBounds(717, 30, 10, ($gridHeight - 31))
    $ui.GridHost.Invalidate()
    $ui.Scroll.Invalidate()
}

function Update-FooterLayout {
    $ui = $App.UI
    $x = 744 - $ui.BtnFix.Width
    $ui.BtnFix.Location = New-Object System.Drawing.Point($x, 12)
    $x -= 8 + $ui.BtnReport.Width
    $ui.BtnReport.Location = New-Object System.Drawing.Point($x, 13)
    $x -= 8 + $ui.BtnRefresh.Width
    $ui.BtnRefresh.Location = New-Object System.Drawing.Point($x, 13)
}

function Set-SelectAll {
    param([bool]$Checked, [bool]$Available)
    $box = $App.UI.SelectAll
    $box.Tag.Checked   = $Checked
    $box.Tag.Available = $Available
    if ($Available -and -not $App.Running) { $box.Cursor = [System.Windows.Forms.Cursors]::Hand }
    else { $box.Cursor = [System.Windows.Forms.Cursors]::Default }
    $box.Invalidate()
}

function Update-Selection {
    $grid    = $App.UI.Grid
    $fixable = 0
    $checked = 0
    foreach ($row in $grid.Rows) {
        $st = $row.Tag
        if ($st -and $st.CanFix) {
            $fixable++
            if ([bool]$row.Cells[0].Value) { $checked++ }
        }
    }

    Set-ButtonState -Button $App.UI.BtnFix -Enabled (($checked -gt 0) -and (-not $App.Running))

    if ($fixable -eq 0) {
        $count = @($App.States).Count
        $App.UI.SectionHint = "$count $(Get-ServiceWord $count)"
    }
    else { $App.UI.SectionHint = "Выбрано $checked из $fixable" }
    $App.UI.Section.Invalidate()

    Set-SelectAll -Checked (($fixable -gt 0) -and ($checked -eq $fixable)) -Available ($fixable -gt 0)
}

function Update-View {
    $grid = $App.UI.Grid
    $App.Populating = $true
    try {
        $grid.Rows.Clear()

        $sorted = $App.States | Sort-Object -Property `
            @{ Expression = {
                    $item = $_
                    if ($item.ProblemKind -eq 'Startup') { 0 }
                    elseif ($item.ProblemKind -eq 'Stopped') { 1 }
                    elseif ($item.Starting -or $item.PendingReboot) { 2 }
                    elseif ($item.Exists) { 3 }
                    else { 4 }
                } },
            @{ Expression = { $_.DisplayName } }

        foreach ($st in $sorted) {
            $statusText  = 'Не найдена'
            $startupText = '—'
            if ($st.Exists) {
                $statusText  = Get-StatusRu $st.CurrentStatus
                $startupText = Get-StartupRu $st.CurrentStartup
            }
            $index = $grid.Rows.Add(@([bool]$st.CheckDefault, $st.DisplayName, $statusText, $startupText, $st.Description))
            $row = $grid.Rows[$index]
            $row.Tag = $st
            $row.Height = 43
            $row.Cells[0].ReadOnly = (-not $st.CanFix)
        }
    }
    finally { $App.Populating = $false }

    $grid.ClearSelection()
    try { $grid.CurrentCell = $null } catch { }
    if ($grid.RowCount -gt 0) { try { $grid.FirstDisplayedScrollingRowIndex = 0 } catch { } }
    Update-Summary
    Update-Selection
    $App.UI.Scroll.Invalidate()
}

function Invoke-Scan {
    Set-StatusText 'Проверяю службы Windows...'
    [System.Windows.Forms.Application]::DoEvents()
    $App.States = Get-AllServiceStates
    Update-View
}

function Invoke-Reboot {
    param($Owner)

    $code    = 0
    $failure = ''
    try {
        & $SHUTDOWN_EXE /r /t 10 /c 'Service Restorer' | Out-Null
        $code = $LASTEXITCODE
    }
    catch {
        $code    = -1
        $failure = Get-ShortError $_
    }

    if ($code -ne 0) {
        $explanation = "Windows не приняла команду перезагрузки (код $code)."
        # 1190: перезагрузку уже запланировал кто-то другой. Чужую не отменяем.
        if ($code -eq 1190) {
            $explanation = 'Перезагрузка уже запланирована другой программой. Утилита чужие команды не отменяет: дождитесь её или отмените сами.'
        }
        elseif ($code -eq -1) {
            $explanation = "Не удалось выполнить команду перезагрузки: $failure"
        }
        Show-DarkDialog -Owner $Owner -Title 'Не получилось перезагрузить' `
            -Text $explanation `
            -Note 'Перезагрузите компьютер вручную, иначе часть изменений не применится.' `
            -PrimaryText 'Понятно' | Out-Null
        return
    }

    $cancelled = Show-CountdownWindow -Owner $Owner -Seconds 10
    if ($cancelled) { Set-StatusText 'Перезагрузка отменена. Изменения применятся после следующей перезагрузки' }
    else { Set-StatusText 'Перезагрузка компьютера' }
}

function Set-Spinner {
    param([bool]$On)
    $timer = $App.UI.SpinTimer
    if (-not $timer) { return }
    if ($On) { $timer.Start() } else { $timer.Stop() }
}

function Invoke-FixSelected {
    $grid  = $App.UI.Grid
    $queue = @()
    foreach ($row in $grid.Rows) {
        $st = $row.Tag
        if ($st -and $st.CanFix -and [bool]$row.Cells[0].Value) { $queue += $st }
    }
    if ($queue.Count -eq 0) { return }

    $App.Running  = $true
    $App.Fixed    = 0
    $App.Failed   = 0
    $App.Errors   = @()
    $App.Notes    = @()
    $App.Progress.Total = $queue.Count
    $App.Progress.Index = 0
    $App.Progress.Line  = ''
    $hadError = @{}

    $App.UI.Summary.Visible  = $false
    $App.UI.Progress.Visible = $true
    Update-Layout
    $grid.Enabled = $false
    Set-ButtonState -Button $App.UI.BtnFix     -Enabled $false
    Set-ButtonState -Button $App.UI.BtnRefresh -Enabled $false
    Set-ButtonState -Button $App.UI.BtnReport  -Enabled $false
    Set-SelectAll -Checked $App.UI.SelectAll.Tag.Checked -Available $App.UI.SelectAll.Tag.Available
    Set-ButtonText -Button $App.UI.BtnFix -Text 'Включение…'
    Update-FooterLayout
    Set-StatusText 'Включение служб'
    Set-Spinner -On $true

    try {
        $done = 0
        foreach ($st in $queue) {
            $action = 'запуск службы'
            if ($st.ProblemKind -eq 'Startup') {
                $action = "тип запуска «$(Get-StartupRu $st.Target)»"
                if ($st.Kind -eq 'Service') { $action += ', запуск службы' }
            }
            $App.Progress.Index = $done
            $App.Progress.Line  = "$($st.Name): $action"
            $App.UI.Progress.Invalidate()
            $App.UI.Progress.Update()
            [System.Windows.Forms.Application]::DoEvents()

            $result = Invoke-RepairInBackground -State $st

            foreach ($note in $result.Notes) {
                $App.Notes += "$($st.DisplayName) [$($st.Key)]: $note"
            }

            if (-not $result.Success) {
                $hadError[$st.Key] = $true
                foreach ($problem in $result.Errors) {
                    $App.Errors += "$($st.DisplayName) [$($st.Key)]: $problem"
                }
            }
            if ($result.NeedReboot) { $App.NeedReboot = $true }

            $done++
            $App.Progress.Index = $done
            $App.UI.Progress.Invalidate()
            $App.UI.Progress.Update()
            [System.Windows.Forms.Application]::DoEvents()
        }
    }
    finally {
        Set-Spinner -On $false
        $App.Running = $false
        Set-ButtonText -Button $App.UI.BtnFix -Text 'Включить выбранные службы'
        Update-FooterLayout
        $App.UI.Progress.Visible = $false
        $App.UI.Summary.Visible  = $true
        $grid.Enabled = $true
        Set-ButtonState -Button $App.UI.BtnRefresh -Enabled $true
        Set-ButtonState -Button $App.UI.BtnReport  -Enabled $true
    }

    Invoke-Scan

    # Считаем по повторной проверке: твикер мог сразу вернуть всё назад.
    $App.Fixed  = 0
    $App.Failed = 0
    foreach ($st in $queue) {
        $after = $App.States | Where-Object { $_.Key -eq $st.Key } | Select-Object -First 1
        $waiting = ($after -and $after.Starting -and $hadError.ContainsKey($st.Key))
        if ($after -and (-not $after.IsProblem) -and (-not $waiting)) {
            $App.Fixed++
        }
        else {
            $App.Failed++
            if (-not $hadError.ContainsKey($st.Key)) {
                $App.Errors += "$($st.DisplayName) [$($st.Key)]: команда выполнена без ошибки, но состояние не изменилось. Проверьте, не возвращает ли настройку твикер из автозагрузки"
            }
        }
    }

    $errorText = ''
    if ($App.Errors.Count -gt 0) {
        $shown = @($App.Errors | Select-Object -First 3 | ForEach-Object { Get-ShortError $_ 120 })
        $errorText = $shown -join "`r`n"
        if ($App.Errors.Count -gt 3) {
            $errorText += "`r`n… и ещё $($App.Errors.Count - 3). Полный список в отчёте."
        }
    }

    if ($App.Fixed -gt 0 -and -not $App.NeedReboot) {
        Set-StatusText "Включено служб: $($App.Fixed). Перезагрузка не нужна"
        $note = ''
        if ($errorText) { $note = "Не удалось включить: $($App.Failed)." + "`r`n" + $errorText }
        Show-DarkDialog -Owner $App.UI.Form `
            -Title 'Службы включены' `
            -Text 'Службы запущены и уже работают. Перезагрузка не нужна.' `
            -Note $note -PrimaryText 'Понятно' | Out-Null
    }
    elseif ($App.Fixed -gt 0) {
        Set-StatusText "Включено служб: $($App.Fixed). Требуется перезагрузка"
        $note = 'До перезагрузки службы считаются отключёнными.'
        if ($errorText) { $note = "Не удалось включить: $($App.Failed)." + "`r`n" + $errorText }

        $answer = Show-DarkDialog -Owner $App.UI.Form `
            -Title 'Службы включены' `
            -Text 'Изменения применятся после перезагрузки компьютера. Перезагрузить сейчас?' `
            -Note $note `
            -PrimaryText 'Перезагрузить' -SecondaryText 'Позже'

        if ($answer -eq 'primary') { Invoke-Reboot -Owner $App.UI.Form }
        else { Set-StatusText 'Перезагрузка отложена. Изменения применятся после неё' }
    }
    else {
        Set-StatusText "Не удалось включить службы. Ошибок: $($App.Failed)"
        Show-DarkDialog -Owner $App.UI.Form `
            -Title 'Не удалось включить службы' `
            -Text 'Windows отказала в изменении. Обычно это значит, что права администратора отозваны политикой или служба заблокирована сторонней программой.' `
            -Note $errorText -PrimaryText 'Понятно' | Out-Null
    }
}

function Invoke-SaveReport {
    try {
        $path = Export-Report
        Set-StatusText "Отчёт сохранён: $path"
        Show-DarkDialog -Owner $App.UI.Form -Title 'Отчёт сохранён' `
            -Text 'В нём состояние служб до и после. Ещё там есть имя компьютера и учётной записи, учитывайте это, если будете кому-то его отправлять.' `
            -Note $path -PrimaryText 'Понятно' | Out-Null
    }
    catch {
        Show-DarkDialog -Owner $App.UI.Form -Title 'Не удалось сохранить отчёт' `
            -Text (Get-ShortError $_) -PrimaryText 'Понятно' | Out-Null
    }
}

function Get-ScrollMetrics {
    $grid  = $App.UI.Grid
    $track = $App.UI.Scroll.Height
    $rows  = $grid.RowCount
    $visible = [Math]::Max(1, $grid.DisplayedRowCount($false))
    if ($rows -le $visible) { return @{ Track = $track; Size = 0; Top = 0; MaxFirst = 0; Visible = $visible } }
    $maxFirst = $rows - $visible
    $size  = [Math]::Max(24, [int]($track * $visible / $rows))
    $first = [Math]::Max(0, $grid.FirstDisplayedScrollingRowIndex)
    $top   = [int](($track - $size) * [Math]::Min($first, $maxFirst) / $maxFirst)
    return @{ Track = $track; Size = $size; Top = $top; MaxFirst = $maxFirst; Visible = $visible }
}

function Set-FirstRow {
    param([int]$Index)
    $grid = $App.UI.Grid
    if ($grid.RowCount -le 0) { return }
    $maxFirst = [Math]::Max(0, $grid.RowCount - [Math]::Max(1, $grid.DisplayedRowCount($false)))
    $Index = [Math]::Min($maxFirst, [Math]::Max(0, $Index))
    if ($grid.FirstDisplayedScrollingRowIndex -ne $Index) {
        try { $grid.FirstDisplayedScrollingRowIndex = $Index } catch { }
    }
    $App.UI.Scroll.Invalidate()
}

function Show-MainWindow {
    $App.UI.Fonts  = New-AppFonts
    $App.UI.Images = New-AppImages
    $fonts = $App.UI.Fonts

    $form = New-ChromeForm
    $App.UI.Form = $form
    $null = New-TitleBar -Form $form

    $content = New-Object System.Windows.Forms.Panel
    $content.SetBounds(1, 34, 760, 587)
    $content.BackColor = Get-Color $CLR.Bg
    $form.Controls.Add($content)
    $App.UI.FooterTop = 502

    $header = New-Object System.Windows.Forms.Panel
    $header.SetBounds(0, 0, 760, 63)
    $header.BackColor = Get-Color $CLR.Bg
    Enable-DoubleBuffer $header
    $header.Add_Paint({
        param($s, $e)
        $g = $e.Graphics; $f = $App.UI.Fonts
        Invoke-DrawImage -Graphics $g -Image $App.UI.Images.Logo36 -X 16 -Y 13
        Invoke-DrawLine -Graphics $g -Text 'Service Restorer' -Font $f.Header -Color $CLR.Text -X 63 -Top 11 -LineHeight 20.6

        Invoke-FillRect -Graphics $g -Color $CLR.Border2 -X 0 -Y 62 -W 760 -H 1
    })
    $content.Controls.Add($header)

    # Через explorer.exe, чтобы браузер не открылся с правами администратора.
    $link = New-Object System.Windows.Forms.Panel
    $link.SetBounds(63, 35, ((Get-TextWidth 'Исходный код на GitHub' $fonts.Link) + 2), 16)
    $link.BackColor = Get-Color $CLR.Bg
    $link.Cursor = [System.Windows.Forms.Cursors]::Hand
    Enable-DoubleBuffer $link
    $link.Tag = @{ Hover = $false }
    $link.Add_Paint({
        param($s, $e)
        $color = $CLR.Muted
        if ($s.Tag.Hover) { $color = $CLR.Text2 }
        Invoke-DrawLine -Graphics $e.Graphics -Text 'Исходный код на GitHub' -Font $App.UI.Fonts.Link -Color $color -X 0 -Top 0 -LineHeight 16
    })
    $link.Add_MouseEnter({ param($s, $e) $s.Tag.Hover = $true; $s.Invalidate() })
    $link.Add_MouseLeave({ param($s, $e) $s.Tag.Hover = $false; $s.Invalidate() })
    $link.Add_Click({
        try { Start-Process -FilePath 'explorer.exe' -ArgumentList $REPO_URL }
        catch { }
    })
    $header.Controls.Add($link)

    $summary = New-Object System.Windows.Forms.Panel
    $summary.BackColor = Get-Color $CLR.Bg
    Enable-DoubleBuffer $summary
    $summary.Add_Paint({
        param($s, $e)
        $d = $App.UI.SummaryData
        if (-not $d) { return }
        $g = $e.Graphics; $f = $App.UI.Fonts
        Invoke-FillRounded -Graphics $g -X 0 -Y 0 -W $s.Width -H $s.Height -R 5 -Fill $CLR.Panel -Border $CLR.Border
        Invoke-DrawDot -Graphics $g -Color $d.Color -X 16 -Y 21.5 -Size 9
        Invoke-DrawLine -Graphics $g -Text $d.Title -Font $f.SummaryTitle -Color $CLR.Text -X 34 -Top 14 -LineHeight 24
        Invoke-DrawLines -Graphics $g -Lines $d.TextLines -Font $f.SummaryText -Color $CLR.ModalText -X 34 -Top 44 -LineHeight 18.75
        if ($d.BreakLines) {
            $y = 44 + $d.TextLines.Count * 18.75 + 5
            Invoke-DrawLines -Graphics $g -Lines $d.BreakLines -Font $f.SummaryHint -Color $CLR.Muted3 -X 34 -Top $y -LineHeight 16.7
        }
    })
    $content.Controls.Add($summary)
    $App.UI.Summary = $summary

    $progress = New-Object System.Windows.Forms.Panel
    $progress.BackColor = Get-Color $CLR.Bg
    $progress.Visible = $false
    Enable-DoubleBuffer $progress
    $progress.Add_Paint({
        param($s, $e)
        $g = $e.Graphics; $f = $App.UI.Fonts; $p = $App.Progress
        Invoke-FillRounded -Graphics $g -X 0 -Y 0 -W $s.Width -H $s.Height -R 5 -Fill $CLR.Panel -Border $CLR.Border

        $pen = New-Object System.Drawing.Pen((Get-Color $CLR.Spinner), 1.5)
        $oldMode = $g.SmoothingMode
        try {
            $pen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
            $pen.EndCap   = [System.Drawing.Drawing2D.LineCap]::Round
            $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
            $g.DrawArc($pen, [single]17.6, [single]18.6, [single]9.75, [single]9.75, [single]$App.UI.SpinAngle, [single]270)
        }
        finally { $g.SmoothingMode = $oldMode; $pen.Dispose() }

        Invoke-DrawLine -Graphics $g -Text 'Включение служб' -Font $f.ProgressTop -Color $CLR.Text -X 38 -Top 14 -LineHeight 19
        Invoke-DrawLine -Graphics $g -Text "$($p.Index) / $($p.Total)" -Font $f.Counter -Color $CLR.Muted -X 712 -Top 14 -LineHeight 19 -Align 'Right'
        Invoke-FillRounded -Graphics $g -X 16 -Y 45 -W 696 -H 4 -R 2 -Fill $CLR.Chrome
        if ($p.Total -gt 0 -and $p.Index -gt 0) {
            $done = [Math]::Max(4, 696 * $p.Index / $p.Total)
            Invoke-FillRounded -Graphics $g -X 16 -Y 45 -W $done -H 4 -R 2 -Fill $CLR.Accent
        }
        Invoke-DrawLine -Graphics $g -Text $p.Line -Font $f.MonoLine -Color $CLR.ModalText -X 16 -Top 58 -LineHeight 16 -MaxWidth 696
    })
    $content.Controls.Add($progress)
    $App.UI.Progress = $progress

    $spin = New-Object System.Windows.Forms.Timer
    $spin.Interval = 50
    $spin.Add_Tick({
        $App.UI.SpinAngle = ($App.UI.SpinAngle + 24) % 360
        $App.UI.Progress.Invalidate((New-Object System.Drawing.Rectangle(14, 16, 18, 18)))
    })
    $App.UI.SpinTimer = $spin
    $App.UI.SpinAngle = 0

    $section = New-Object System.Windows.Forms.Panel
    $section.BackColor = Get-Color $CLR.Bg
    Enable-DoubleBuffer $section
    $section.Add_Paint({
        param($s, $e)
        $f = $App.UI.Fonts
        Invoke-DrawSpaced -Graphics $e.Graphics -Text 'СЛУЖБЫ WINDOWS' -Font $f.Section -Color $CLR.Muted2 -X 18 -Top 14 -LineHeight 15 -Spacing 1
        Invoke-DrawLine -Graphics $e.Graphics -Text $App.UI.SectionHint -Font $f.Hint -Color $CLR.Muted2 -X 742 -Top 14 -LineHeight 15 -Align 'Right'
    })
    $content.Controls.Add($section)
    $App.UI.Section = $section
    $App.UI.SectionHint = ''

    $gridHost = New-Object System.Windows.Forms.Panel
    $gridHost.BackColor = Get-Color $CLR.Bg
    Enable-DoubleBuffer $gridHost
    $gridHost.Add_Paint({
        param($s, $e)
        $g = $e.Graphics
        Invoke-FillRounded -Graphics $g -X 0 -Y 0 -W $s.Width -H $s.Height -R 5 -Fill $CLR.Panel -TopOnly
        $path = New-RoundedPath -X 0.5 -Y 0.5 -W ($s.Width - 1) -H ($s.Height - 1) -R 5 -TopOnly
        $saved = $g.Save()
        try {
            $g.SetClip($path)
            Invoke-FillRect -Graphics $g -Color $CLR.PanelHead -X 717 -Y 1 -W 10 -H 28
            Invoke-FillRect -Graphics $g -Color $CLR.Border -X 717 -Y 29 -W 10 -H 1
        }
        finally { $g.Restore($saved); $path.Dispose() }
        Invoke-FillRounded -Graphics $g -X 0 -Y 0 -W $s.Width -H $s.Height -R 5 -Border $CLR.Border -TopOnly
    })
    $content.Controls.Add($gridHost)
    $App.UI.GridHost = $gridHost

    $grid = New-Object System.Windows.Forms.DataGridView
    $grid.BackgroundColor            = Get-Color $CLR.Panel
    $grid.GridColor                  = Get-Color $CLR.Line
    $grid.BorderStyle                = [System.Windows.Forms.BorderStyle]::None
    $grid.CellBorderStyle            = [System.Windows.Forms.DataGridViewCellBorderStyle]::None
    $grid.ColumnHeadersBorderStyle   = [System.Windows.Forms.DataGridViewHeaderBorderStyle]::None
    $grid.EnableHeadersVisualStyles  = $false
    $grid.ColumnHeadersHeightSizeMode= [System.Windows.Forms.DataGridViewColumnHeadersHeightSizeMode]::DisableResizing
    $grid.ColumnHeadersHeight        = 29
    $grid.RowTemplate.Height         = 43
    $grid.AllowUserToAddRows         = $false
    $grid.AllowUserToDeleteRows      = $false
    $grid.AllowUserToResizeRows      = $false
    $grid.AllowUserToResizeColumns   = $false
    $grid.AllowUserToOrderColumns    = $false
    $grid.RowHeadersVisible          = $false
    $grid.SelectionMode              = [System.Windows.Forms.DataGridViewSelectionMode]::FullRowSelect
    $grid.MultiSelect                = $false
    $grid.ScrollBars                 = [System.Windows.Forms.ScrollBars]::None
    $grid.ShowCellToolTips           = $false
    $grid.TabStop                    = $true

    $grid.DefaultCellStyle.BackColor          = Get-Color $CLR.Panel
    $grid.DefaultCellStyle.ForeColor          = Get-Color $CLR.Text2
    $grid.DefaultCellStyle.SelectionBackColor = Get-Color $CLR.Panel
    $grid.DefaultCellStyle.SelectionForeColor = Get-Color $CLR.Text2
    $grid.DefaultCellStyle.Font               = $fonts.RowText
    $grid.RowsDefaultCellStyle.BackColor      = Get-Color $CLR.Panel
    $grid.ColumnHeadersDefaultCellStyle.BackColor          = Get-Color $CLR.PanelHead
    $grid.ColumnHeadersDefaultCellStyle.ForeColor          = Get-Color $CLR.Head
    $grid.ColumnHeadersDefaultCellStyle.SelectionBackColor = Get-Color $CLR.PanelHead
    $grid.ColumnHeadersDefaultCellStyle.SelectionForeColor = Get-Color $CLR.Head
    $grid.ColumnHeadersDefaultCellStyle.Font               = $fonts.GridHead
    Enable-DoubleBuffer $grid

    $columns = @(
        @{ Type = 'Check'; Name = 'Select';      Header = '';            Width = 38 }
        @{ Type = 'Text';  Name = 'Service';     Header = 'Служба';      Width = 202 }
        @{ Type = 'Text';  Name = 'State';       Header = 'Состояние';   Width = 96 }
        @{ Type = 'Text';  Name = 'Startup';     Header = 'Тип запуска'; Width = 112 }
        @{ Type = 'Text';  Name = 'Description'; Header = 'Что делает';  Width = 0 }
    )
    foreach ($c in $columns) {
        if ($c.Type -eq 'Check') { $col = New-Object System.Windows.Forms.DataGridViewCheckBoxColumn }
        else { $col = New-Object System.Windows.Forms.DataGridViewTextBoxColumn; $col.ReadOnly = $true }
        $col.Name       = $c.Name
        $col.HeaderText = $c.Header
        $col.SortMode   = [System.Windows.Forms.DataGridViewColumnSortMode]::NotSortable
        $col.Resizable  = [System.Windows.Forms.DataGridViewTriState]::False
        if ($c.Width -gt 0) { $col.Width = $c.Width }
        else { $col.AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill }
        $grid.Columns.Add($col) | Out-Null
    }
    $gridHost.Controls.Add($grid)
    $App.UI.Grid = $grid

    $grid.Add_CellPainting({
        param($s, $e)
        if ($e.ColumnIndex -lt 0) { return }
        $g = $e.Graphics; $f = $App.UI.Fonts; $b = $e.CellBounds

        if ($e.RowIndex -lt 0) {
            Invoke-FillRect -Graphics $g -Color $CLR.PanelHead -X $b.X -Y $b.Y -W $b.Width -H $b.Height
            Invoke-FillRect -Graphics $g -Color $CLR.Border -X $b.X -Y ($b.Bottom - 1) -W $b.Width -H 1
            if ($e.ColumnIndex -eq 0) {
                $corner = New-RoundedPath -X -0.5 -Y -0.5 -W 727 -H 200 -R 5 -TopOnly
                $area = New-Object System.Drawing.Region((New-Object System.Drawing.Rectangle(0, 0, 6, 6)))
                $brush = New-Object System.Drawing.SolidBrush((Get-Color $CLR.Bg))
                $pen = New-Object System.Drawing.Pen((Get-Color $CLR.Border))
                $saved = $g.Save()
                try {
                    $area.Exclude($corner)
                    $g.FillRegion($brush, $area)
                    $g.SetClip((New-Object System.Drawing.Rectangle(0, 0, 6, 6)))
                    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
                    $g.DrawPath($pen, $corner)
                }
                finally { $g.Restore($saved); $corner.Dispose(); $area.Dispose(); $brush.Dispose(); $pen.Dispose() }
            }
            $headerText = [string]$e.FormattedValue
            if ($headerText) {
                Invoke-DrawLine -Graphics $g -Text $headerText.ToUpper() -Font $f.GridHead -Color $CLR.Head -X $b.X -Top $b.Y -LineHeight ($b.Height - 1) -MaxWidth ($b.Width - 4)
            }
            $e.Handled = $true
            return
        }

        $row   = $s.Rows[$e.RowIndex]
        $state = $row.Tag
        if (-not $state) { return }

        $back = $CLR.Panel; $mark = ''
        if (-not $state.Exists) { $back = $CLR.RowMissing }
        elseif ($state.ProblemKind -eq 'Startup') { $back = $CLR.RowProblem; $mark = $CLR.Red }
        elseif ($state.ProblemKind -eq 'Stopped') { $back = $CLR.RowWarn;    $mark = $CLR.Amber }
        Invoke-FillRect -Graphics $g -Color $back -X $b.X -Y $b.Y -W $b.Width -H $b.Height
        Invoke-FillRect -Graphics $g -Color $CLR.Line -X $b.X -Y ($b.Bottom - 1) -W $b.Width -H 1

        switch ($e.ColumnIndex) {
            0 {
                if ($mark) { Invoke-FillRect -Graphics $g -Color $mark -X $b.X -Y $b.Y -W 2 -H ($b.Height - 1) }
                $isChecked = $false
                try { $isChecked = [bool]$row.Cells[0].Value } catch { }
                Invoke-DrawCheckBox -Graphics $g -X ($b.X + 13) -Y ($b.Y + 14) -Checked $isChecked -Enabled (-not $row.Cells[0].ReadOnly)
            }
            1 {
                $titleColor = '#C3C7CD'
                if ($state.IsProblem) { $titleColor = $CLR.Text } elseif (-not $state.Exists) { $titleColor = $CLR.Muted2 }
                Invoke-DrawLine -Graphics $g -Text $state.DisplayName -Font $f.RowTitle -Color $titleColor -X $b.X -Top ($b.Y + 5) -LineHeight 17 -MaxWidth ($b.Width - 8)
                Invoke-DrawLine -Graphics $g -Text $state.Key -Font $f.RowId -Color $CLR.Muted2 -X $b.X -Top ($b.Y + 22) -LineHeight 15 -MaxWidth ($b.Width - 8)
            }
            2 {
                $dot = $CLR.Green; $color = $CLR.Muted; $text = 'Не найдена'
                if (-not $state.Exists) { $dot = $CLR.Muted2; $color = $CLR.Muted2 }
                else {
                    $text = Get-StatusRu $state.CurrentStatus
                    if ($state.ProblemKind -eq 'Startup') { $dot = $CLR.Red; $color = $CLR.RedText }
                    elseif ($state.ProblemKind -eq 'Stopped' -or $state.Starting -or $state.PendingReboot) { $dot = $CLR.Amber; $color = $CLR.AmberText }
                }
                Invoke-DrawDot -Graphics $g -Color $dot -X $b.X -Y ($b.Y + 18.5) -Size 6
                Invoke-DrawLine -Graphics $g -Text $text -Font $f.RowText -Color $color -X ($b.X + 13) -Top $b.Y -LineHeight ($b.Height - 1) -MaxWidth ($b.Width - 13)
            }
            3 {
                $text = '—'; $color = $CLR.Muted3
                if ($state.Exists) {
                    $text = Get-StartupRu $state.CurrentStartup
                    if ($state.ProblemKind -eq 'Startup') { $color = $CLR.RedText } elseif ($state.IsProblem) { $color = $CLR.Muted }
                }
                Invoke-DrawLine -Graphics $g -Text $text -Font $f.RowText -Color $color -X $b.X -Top $b.Y -LineHeight ($b.Height - 1) -MaxWidth ($b.Width - 8)
            }
            default {
                $color = $CLR.Muted3
                if ($state.IsProblem) { $color = $CLR.Text3 }
                $text = $state.Description
                if ($state.Hint) { $text = $state.Hint; $color = $CLR.AmberText }
                $lines = Split-TextLines $text $f.RowText ($b.Width - 10)
                $top = $b.Y + (($b.Height - 1) - $lines.Count * 16.2) / 2
                Invoke-DrawLines -Graphics $g -Lines $lines -Font $f.RowText -Color $color -X $b.X -Top $top -LineHeight 16.2
            }
        }
        $e.Handled = $true
    })

    $grid.Add_CurrentCellDirtyStateChanged({
        param($s, $e)
        if ($s.IsCurrentCellDirty) { $s.CommitEdit([System.Windows.Forms.DataGridViewDataErrorContexts]::Commit) }
    })

    $grid.Add_CellValueChanged({
        param($s, $e)
        if ($App.Populating -or $e.RowIndex -lt 0) { return }
        $s.InvalidateRow($e.RowIndex)
        Update-Selection
    })

    $grid.Add_CellClick({
        param($s, $e)
        if ($App.Running) { return }
        if ($e.RowIndex -lt 0 -or $e.ColumnIndex -le 0) { return }
        $cell = $s.Rows[$e.RowIndex].Cells[0]
        if ($cell.ReadOnly) { return }
        $cell.Value = (-not [bool]$cell.Value)
    })

    $grid.Add_CellMouseMove({
        param($s, $e)
        $cursor = [System.Windows.Forms.Cursors]::Default
        if (-not $App.Running -and $e.RowIndex -ge 0) {
            $st = $s.Rows[$e.RowIndex].Tag
            if ($st -and $st.CanFix) { $cursor = [System.Windows.Forms.Cursors]::Hand }
        }
        if ($s.Cursor -ne $cursor) { $s.Cursor = $cursor }
    })

    $grid.Add_MouseWheel({
        param($s, $e)
        if ($e -is [System.Windows.Forms.HandledMouseEventArgs]) { $e.Handled = $true }
        $step = 2
        if ($e.Delta -gt 0) { $step = -2 }
        Set-FirstRow ($s.FirstDisplayedScrollingRowIndex + $step)
    })
    $grid.Add_Scroll({ $App.UI.Scroll.Invalidate() })

    $scroll = New-Object System.Windows.Forms.Panel
    $scroll.BackColor = Get-Color $CLR.Bg
    Enable-DoubleBuffer $scroll
    $scroll.Tag = @{ Drag = $false; StartY = 0; StartFirst = 0 }
    $scroll.Add_Paint({
        param($s, $e)
        $m = Get-ScrollMetrics
        if ($m.Size -gt 0) {
            Invoke-FillRounded -Graphics $e.Graphics -X 2 -Y ($m.Top + 2) -W 6 -H ($m.Size - 4) -R 3 -Fill $CLR.Thumb
        }
    })
    $scroll.Add_MouseDown({
        param($s, $e)
        $m = Get-ScrollMetrics
        if ($m.Size -eq 0) { return }
        $first = $App.UI.Grid.FirstDisplayedScrollingRowIndex
        if ($e.Y -ge $m.Top -and $e.Y -lt ($m.Top + $m.Size)) {
            $s.Tag.Drag = $true; $s.Tag.StartY = $e.Y; $s.Tag.StartFirst = $first
        }
        elseif ($e.Y -lt $m.Top) { Set-FirstRow ($first - $m.Visible) }
        else { Set-FirstRow ($first + $m.Visible) }
    })
    $scroll.Add_MouseMove({
        param($s, $e)
        if (-not $s.Tag.Drag) { return }
        $m = Get-ScrollMetrics
        if ($m.Size -eq 0 -or $m.Track -le $m.Size) { return }
        $rowsPerPixel = $m.MaxFirst / ($m.Track - $m.Size)
        Set-FirstRow ([int][Math]::Round($s.Tag.StartFirst + ($e.Y - $s.Tag.StartY) * $rowsPerPixel))
    })
    $scroll.Add_MouseUp({ param($s, $e) $s.Tag.Drag = $false })
    $gridHost.Controls.Add($scroll)
    $App.UI.Scroll = $scroll

    $footer = New-Object System.Windows.Forms.Panel
    $footer.SetBounds(0, $App.UI.FooterTop, 760, 60)
    $footer.BackColor = Get-Color $CLR.Bg
    Enable-DoubleBuffer $footer
    $footer.Add_Paint({ param($s, $e) Invoke-FillRect -Graphics $e.Graphics -Color $CLR.Border2 -X 0 -Y 0 -W $s.Width -H 1 })
    $content.Controls.Add($footer)

    $selectAll = New-Object System.Windows.Forms.Panel
    $selectAll.SetBounds(16, 20, (15 + 8 + (Get-TextWidth 'Выбрать все' $fonts.SelectAll) + 2), 20)
    $selectAll.BackColor = Get-Color $CLR.Bg
    Enable-DoubleBuffer $selectAll
    $selectAll.Tag = @{ Checked = $false; Available = $false }
    $selectAll.Add_Paint({
        param($s, $e)
        $t = $s.Tag
        $opacity = 1
        if (-not $t.Available) { $opacity = 0.45 }
        Invoke-DrawCheckBox -Graphics $e.Graphics -X 0 -Y 2.5 -Checked $t.Checked -Enabled $t.Available -Opacity $opacity -Surface $CLR.Bg
        $color = $CLR.Text3
        if ($opacity -lt 1) { $color = Get-Blend $CLR.Text3 $CLR.Bg $opacity }
        Invoke-DrawLine -Graphics $e.Graphics -Text 'Выбрать все' -Font $App.UI.Fonts.SelectAll -Color $color -X 23 -Top 0 -LineHeight 20
    })
    $selectAll.Add_Click({
        param($s, $e)
        if ($App.Running -or -not $s.Tag.Available) { return }
        $target = -not $s.Tag.Checked
        $App.Populating = $true
        try {
            foreach ($row in $App.UI.Grid.Rows) {
                $st = $row.Tag
                if ($st -and $st.CanFix) { $row.Cells[0].Value = $target }
            }
        }
        finally { $App.Populating = $false }
        $App.UI.Grid.Invalidate()
        Update-Selection
    })
    $footer.Controls.Add($selectAll)
    $App.UI.SelectAll = $selectAll

    $btnRefresh = New-UiButton -Text 'Обновить' -Font $fonts.Button
    $btnRefresh.Add_Click({ Invoke-Scan })
    $footer.Controls.Add($btnRefresh)
    $App.UI.BtnRefresh = $btnRefresh

    $btnReport = New-UiButton -Text 'Сохранить отчёт' -Font $fonts.Button
    $btnReport.Add_Click({ Invoke-SaveReport })
    $footer.Controls.Add($btnReport)
    $App.UI.BtnReport = $btnReport

    $btnFix = New-UiButton -Text 'Включить выбранные службы' -Kind 'primary' -Font $fonts.ButtonMain -PadX 17 -Height 37
    $btnFix.Add_Click({ Invoke-FixSelected })
    $footer.Controls.Add($btnFix)
    $App.UI.BtnFix = $btnFix
    Update-FooterLayout

    $statusLine = New-Object System.Windows.Forms.Panel
    $statusLine.SetBounds(0, 562, 760, 1)
    $statusLine.BackColor = Get-Color $CLR.TitleLine
    $content.Controls.Add($statusLine)

    $status = New-Object System.Windows.Forms.StatusStrip
    $status.Dock       = [System.Windows.Forms.DockStyle]::Bottom
    $status.AutoSize   = $false
    $status.Height     = 24
    $status.SizingGrip = $false
    $renderer = New-Object System.Windows.Forms.ToolStripSystemRenderer
    $renderer.add_RenderToolStripBorder({
        param($sender, $e)
        Invoke-FillRect -Graphics $e.Graphics -Color $CLR.Chrome -X 0 -Y 0 -W $e.ToolStrip.Width -H 2
    })
    $status.Renderer   = $renderer
    $status.BackColor  = Get-Color $CLR.Chrome
    $status.Padding    = New-Object System.Windows.Forms.Padding(12, 0, 12, 0)

    $statusLeft = New-Object System.Windows.Forms.ToolStripStatusLabel
    $statusLeft.Spring    = $true
    $statusLeft.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $statusLeft.ForeColor = Get-Color $CLR.Muted
    $statusLeft.BackColor = Get-Color $CLR.Chrome
    $statusLeft.Font      = $fonts.Status
    $statusLeft.Text      = 'Запуск...'

    $statusRight = New-Object System.Windows.Forms.ToolStripStatusLabel
    $statusRight.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $statusRight.ForeColor = Get-Color $CLR.StatusRight
    $statusRight.BackColor = Get-Color $CLR.Chrome
    $statusRight.Font      = $fonts.Status
    $statusRight.Text      = "Администратор   $SCRIPT_VERSION"

    $status.Items.AddRange([System.Windows.Forms.ToolStripItem[]]@($statusLeft, $statusRight))
    $content.Controls.Add($status)
    $App.UI.Status     = $status
    $App.UI.StatusLeft = $statusLeft

    Update-Layout

    # DoEvents пропускает клики, поэтому окно могли бы закрыть посреди починки.
    $form.Add_FormClosing({
        param($s, $e)
        if ($App.Running) {
            $e.Cancel = $true
            Set-StatusText 'Идёт включение служб, дождитесь окончания'
        }
    })

    $form.Add_Shown({ Invoke-Scan })

    try {
        $form.ShowDialog() | Out-Null
    }
    finally {
        $spin.Stop(); $spin.Dispose()
        $form.Dispose()
        Remove-AppResources
    }
}

try {
    Set-Location -LiteralPath $env:SystemRoot
    [Environment]::CurrentDirectory = $env:SystemRoot
}
catch { }

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
try { [System.Windows.Forms.Application]::SetCompatibleTextRenderingDefault($false) } catch { }

if (Test-Admin) {
    $mutexNew = $true
    $mutex    = $null
    try { $mutex = New-Object System.Threading.Mutex($true, 'Global\ServiceRestorer', [ref]$mutexNew) }
    catch { $mutexNew = $true }

    try {
        if ($mutexNew) {
            Show-MainWindow
        }
        else {
            $App.UI.Fonts  = New-AppFonts
            $App.UI.Images = New-AppImages
            try {
                Show-DarkDialog -Title 'Утилита уже запущена' `
                    -Text 'Окно Service Restorer уже открыто на этом компьютере. Закройте его и запустите команду заново.' `
                    -PrimaryText 'Понятно' | Out-Null
            }
            finally { Remove-AppResources }
        }
    }
    finally {
        if ($mutex) {
            if ($mutexNew) { try { $mutex.ReleaseMutex() } catch { } }
            $mutex.Dispose()
        }
    }
}
else {
    $source = Get-OwnSource
    $reason = 'nosource'
    if ($source) {
        $reason = Invoke-Elevate -Source $source
        if ($reason -eq 'started') { exit }
    }

    $App.UI.Fonts  = New-AppFonts
    $App.UI.Images = New-AppImages
    try { Show-NoAdminWindow -Reason $reason -Source $source } finally { Remove-AppResources }
    exit
}

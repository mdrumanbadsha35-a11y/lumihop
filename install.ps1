# Installs LumiHop for the current user, or updates it. Needs no administrator rights.
#
#   irm https://raw.githubusercontent.com/mdrumanbadsha35-a11y/lumihop/master/install.ps1 | iex
#
# To remove it: Windows Settings > Apps > LumiHop
& {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    $folder = "$env:LOCALAPPDATA\Programs\LumiHop"
    $shortcut = "$([Environment]::GetFolderPath('Programs'))\LumiHop.lnk"
    $registry = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\LumiHop'

    if (Get-Process LumiHop -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$folder\*" }) {
        throw 'LumiHop is running. Close it and try again.'
    }

    # Test versions are only for those who ask for them: $env:LUMIHOP_BETA = 1
    if ($env:LUMIHOP_BETA) {
        $release = @(Invoke-RestMethod 'https://api.github.com/repos/mdrumanbadsha35-a11y/lumihop/releases')[0]
        if ($release -is [array]) { $release = $release[0] }
    }
    else {
        $release = Invoke-RestMethod 'https://api.github.com/repos/mdrumanbadsha35-a11y/lumihop/releases/latest'
    }
    $asset = $release.assets | Where-Object name -eq 'LumiHop-x64.zip'
    if (-not $asset -or $asset.digest -notlike 'sha256:*') { throw 'The latest release has no download for this PC.' }

    "Downloading LumiHop $($release.tag_name)..."
    $zip = Join-Path ([IO.Path]::GetTempPath()) "LumiHop-$([guid]::NewGuid()).zip"
    $new = "$folder.new"
    try {
        Invoke-WebRequest $asset.browser_download_url -OutFile $zip -UseBasicParsing
        if ((Get-FileHash $zip -Algorithm SHA256).Hash -ne $asset.digest.Substring(7)) { throw 'The download is damaged. Try again.' }

        # Only replace the old version once the new one is complete
        if (Test-Path $new) { Remove-Item $new -Recurse -Force }
        Expand-Archive $zip $new
        if (-not (Test-Path "$new\LumiHop.exe")) { throw 'The download is incomplete. Try again.' }
        if (Test-Path $folder) { Remove-Item $folder -Recurse -Force }
        Move-Item $new $folder
    }
    finally {
        Remove-Item $zip -ErrorAction SilentlyContinue
    }

    $link = (New-Object -ComObject WScript.Shell).CreateShortcut($shortcut)
    $link.TargetPath = "$folder\LumiHop.exe"
    $link.WorkingDirectory = $folder
    $link.Save()

    # Paired PCs and settings stay, like with other apps
    $remove = "Get-Process LumiHop -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep 1; Remove-Item -Recurse -Force '$($folder -replace "'", "''")', '$($shortcut -replace "'", "''")', '$registry'"
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($remove))
    New-Item $registry -Force | Out-Null
    $values = @{
        DisplayName = 'LumiHop'
        DisplayVersion = $release.tag_name.TrimStart('v')
        DisplayIcon = "$folder\LumiHop.exe"
        Publisher = 'LumiHop'
        URLInfoAbout = 'https://github.com/mdrumanbadsha35-a11y/lumihop'
        InstallLocation = $folder
        UninstallString = "powershell.exe -NoProfile -WindowStyle Hidden -EncodedCommand $encoded"
    }
    foreach ($name in $values.Keys) { Set-ItemProperty $registry $name $values[$name] }
    Set-ItemProperty $registry NoModify 1 -Type DWord
    Set-ItemProperty $registry NoRepair 1 -Type DWord

    "LumiHop $($release.tag_name) is installed. You can find it in the Start menu."
}

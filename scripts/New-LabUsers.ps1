param(
    [Parameter(Mandatory)] [string] $UpnSuffix,
    [string] $CsvPath = "C:\Lab\users.csv"
)

$base     = "DC=corp,DC=talallab,DC=internal"
$password = Read-Host -AsSecureString "Initial password for lab users"

# 1) Security groups, one per department
foreach ($dept in "IT","Finance","HR") {
    $name = "GG-$dept"
    if (-not (Get-ADGroup -Filter "Name -eq '$name'")) {
        New-ADGroup -Name $name -GroupScope Global -GroupCategory Security `
            -Path "OU=Groups,OU=Lab,$base"
    }
}

# 2) Users
foreach ($u in Import-Csv $CsvPath) {
    $sam = ($u.FirstName.Substring(0,1) + $u.LastName).ToLower()
    if (Get-ADUser -Filter "SamAccountName -eq '$sam'") {
        Write-Host "Skipping $sam (already exists)"
        continue
    }
    New-ADUser -Name "$($u.FirstName) $($u.LastName)" `
        -GivenName $u.FirstName -Surname $u.LastName `
        -SamAccountName $sam `
        -UserPrincipalName "$sam@$UpnSuffix" `
        -Department $u.Department -Title $u.Title `
        -Path "OU=$($u.Department),OU=Users,OU=Lab,$base" `
        -AccountPassword $password -Enabled $true
    Add-ADGroupMember -Identity "GG-$($u.Department)" -Members $sam
    Write-Host "Created $sam"
}
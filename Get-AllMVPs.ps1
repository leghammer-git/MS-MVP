param(
    [int]$PageSize = 100,
    [int]$DelaySeconds = 0.25,
    [string]$OutputJson = "mvp_all_profiles.json",
    [string]$OutputCsv = "mvp_all_profiles_summary.csv"
)

$ErrorActionPreference = 'Stop'

$baseUrl = "https://mavenapi-prod.azurewebsites.net/api"
$listUrl = "$baseUrl/CommunityLeaders/search/"
$profileBaseUrl = "$baseUrl/mvp/UserProfiles/public"

$allResults = @()
$pageIndex = 1

Write-Host "Collecting MVP list pages..."
do {
    $body = @{
        searchKey                    = ""
        academicInstitution          = ""
        program                      = @("MVP")
        countryRegionList            = @()
        stateProvinceList            = @()
        languagesList                = @()
        milestonesList               = @()
        academicCountryRegionList    = @()
        technologyFocusAreaList      = @()
        industryFocusList            = @()
        technicalExpertiseList       = @()
        technologyFocusAreaGroupList = @()
        pageIndex                    = $pageIndex
        pageSize                     = $PageSize
    } | ConvertTo-Json

    $response = Invoke-RestMethod -Uri $listUrl -Method Post -Body $body -ContentType "application/json"
    $batch = $response.communityLeaderProfiles

    if (-not $batch) {
        break
    }

    $allResults += $batch
    Write-Host "Page $pageIndex returned $($batch.Count) records (total so far: $($allResults.Count))"
    $pageIndex++
} while ($batch.Count -eq $PageSize)

Write-Host "Collected $($allResults.Count) MVP records."

if ($allResults.Count -eq 0) {
    Write-Error "No MVP records were retrieved."
    exit 1
}

function Format-SocialLinks {
    param([array]$socialNetworks)

    if (-not $socialNetworks) { return "" }

    return ($socialNetworks | ForEach-Object {
        $name = $_.socialNetworkName
        $urlPrefix = $_.socialNetworkUrlPrefix
        $handle = $_.handle
        if (-not $urlPrefix) { return $name }
        $url = if ($handle -and $handle -notmatch '^https?://') { $urlPrefix.TrimEnd('/') + '/' + $handle.TrimStart('/') } else { $handle }
        "$name=$url"
    }) -join '; '
}

$profiles = @()
$failedProfiles = @()
$uniqueIds = $allResults | Select-Object -ExpandProperty userProfileIdentifier -Unique
$profileIndex = 0
$totalProfiles = $uniqueIds.Count

Write-Host "Fetching detailed profiles for $totalProfiles MVPs..."
foreach ($profileId in $uniqueIds) {
    if (-not $profileId) {
        continue
    }

    $profileIndex++
    $apiUrl = "$profileBaseUrl/$profileId"
    Write-Host "Fetching profile $profileIndex/$totalProfiles: $profileId"

    try {
        $response = Invoke-RestMethod -Uri $apiUrl -Headers @{ 'User-Agent' = 'Mozilla/5.0' } -Method Get
        $profiles += $response.userProfile
    }
    catch {
        Write-Warning "Failed to fetch profile $profileId : $($_.Exception.Message)"
        $failedProfiles += [pscustomobject]@{
            ProfileId = $profileId
            Error = $_.Exception.Message
        }
    }

    Start-Sleep -Seconds $DelaySeconds
}

if ($profiles.Count -gt 0) {
    Write-Host "Saving full profile JSON to $OutputJson"
    $profiles | ConvertTo-Json -Depth 10 | Set-Content -Path $OutputJson -Encoding UTF8

    Write-Host "Saving profile summary CSV to $OutputCsv"
    $profiles |
        Select-Object @{Name='ProfileId';Expression={$_.userProfileIdentifier}},
                      @{Name='FirstName';Expression={$_.firstName}},
                      @{Name='LastName';Expression={$_.lastName}},
                      @{Name='CompanyName';Expression={$_.companyName}},
                      @{Name='TitleName';Expression={$_.titleName}},
                      @{Name='Headline';Expression={$_.headline}},
                      @{Name='Biography';Expression={$_.biography}},
                      @{Name='Country';Expression={$_.addressCountryOrRegionName}},
                      @{Name='YearsInProgram';Expression={$_.yearsInProgram}},
                      @{Name='TechnologyFocusArea';Expression={($_.technologyFocusArea -join '; ')}},
                      @{Name='AwardCategory';Expression={($_.awardCategory -join '; ')}},
                      @{Name='FunctionalRoles';Expression={($_.functionalRoles -join '; ')}},
                      @{Name='Languages';Expression={($_.languages -join '; ')}},
                      @{Name='ProfilePictureUrl';Expression={$_.profilePictureUrl}},
                      @{Name='Tenant';Expression={($_.tenants -join '; ')}},
                      @{Name='SocialLinks';Expression={Format-SocialLinks -socialNetworks $_.userProfileSocialNetwork}} |
        Export-Csv -Path $OutputCsv -NoTypeInformation -Encoding UTF8
}

Write-Host "Completed. Profiles fetched: $($profiles.Count). Failed: $($failedProfiles.Count)."
if ($failedProfiles.Count -gt 0) {
    Write-Host "Failed profile IDs:"
    $failedProfiles | Format-Table -AutoSize
}
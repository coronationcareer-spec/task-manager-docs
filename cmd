
$Owner = "coronationcareer-spec"
$Repo = "website-redesign"
$ProjectNumber = 2
$Base = "$HOME\GitHub-Evidence"
$Evidence = "$Base\$Repo-evidence"
$Activity = "$Evidence\issue-activity"
$Zip = "$Base\$Repo-evidence.zip"

# Check GitHub authentication
gh auth status
if ($LASTEXITCODE -ne 0) { throw "GitHub authentication failed." }

# Create folders
New-Item -ItemType Directory -Force -Path $Evidence, $Activity | Out-Null

# Clone repository if it doesn't already exist
if (-not (Test-Path "$Evidence\repository\.git")) {
    if (Test-Path "$Evidence\repository") {
        Remove-Item "$Evidence\repository" -Recurse -Force
    }
    gh repo clone "$Owner/$Repo" "$Evidence\repository"
    if ($LASTEXITCODE -ne 0) { throw "Repository clone failed." }
} else {
    Write-Host "Repository clone already exists."
}

# Export repository details
gh repo view "$Owner/$Repo" --json name,description,url,visibility,createdAt,updatedAt |
    Out-File "$Evidence\repository-details.json" -Encoding utf8
if ($LASTEXITCODE -ne 0) { throw "Repository details export failed." }

# Export issues and labels
gh api "repos/$Owner/$Repo/issues?state=all&per_page=100" |
    Out-File "$Evidence\issues.json" -Encoding utf8
if ($LASTEXITCODE -ne 0) { throw "Issues export failed." }

gh api "repos/$Owner/$Repo/labels?per_page=100" |
    Out-File "$Evidence\labels.json" -Encoding utf8
if ($LASTEXITCODE -ne 0) { throw "Labels export failed." }

# Export comments and events for every issue
$Issues = Get-Content "$Evidence\issues.json" -Raw | ConvertFrom-Json

foreach ($Issue in $Issues) {
    if ($Issue.pull_request) { continue }

    $N = $Issue.number
    Write-Host "Exporting issue #$N"

    gh api "repos/$Owner/$Repo/issues/$N/comments?per_page=100" |
        Out-File "$Activity\issue-$N-comments.json" -Encoding utf8
    if ($LASTEXITCODE -ne 0) { throw "Comments export failed for issue #$N." }

    gh api "repos/$Owner/$Repo/issues/$N/events?per_page=100" |
        Out-File "$Activity\issue-$N-events.json" -Encoding utf8
    if ($LASTEXITCODE -ne 0) { throw "Events export failed for issue #$N." }
}

# Export GitHub Projects V2 board
$Query = @'
query {
  viewer {
    projectV2(number: PROJECT_NUMBER) {
      id
      title
      url
      fields(first: 50) {
        nodes {
          ... on ProjectV2FieldCommon { id name }
          ... on ProjectV2SingleSelectField {
            id
            name
            options { id name }
          }
        }
      }
      items(first: 100) {
        nodes {
          id
          content {
            ... on Issue { number title url state }
            ... on DraftIssue { title body }
          }
          fieldValues(first: 50) {
            nodes {
              ... on ProjectV2ItemFieldSingleSelectValue {
                name
                field { ... on ProjectV2FieldCommon { name } }
              }
              ... on ProjectV2ItemFieldNumberValue {
                number
                field { ... on ProjectV2FieldCommon { name } }
              }
            }
          }
        }
      }
    }
  }
}
'@

$Query = $Query.Replace("PROJECT_NUMBER", [string]$ProjectNumber)
$ProjectResult = gh api graphql -f query="$Query"
if ($LASTEXITCODE -ne 0) { throw "Project export failed." }

$ProjectResult | Out-File "$Evidence\project.json" -Encoding utf8

# Verify GraphQL returned the requested project
$ParsedProject = $ProjectResult | ConvertFrom-Json
if (-not $ParsedProject.data.viewer.projectV2) {
    throw "Project data is missing. Check project number and read:project permission."
}

# Create ZIP
if (Test-Path $Zip) { Remove-Item $Zip -Force }
Compress-Archive -Path "$Evidence\*" -DestinationPath $Zip -Force

# Finish
Write-Host "`nEXPORT COMPLETE" -ForegroundColor Green
Write-Host "Evidence folder: $Evidence"
Write-Host "ZIP archive: $Zip"

Invoke-Item $Zip

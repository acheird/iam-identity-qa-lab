# provision-users.ps1
# Joiner script (REQ-007).
# This version: find existing employees by EmployeeID, create any
# that don't exist yet, and assign their department group and realm
# roles. Mover/reconciliation logic (ensuring an already-existing
# identity still matches the CSV) is not implemented here — that is
# update-users.ps1's job.
# It only acts on Active employees: a Terminated employee is skipped
# (BUG-005 fix); see architecture.md Section 8, "Status-scoped
# responsibility".

. "$PSScriptRoot\KeycloakAuth.ps1"
. "$PSScriptRoot\KeycloakUsers.ps1"
. "$PSScriptRoot\KeycloakMembership.ps1"

$csvPath = "$PSScriptRoot\..\data\employees.csv"
$employees = Import-Csv -Path $csvPath

Write-Host "Loaded $($employees.Count) employee record(s) from $csvPath" -ForegroundColor Cyan

$tokenResponse = Get-KeycloakToken
$accessToken = $tokenResponse.access_token

foreach ($employee in $employees) {
    # BUG-005: the Joiner only provisions Active employees. Terminated
    # employees are handled exclusively by the Leaver.
    if ($employee.Status -eq "Terminated") {
        Write-Host "  $($employee.EmployeeID): skipped - employee is Terminated" -ForegroundColor Yellow
        continue
    }

    # Username is a human-readable login identifier only. It is NOT
    # the uniqueness anchor - EmployeeID is (REQ-002). See
    # Get-KeycloakUserByEmployeeId in KeycloakUsers.ps1.
    # BUG-001 fix (ADR-0007): FirstName alone collided when two
    # employees shared a first name. Appending EmployeeID makes the
    # username deterministic and unique, inheriting uniqueness from
    # the same anchor REQ-002 already guarantees.
    $username = "$($employee.FirstName)-$($employee.EmployeeID)".ToLower()

    $existingUser = Get-KeycloakUserByEmployeeId -EmployeeId $employee.EmployeeID -AccessToken $accessToken

    if ($existingUser) {
        # BUG-004 fix: log the ACTUAL Keycloak username, not the
        # computed one — they legitimately differ for employees
        # provisioned before ADR-0007's naming scheme (see its
        # "Existing Usernames" section). The computed $username is
        # only correct for the "not found - creating" branch below.
        Write-Host "  $($employee.EmployeeID) ($($existingUser.username)): FOUND in Keycloak (id: $($existingUser.id))" -ForegroundColor Yellow
    }
    else {
        Write-Host "  $($employee.EmployeeID) ($username): NOT FOUND - creating..." -ForegroundColor Green

        $newUserId = New-KeycloakUser `
            -Username $username `
            -FirstName $employee.FirstName `
            -LastName $employee.LastName `
            -Email $employee.Email `
            -EmployeeId $employee.EmployeeID `
            -AccessToken $accessToken

        Write-Host "  $($employee.EmployeeID) ($username): CREATED (id: $newUserId)" -ForegroundColor Cyan

        Set-DepartmentMembership -UserId $newUserId -Department $employee.Department -AccessToken $accessToken
        Write-Host "  $($employee.EmployeeID) ($username): added to department-$($employee.Department.ToLower())" -ForegroundColor Cyan

        $assignedRoles = Set-RoleMembership -UserId $newUserId -Role $employee.Role -AccessToken $accessToken
        Write-Host "  $($employee.EmployeeID) ($username): role(s) assigned ($($assignedRoles -join ', '))" -ForegroundColor Cyan
    }
}

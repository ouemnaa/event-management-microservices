param(
    [string]$MySql = 'C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe',
    [string]$DatabaseHost = '127.0.0.1',
    [int]$DatabasePort = 3306,
    [string]$AdminUser = 'root',
    [switch]$IncludeFeedback
)
# Idempotent schema/account provisioning. No credentials are written to files or stdout.
# Set MYSQL_ADMIN_PASSWORD and the three *_DB_PASSWORD variables in this process first.
$ErrorActionPreference = 'Stop'
$accounts = @(
    @{ Schema='events_db'; User='events'; Secret=$env:EVENTS_DB_PASSWORD },
    @{ Schema='participants_db'; User='participants'; Secret=$env:PARTICIPANTS_DB_PASSWORD },
    @{ Schema='logistics_db'; User='logistics'; Secret=$env:LOGISTICS_DB_PASSWORD }
)
if ($IncludeFeedback) { $accounts += @{ Schema='feedback_db'; User='feedback'; Secret=$env:FEEDBACK_DB_PASSWORD } }
if (-not (Test-Path -LiteralPath $MySql)) { throw 'MySQL client not found; supply -MySql' }
foreach ($account in $accounts) {
    # Restrict characters to permit safe SQL literal encoding; random hex meets this policy.
    if ($account.Secret -notmatch '^[a-zA-Z0-9_!@#%^*+=.,:-]{16,128}$') {
        throw "Set the password for $($account.Schema): 16-128 letters, digits or _!@#%^*+=.,:-"
    }
}
$oldPassword = $env:MYSQL_PWD
try {
    $env:MYSQL_PWD = $env:MYSQL_ADMIN_PASSWORD
    $sql = [System.Collections.Generic.List[string]]::new()
    foreach ($account in $accounts) {
        $schema=$account.Schema; $user=$account.User; $secret=$account.Secret
        $sql.Add("CREATE DATABASE IF NOT EXISTS ``$schema`` CHARACTER SET utf8mb4;")
        # Account host is a connection permission; schema grants remain strictly isolated.
        $sql.Add("CREATE USER IF NOT EXISTS '$user'@'%' IDENTIFIED BY '$secret';")
        $sql.Add("ALTER USER '$user'@'%' IDENTIFIED BY '$secret';")
        $sql.Add("REVOKE ALL PRIVILEGES, GRANT OPTION FROM '$user'@'%';")
        $sql.Add("GRANT SELECT, INSERT, UPDATE, DELETE, CREATE, ALTER, INDEX, REFERENCES ON ``$schema``.* TO '$user'@'%';")
    }
    # Never echo SQL containing secrets, including mysql diagnostics on failure.
    $diagnostic = (($sql -join "`n") | & $MySql --protocol=TCP "--host=$DatabaseHost" "--port=$DatabasePort" "--user=$AdminUser" --batch 2>&1)
    if ($LASTEXITCODE -ne 0) { throw 'Database initialization failed. Verify administrator credentials, connectivity and account-management permissions.' }
    Write-Output ('Initialized schema-restricted accounts: ' + (($accounts | ForEach-Object Schema) -join ', '))
} finally { $env:MYSQL_PWD=$oldPassword }

# ----- Compilation groupée des types C# des modules (insérée par l'assembleur) -----
# Chaque compilation lance le compilateur C# de Windows (environ une seconde) : les sources de tous les modules
# sont compilées en une seule fois pour accélérer le démarrage. En cas d'échec, chaque module compile ensuite
# son propre code séparément (gardes ci-dessous) : un module défaillant n'empêche pas les autres de fonctionner.
$script:ErreurCompilationGroupee = $null
try {
    $sourcesModulesCs = @(Get-Variable -Scope Script -Name 'CodeCSharp?*' -ErrorAction SilentlyContinue |
        Sort-Object -Property Name | ForEach-Object { [string]$_.Value } | Where-Object { $_ })
    if ($sourcesModulesCs.Count -gt 0) {
        # Les directives using doivent précéder tout le reste : elles sont regroupées en tête, sans doublon
        $directivesCs = New-Object System.Collections.Generic.List[string]
        $corpsCs = New-Object System.Text.StringBuilder
        foreach ($sourceCs in $sourcesModulesCs) {
            foreach ($ligneCs in ($sourceCs -split "`r?`n")) {
                if ($ligneCs -match '^\s*using\s+[A-Za-z_][\w\.]*\s*;\s*$') {
                    $directive = $ligneCs.Trim()
                    if (-not $directivesCs.Contains($directive)) { $directivesCs.Add($directive) }
                } else {
                    [void]$corpsCs.AppendLine($ligneCs)
                }
            }
        }
        $sourceGroupee = ($directivesCs -join [Environment]::NewLine) + [Environment]::NewLine + $corpsCs.ToString()
        Add-Type -TypeDefinition $sourceGroupee -Language CSharp -IgnoreWarnings -ErrorAction Stop
    }
} catch {
    $script:ErreurCompilationGroupee = $_.Exception.Message
}

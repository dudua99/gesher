# Copyright (C) 2026 The Gesher Authors; SPDX-License-Identifier: Apache-2.0
# Compares the Control Center script of two package directories with the
# PowerShell parser: each panel is composed with the modules it dot-sources at
# top level inlined, then its top-level function definitions (by name, text) and
# its other top-level statements (text, in order) must be the same.
param(
    [Parameter(Mandatory)] [string] $Baseline,
    [Parameter(Mandatory)] [string] $Candidate
)
$ErrorActionPreference = 'Stop'
$script:SharedHelpers = @('gesher-panel-view.ps1', 'gesher-panel-actions.ps1', 'gesher-panel-native.ps1')

function Get-ComposedPanel([string] $directory) {
    $script:ModuleDirectory = $directory
    $inline = [Text.RegularExpressions.MatchEvaluator] {
        param($match)
        $module = $match.Groups[1].Value
        if ($script:SharedHelpers -contains $module) { return $match.Value }
        return [IO.File]::ReadAllText((Join-Path $script:ModuleDirectory $module))
    }
    $text = [regex]::Replace([IO.File]::ReadAllText((Join-Path $directory 'gesher-control-panel.ps1')),
        "(?m)^\. \(Join-Path \`$here '(gesher-panel-[a-z-]+\.ps1)'\)", $inline)
    $tokens = $null; $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseInput($text, [ref]$tokens, [ref]$errors)
    if ($errors.Count) { throw ($errors | Out-String) }
    $functions = [ordered]@{}
    $statements = [Collections.Generic.List[string]]::new()
    foreach ($statement in $ast.EndBlock.Statements) {
        if ($statement -is [Management.Automation.Language.FunctionDefinitionAst]) {
            if ($functions.Contains($statement.Name)) { throw "Defined twice: $($statement.Name)" }
            $functions[$statement.Name] = $statement.Extent.Text
        } else {
            $statements.Add($statement.Extent.Text)
        }
    }
    return @{ Functions = $functions; Statements = $statements }
}

$before = Get-ComposedPanel ([IO.Path]::GetFullPath($Baseline))
$after = Get-ComposedPanel ([IO.Path]::GetFullPath($Candidate))
$problems = [Collections.Generic.List[string]]::new()
foreach ($name in $before.Functions.Keys) {
    if (-not $after.Functions.Contains($name)) { $problems.Add("missing function $name") }
    elseif ($after.Functions[$name] -cne $before.Functions[$name]) { $problems.Add("changed function $name") }
}
foreach ($name in $after.Functions.Keys) {
    if (-not $before.Functions.Contains($name)) { $problems.Add("new function $name") }
}
if ($after.Statements.Count -ne $before.Statements.Count) {
    $problems.Add("statement count $($before.Statements.Count) -> $($after.Statements.Count)")
}
for ($index = 0; $index -lt [Math]::Min($before.Statements.Count, $after.Statements.Count); $index++) {
    if ($after.Statements[$index] -cne $before.Statements[$index]) {
        $problems.Add("statement $index differs: $(($before.Statements[$index] -split "`n")[0])")
        break
    }
}
if ($problems.Count) {
    $problems | ForEach-Object { "AST DIFFERS: $_" }
    exit 1
}
"AST IDENTICAL: $($before.Functions.Count) functions, $($before.Statements.Count) top-level statements in order"

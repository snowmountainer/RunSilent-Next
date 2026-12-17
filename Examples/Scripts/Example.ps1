Write-Output "RunSilent Next example script started."
Write-Output "Computer: $env:COMPUTERNAME"
Write-Output "User: $([System.Security.Principal.WindowsIdentity]::GetCurrent().Name)"
Write-Output "Execution completed successfully."

exit 0

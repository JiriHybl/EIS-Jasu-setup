<# EIS Runtime - Intune detection script (runs in USER context, 64-bit) #>
$ProductCode = '{PUT-PRODUCT-CODE-HERE}'

$installer = New-Object -ComObject WindowsInstaller.Installer
if ($installer.ProductState($ProductCode) -eq 5) {   # 5 = installed (current user or machine)
    Write-Output 'EIS Runtime detected'
    exit 0
}
exit 1

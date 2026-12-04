<#
  Lager files\halisoncode.ico fra Halison Code-ikonet (256x256 PNG) i mod-repoet, med størrelsene Windows bruker.
  Kjøres for hånd når ikonet endres:

    git -C <mod-repo> show origin/develop:common/src/main/resources/assets/halisoncode/icon.png > icon.png   (i cmd)
    powershell -NoProfile -File tools\lag-ikon.ps1 -Png icon.png
#>
param(
  [Parameter(Mandatory = $true)][string]$Png,
  [string]$Ico
)
$ErrorActionPreference = "Stop"
if (-not $Ico) { $Ico = Join-Path (Split-Path -Parent $PSScriptRoot) "files\halisoncode.ico" }
Add-Type -AssemblyName System.Drawing

$source = [Drawing.Image]::FromFile((Resolve-Path $Png).Path)
$images = foreach ($size in 16, 24, 32, 48, 64, 128, 256) {
  $bmp = New-Object Drawing.Bitmap $size, $size
  $g = [Drawing.Graphics]::FromImage($bmp)
  # Pikselgrafikk: nærmeste nabo holder kantene skarpe
  $g.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
  $g.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::Half
  $g.DrawImage($source, 0, 0, $size, $size)
  $g.Dispose()
  $ms = New-Object IO.MemoryStream
  $bmp.Save($ms, [Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
  , @($size, $ms.ToArray())
}
$source.Dispose()

# ICO: 6 byte topp, 16 byte per bilde, så PNG-dataene (støttes fra Windows Vista)
$out = New-Object IO.MemoryStream
$w = New-Object IO.BinaryWriter $out
$w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$images.Count)
$offset = 6 + 16 * $images.Count
foreach ($img in $images) {
  $s = $img[0]; $data = $img[1]
  $dim = if ($s -ge 256) { 0 } else { $s }
  $w.Write([byte]$dim); $w.Write([byte]$dim); $w.Write([byte]0); $w.Write([byte]0)
  $w.Write([uint16]1); $w.Write([uint16]32); $w.Write([uint32]$data.Length); $w.Write([uint32]$offset)
  $offset += $data.Length
}
foreach ($img in $images) { $w.Write([byte[]]$img[1]) }
$w.Flush()
New-Item -ItemType Directory -Force (Split-Path -Parent $Ico) | Out-Null
[IO.File]::WriteAllBytes($Ico, $out.ToArray())
Write-Host "Skrev $Ico ($($images.Count) størrelser)."

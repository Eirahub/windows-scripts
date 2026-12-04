# Leser og skriver ukomprimert NBT (Minecraft sin servers.dat). Alle tagger tas vare på, så filen
# skrives tilbake slik Minecraft lagde den, med våre endringer.
#
# En tagg er @{ Type; Name; Value }. Compound: Value er en liste med tagger. List: Value er
# @{ ElemType; Items } der Items er verdiene (for compound-elementer en liste med tagger).
# Strenger er Javas "modified UTF-8", som DataInput.readUTF/writeUTF.

function Nbt-Tag([int]$Type, [string]$Name, $Value) { return [pscustomobject]@{ Type = $Type; Name = $Name; Value = $Value } }

function Nbt-NewCompound { return , (New-Object System.Collections.Generic.List[object]) }

# --- Lesing ---

function Nbt-ReadBytes($S, [int]$Count) {
  if ($S.P + $Count -gt $S.B.Length) { throw "NBT: filen slutter for tidlig" }
  $r = New-Object byte[] $Count
  [Array]::Copy($S.B, $S.P, $r, 0, $Count)
  $S.P += $Count
  return , $r
}

# Tall er big-endian i NBT
function Nbt-ReadBE($S, [int]$Count) {
  $b = Nbt-ReadBytes $S $Count
  if ([BitConverter]::IsLittleEndian) { [Array]::Reverse($b) }
  return , $b
}

function Nbt-ReadString($S) {
  $len = [BitConverter]::ToUInt16((Nbt-ReadBE $S 2), 0)
  $b = Nbt-ReadBytes $S $len
  $sb = New-Object Text.StringBuilder
  $i = 0
  while ($i -lt $len) {
    $c = [int]$b[$i]
    if ($c -lt 0x80) { [void]$sb.Append([char]$c); $i += 1 }
    elseif (($c -band 0xE0) -eq 0xC0) { [void]$sb.Append([char]((($c -band 0x1F) -shl 6) -bor ($b[$i + 1] -band 0x3F))); $i += 2 }
    else { [void]$sb.Append([char]((($c -band 0x0F) -shl 12) -bor (($b[$i + 1] -band 0x3F) -shl 6) -bor ($b[$i + 2] -band 0x3F))); $i += 3 }
  }
  return $sb.ToString()
}

function Nbt-ReadPayload($S, [int]$Type) {
  switch ($Type) {
    1 {
      $v = [int](Nbt-ReadBytes $S 1)[0]
      if ($v -gt 127) { $v -= 256 }
      return [sbyte]$v
    }
    2 { return [BitConverter]::ToInt16((Nbt-ReadBE $S 2), 0) }
    3 { return [BitConverter]::ToInt32((Nbt-ReadBE $S 4), 0) }
    4 { return [BitConverter]::ToInt64((Nbt-ReadBE $S 8), 0) }
    5 { return [BitConverter]::ToSingle((Nbt-ReadBE $S 4), 0) }
    6 { return [BitConverter]::ToDouble((Nbt-ReadBE $S 8), 0) }
    7 {
      $n = [BitConverter]::ToInt32((Nbt-ReadBE $S 4), 0)
      return , (Nbt-ReadBytes $S $n)
    }
    8 { return (Nbt-ReadString $S) }
    9 {
      $elem = [int](Nbt-ReadBytes $S 1)[0]
      $n = [BitConverter]::ToInt32((Nbt-ReadBE $S 4), 0)
      $items = New-Object System.Collections.Generic.List[object]
      for ($i = 0; $i -lt $n; $i++) { $items.Add((Nbt-ReadPayload $S $elem)) }
      return [pscustomobject]@{ ElemType = $elem; Items = $items }
    }
    10 {
      $tags = New-Object System.Collections.Generic.List[object]
      while ($true) {
        $t = [int](Nbt-ReadBytes $S 1)[0]
        if ($t -eq 0) { break }
        $name = Nbt-ReadString $S
        $tags.Add((Nbt-Tag $t $name (Nbt-ReadPayload $S $t)))
      }
      return , $tags
    }
    11 {
      $n = [BitConverter]::ToInt32((Nbt-ReadBE $S 4), 0)
      $a = New-Object int[] $n
      for ($i = 0; $i -lt $n; $i++) { $a[$i] = [BitConverter]::ToInt32((Nbt-ReadBE $S 4), 0) }
      return , $a
    }
    12 {
      $n = [BitConverter]::ToInt32((Nbt-ReadBE $S 4), 0)
      $a = New-Object long[] $n
      for ($i = 0; $i -lt $n; $i++) { $a[$i] = [BitConverter]::ToInt64((Nbt-ReadBE $S 8), 0) }
      return , $a
    }
    default { throw "NBT: ukjent taggtype $Type" }
  }
}

# Read-Nbt <bytes>: rot-taggen (en compound)
function Read-Nbt([byte[]]$Bytes) {
  if ($Bytes.Length -ge 2 -and $Bytes[0] -eq 0x1F -and $Bytes[1] -eq 0x8B) { throw "NBT: filen er komprimert (gzip)" }
  $S = @{ B = $Bytes; P = 0 }
  $type = [int](Nbt-ReadBytes $S 1)[0]
  if ($type -ne 10) { throw "NBT: roten er ikke en compound" }
  $name = Nbt-ReadString $S
  return (Nbt-Tag 10 $name (Nbt-ReadPayload $S 10))
}

# --- Skriving ---

function Nbt-WriteBE($Out, [byte[]]$Bytes) {
  if ([BitConverter]::IsLittleEndian) { [Array]::Reverse($Bytes) }
  $Out.Write($Bytes, 0, $Bytes.Length)
}

function Nbt-WriteString($Out, [string]$Text) {
  $ms = New-Object IO.MemoryStream
  foreach ($ch in $Text.ToCharArray()) {
    $c = [int]$ch
    if ($c -ge 1 -and $c -lt 0x80) { $ms.WriteByte($c) }
    elseif ($c -lt 0x800) { $ms.WriteByte(0xC0 -bor ($c -shr 6)); $ms.WriteByte(0x80 -bor ($c -band 0x3F)) }
    else { $ms.WriteByte(0xE0 -bor ($c -shr 12)); $ms.WriteByte(0x80 -bor (($c -shr 6) -band 0x3F)); $ms.WriteByte(0x80 -bor ($c -band 0x3F)) }
  }
  if ($ms.Length -gt 65535) { throw "NBT: for lang streng" }
  Nbt-WriteBE $Out ([BitConverter]::GetBytes([uint16]$ms.Length))
  $b = $ms.ToArray()
  $Out.Write($b, 0, $b.Length)
}

function Nbt-WritePayload($Out, [int]$Type, $Value) {
  switch ($Type) {
    1 { $Out.WriteByte([byte]([sbyte]$Value -band 0xFF)) }
    2 { Nbt-WriteBE $Out ([BitConverter]::GetBytes([int16]$Value)) }
    3 { Nbt-WriteBE $Out ([BitConverter]::GetBytes([int32]$Value)) }
    4 { Nbt-WriteBE $Out ([BitConverter]::GetBytes([int64]$Value)) }
    5 { Nbt-WriteBE $Out ([BitConverter]::GetBytes([single]$Value)) }
    6 { Nbt-WriteBE $Out ([BitConverter]::GetBytes([double]$Value)) }
    7 {
      $b = [byte[]]$Value
      Nbt-WriteBE $Out ([BitConverter]::GetBytes([int32]$b.Length))
      $Out.Write($b, 0, $b.Length)
    }
    8 { Nbt-WriteString $Out ([string]$Value) }
    9 {
      # Items er en liste med lister (compound-elementer); @() på den gir feil i PowerShell, så tell direkte
      $count = 0
      if ($Value.Items -is [Collections.ICollection]) { $count = $Value.Items.Count }
      $elem = [int]$Value.ElemType
      if ($count -eq 0) { $elem = 0 } elseif ($elem -eq 0) { throw "NBT: liste uten elementtype" }
      $Out.WriteByte([byte]$elem)
      Nbt-WriteBE $Out ([BitConverter]::GetBytes([int32]$count))
      foreach ($it in $Value.Items) { Nbt-WritePayload $Out $elem $it }
    }
    10 {
      foreach ($t in $Value) {
        $Out.WriteByte([byte]$t.Type)
        Nbt-WriteString $Out $t.Name
        Nbt-WritePayload $Out $t.Type $t.Value
      }
      $Out.WriteByte(0)
    }
    11 {
      $a = [int[]]$Value
      Nbt-WriteBE $Out ([BitConverter]::GetBytes([int32]$a.Length))
      foreach ($x in $a) { Nbt-WriteBE $Out ([BitConverter]::GetBytes([int32]$x)) }
    }
    12 {
      $a = [long[]]$Value
      Nbt-WriteBE $Out ([BitConverter]::GetBytes([int32]$a.Length))
      foreach ($x in $a) { Nbt-WriteBE $Out ([BitConverter]::GetBytes([int64]$x)) }
    }
    default { throw "NBT: ukjent taggtype $Type" }
  }
}

# Write-Nbt <rot-tagg>: bytene
function Write-Nbt($Root) {
  $ms = New-Object IO.MemoryStream
  $ms.WriteByte(10)
  Nbt-WriteString $ms $Root.Name
  Nbt-WritePayload $ms 10 $Root.Value
  return , $ms.ToArray()
}

# Tagg med navnet i en compound (liste med tagger), eller $null
function Nbt-Get($Compound, [string]$Name) {
  foreach ($t in $Compound) { if ($t.Name -eq $Name) { return $t } }
  return $null
}

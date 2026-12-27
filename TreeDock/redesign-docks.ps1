[CmdletBinding()]
param([switch]$NoLaunch)

$ErrorActionPreference='Stop'
$root=$PSScriptRoot.Replace('\','/')
$skinRoot="$root/Rainmeter/Skins/TreeDock"
$archiveRoot="$root/Rainmeter/Backups"
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
# Rainmeter is DPI virtualized: these are logical pixels, not the physical 2560x1600.
$screen=[Windows.Forms.Screen]::PrimaryScreen
$screenWidth=$screen.Bounds.Width
$screenHeight=$screen.Bounds.Height
$taskbarHeight=[Math]::Max(0,$screen.Bounds.Bottom-$screen.WorkingArea.Bottom)
if($taskbarHeight -eq 0){$taskbarHeight=48}
$leftHeight=$screenHeight-32-$taskbarHeight
$topCapacity=[Math]::Min([Math]::Max(0,[int][Math]::Floor(($screenWidth-520)/35)),[Math]::Max(0,[int][Math]::Floor(($screenWidth-42)/35)))
# Leave the bottom of the left dock free for the QQ Music visualizer.
$leftCapacity=[Math]::Max(0,[int][Math]::Floor(($leftHeight-130)/35)-4)
$w=New-Object -ComObject WScript.Shell
$cp=[Environment]::GetFolderPath('CommonPrograms')
$ap=[Environment]::GetFolderPath('Programs')
$excluded='Administrative Tools|Accessibility|Windows PowerShell|Office Tools|Startup|System Tools|Git\\|Accessories|Slamtec|VMware\\'
# Respect the user's explicit display list instead of refilling removed shortcuts.
$preferences=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'dock-preferences.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$hiddenTopApps=@($preferences.HiddenApplications)
$visibleApplications=@($preferences.VisibleApplications)
$links=Get-ChildItem $ap,$cp -Filter '*.lnk' -Recurse -ErrorAction SilentlyContinue | Where-Object {
 $_.FullName -notmatch $excluded -and $_.BaseName -notmatch '卸载|政策|手册|Help|Release Notes|Skype|Publisher|OneDrive|Rainmeter|QQ音乐|听歌识曲' -and $hiddenTopApps -notcontains $_.BaseName -and $visibleApplications -contains $_.BaseName
}
$priority=@('Google Chrome','Microsoft Edge','微信','飞书','Codex','Cursor','Visual Studio Code','Excel','Word','PowerPoint','Snipaste','DeepSeek Harness','VMware Workstation Pro','TIM','Acrobat Reader','EV录屏','ZCode','CC Switch','FlClash','7-Zip File Manager','Outlook (classic)','OneNote','Access')
$items=New-Object System.Collections.Generic.List[object]
$seen=@{}
foreach($name in $priority){
 $lnk=$links | Where-Object {$_.BaseName -ieq $name} | Select-Object -First 1
 if($name -eq 'Codex' -and $visibleApplications -contains $name -and $hiddenTopApps -notcontains $name -and (Test-Path -LiteralPath "$root/Codex.lnk" -PathType Leaf)){
  $lnk=Get-Item -LiteralPath "$root/Codex.lnk"
 }
 if($lnk){
  $s=$w.CreateShortcut($lnk.FullName)
  if($s.TargetPath -and (Test-Path -LiteralPath $s.TargetPath -PathType Leaf) -and -not $seen.ContainsKey($s.TargetPath)){
   $items.Add([pscustomobject]@{Name=$name;Path=$lnk.FullName;Target=$s.TargetPath;Icon=$s.IconLocation})
   $seen[$s.TargetPath]=$true
  }
 }
}
foreach($lnk in ($links | Sort-Object BaseName)){
 $s=$w.CreateShortcut($lnk.FullName)
 if($s.TargetPath -and (Test-Path -LiteralPath $s.TargetPath -PathType Leaf) -and -not $seen.ContainsKey($s.TargetPath) -and $items.Count -lt ($topCapacity+$leftCapacity)){
  $items.Add([pscustomobject]@{Name=$lnk.BaseName;Path=$lnk.FullName;Target=$s.TargetPath;Icon=$s.IconLocation})
  $seen[$s.TargetPath]=$true
 }
}
# Divide only the explicitly visible apps; the folder remains a separate shortcut.
$ordered=New-Object System.Collections.Generic.List[object]
foreach($name in $visibleApplications){
 foreach($app in $items){if($app.Name -eq $name){[void]$ordered.Add($app)}}
}
$topTarget=[int][Math]::Ceiling($ordered.Count/2.0)
$topTarget=[Math]::Max($ordered.Count-$leftCapacity,[Math]::Min($topCapacity,$topTarget))
if($topTarget -gt $topCapacity -or ($ordered.Count-$topTarget) -gt $leftCapacity){throw 'Visible apps exceed dock capacity.'}
$topList=New-Object System.Collections.Generic.List[object]
$leftList=New-Object System.Collections.Generic.List[object]
for($n=0;$n -lt $ordered.Count;$n++){
 if($n -lt $topTarget){[void]$topList.Add($ordered[$n])}else{[void]$leftList.Add($ordered[$n])}
}
# Keep the browser easy to reach at the top of the left dock.
$edge=$leftList | Where-Object {$_.Name -eq 'Microsoft Edge'} | Select-Object -First 1
if($edge){[void]$leftList.Remove($edge);$leftList.Insert(0,$edge)}
$items=New-Object System.Collections.Generic.List[object]
foreach($app in $topList){[void]$items.Add($app)}
foreach($app in $leftList){[void]$items.Add($app)}
$topCount=$topList.Count
$resources="$root/Rainmeter/Skins/TreeDock/@Resources"
New-Item -ItemType Directory -Force -Path "$resources/Icons","$skinRoot/Top","$skinRoot/Left" | Out-Null
foreach($iconName in 'left0','top0'){
 $iconPath="$resources/Icons/$iconName.png"
 if(Test-Path -LiteralPath $iconPath){continue}
 $ico=[Drawing.Icon]::ExtractAssociatedIcon((Join-Path $env:WINDIR 'explorer.exe'))
 $bmp=$ico.ToBitmap()
 try{$bmp.Save($iconPath,[Drawing.Imaging.ImageFormat]::Png)}finally{$bmp.Dispose();$ico.Dispose()}
}
$i=0
foreach($a in $items){
 $target=$a.Target
 if($a.Name -eq 'Codex'){
  try{
   $pkg=Get-AppxPackage 'OpenAI.Codex' -ErrorAction Stop | Select-Object -First 1
   if($pkg -and (Test-Path -LiteralPath (Join-Path $pkg.InstallLocation 'app\ChatGPT.exe'))){
    $target=Join-Path $pkg.InstallLocation 'app\ChatGPT.exe'
   }
  }catch{}
 }
 try{
  $ico=[Drawing.Icon]::ExtractAssociatedIcon($target)
  $bmp=$ico.ToBitmap()
  $bmp.Save("$resources/Icons/app$i.png",[Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose();$ico.Dispose()
 }catch{Copy-Item "$resources/Icons/top0.png" "$resources/Icons/app$i.png"}
 $i++
}
function WriteSkin($side,$text){
 $file="$root/Rainmeter/Skins/TreeDock/$side/$side.ini"
 [IO.File]::WriteAllText($file,$text,[Text.Encoding]::Unicode)
}
$top=@'
[Rainmeter]
Update=40
AccurateText=1
DynamicWindowSize=1
OnRefreshAction=["__ROOT__/TreeDockMusic.exe"]["__ROOT__/TreeDockStartup.exe" "-File" "__ROOT__/dock-glass.ps1"]["__ROOT__/TreeDockServices.exe"]

[Background]
Meter=Shape
UpdateDivider=-1
Shape=Rectangle 0,0,(#SCREENAREAWIDTH#-320),32 | Fill Color 255,255,255,36 | StrokeWidth 0

[Windows]
Meter=Shape
UpdateDivider=-1
Shape=Rectangle 11,10,5,5 | Fill Color 0,120,215 | StrokeWidth 0
Shape2=Rectangle 18,10,5,5 | Fill Color 0,120,215 | StrokeWidth 0
Shape3=Rectangle 11,17,5,5 | Fill Color 0,120,215 | StrokeWidth 0
Shape4=Rectangle 18,17,5,5 | Fill Color 0,120,215 | StrokeWidth 0
LeftMouseUpAction=["__ROOT__/StartMenuButton.exe"]
ToolTipText=开始菜单
MouseActionCursor=1

'@
$left=@'
[Rainmeter]
Update=50
AccurateText=1
DynamicWindowSize=1
OnRefreshAction=["__ROOT__/TreeDockStartup.exe" "-File" "__ROOT__/dock-glass.ps1"]["__ROOT__/TreeDockServices.exe"]

[Variables]
CodexCount=0

[Background]
Meter=Shape
UpdateDivider=-1
Shape=Rectangle 0,0,34,__LEFTHEIGHT__ | Fill Color 255,255,255,36 | StrokeWidth 0
LeftMouseUpAction=[!CommandMeasure MeasureVolumeScript "EndDrag()"]

'@
for($i=0;$i -lt $items.Count;$i++){
 $a=$items[$i]
 if($i -lt $topCount){$x=43+$i*35;$y=7}else{$x=7;$y=12+($i-$topCount)*35}
 $block=@"

[App$i]
Meter=Image
UpdateDivider=-1
ImageName=#@#Icons/app$i.png
X=$x
Y=$y
W=20
H=20
PreserveAspectRatio=1
LeftMouseUpAction=["$($a.Path)"]
MouseActionCursor=1
ToolTipText=$($a.Name)
MouseOverAction=[!SetOption App$i ImageTint "155,210,255"][!UpdateMeter App$i][!Redraw]
MouseLeaveAction=[!SetOption App$i ImageTint "255,255,255"][!UpdateMeter App$i][!Redraw]

"@
 if($i -lt $topCount){$top+=$block}else{$left+=$block}
}
# Use named fields; array concatenation can otherwise split the Downloads path.
$folders=@(
 [pscustomobject]@{Name='资源管理器';Path=(Join-Path $env:WINDIR 'explorer.exe');Icon='left0'}
)
$offset=[Math]::Max(0,$items.Count-$topCount)
$j=0
foreach($f in $folders){
 $y=12+($offset+$j)*35
 $left+=@"

[Folder$j]
Meter=Image
UpdateDivider=-1
ImageName=#@#Icons/$($f.Icon).png
X=7
Y=$y
W=20
H=20
LeftMouseUpAction=["$($f.Path)"]
ToolTipText=$($f.Name)
MouseActionCursor=1

"@
 $j++
}
$left+=@'

[AllApps]
Meter=Shape
Shape=Rectangle 4,4,4,4 | Fill Color 55,68,86 | StrokeWidth 0
Shape2=Rectangle 10,4,4,4 | Fill Color 55,68,86 | StrokeWidth 0
Shape3=Rectangle 4,10,4,4 | Fill Color 55,68,86 | StrokeWidth 0
Shape4=Rectangle 10,10,4,4 | Fill Color 55,68,86 | StrokeWidth 0
X=10
Y=__ALLAPPSY__
LeftMouseUpAction=["explorer.exe" "shell:AppsFolder"]
ToolTipText=所有应用
MouseActionCursor=1

[MeasureCodexScript]
Measure=Script
ScriptFile=#@#CodexLabel.lua
UpdateDivider=20

[MeasureTick]
Measure=Calc
Formula=(MeasureTick+1)%100000

[MeasureH0]
Measure=Calc
Formula=Min(12,#CodexCount#*(1.4+2.8*Abs(Sin(MeasureTick*(0.16+#CodexCount#*0.08)))))
DynamicVariables=1

[MeasureH1]
Measure=Calc
Formula=Min(12,#CodexCount#*(1.4+2.8*Abs(Sin(MeasureTick*(0.16+#CodexCount#*0.08)+1.4))))
DynamicVariables=1

[MeasureH2]
Measure=Calc
Formula=Min(12,#CodexCount#*(1.4+2.8*Abs(Sin(MeasureTick*(0.16+#CodexCount#*0.08)+2.8))))
DynamicVariables=1

[MeasureH3]
Measure=Calc
Formula=Min(12,#CodexCount#*(1.4+2.8*Abs(Sin(MeasureTick*(0.16+#CodexCount#*0.08)+4.2))))
DynamicVariables=1

[MeasureVolume]
Measure=Plugin
OnChangeAction=[!UpdateMeter VolumeFill][!Redraw]
Plugin=Win7Audio
MinValue=0
MaxValue=100

[MeasureVolumeScript]
Measure=Script
ScriptFile=#@#VolumeBar.lua
UpdateDivider=10

[VolumeIcon]
Meter=Shape
UpdateDivider=-1
X=8
Y=__VOLUMEICONY__
Shape=Rectangle 2,6,4,6,1 | Fill Color 28,34,44,230 | StrokeWidth 0
Shape2=Path Cone | Fill Color 28,34,44,230 | StrokeWidth 0
Shape3=Arc 13,4,13,14,4,5,0,0 | Stroke Color 28,34,44,230 | StrokeWidth 1.2 | Fill Color 0,0,0,0
Cone=6,6 | LineTo 11,2 | LineTo 11,16 | LineTo 6,12 | ClosePath 1
LeftMouseUpAction=[!CommandMeasure MeasureVolume "ToggleMute"][!UpdateMeasure MeasureVolume][!Redraw]
MouseScrollUpAction=[!CommandMeasure MeasureVolume "ChangeVolume 5"][!UpdateMeasure MeasureVolume][!Redraw]
MouseScrollDownAction=[!CommandMeasure MeasureVolume "ChangeVolume -5"][!UpdateMeasure MeasureVolume][!Redraw]
MouseActionCursor=1
ToolTipText=Volume

[VolumeTrack]
Meter=Shape
UpdateDivider=-1
X=14
Y=__VOLUMEY__
W=6
H=__VOLUMEH__
Shape=Rectangle 0,0,6,__VOLUMEH__,3 | Fill Color 40,48,60,55 | StrokeWidth 0
ToolTipText=Volume

[VolumeFill]
Meter=Bar
UpdateDivider=-1
MeasureName=MeasureVolume
X=14
Y=__VOLUMEY__
W=6
H=__VOLUMEH__
BarOrientation=Vertical
BarColor=70,150,220
SolidColor=0,0,0,1
ToolTipText=Volume

__VOLUMEHITS__
[MeasureToken]
Measure=Script
ScriptFile=#@#TokenBar.lua
UpdateDivider=20

[MeasureTokenValue]
Measure=Calc
Formula=MeasureToken
MinValue=0
MaxValue=1

[TokenTrack]
Meter=Shape
X=14
Y=__TOKENY__
W=6
H=__TOKENH__
Shape=Rectangle 0,0,6,__TOKENH__,3 | Fill Color 40,48,60,55 | StrokeWidth 0
ToolTipText=Token API 剩余 / $400

[TokenFill]
Meter=Bar
MeasureName=MeasureTokenValue
X=14
Y=__TOKENY__
W=6
H=__TOKENH__
BarOrientation=Vertical
BarColor=34,150,84
SolidColor=0,0,0,1
ToolTipText=Token API 剩余 / $400

[CodexBeat0]
Meter=Shape
DynamicVariables=1
X=10
Y=__BEATY__
Shape=Rectangle 0,(12-[MeasureH0]),2,[MeasureH0],1 | Fill Color 0,0,0,230 | StrokeWidth 0

[CodexBeat1]
Meter=Shape
DynamicVariables=1
X=14
Y=__BEATY__
Shape=Rectangle 0,(12-[MeasureH1]),2,[MeasureH1],1 | Fill Color 0,0,0,230 | StrokeWidth 0

[CodexBeat2]
Meter=Shape
DynamicVariables=1
X=18
Y=__BEATY__
Shape=Rectangle 0,(12-[MeasureH2]),2,[MeasureH2],1 | Fill Color 0,0,0,230 | StrokeWidth 0

[CodexBeat3]
Meter=Shape
DynamicVariables=1
X=22
Y=__BEATY__
Shape=Rectangle 0,(12-[MeasureH3]),2,[MeasureH3],1 | Fill Color 0,0,0,230 | StrokeWidth 0

[CodexIcon]
Meter=Image
UpdateDivider=-1
ImageName=#@#Icons/codex.png
X=4
Y=__CODEXY__
W=26
H=26
PreserveAspectRatio=1
LeftMouseUpAction=["__CODEXLAUNCH__"]
MouseActionCursor=1
ToolTipText=打开 Codex

[CodexBadge]
Meter=String
X=17
Y=__BADGEY__
W=34
StringAlign=Center
FontFace=Segoe UI
FontSize=8
FontColor=0,0,0
StringStyle=Bold
AntiAlias=1
DynamicVariables=1
Text=[&MeasureCodexScript:GetLabel()]
LeftMouseUpAction=["__CODEXLAUNCH__"]
MouseActionCursor=1
ToolTipText=打开 Codex
'@
$qqTargetCheck=''
$settingsFile=Join-Path $PSScriptRoot 'install.json'
if(Test-Path -LiteralPath $settingsFile){
 $qqTargetCheck=[string](Get-Content -LiteralPath $settingsFile -Raw -Encoding UTF8 | ConvertFrom-Json).Qq
}
$qqLaunch=$qqTargetCheck
if(!$qqTargetCheck -or !(Test-Path -LiteralPath $qqTargetCheck -PathType Leaf)){
 $qqLinkCheck=Get-ChildItem $ap,$cp -Filter '*.lnk' -Recurse -ErrorAction SilentlyContinue | Where-Object {$_.BaseName -in 'QQ音乐','QQMusic'} | Select-Object -First 1
 if($qqLinkCheck){
  $qqLaunch=$qqLinkCheck.FullName
  $qqTargetCheck=$w.CreateShortcut($qqLaunch).TargetPath
 }
}
if ($qqTargetCheck -and (Test-Path -LiteralPath $qqTargetCheck -PathType Leaf)) {
$qqIconSource=$qqTargetCheck
try{
 $ico=[Drawing.Icon]::ExtractAssociatedIcon($qqIconSource)
 $bmp=$ico.ToBitmap()
 $bmp.Save("$resources/Icons/qqmusic.png",[Drawing.Imaging.ImageFormat]::Png)
 $bmp.Dispose();$ico.Dispose()
}catch{Copy-Item -LiteralPath "$resources/Icons/top0.png" -Destination "$resources/Icons/qqmusic.png" -Force}
$musicX=43+$topCount*35
$textX=$musicX+26
$textW=78
$btn=16
$prevX=$textX+$textW+6
$playX=$prevX+$btn+3
$nextX=$playX+$btn+3
$waveX=$nextX+$btn+8
$seekX=$prevX
$seekW=$nextX+$btn-$prevX
$top+=@"

[MeasureNow]
Measure=Plugin
Plugin=WebParser
URL=file://#@#nowplaying.txt
CodePage=65001
RegExp=(?s)^([^\r\n]*)\r?\n([^\r\n]*)\r?\n(\d+)\r?\n([0-9.]+)
UpdateRate=4

[MeasureSong]
Measure=Plugin
OnChangeAction=[!UpdateMeter Song][!Redraw]
Plugin=WebParser
URL=[MeasureNow]
StringIndex=1

[MeasureArtist]
Measure=Plugin
OnChangeAction=[!UpdateMeter Artist][!Redraw]
Plugin=WebParser
URL=[MeasureNow]
StringIndex=2

[MusicIcon]
Meter=Image
UpdateDivider=-1
ImageName=#@#Icons/qqmusic.png
X=$musicX
Y=6
W=20
H=20
PreserveAspectRatio=1
LeftMouseUpAction=["$qqLaunch"]
MouseActionCursor=1
ToolTipText=QQ音乐
MouseOverAction=[!SetOption MusicIcon ImageTint "155,210,255"][!UpdateMeter MusicIcon][!Redraw]
MouseLeaveAction=[!SetOption MusicIcon ImageTint "255,255,255"][!UpdateMeter MusicIcon][!Redraw]

[Song]
Meter=String
UpdateDivider=-1
MeasureName=MeasureSong
X=$textX
Y=1
W=$textW
H=15
FontFace=Microsoft YaHei UI
FontSize=9
FontColor=28,34,44
StringStyle=Bold
AntiAlias=1
ClipString=1
Text=%1
Substitute="":"QQ音乐"
LeftMouseUpAction=["$qqLaunch"]
MouseActionCursor=1

[Artist]
Meter=String
UpdateDivider=-1
MeasureName=MeasureArtist
X=$textX
Y=16
W=$textW
H=14
FontFace=Microsoft YaHei UI
FontSize=8
FontColor=86,96,112
AntiAlias=1
ClipString=1
Text=%1
Substitute="":"未在播放"
LeftMouseUpAction=["$qqLaunch"]
MouseActionCursor=1

[MeasurePlaying]
Measure=Plugin
Plugin=WebParser
URL=[MeasureNow]
StringIndex=3

; Keep state polling independent so playback can restart the dormant visualizer.
[MeasurePlayGate]
Measure=Calc
Formula=MeasurePlaying
IfCondition=MeasurePlayGate = 1
IfTrueAction=[!HideMeter BtnPlay][!ShowMeter BtnPause][!SetOptionGroup MusicWave UpdateDivider 1][!UpdateMeasureGroup MusicWave][!UpdateMeterGroup MusicWave][!Redraw]
IfFalseAction=[!ShowMeter BtnPlay][!HideMeter BtnPause][!SetOptionGroup MusicWave UpdateDivider -1][!UpdateMeasureGroup MusicWave][!UpdateMeterGroup MusicWave][!Redraw]
IfConditionMode=0

[BtnPrev]
Meter=Shape
UpdateDivider=-1
X=$prevX
Y=8
Shape=Rectangle 0,0,16,16,4 | Fill Color 32,40,52,28 | StrokeWidth 0
Shape2=Path Prev | StrokeWidth 0 | Fill Color 36,44,56
Prev=11,2 | LineTo 3,8 | LineTo 11,14 | ClosePath 1
LeftMouseUpAction=["powershell.exe" "-NoProfile" "-ExecutionPolicy" "Bypass" "-WindowStyle" "Hidden" "-File" "$root/qq-nowplaying.ps1" "-Command" "Previous"]
MouseActionCursor=1
ToolTipText=上一首

[BtnPlay]
Meter=Shape
UpdateDivider=-1
X=$playX
Y=8
Shape=Rectangle 0,0,16,16,4 | Fill Color 32,40,52,28 | StrokeWidth 0
Shape2=Path Play | StrokeWidth 0 | Fill Color 36,44,56
Play=4,2 | LineTo 13,8 | LineTo 4,14 | ClosePath 1
LeftMouseUpAction=["powershell.exe" "-NoProfile" "-ExecutionPolicy" "Bypass" "-WindowStyle" "Hidden" "-File" "$root/qq-nowplaying.ps1" "-Command" "Toggle"]
MouseActionCursor=1
ToolTipText=播放

[BtnPause]
Meter=Shape
UpdateDivider=-1
X=$playX
Y=8
Hidden=1
Shape=Rectangle 0,0,16,16,4 | Fill Color 32,40,52,28 | StrokeWidth 0
Shape2=Rectangle 3,3,3,10,1 | Fill Color 36,44,56 | StrokeWidth 0
Shape3=Rectangle 10,3,3,10,1 | Fill Color 36,44,56 | StrokeWidth 0
LeftMouseUpAction=["powershell.exe" "-NoProfile" "-ExecutionPolicy" "Bypass" "-WindowStyle" "Hidden" "-File" "$root/qq-nowplaying.ps1" "-Command" "Toggle"]
MouseActionCursor=1
ToolTipText=暂停

[BtnNext]
Meter=Shape
UpdateDivider=-1
X=$nextX
Y=8
Shape=Rectangle 0,0,16,16,4 | Fill Color 32,40,52,28 | StrokeWidth 0
Shape2=Path Next | StrokeWidth 0 | Fill Color 36,44,56
Next=5,2 | LineTo 13,8 | LineTo 5,14 | ClosePath 1
LeftMouseUpAction=["powershell.exe" "-NoProfile" "-ExecutionPolicy" "Bypass" "-WindowStyle" "Hidden" "-File" "$root/qq-nowplaying.ps1" "-Command" "Next"]
MouseActionCursor=1
ToolTipText=下一首

[MeasureProgress]
Measure=Plugin
Plugin=WebParser
URL=[MeasureNow]
StringIndex=4

[MeasureProgressValue]
Measure=Calc
OnChangeAction=[!UpdateMeter SeekFill][!Redraw]
Formula=MeasureProgress
MinValue=0
MaxValue=1

[MeasureSeekRatio]
Measure=Calc
Formula=0
UpdateDivider=-1

[SeekTrack]
Meter=Shape
UpdateDivider=-1
X=$seekX
Y=26
Shape=Rectangle 0,1,$seekW,3,1.5 | Fill Color 40,48,60,80 | StrokeWidth 0

[SeekFill]
Meter=Bar
UpdateDivider=-1
MeasureName=MeasureProgressValue
X=$($seekX+1)
Y=27
W=$($seekW-2)
H=3
BarOrientation=Horizontal
BarColor=92,176,232,255
SolidColor=0,0,0,1

[SeekHit]
Meter=Shape
UpdateDivider=-1
DynamicVariables=1
X=$seekX
Y=23
Shape=Rectangle 0,0,$seekW,9 | Fill Color 0,0,0,1 | StrokeWidth 0
LeftMouseUpAction=[!SetOption MeasureSeekRatio Formula "(Max(0,Min(0.99,(`$MouseX`$-$seekX)/$seekW)))"][!UpdateMeasure MeasureSeekRatio]["powershell.exe" "-NoProfile" "-ExecutionPolicy" "Bypass" "-WindowStyle" "Hidden" "-File" "$root/qq-nowplaying.ps1" "-Command" "Seek" "-MouseX" "`$MouseX`$" "-Origin" "$seekX" "-Width" "$seekW"]
MouseActionCursor=1
ToolTipText=拖动调整进度

"@
$waveRight=$screenWidth-470
$waveSpan=[Math]::Max(72,$waveRight-$waveX)
$barW=2
$gap=2
$barCount=[Math]::Max(16,[int][Math]::Floor(($waveSpan+$gap)/($barW+$gap)))
$top+=@"

[MeasureAudio]
Measure=Plugin
Group=MusicWave
UpdateDivider=-1
Plugin=AudioLevel
Port=Output
FFTSize=1024
FFTOverlap=512
FFTAttack=40
FFTDecay=260
Bands=$barCount
FreqMin=80
FreqMax=8000
Sensitivity=70

"@
for($b=0;$b -lt $barCount;$b++){
 $x=$waveX+$b*($barW+$gap)
 $center=[Math]::Abs(($b/([Math]::Max(1,$barCount-1)))*2-1)
 $green=[int](176-28*$center)
 $red=[int](18+16*(1-$center))
 $color="$red,$green,118"
 $top+=@"

[MeasureBand$b]
Measure=Plugin
Group=MusicWave
UpdateDivider=-1
Plugin=AudioLevel
Parent=MeasureAudio
Type=Band
BandIdx=$b

[MeasureVis$b]
Measure=Calc
Group=MusicWave
UpdateDivider=-1
Formula=0.22+0.78*MeasurePlaying*Min(1,MeasureBand$b*2.05)
MinValue=0
MaxValue=1

[Bar$b]
Meter=Shape
Group=MusicWave
UpdateDivider=-1
DynamicVariables=1
X=$x
Y=7
Shape=Rectangle 0,((1-[MeasureVis$b])*9),2,([MeasureVis$b]*18),1 | Fill Color $color,210 | StrokeWidth 0
LeftMouseUpAction=["$qqLaunch"]
MouseActionCursor=1
ToolTipText=QQ音乐音波

"@
}

}
$top=$top.Replace('__ROOT__',$root)
$left=$left.Replace('__ROOT__',$root)
if (-not ($qqTargetCheck -and (Test-Path -LiteralPath $qqTargetCheck -PathType Leaf))) {
    $top = [regex]::Replace($top, '\["[^"]*qq-nowplaying\.ps1"\]', '')
    $left = [regex]::Replace($left, '\["[^"]*qq-nowplaying\.ps1"\]', '')
}
$codexLaunch="$root/Codex.lnk"
foreach($a in $items){ if($a.Name -eq 'Codex'){ $codexLaunch=$a.Path.Replace('\','/') } }
try{
 $codexPkg=Get-AppxPackage 'OpenAI.Codex' | Select-Object -First 1
 $codexExe=Join-Path $codexPkg.InstallLocation 'app\ChatGPT.exe'
 if(Test-Path -LiteralPath $codexExe){
  $ico=[Drawing.Icon]::ExtractAssociatedIcon($codexExe)
  $bmp=$ico.ToBitmap()
  $bmp.Save("$resources/Icons/codex.png",[Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose();$ico.Dispose()
 }
}catch{}
$allAppsY=$leftHeight-30
$codexY=$leftHeight-40
$beatY=$codexY-14
$tokenH=90
$tokenY=$beatY-12-$tokenH
$volumeH=80
$volumeY=$codexY-16-$volumeH
$volumeIconY=$volumeY-22
$sliceCount=16
$sliceH=[int]($volumeH/$sliceCount)
$volumeHits=New-Object System.Text.StringBuilder
for($i=0;$i -lt $sliceCount;$i++){
 $pct=[int][Math]::Round((($sliceCount-1-$i)/[double]($sliceCount-1))*100)
 $hitY=$volumeY+$i*$sliceH
 [void]$volumeHits.Append(@"
[VolumeHit$i]
Meter=Shape
UpdateDivider=-1
X=2
Y=$hitY
W=30
H=$sliceH
Shape=Rectangle 0,0,30,$sliceH | Fill Color 255,255,255,1 | StrokeWidth 0
LeftMouseDownAction=[!CommandMeasure MeasureVolumeScript "Begin($pct)"]
MouseOverAction=[!CommandMeasure MeasureVolumeScript "Drag($pct)"]
LeftMouseUpAction=[!CommandMeasure MeasureVolumeScript "EndDrag()"]
MouseScrollUpAction=[!CommandMeasure MeasureVolume "ChangeVolume 5"][!UpdateMeasure MeasureVolume][!Redraw]
MouseScrollDownAction=[!CommandMeasure MeasureVolume "ChangeVolume -5"][!UpdateMeasure MeasureVolume][!Redraw]
MouseActionCursor=1

"@)
}
# Keep the requested launcher and volume control; do not restore unused widgets.
$left=[regex]::Replace($left,'(?ms)^\[(?:AllApps|MeasureCodexScript|MeasureTick|MeasureH[0-3]|MeasureToken|MeasureTokenValue|TokenTrack|TokenFill|CodexBeat[0-3]|CodexBadge)\]\r?\n.*?(?=^\[|\z)','')
$left=$left.Replace('__LEFTHEIGHT__',[string]$leftHeight).Replace('__ALLAPPSY__',[string]$allAppsY).Replace('__CODEXY__',[string]$codexY).Replace('__BADGEY__',[string]($allAppsY-24)).Replace('__BEATY__',[string]$beatY).Replace('__TOKENY__',[string]$tokenY).Replace('__TOKENH__',[string]$tokenH).Replace('__VOLUMEICONY__',[string]$volumeIconY).Replace('__VOLUMEY__',[string]$volumeY).Replace('__VOLUMEH__',[string]$volumeH).Replace('__VOLUMEHITS__',$volumeHits.ToString()).Replace('__CODEXLAUNCH__',$codexLaunch)
if(!(Test-Path -LiteralPath $codexLaunch -PathType Leaf) -or !(Test-Path -LiteralPath "$resources/Icons/codex.png")){
 $left=[regex]::Replace($left,'(?ms)^\[CodexIcon\]\r?\n.*?(?=^\[|\z)','')
}
if(!$qqTargetCheck -or !(Test-Path -LiteralPath $qqTargetCheck -PathType Leaf)){
 $top=$top.Replace('["'+$root+'/TreeDockMusic.exe"]','')
}
WriteSkin Top $top
WriteSkin Left $left
if(-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'StartMenuButton.exe') -PathType Leaf)){
$csc=Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
if(-not (Test-Path -LiteralPath $csc)){$csc=Join-Path $env:WINDIR 'Microsoft.NET/Framework/v4.0.30319/csc.exe'}
if(-not (Test-Path -LiteralPath $csc)){throw 'C# compiler unavailable for the Start menu button.'}
$rootWin=$PSScriptRoot
& $csc /nologo /target:winexe "/out:$rootWin\StartMenuButton.exe" "$rootWin\StartMenuButton.cs"
if($LASTEXITCODE -ne 0){throw 'Failed to compile the Start menu button.'}
}
# Keep historical skins outside SkinPath so Rainmeter cannot auto-select them.
New-Item -ItemType Directory -Force -Path $archiveRoot | Out-Null
foreach($side in 'Top','Left'){
	$oldSkin=Join-Path $skinRoot "$side/$side.before-redesign.ini"
	if(Test-Path -LiteralPath $oldSkin){
		$archivedSkin=Join-Path $archiveRoot "$side.before-redesign.ini"
		if(Test-Path -LiteralPath $archivedSkin){$archivedSkin=Join-Path $archiveRoot "$side.$(Get-Date -Format 'yyyyMMdd-HHmmss').before-redesign.ini"}
		Move-Item -LiteralPath $oldSkin -Destination $archivedSkin
	}
}
$ini=@'
[Rainmeter]
Language=2052
SkinPath=__SKINPATH__
DesktopWorkArea=34,32,0,__TASKBARHEIGHT__
DesktopWorkAreaType=1
Logging=1

[TreeDock\Top]
Active=1
WindowX=0
WindowY=0
AlwaysOnTop=2
Draggable=0
KeepOnScreen=1
ClickThrough=0
AlphaValue=255
SnapEdges=0

[TreeDock\Left]
Active=1
WindowX=0
WindowY=32
AlwaysOnTop=2
Draggable=0
KeepOnScreen=1
ClickThrough=0
AlphaValue=255
SnapEdges=0
'@
$ini=$ini.Replace('__SKINPATH__',(Join-Path $PSScriptRoot 'Rainmeter\Skins\')).Replace('__TASKBARHEIGHT__',[string]$taskbarHeight)
[IO.File]::WriteAllText("$root/Rainmeter/Rainmeter.ini",$ini,[Text.Encoding]::Unicode)
ConvertTo-Json -InputObject @($items.ToArray()) | Set-Content "$root/应用栏清单.json" -Encoding utf8
"Applications: $($items.Count); top: $topCount; left: $($items.Count-$topCount); folders: $($folders.Count)"
if(-not $NoLaunch){& (Join-Path $PSScriptRoot 'start-layout.ps1') -SkipRegenerate}

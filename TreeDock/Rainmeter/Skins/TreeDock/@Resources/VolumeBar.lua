local dragging = false
local previousPercent = nil

function Update()
    local measure = SKIN:GetMeasure("MeasureVolume")
    local value = 0
    if measure then
        value = measure:GetValue() or 0
    end
    local percent = math.floor(value + 0.5)
    if percent == previousPercent then return end
    previousPercent = percent
    local text = string.format("音量 %d%%    拖动或点击调节，滚轮加减，点击喇叭静音", percent)
    SKIN:Bang("!SetOption", "VolumeIcon", "ToolTipText", text)
    SKIN:Bang("!SetOption", "VolumeFill", "ToolTipText", text)
    SKIN:Bang("!SetOption", "VolumeTrack", "ToolTipText", text)
    SKIN:Bang("!UpdateMeter", "VolumeIcon")
    SKIN:Bang("!UpdateMeter", "VolumeFill")
    SKIN:Bang("!UpdateMeter", "VolumeTrack")
end

function Apply(pct)
    pct = tonumber(pct) or 0
    if pct < 0 then pct = 0 end
    if pct > 100 then pct = 100 end
    SKIN:Bang("!CommandMeasure", "MeasureVolume", "SetVolume " .. math.floor(pct + 0.5))
    SKIN:Bang("!UpdateMeasure", "MeasureVolume")
    SKIN:Bang("!UpdateMeter", "VolumeFill")
    SKIN:Bang("!Redraw")
end

function Begin(pct)
    dragging = true
    Apply(pct)
end

function Drag(pct)
    if dragging then
        Apply(pct)
    end
end

function EndDrag()
    dragging = false
end

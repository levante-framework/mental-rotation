-- Supplementary tables and figures are titled "Table S" / "Figure S", and
-- Quarto separates the title from the number with a no-break space, so labels
-- and references read "Table S 1". Remove that space to give "Table S1".

local nbsp = "\u{00A0}"

-- the number after the no-break space: a digit (Word) or \ref{...} (LaTeX)
local function is_number(el)
  return el and ((el.t == "Str" and el.text:match("^%d")) or
                 (el.t == "RawInline" and el.text:match("^\\ref{")))
end

function Inlines(els)
  for i = #els - 2, 1, -1 do
    if els[i].t == "Str" and els[i].text:match("S$") and
       els[i + 1].t == "Str" and els[i + 1].text == nbsp and is_number(els[i + 2]) then
      els:remove(i + 1)
    end
  end
  return els
end

-- the same space inside a single string ("S\u{00A0}1:")
function Str(el)
  local s = el.text:gsub("S" .. nbsp .. "(%d)", "S%1")
  if s ~= el.text then return pandoc.Str(s) end
end

-- LaTeX caption labels are typeset by the caption package, not from the AST
function Meta(meta)
  if quarto.doc.is_format("pdf") then
    quarto.doc.include_text("in-header", [[
\DeclareCaptionLabelFormat{nospace}{#1#2}
\captionsetup[table]{labelformat=nospace}
\captionsetup[figure]{labelformat=nospace}
]])
  end
end

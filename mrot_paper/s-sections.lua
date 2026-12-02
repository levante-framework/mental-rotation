-- Number the supplement's sections "S1", "S1.1", ... in Word, to match table
-- and figure labels such as "Table S4.1" (crossref chapters: true numbers those
-- by top-level section). Quarto's number-sections cannot add a prefix in Word,
-- so the numbers are written into the heading text instead. The PDF numbers
-- its sections through LaTeX (see the supplement's header), so this filter
-- leaves LaTeX output alone. Headings marked {.unnumbered} are left as they are.

local counts = { 0, 0 }

function Header(el)
  if FORMAT:match("latex") then return nil end
  if el.level > 2 or el.classes:includes("unnumbered") then return nil end
  counts[el.level] = counts[el.level] + 1
  if el.level == 1 then counts[2] = 0 end
  local num = el.level == 1 and ("S" .. counts[1])
                             or ("S" .. counts[1] .. "." .. counts[2])
  el.content:insert(1, pandoc.Space())
  el.content:insert(1, pandoc.Str(num))
  return el
end

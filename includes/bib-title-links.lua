-- Quarto 2 does not turn `\href{url}{text}` in a BibTeX title into a link. The
-- reference list shows `\Href{url}` as text, with the case of the url changed.
-- This filter makes the link again. It reads the urls from the .bib files, so
-- that the link has the url as it was written.

local function read_urls(paths)
  local urls = {}
  for _, path in ipairs(paths) do
    local file = io.open(path, "r")
    if file then
      local text = file:read("a")
      file:close()
      for url in text:gmatch("\\href%s*{([^}]*)}") do
        urls[url:lower()] = url
      end
    end
  end
  return urls
end

local function bib_paths(meta)
  local bib = meta.bibliography
  local paths = {}
  if bib == nil then
    return paths
  end
  local root = quarto.project.directory or "."
  local entries = bib
  if pandoc.utils.type(bib) ~= "List" then
    entries = { bib }
  end
  for _, entry in ipairs(entries) do
    table.insert(paths, root .. "/" .. pandoc.utils.stringify(entry))
  end
  return paths
end

function Pandoc(doc)
  local urls = nil

  local function link_titles(inlines)
    local out = pandoc.List()
    local changed = false
    local i = 1
    while i <= #inlines do
      local el = inlines[i]
      local nxt = inlines[i + 1]
      local shown = nil
      if el.t == "Str" and el.text:find("\\[Hh]ref{") then
        -- The first url is the one to use. Some entries nest `\href` commands.
        shown = el.text:match("https?://[^}%s]+")
      end
      if shown then
        if urls == nil then
          urls = read_urls(bib_paths(doc.meta))
        end
        local key = shown:gsub("\\", ""):lower()
        local url = urls[key] or key
        -- What is left of the text after the `\href{...}` commands.
        local rest = el.text:gsub("\\[Hh]ref{[^}]*}", ""):gsub("^\\[Hh]ref{", ""):gsub("[{}]", "")
        if rest == "" and nxt and nxt.t == "Span" then
          out:insert(pandoc.Link(nxt.content, url))
          i = i + 2
        else
          -- The title is not in its own span: link the rest of this run of text.
          local text = pandoc.List()
          if rest ~= "" then
            text:insert(pandoc.Str(rest))
          end
          for k = i + 1, #inlines do
            text:insert(inlines[k])
          end
          out:insert(pandoc.Link(text, url))
          i = #inlines + 1
        end
        changed = true
      else
        out:insert(el)
        i = i + 1
      end
    end
    if changed then
      return out
    end
  end

  return doc:walk({
    Div = function(div)
      if div.classes:includes("csl-entry") then
        return div:walk({ Inlines = link_titles })
      end
    end
  })
end

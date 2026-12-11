--- MC Typst Preamble - Read and resolve Typst preambles
--- @module "preamble"
--- @license MIT
--- @copyright 2026 Mickaël Canouil
--- @author Mickaël Canouil
--- @version 1.0.0
--- @brief Shared preamble helpers used by both the typst-render and typst-math filters.
--- @description Pandoc parses every metadata string as Markdown, so a front
---   matter preamble arrives as inlines or blocks rather than as text. This
---   module recovers the text where it can be recovered exactly, and reports
---   the value where it cannot.

local M = {}

local EXTENSION_NAME = 'typst-render'

local log = require(quarto.utils.resolve_path('_vendor/quarto-lua-modules/logging.lua'):gsub('%.lua$', ''))
local paths = require(quarto.utils.resolve_path('_vendor/quarto-lua-modules/paths.lua'):gsub('%.lua$', ''))
local typst_cli = require(quarto.utils.resolve_path('_modules/typst-cli.lua'):gsub('%.lua$', ''))

--- Contents of preamble files read during this render pass, keyed by path.
local read_cache = {}

--- Characters that Pandoc's `smart` extension or escape handling put in place
--- of what was typed: right single quote, en dash, em dash, ellipsis, and
--- no-break space.
local LOSSY_CHARACTERS = { '\u{2019}', '\u{2013}', '\u{2014}', '\u{2026}', '\u{00A0}' }

--- Clear the file cache. Each filter calls this in its Meta pass.
function M.reset()
  read_cache = {}
end

--- Whether a list of inlines holds only `Str` and `Space` elements.
--- @param inlines pandoc.Inlines
--- @return boolean
local function is_plain_words(inlines)
  for _, inline in ipairs(inlines) do
    if inline.t ~= 'Str' and inline.t ~= 'Space' then
      return false
    end
  end
  return true
end

--- Whether a text holds a character that proves Markdown changed it.
--- @param text string
--- @return boolean
local function has_lossy_character(text)
  for _, character in ipairs(LOSSY_CHARACTERS) do
    if text:find(character, 1, true) then
      return true
    end
  end
  return false
end

--- Join a run of `Code` or `RawInline` elements separated by single
--- `SoftBreak` elements.
--- @param inlines pandoc.Inlines
--- @return string|nil Joined text, or nil when the inlines have another shape
local function join_code_run(inlines)
  local lines = {}
  for index, inline in ipairs(inlines) do
    if index % 2 == 1 then
      if inline.t ~= 'Code' and inline.t ~= 'RawInline' then
        return nil
      end
      lines[#lines + 1] = inline.text
    elseif inline.t ~= 'SoftBreak' then
      return nil
    end
  end
  if #inlines % 2 == 0 then
    return nil
  end
  return table.concat(lines, '\n')
end

--- Turn one metadata entry into the inlines it holds.
--- A `Blocks` value is accepted when it holds only `Para` and `Plain` blocks;
--- a `SoftBreak` joins consecutive blocks, so lines of code separated by a
--- blank line read as one run.
--- @param value any Metadata value
--- @return pandoc.Inlines|nil Inlines, or nil when the value has another shape
local function entry_inlines(value)
  local value_type = pandoc.utils.type(value)
  if value_type == 'Inlines' then
    return value
  end
  if value_type == 'Blocks' then
    local inlines = pandoc.Inlines({})
    for index, block in ipairs(value) do
      if block.t ~= 'Para' and block.t ~= 'Plain' then
        return nil
      end
      if index > 1 then
        inlines:insert(pandoc.SoftBreak())
      end
      inlines:extend(block.content)
    end
    return inlines
  end
  if value_type == 'string' then
    return pandoc.Inlines({ pandoc.Str(value) })
  end
  return nil
end

--- Read one metadata entry as verbatim text.
--- @param value any Metadata value
--- @param option string Option name, for the error message
--- @return string|nil Verbatim text, or nil when it is empty or rejected
local function read_entry(value, option)
  local inlines = entry_inlines(value)
  if inlines and #inlines == 0 then
    return nil
  end
  if inlines and is_plain_words(inlines) then
    local text = pandoc.utils.stringify(inlines)
    if not has_lossy_character(text) then
      return text
    end
  elseif inlines then
    local text = join_code_run(inlines)
    if text then
      return text
    end
  end
  log.log_error(
    EXTENSION_NAME,
    "'" .. option .. "' was read as Markdown and cannot be passed to Typst unchanged. "
    .. 'Put the code in a .typ file, or wrap each line in backticks.'
  )
  return nil
end

--- Read a preamble option from document metadata as verbatim text.
--- Each list item is read on its own, and a rejected item is skipped.
--- @param value any Metadata value: a single value or a list
--- @param option string Option name, for the error message
--- @return string[] Verbatim entries
function M.read_meta(value, option)
  local entries = {}
  if value == nil then
    return entries
  end
  local items = pandoc.utils.type(value) == 'List' and value or { value }
  for _, item in ipairs(items) do
    local text = read_entry(item, option)
    if text then
      entries[#entries + 1] = text
    end
  end
  return entries
end

--- Resolve a single preamble entry to Typst code.
--- A value that ends with `.typ` is a file path and its contents are read;
--- any other value is Typst code.
--- @param value string Typst code or path to a `.typ` file
--- @return string|nil Typst code, or nil when empty or unreadable
local function resolve_entry(value)
  if not value or value == '' then
    return nil
  end
  if not value:match('%.typ$') then
    return value
  end
  local file_path = paths.resolve_project_path(value)
  local content = read_cache[file_path]
  if content == nil then
    content = typst_cli.read_file(file_path)
    read_cache[file_path] = content or false
  end
  if content then
    return content
  end
  log.log_error(EXTENSION_NAME, 'Could not read preamble file: ' .. value)
  return nil
end

--- Resolve a preamble to Typst code.
--- @param value string|string[]|nil One entry or a list of entries
--- @return string|nil Typst code joined with newlines, or nil when empty
function M.resolve(value)
  if type(value) == 'string' then
    return resolve_entry(value)
  end
  if type(value) ~= 'table' then
    return nil
  end
  local parts = {}
  for _, entry in ipairs(value) do
    local resolved = resolve_entry(entry)
    if resolved then
      parts[#parts + 1] = resolved
    end
  end
  if #parts > 0 then
    return table.concat(parts, '\n')
  end
  return nil
end

return M

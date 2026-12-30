--- Compat - What Quarto 2 lacks, or gets wrong, for the Typst filters
--- @module "compat"
--- @license MIT
--- @copyright 2026 Mickaël Canouil
--- @author Mickaël Canouil

local M = {}

--- Check the output format.
--- Quarto 2 has no `quarto.format`. `quarto.doc.is_format` is public in both,
--- but Quarto 1 answers differently for `jats_archiving`, so its own function
--- is used when it exists.
--- @param name string One of 'html', 'latex', 'docx', 'powerpoint', 'typst', 'jats'
--- @return boolean
function M.is_output(name)
  if quarto.format then
    return quarto.format['is_' .. name .. '_output']()
  end
  return quarto.doc.is_format(name == 'powerpoint' and 'pptx' or name)
end

--- The value that removes a block. Quarto 2 has no `pandoc.Null`.
--- @return pandoc.Null|table
function M.nothing()
  return pandoc.Null and pandoc.Null() or {}
end

--- Whether this is a Quarto 2 whose `pandoc.path.join` keeps what comes before
--- an absolute segment (before 2.0.56). Every compilation path would be wrong.
--- @return boolean
function M.has_broken_path_join()
  return not quarto.format and pandoc.path.join({ '/a', '/b' }) ~= '/b'
end

return M

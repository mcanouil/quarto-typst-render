--- MC Typst Imports - Content of local Typst imports for cache keys
--- @module "imports"
--- @license MIT
--- @copyright 2026 Mickaël Canouil
--- @author Mickaël Canouil
--- @version 1.0.0
--- @brief Shared import scanning used by both the typst-render and typst-math filters.

local M = {}

local typst_cli = require(quarto.utils.resolve_path('_modules/typst-cli.lua'):gsub('%.lua$', ''))

--- Extract local file paths referenced by #import and #include statements.
--- Skips package imports (paths starting with @).
--- @param source string Typst source to scan
--- @return table List of unique local file path strings
local function extract_local_file_refs(source)
  local refs, seen = {}, {}
  local function add(path)
    if path:sub(1, 1) ~= '@' and not seen[path] then
      seen[path] = true
      refs[#refs + 1] = path
    end
  end
  for p in source:gmatch('#import%s*"([^"]+)"') do add(p) end
  for p in source:gmatch("#import%s*'([^']+)'") do add(p) end
  for p in source:gmatch('#include%s*"([^"]+)"') do add(p) end
  for p in source:gmatch("#include%s*'([^']+)'") do add(p) end
  return refs
end

--- Resolve an import path the way Typst does: a leading `/` is relative to the
--- project root, anything else to the folder of the file that imports it.
--- @param ref string Path as written in the #import or #include
--- @param root string Absolute Typst project root path
--- @param base_dir string Absolute folder of the importing file
--- @return string Absolute path with `.` and `..` collapsed
local function resolve_import_path(ref, root, base_dir)
  local joined = ref:sub(1, 1) == '/' and (root .. ref) or pandoc.path.join({ base_dir, ref })
  -- pandoc.path.normalize keeps `..`, so collapse it here: one file must map to
  -- one path, or a cycle spelt through `..` would never be seen as visited.
  -- An absolute path clamps `..` at its root component; a relative one, as when
  -- the root is not a project directory, keeps the `..` it cannot pop.
  local absolute = pandoc.path.is_absolute(joined)
  local segments = {}
  for _, part in ipairs(pandoc.path.split(pandoc.path.normalize(joined))) do
    if part == '..' then
      local last = segments[#segments]
      if last and last ~= '..' and not (absolute and #segments == 1) then
        segments[#segments] = nil
      elseif not absolute then
        segments[#segments + 1] = '..'
      end
    elseif part ~= '.' then
      segments[#segments + 1] = part
    end
  end
  if #segments == 0 then return '.' end
  return pandoc.path.join(segments)
end

--- Recursively collect the content of locally imported Typst files for cache hashing.
--- The block itself compiles from stdin, which Typst places at the root, so its
--- imports resolve against the root; a nested file's imports resolve against its
--- own folder.
--- Missing files are silently skipped; cycles are prevented via visited table.
--- @param source string Typst source to scan for imports
--- @param root string Absolute Typst project root path
--- @param base_dir string Absolute folder that relative imports in source resolve against
--- @param visited table Set of already-visited absolute paths (prevents cycles)
--- @return string Concatenated path+content string for all reachable local imports
function M.collect(source, root, base_dir, visited)
  local parts = {}
  for _, ref in ipairs(extract_local_file_refs(source)) do
    local abs_path = resolve_import_path(ref, root, base_dir)
    if not visited[abs_path] then
      visited[abs_path] = true
      local content = typst_cli.read_file_cached(abs_path)
      if content then
        parts[#parts + 1] = ref .. '\0' .. content
        local sub = M.collect(content, root, pandoc.path.directory(abs_path), visited)
        if sub ~= '' then parts[#parts + 1] = sub end
      end
    end
  end
  return table.concat(parts, '\n')
end

return M
